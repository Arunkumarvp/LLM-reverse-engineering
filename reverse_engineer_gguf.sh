#!/usr/bin/env bash
set -euo pipefail

MODEL_FILE=""
OUTPUT_FILE=""

usage() {
  cat <<EOF
Usage: $0 [path/to/model.gguf] [-o path/to/report.txt]

Generate a complete reverse-engineering report for a GGUF model.

Options:
  -o, --output   Output report file path. Defaults to <model-name>-reverse-engineer-report.txt
  -h, --help     Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -o|--output)
      shift
      OUTPUT_FILE=${1:-}
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
    *)
      if [[ -z "$MODEL_FILE" ]]; then
        MODEL_FILE=$1
      else
        echo "Unexpected argument: $1" >&2
        usage
        exit 1
      fi
      ;;
  esac
  shift
done

MODEL_FILE=${MODEL_FILE:-qwen2.5-0.5b-instruct-q4_k_m.gguf}
OUTPUT_FILE=${OUTPUT_FILE:-"$(basename "${MODEL_FILE%.*}")-reverse-engineer-report.txt"}

if [[ ! -f "$MODEL_FILE" ]]; then
  echo "Error: model file not found: $MODEL_FILE" >&2
  exit 1
fi

if [[ -e "$OUTPUT_FILE" && ! -w "$OUTPUT_FILE" ]]; then
  echo "Error: output file exists and is not writable: $OUTPUT_FILE" >&2
  exit 1
fi

cat > "$OUTPUT_FILE" <<EOF
Reverse engineering report: $OUTPUT_FILE
Model file: $MODEL_FILE
Generated: $(date -u +'%Y-%m-%dT%H:%M:%SZ')
EOF

printf "Inspecting GGUF model: %s\nReport: %s\n\n" "$MODEL_FILE" "$OUTPUT_FILE"

if command -v gguf-inspect >/dev/null 2>&1; then
  printf "Using gguf-inspect from PATH...\n\n" | tee -a "$OUTPUT_FILE"
  gguf-inspect "$MODEL_FILE" 2>&1 | tee -a "$OUTPUT_FILE"
  printf "\nReport saved to %s\n" "$OUTPUT_FILE"
  exit 0
fi

if [[ -x ./gguf-inspect ]]; then
  printf "Using local ./gguf-inspect...\n\n" | tee -a "$OUTPUT_FILE"
  ./gguf-inspect "$MODEL_FILE" 2>&1 | tee -a "$OUTPUT_FILE"
  printf "\nReport saved to %s\n" "$OUTPUT_FILE"
  exit 0
fi

printf "gguf-inspect not found. Using Python fallback.\n\n" | tee -a "$OUTPUT_FILE"

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is required" | tee -a "$OUTPUT_FILE" >&2
  exit 1
fi

VENV_DIR=$(mktemp -d)
cleanup() {
  rm -rf "$VENV_DIR"
}
trap cleanup EXIT

python3 -m venv "$VENV_DIR" >/dev/null 2>&1 || {
  echo "Error: unable to create virtual environment" | tee -a "$OUTPUT_FILE" >&2
  exit 1
}

source "$VENV_DIR/bin/activate"
python3 -m pip install --quiet --upgrade pip >/dev/null 2>&1 || true
python3 -m pip install --quiet gguf >/dev/null 2>&1 || {
  echo "Error: unable to install gguf inside virtual environment" | tee -a "$OUTPUT_FILE" >&2
  exit 1
}

"$VENV_DIR/bin/python3" - "$MODEL_FILE" "$OUTPUT_FILE" <<'PY'
import sys
from pprint import pformat

model_path = sys.argv[1]
report_path = sys.argv[2]

import gguf
from gguf import gguf_reader

lines = []

def writeln(message=''):
    lines.append(str(message))


def dump_meta(title, meta):
    writeln(f'--- {title} ---')
    if meta is None:
        writeln('No metadata found.')
        return
    if isinstance(meta, dict):
        for k, v in sorted(meta.items()):
            writeln(f'{k}: {v}')
    else:
        try:
            for k in sorted(meta):
                writeln(f'{k}: {meta[k]}')
        except Exception:
            writeln(pformat(meta))


def infer_tensor_details(tensor):
    shape = getattr(tensor, 'shape', None)
    dtype = getattr(tensor, 'tensor_type', None)
    if shape is not None:
        shape = tuple(int(x) for x in shape)
    if dtype is None:
        dtype = getattr(tensor, 'dtype', None)
    return shape, dtype

reader = gguf_reader.GGUFReader(model_path)

writeln('--- SUMMARY ---')
writeln(f'GGUF version: {reader.get_field("GGUF.version").parts[0][0] if reader.get_field("GGUF.version") else "unknown"}')
writeln(f'Tensor count: {reader.get_field("GGUF.tensor_count").parts[0][0] if reader.get_field("GGUF.tensor_count") else "unknown"}')
writeln(f'KV field count: {reader.get_field("GGUF.kv_count").parts[0][0] if reader.get_field("GGUF.kv_count") else "unknown"}')

fields = reader.fields
writeln('\n--- METADATA FIELDS ---')
for key, field in fields.items():
    if key.startswith('GGUF.'):
        continue
    try:
        value = field.parts[0][0] if field.parts and field.parts[0] else None
    except Exception:
        value = '<unable to decode>'
    writeln(f'{key}: {value}')

writeln('\n--- TENSORS ---')
tensors = reader.tensors
writeln(f'Total tensors: {len(tensors)}')
for idx, tensor in enumerate(tensors[:200], start=1):
    shape, dtype = infer_tensor_details(tensor)
    writeln(f'{idx}. {tensor.name}: shape={shape} dtype={dtype} bytes={tensor.n_bytes} elements={tensor.n_elements}')

writeln('\n--- TENSOR SAMPLE ---')
for tensor in tensors[:10]:
    shape, dtype = infer_tensor_details(tensor)
    writeln(f'{tensor.name}: shape={shape} dtype={dtype} data_offset={tensor.data_offset}')

with open(report_path, 'a', encoding='utf-8') as outf:
    outf.write('\n'.join(lines) + '\n')

print(f'Report saved to {report_path}')
PY

printf "\nDone. Full report saved to %s\n" "$OUTPUT_FILE"
