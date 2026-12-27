#!/usr/bin/env bash
# Smoke test of an embedding-gateway image, run the way a deployment runs it: one container per model, side by side,
# read-only, without capabilities, with its memory limit, on an internal Docker network. A throwaway client container
# (a pinned Python image) on the same network calls the OpenAI-compatible POST /v1/embeddings.
#
# For each model: health, the model name, the number of values per text, the order of several texts, a text at the
# limit, a clear error for a longer one, a question that finds the passage with the same meaning in another language,
# and the vectors of two fixed texts against tests/reference/<model>.json. Prints times and the servers' memory, then
# removes everything it created (by name). Nothing is published on the host.
#
# Usage: tests/smoke-test.sh <image>   (needs only docker)
#   SMOKE_NAME       prefix of the names of the containers and the network (default embedding-gateway-smoke)
#   WRITE_REFERENCE  set to 1 to write tests/reference/ from this image instead of comparing with it. Only for a
#                    deliberate change of the vectors: every stored vector then has to be computed again.
set -euo pipefail

image=${1:?usage: smoke-test.sh <image>}
here=$(cd "$(dirname "$0")" && pwd)
name=${SMOKE_NAME:-embedding-gateway-smoke}
net=$name-net gemma=$name-gemma granite=$name-granite client=$name-client
# python:3.14-slim, the multi-platform index (amd64 and arm64)
client_image=python:3.14-slim@sha256:03d49e06b761277805c529646a538515c22d7b1e2240fc62b704b0e027a2ae2e

cleanup() {
  docker rm -f "$gemma" "$granite" "$client" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# Without a model name the container must say what is missing and stop
status=0
out=$(docker run --rm --network none "$image" 2>&1) || status=$?
[[ $status == 64 && $out == *"name the model to serve"* ]] || fail "no model named: exit $status, $out"

# llama-server loads the build of its CPU code that fits the processor. Without the plain x86-64 one the image would not
# start on an older amd64 processor, which the test host's own would not show
if [[ $(docker image inspect -f '{{.Architecture}}' "$image") == amd64 ]]; then
  docker run --rm --network none --entrypoint test "$image" -f /app/libggml-cpu-x64.so ||
    fail "no CPU build for every amd64 processor (libggml-cpu-x64.so)"
fi

docker network create --internal "$net" >/dev/null
serve() { # container alias memory model
  docker run -d --name "$1" --network "$net" --network-alias "$2" \
    --read-only --memory "$3" --memory-swap "$3" --pids-limit 256 \
    --cap-drop ALL --security-opt no-new-privileges:true --health-start-interval 2s \
    "$image" "$4" >/dev/null
}
serve "$gemma" gemma 1g embeddinggemma-300m
serve "$granite" granite 512m granite-embedding-107m-multilingual
docker run -d --name "$client" --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges:true \
  --user 65534:65534 "$client_image" sleep infinity >/dev/null

for server in "$gemma" "$granite"; do
  status=
  for _ in $(seq 120); do
    status=$(docker inspect -f '{{.State.Status}} {{.State.Health.Status}}' "$server")
    case $status in
      "running healthy") break ;;
      running*) sleep 2 ;;
      *) break ;;
    esac
  done
  if [[ $status != "running healthy" ]]; then
    docker logs "$server" 2>&1 | tail -50
    fail "$server did not become healthy: $status"
  fi
done

check() { # host model values longest-words too-long-words query-prefix passage-prefix
  local reference=
  if [[ ${WRITE_REFERENCE:-} != 1 ]]; then
    [[ -s $here/reference/$2.json ]] || fail "tests/reference/$2.json is missing or empty"
    reference=$(cat "$here/reference/$2.json")
  fi
  docker exec -i -e WRITE_REFERENCE="${WRITE_REFERENCE:-}" -e REFERENCE="$reference" "$client" \
    python3 - "$@" < "$here/client.py"
}
run() { # model arguments of check
  local out
  out=$(check "$@") || { echo "$out"; fail "checks of $2"; }
  grep -v '^REFERENCE=' <<< "$out"
  if [[ ${WRITE_REFERENCE:-} == 1 ]]; then
    sed -n 's/^REFERENCE=//p' <<< "$out" > "$here/reference/$2.json"
    echo "wrote tests/reference/$2.json"
  fi
}
# "word " is one token for both tokenizers, so these are just under and just over 2,048 and 512 tokens
run gemma embeddinggemma-300m 768 2000 2100 'task: search result | query: ' 'title: none | text: '
run granite granite-embedding-107m-multilingual 384 490 530 '' ''

for server in "$gemma" "$granite"; do
  echo "$server memory: $(docker stats --no-stream --format '{{.MemUsage}}' "$server")"
done
echo "ok: smoke test"
