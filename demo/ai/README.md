# Local settings helper

The helper runs on the Linux host. It converts a sentence into a settings candidate and runs the same `relay-check` executable used by the core. A rejected candidate leaves `accepted.conf` unchanged. The file `result.txt` contains the checker result for the status page.

The model is Qwen2.5 0.5B Instruct, Q4_0 in GGUF format. The file is 428,730,208 bytes. Its licence is Apache 2.0. [Model and licence](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF).

Download the model and runtime once to the Linux disk. Each use costs 0 and needs no network, account or key. The runtime used for the recorded check was b9000, Linux x64, 13,932,900 bytes.

```bash
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-g"
mkdir -p "$FOUNDATION_WORK/model"
curl -fL https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5d/qwen2.5-0.5b-instruct-q4_0.gguf \
    -o "$FOUNDATION_WORK/model/qwen2.5-0.5b-instruct-q4_0.gguf"
curl -fL https://github.com/ggml-org/llama.cpp/releases/download/b9000/llama-b9000-bin-ubuntu-x64.tar.gz \
    -o "$FOUNDATION_WORK/model/runtime-b9000.tar.gz"
tar -xzf "$FOUNDATION_WORK/model/runtime-b9000.tar.gz" -C "$FOUNDATION_WORK/model"
make -C tests/host/relay relay-check OUT="$FOUNDATION_WORK"
python3 demo/ai/settings.py --checker "$FOUNDATION_WORK/relay-check" \
    --state "$FOUNDATION_WORK/settings" \
    --completion "$FOUNDATION_WORK/model/llama-b9000/llama-completion" \
    --model "$FOUNDATION_WORK/model/qwen2.5-0.5b-instruct-q4_0.gguf" \
    --show-candidate --sentence "Trip if current is over 600 A for 100 ms"
```

Exit 0 means the checker accepted the file. Exit 1 means the checker rejected it and printed the error names. Exit 2 means the helper or checker could not complete. Read the accepted values before using them. The checker validates fields and limits. The model interprets the sentence.

T8 uses `--model-output FILE` to send fixed candidate bytes through the same checker and publish path. The optional check sends three sentences to the local model with network access disabled.

```bash
bash tests/host/page/model-smoke.sh \
    "$FOUNDATION_WORK/model/qwen2.5-0.5b-instruct-q4_0.gguf" \
    "$FOUNDATION_WORK/model/llama-b9000/llama-completion"
```

A live run of this check, with the real model and network access off, is saved in [evidence/tests-model-smoke.txt](../../evidence/tests-model-smoke.txt). The model proposed settings for all 3 sentences. The checker accepted the first 2 and rejected the 11000 A pickup as out of range (`RELAY_ERR_PICKUP`).
