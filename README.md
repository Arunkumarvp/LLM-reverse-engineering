# GGUF Reverse Engineering

This folder contains a GGUF model file and a reverse-engineering helper script for inspecting it.

## Contents

- `qwen2.5-0.5b-instruct-q4_k_m.gguf`
  - The model file in GGUF format.
- `reverse_engineer_gguf.sh`
  - Shell script that reads the GGUF file and generates a reverse-engineering report.
- `user-qwen-report.txt`
  - Example output report produced by running the script.
- `qwen-report.txt`
  - A report file created earlier; it may be owned by `root` and not writable without permission changes.

## Purpose

The goal of this repository is to inspect the GGUF model file and extract as much useful reverse-engineering information as possible, including:

- model metadata
- tokenizer hints
- tensor counts and names
- tensor shapes and quantization hints
- GGUF file version and structure

## How It Works

`reverse_engineer_gguf.sh` performs the following steps:

1. Accepts a GGUF model file as input.
2. Accepts an optional output report path via `-o` or `--output`.
3. Validates that the model file exists and that the output path is writable.
4. Writes the report header to the output file.
5. Tries to use `gguf-inspect` if it is installed and available on `PATH`.
6. If `gguf-inspect` is not available, it creates a temporary Python virtual environment (`venv`).
7. Installs the `gguf` Python package inside that virtual environment.
8. Uses `gguf.GGUFReader` to parse the model file directly and collect useful information.
9. Appends the results to the report file.

## Usage

From this directory, run:

```bash
cd /home/redmon/models
bash reverse_engineer_gguf.sh qwen2.5-0.5b-instruct-q4_k_m.gguf
```

This generates the default report file:

```bash
qwen2.5-0.5b-instruct-q4_k_m-reverse-engineer-report.txt
```

To specify a custom output file:

```bash
bash reverse_engineer_gguf.sh qwen2.5-0.5b-instruct-q4_k_m.gguf -o qwen-report.txt
```

## Troubleshooting

- If the script fails because the output file is not writable, either choose a different output filename or change the file permissions.
- If the system Python environment is externally managed, the script uses a temporary virtual environment so it does not install packages system-wide.
- If the report does not contain useful data, make sure the model file is a valid GGUF file.

## Notes

- The report is a static reverse-engineering summary. It does not perform model inference.
- The script is intentionally conservative: it does not modify the GGUF model file.
- The temporary Python virtual environment is cleaned up automatically after the script finishes.

## Understanding the report output

The report is divided into several sections.

### Header

- `Reverse engineering report`: the output file name.
- `Model file`: the GGUF file being inspected.
- `Generated`: UTC timestamp when the report was created.
- `gguf-inspect not found. Using Python fallback.`: indicates the script used the Python fallback parser rather than an external `gguf-inspect` binary.

### SUMMARY

- `GGUF version`: version of the GGUF container/serialization format stored in the file header.
- `Tensor count`: how many tensors are stored in the model file.
- `KV field count`: how many metadata key/value fields are present in the GGUF header.

### METADATA FIELDS

This section lists all GGUF metadata fields found in the file. Each line shows the field name and a raw value extracted from the reader.

Common field names include:

- `general.architecture`: architecture identifier.
- `general.type`: model type.
- `general.name`: model name.
- `general.version`: version string or model release label.
- `general.finetune`: fine-tune or instruction-tuning label.
- `general.size_label`: human-readable size label, such as `qwen-2.5b`.
- `general.file_type`: file type code.
- `general.quantization_version`: quantization scheme version stored in GGUF.
- `qwen2.block_count`: number of transformer blocks.
- `qwen2.context_length`: sequence length / context window size.
- `qwen2.embedding_length`: embedding dimension.
- `qwen2.feed_forward_length`: hidden dimension in the feed-forward layers.
- `qwen2.attention.head_count`: number of attention heads.
- `qwen2.attention.head_count_kv`: key/value head count.
- `qwen2.rope.freq_base`: base frequency used for rotary positional embeddings.
- `qwen2.attention.layer_norm_rms_epsilon`: RMS layer norm epsilon value.
- `tokenizer.ggml.*`: tokenizer configuration values, such as token IDs and tokenizer files.
- `tokenizer.chat_template`: chat system prompt or chat template stored in metadata.

> Note: the current script prints raw reader values for metadata fields. Some string values may appear as numeric or byte-length values rather than decoded text.

### TENSORS

Each tensor line has this structure:

- `name`: tensor identifier in the model.
- `shape=(...)`: tensor dimensions.
- `dtype=<code>`: GGUF quantization or data type code.
- `bytes=`: number of bytes used by this tensor data.
- `elements=`: number of scalar values in the tensor.

Example fields:

- `output.weight`: final output projection matrix.
- `token_embd.weight`: token embedding matrix.
- `blk.N.*`: tensors belonging to transformer block `N`.
- `attn_k`, `attn_q`, `attn_v`: attention key/query/value projection weights.
- `attn_output.weight`: attention output projection.
- `ffn_down.weight`, `ffn_gate.weight`, `ffn_up.weight`: gated feed-forward weights.
- `attn_norm.weight` / `ffn_norm.weight`: layer normalization weights.

#### GGUF dtype codes

The `dtype=` value is a numeric GGUF quantization type code. Common codes include:

- `0` = F32
- `1` = F16
- `2` = Q4_0
- `3` = Q4_1
- `6` = Q5_0
- `7` = Q5_1
- `8` = Q8_0
- `9` = Q8_1
- `10` = Q2_K
- `11` = Q3_K
- `12` = Q4_K
- `13` = Q5_K
- `14` = Q6_K
- `15` = Q8_K
- `16` = IQ2_XXS
- `17` = IQ2_XS
- `18` = IQ3_XXS
- `19` = IQ1_S
- `20` = IQ4_NL
- `21` = IQ3_S
- `22` = IQ2_S
- `23` = Q4_XS
- `24` = I8
- `25` = I16
- `26` = I32
- `27` = I64
- `28` = F64
- `29` = IQ1_M
- `30` = BF16
- `34` = TQ1_0
- `35` = TQ2_0
- `39` = MXFP4
- `40` = NVFP4
- `41` = Q1_0

### TENSOR SAMPLE

This section shows a small sample of tensors with their file data offset, which is useful for locating the raw tensor bytes in the GGUF file.

### What the model structure means

The presence of tensors such as `blk.*.attn_q.weight` and `blk.*.ffn_up.weight` indicates a transformer architecture with multi-head attention and gated feed-forward layers. The `qwen2.*` metadata fields are specific to the QWEN model family.

## Example

A successful run looks like this:

```bash
bash reverse_engineer_gguf.sh qwen2.5-0.5b-instruct-q4_k_m.gguf -o user-qwen-report.txt
```

Then inspect:

```bash
less user-qwen-report.txt
```
