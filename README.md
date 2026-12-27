# embedding-gateway

Small multilingual text embedding models as a container image, for self-hosting behind an OpenAI-compatible proxy.

The image runs [llama.cpp](https://github.com/ggml-org/llama.cpp)'s `llama-server` (release `b13681`) on a CPU and
answers the OpenAI-compatible `POST /v1/embeddings` on port 8080. Both model files are part of the image and are
checked against their SHA-256 at build time, so a container downloads nothing and needs no volume. It is built for
`linux/amd64` and `linux/arm64`, under one reference: a host pulls the image of its own processor type.

> Status: alpha. Image tags, defaults and the command line can still change between releases. Pin an image by its
> digest (see [Image tags](#image-tags)).

> EmbeddingGemma is under the [Gemma Terms of Use](licenses/GEMMA_TERMS_OF_USE.md), which restrict what it may be used
> for. By downloading or running the image you accept them. See [THIRD-PARTY.md](THIRD-PARTY.md).

## Models

One container serves one model, named by the command after the image.

| | `embeddinggemma-300m` | `granite-embedding-107m-multilingual` |
| --- | --- | --- |
| Model | EmbeddingGemma 300M, 8 bit | Granite Embedding 107M multilingual, 8 bit |
| Numbers per text | 768 | 384 |
| Longest text | 2,048 tokens | 512 tokens |
| Strength | accuracy, many languages | speed, little memory. Russian is not officially supported |
| Memory limit to set | 1 GB (about 480 MB used) | 512 MB (about 250 MB used) |
| Pooling | mean | CLS |

The vectors of the two models can never be compared with each other: store the model's name next to every vector.

## What the caller has to do

The server passes texts to the model as they are.

- **Cut long texts.** A text over the limit is refused with HTTP 400 ("... is too large to process" or "... is larger
  than the max context size"), and with it the whole request. Tokens are not characters: cut with a margin, or cut
  shorter and try again after such an error.
- **Add the prefixes** that EmbeddingGemma expects. Without them it still answers, but finds less.

  | For | Prefix |
  | --- | --- |
  | a question | `task: search result \| query: ` |
  | a passage | `title: none \| text: ` |

  Granite needs none.

## Run

```sh
docker run -d --name embeddinggemma -p 127.0.0.1:8080:8080 \
  --read-only --memory 1g --cap-drop ALL --security-opt no-new-privileges:true \
  ghcr.io/drmeosch/embedding-gateway:<short commit SHA>@sha256:<digest> embeddinggemma-300m

docker run -d --name granite-embedding -p 127.0.0.1:8081:8080 \
  --read-only --memory 512m --cap-drop ALL --security-opt no-new-privileges:true \
  ghcr.io/drmeosch/embedding-gateway:<short commit SHA>@sha256:<digest> granite-embedding-107m-multilingual
```

The server has no authentication: keep the port on a private network or behind a proxy that checks keys, as above
where it is only published on the loopback address. The container runs as an unprivileged user, works with a read-only
root file system and without outbound network access, and reports its state through the Docker health check
(`GET /health`).

```sh
curl -fsS http://127.0.0.1:8080/v1/embeddings \
  -H 'Content-Type: application/json' \
  -d '{"model": "embeddinggemma-300m", "input": ["task: search result | query: How do plants grow?"]}'
```

`input` is one text or a list; the vectors come back in the order of the texts, each scaled to length 1.

In an OpenAI-compatible proxy, register each container as an OpenAI-compatible embedding model with the base URL
`http://<host>:8080/v1`, the model name from the table and any API key.

## Command line

The image starts `llama-server` through [`serve-model`](serve-model):

| Flag | Why |
| --- | --- |
| `--offline`, `--no-webui` | Never download anything; the API only. |
| `--no-slots`, `--cache-ram 0` | Nothing of a request is kept or shown after it is answered, and memory does not grow with a prompt cache. |
| `--embeddings`, `--model`, `--alias`, `--pooling` | The model, its name in requests and how it forms one vector from a text. |
| `-c 8192` or `-c 2048`, `-np 4` | Four texts at once. The context is shared by them, so the longest text is a quarter of `-c`. |
| `-b 2048 -ub 2048` | A whole text is processed in one batch. |
| `-t 2` | Two CPU threads. |

Arguments after the model name are appended and override these (the last value wins), for example
`embeddinggemma-300m -t 4`. Changing `-np` or `-c` changes the longest text.

Speed depends on the CPU. The amd64 image runs on every 64-bit x86 processor: at start `llama-server` loads the
build of its CPU code that fits. Without AVX2 (Intel before 2013, or a virtual machine that hides it; `lscpu` shows
the flags) it is several times slower. Measured with 276 passages of about 360 characters (25,000 tokens), 16 per
request, on two cores (the 4 minutes are calculated from 40 passages):

| Processor | `embeddinggemma-300m` | `granite-embedding-107m-multilingual` |
| --- | --- | --- |
| arm64, Neoverse N1 | 44 s | 7 s |
| amd64 without AVX (SSE4.2 only) | about 4 minutes | 28 s |

A request with several long texts can therefore take a minute or more with EmbeddingGemma; set the proxy's time limit
for that.

## When the server is busy

- **Too many requests:** nothing is refused. Texts wait in a queue without a limit until one of the four places is
  free, and `GET /health` keeps answering `ok`. The caller's own time limit is the only sign, so set one that fits the
  size of the request, and send the request to another server when it passes. The server drops the waiting texts of a
  caller that hung up; the batch it is working on is finished first, which can take several seconds.
- **Out of memory:** when the container passes its memory limit, the server is killed and open requests end with a
  closed connection. With a restart policy it comes back within seconds and answers HTTP 503 (`Loading model`) until
  the model is loaded.

## Image tags

Images are published to `ghcr.io/drmeosch/embedding-gateway` by every push to `main` that changes the image, tagged
with the short commit SHA. That tag covers both processor types; the same tag with `-amd64` or `-arm64` behind it is
one of its two parts. Each run prints the exact reference, `<repository>:<tag>@sha256:<digest>`, in its summary.
For a deployment, use that reference with its digest: it always names the same image.

The run then proposes the image to the maintainer's private deployment repository: a pull request that changes only
the image lines and merges by itself once approved there. It needs the GitHub environment `infra-bump` with a GitHub
App's credentials; a fork has none, so remove the `bump` job there.

## Vectors stay the same

Stored vectors are only useful while the server computes the same ones. A new llama.cpp release or model file can
change them, so both are pinned, and the smoke test compares the vectors of fixed texts with
[`tests/reference/`](tests/reference). An update that moves them fails the test, so it is neither published nor
deployed.

The two processor types do not compute exactly the same vectors, but they fit together: the reference vectors are from
arm64, and the amd64 image has to match them within the same limit. With the 276 passages above and 40 questions, the
same text had a similarity of at least 0.9995 (EmbeddingGemma) and 0.9999 (Granite) between arm64 and amd64. When half
of the passages came from each, the best passage stayed the same for every question. So one index can hold vectors from
both.

If such a change is wanted, write new reference vectors with `WRITE_REFERENCE=1 tests/smoke-test.sh <image>`, and
compute every stored vector of that model again when the image is deployed.

## Build and test

```sh
docker build -t embedding-gateway .          # on amd64 or arm64; downloads about 460 MB
tests/smoke-test.sh embedding-gateway        # needs only Docker
```

The smoke test runs one container per model, read-only on an internal Docker network, and checks health, the number
of values, the order of several texts, the length limit, the error for a longer text, that a question finds the
passage with the same meaning in another language, and the reference vectors.

[`.github/workflows/image.yml`](.github/workflows/image.yml) does the same on GitHub-hosted amd64 and arm64
runners for pull requests, and on `main` also publishes the tested images as one.

## Licence

The files of this repository are under the [MIT licence](LICENSE). The licence texts in [`licenses/`](licenses) belong
to their owners. The image bundles third-party software and model weights under their own licences, listed in
[THIRD-PARTY.md](THIRD-PARTY.md). Security issues: see [SECURITY.md](SECURITY.md).
