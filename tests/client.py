"""Runs inside the client container of smoke-test.sh, against one server."""

import json
import math
import os
import sys
import time
import urllib.error
import urllib.request

host, model = sys.argv[1:3]
values, fits, too_long = map(int, sys.argv[3:6])
query_prefix, passage_prefix = sys.argv[6:8]
base = f"http://{host}:8080"


def embed(texts):
    body = json.dumps({"model": model, "input": texts}).encode()
    request = urllib.request.Request(base + "/v1/embeddings", data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=300) as response:
        answer = json.load(response)
    assert answer["model"] == model, f"the server calls itself {answer['model']}"
    assert [item["index"] for item in answer["data"]] == list(range(len(texts))), "indexes out of order"
    vectors = [item["embedding"] for item in answer["data"]]
    assert all(len(vector) == values for vector in vectors), f"{[len(v) for v in vectors]} values, not {values}"
    return vectors


def cosine(a, b):
    return sum(x * y for x, y in zip(a, b)) / math.sqrt(sum(x * x for x in a) * sum(y * y for y in b))


passages = [
    "Der Eiffelturm in Paris wurde für die Weltausstellung 1889 gebaut.",
    "Photosynthese ist der Vorgang, mit dem Pflanzen aus Licht, Wasser und Kohlendioxid Zucker herstellen.",
    "Die Zentralbank hat den Leitzins angehoben, um die Inflation zu bremsen.",
    "Ein Sauerteig braucht Mehl, Wasser und mehrere Tage Geduld.",
]
passages = [passage_prefix + text for text in passages]
question = query_prefix + "How do plants make their food from sunlight?"

# Several texts in one request come back in the order sent: each equals the vector of the same text sent alone
together = embed(passages)
for text, vector in zip(passages, together):
    alone = embed([text])[0]
    assert cosine(alone, vector) > 0.999, f"a vector of the list does not belong to its text: {text}"

scores = [cosine(embed([question])[0], vector) for vector in together]
print(f"{model}: question to passages " + " ".join(f"{score:.3f}" for score in scores))
assert scores.index(max(scores)) == 1, "the passage with the same meaning was not found"

start = time.monotonic()
embed(["word " * fits] * 4)
print(f"{model}: 4 texts of about {fits} tokens in {time.monotonic() - start:.1f} s")

try:
    embed(["word " * too_long])
except urllib.error.HTTPError as error:
    message = json.load(error)["error"]["message"]
    print(f"{model}: a longer text gets HTTP {error.code}: {message}")
    assert 400 <= error.code < 500 or "too large" in message, "not an error the caller can understand"
    assert "too large" in message or "context" in message, "the error does not say that the text is too long"
else:
    raise AssertionError(f"a text of about {too_long} tokens was accepted")
embed([question])  # the server still answers afterwards

fixed = embed(passages[:1] + [question])
if os.environ["WRITE_REFERENCE"] == "1":
    print("REFERENCE=" + json.dumps([[round(x, 6) for x in vector] for vector in fixed], separators=(",", ":")))
else:
    reference = os.environ["REFERENCE"]
    similarity = [cosine(a, b) for a, b in zip(fixed, json.loads(reference), strict=True)]
    print(f"{model}: similarity to the reference vectors " + " ".join(f"{s:.6f}" for s in similarity))
    assert min(similarity) > 0.999, "the vectors changed: stored vectors of this model would no longer match"
