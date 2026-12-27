# syntax=docker/dockerfile:1.7
#
# Text embeddings: llama.cpp's llama-server with EmbeddingGemma 300M and Granite 107M multilingual, one container per
# model (README "Run"). The model files are part of the image (checked against their SHA-256), so a container needs no
# download and no volume. The workflow .github/workflows/image.yml builds, tests and publishes it for
# linux/amd64 and linux/arm64.
#
# A new server or model file can change the vectors that callers have stored: tests/smoke-test.sh compares them with
# tests/reference/ and fails when they moved.

# The published llama.cpp server image, release b13681
FROM ghcr.io/ggml-org/llama.cpp:server-b13681@sha256:51eedc876589a6ac3f0d99b62aa37a538250801c3045e9fdf344cd3c3bdd63fe
LABEL org.opencontainers.image.title="embedding-gateway" \
      org.opencontainers.image.description="EmbeddingGemma 300M and Granite 107M multilingual with llama.cpp's llama-server, OpenAI-compatible POST /v1/embeddings on port 8080. EmbeddingGemma is under the Gemma Terms of Use, including its use restrictions: see /licenses in the image."
# Created before the ADDs: a directory that ADD --chmod=0644 creates cannot be entered by an unprivileged user
RUN mkdir /opt/models /licenses
ADD --chmod=0644 --checksum=sha256:b5ce9d77a3fc4b3b39ccb5643c36777911cc4eb46a66962eadfa3f5f60490d63 \
    https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF/resolve/0f741b5a6585bd53aeb15cd1372c56f2a0f65e12/embeddinggemma-300M-Q8_0.gguf \
    /opt/models/
ADD --chmod=0644 --checksum=sha256:15691dfe830257f569a1e3521977351d16eac18e48e414908dc98ed9b8455e07 \
    https://huggingface.co/bartowski/granite-embedding-107m-multilingual-GGUF/resolve/52fed1c818636b7cb8c4e4e3ae73189efeb78081/granite-embedding-107m-multilingual-Q8_0.gguf \
    /opt/models/
COPY --chmod=0644 NOTICE THIRD-PARTY.md LICENSE licenses/* /licenses/
COPY --chmod=0755 serve-model /usr/local/bin/serve-model
USER 10001:10001
# The base image's llama-server finds its libraries only from its own directory
WORKDIR /app
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s \
    CMD curl -fsS -o /dev/null --max-time 4 http://127.0.0.1:8080/health
ENTRYPOINT ["serve-model"]
