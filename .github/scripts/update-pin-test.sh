#!/bin/bash
# Test of update-pin.sh against a made-up deployment checkout and a stand-in for gh.
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/update-pin.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# GitHub's compare/<base>...<head> gives the status of head against base. $STATUS_<base> answers for the build <base>
# against the new build bbbbbbb; any other request gets no answer
mkdir "$work/bin"
cat > "$work/bin/gh" <<'END'
#!/bin/sh
case "$1 $2" in
  "api repos/example/example/compare/aaaaaaa...bbbbbbb") echo "$STATUS_aaaaaaa" ;;
  "api repos/example/example/compare/bbbbbbb...bbbbbbb") echo identical ;;
  "api repos/example/example/compare/ccccccc...bbbbbbb") echo "$STATUS_ccccccc" ;;
  *) exit 1 ;;
esac
END
chmod +x "$work/bin/gh"

image=ghcr.io/drmeosch/embedding-gateway
ref() { # hex-letter
  local commit digest
  commit=$(printf '%7s' '') digest=$(printf '%64s' '')
  printf '%s:%s@sha256:%s' "$image" "${commit// /$1}" "${digest// /$1}"
}
repo=$work/repo
one=$repo/one/compose.yml
two=$repo/two/compose.yml
# Another image and a mention of this one, which must never change
other=$repo/other.yml
git init -q "$repo"
mkdir "$repo/one" "$repo/two"
printf '    image: ghcr.io/example/other:1.0.0\n    # see %s\n' "$(ref a)" > "$other"
untouched=$(cat "$other")

write() { # first-line second-line
  printf 'services:\n  one:\n    image: %s\n' "$1" > "$one"
  printf 'services:\n  two:\n    image: %s\n' "$2" > "$two"
  git -C "$repo" add -A
}
run() { # first-line second-line [pending-ref]; prints the output, keeps the exit status
  write "$1" "$2"
  PATH=$work/bin:$PATH GITHUB_REPOSITORY=example/example "$script" "$repo" "$(ref b)" "${3:-}" 2>&1
}
pinned() { sed -n 's/^    image: //p' "$one" "$two" | paste -sd' '; }
new="$(ref b) $(ref b)"
old="$(ref a) $(ref a)"
quiet() { [[ $1 != *.yml* ]] || fail "the output names a file of the checkout: $1"; }

export STATUS_aaaaaaa=ahead STATUS_ccccccc=behind
out=$(run "$(ref a)" "$(ref a)") || fail "a newer build was refused: $out"
quiet "$out"
[[ $(pinned) == "$new" ]] || fail "a newer build was not set: $(pinned)"
[[ $(cat "$other") == "$untouched" ]] || fail "another file changed"

for status in behind identical; do
  out=$(STATUS_aaaaaaa=$status run "$(ref a)" "$(ref a)") || fail "$status is an error: $out"
  quiet "$out"
  [[ $(pinned) == "$old" ]] || fail "the references changed although the status is $status"
done

out=$(run "$(ref c)" "$(ref a)") || fail "one newer deployed line is an error: $out"
[[ $(pinned) == "$(ref c) $(ref a)" ]] || fail "a newer deployed build was moved back: $(pinned)"

out=$(STATUS_aaaaaaa=diverged run "$(ref a)" "$(ref a)") && fail "diverged builds were accepted"
quiet "$out"

out=$(run example/other:1 example/other:2) || fail "a deployment without the image is an error: $out"
[[ $(pinned) == "example/other:1 example/other:2" ]] || fail "another image was changed"

out=$(run "$(ref a)" "$image:latest") && fail "a line without a digest was accepted"
quiet "$out"

write "$(ref c)" "$(ref c)"
git -C "$repo" -c user.name=test -c user.email=test@example.com commit -qm pending
git -C "$repo" tag pending

out=$(run "$(ref a)" "$(ref a)" pending) || fail "a newer pending build is an error: $out"
quiet "$out"
[[ $(pinned) == "$old" ]] || fail "an older build replaces the pending one"

for status in ahead identical; do
  out=$(STATUS_ccccccc=$status run "$(ref a)" "$(ref a)" pending) || fail "pending $status is an error: $out"
  [[ $(pinned) == "$new" ]] || fail "the build was not set although the pending status is $status"
done

write "$(ref a)" "$(ref a)"
out=$("$script" "$repo" "$image:latest" 2>&1) && fail "an unpinned reference was accepted"
[[ $(pinned) == "$old" ]] || fail "a wrong reference changed the checkout"
echo "ok: update-pin.sh"
