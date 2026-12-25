# Third-party software and models in the image

The files of this repository are under the [MIT licence](LICENSE). The published image also contains the third-party
software and model weights below, each under its own licence. The licence texts are in [`licenses/`](licenses) and, in
the image, in `/licenses`.

## EmbeddingGemma 300M and its GGUF conversion

- Model: [google/embeddinggemma-300m](https://huggingface.co/google/embeddinggemma-300m) by Google.
- Conversion: [ggml-org/embeddinggemma-300M-GGUF](https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF), revision
  `0f741b5a6585bd53aeb15cd1372c56f2a0f65e12`. The image contains its file `embeddinggemma-300M-Q8_0.gguf`, converted
  to GGUF and quantised to 8 bits by ggml-org, so it is a modified form of Google's weights. This project includes it
  unchanged.
- Licence: **not an open-source licence.** It is under the
  [Gemma Terms of Use](licenses/GEMMA_TERMS_OF_USE.md) with the
  [Gemma Prohibited Use Policy](licenses/GEMMA_PROHIBITED_USE_POLICY.md).

Gemma is provided under and subject to the Gemma Terms of Use found at gemma.ai/resources/terms (see also
[NOTICE](NOTICE)).

**Use restrictions.** Whoever downloads, runs or passes on the image or the model may use it only as Section 3.2 of
the Gemma Terms of Use allows: not for the restricted uses of the Gemma Prohibited Use Policy and not in violation of
applicable laws and regulations. These restrictions are a condition of receiving the model from this project. Anyone
who passes the model or the image on must include them in the agreement they pass it on under, and hand over a copy of
the terms.

## Granite Embedding 107M multilingual and its GGUF conversion

- Model:
  [ibm-granite/granite-embedding-107m-multilingual](https://huggingface.co/ibm-granite/granite-embedding-107m-multilingual)
  by IBM, licence [Apache-2.0](licenses/Apache-2.0.txt).
- Conversion:
  [bartowski/granite-embedding-107m-multilingual-GGUF](https://huggingface.co/bartowski/granite-embedding-107m-multilingual-GGUF),
  revision `52fed1c818636b7cb8c4e4e3ae73189efeb78081`, licence Apache-2.0. The image contains its file
  `granite-embedding-107m-multilingual-Q8_0.gguf` (converted to GGUF and quantised to 8 bits) unchanged.

## llama.cpp (`llama-server`)

- The base image is the project's published server image, `ghcr.io/ggml-org/llama.cpp:server-b13681`, pinned by digest
  in the [Dockerfile](Dockerfile). Source:
  [ggml-org/llama.cpp, release b13681](https://github.com/ggml-org/llama.cpp/tree/b13681).
- Licence: [MIT](licenses/llama.cpp-LICENSE.txt), Copyright (c) 2023-2026 The ggml authors.
- Code that llama.cpp vendors is under its own licences, listed in
  [`vendor/`](https://github.com/ggml-org/llama.cpp/tree/b13681/vendor) and
  [`licenses/`](https://github.com/ggml-org/llama.cpp/tree/b13681/licenses) of that release.

## Ubuntu

The base image is built on Ubuntu 26.04. The licence of every Ubuntu package in the image is in
`/usr/share/doc/<package>/copyright` inside it; the source of every package is available from Ubuntu.
