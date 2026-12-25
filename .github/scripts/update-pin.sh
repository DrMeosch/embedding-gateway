#!/bin/bash
# Sets the image reference the deployment repository pins:
#   update-pin.sh <checkout> <reference> [<pending>]
# <reference> is ghcr.io/drmeosch/embedding-gateway:<short commit>@sha256:<digest>, <pending> the commit of a still
# open pull request that proposes a build. Edits only the image lines that pin a build of this repository and leaves
# them uncommitted; no change means there is nothing to propose. The logs of this repository are public and the
# deployment repository is not: never print a file name or a line of the checkout. Needs GITHUB_REPOSITORY and GH_TOKEN
# to compare commits.
set -euo pipefail

usage='usage: update-pin.sh <checkout> <reference> [<pending>]'
checkout=${1:?$usage}
reference=${2:?$usage}
pending=${3:-}
image='ghcr\.io/drmeosch/embedding-gateway'
pattern="^ *image: $image:[0-9a-f]{7}@sha256:[0-9a-f]{64}\$"
fail() { echo "::error::$*" >&2; exit 1; }
nothing_to_do() { echo "::notice::$1, nothing to propose"; exit 0; }

[[ $reference =~ ^$image:([0-9a-f]{7})@sha256:[0-9a-f]{64}$ ]] || fail "'$reference' is not a pinned reference"
build=${BASH_REMATCH[1]}

# The first builds exist before the deployment uses the image
lines=$(git -C "$checkout" grep -hE "^ *image: .*$image" -- '*.yml' '*.yaml') ||
  nothing_to_do "the deployment does not use this image yet"
# A line in another form would stay on its old build without anyone noticing
! grep -qvE "$pattern" <<< "$lines" || fail "an image line does not pin a build by commit and digest"
found=$(git -C "$checkout" grep -lE "$pattern" -- '*.yml' '*.yaml')
mapfile -t files <<< "$found"
cd "$checkout"

# Running an old workflow run again must not move the deployment or the open pull request back
builds() { sed -nE "\\#$pattern#s#.*:([0-9a-f]{7})@.*#\\1#p" "$@" | sort -u; }
compare() { # prints the status of $build against each pinned build read from stdin
  local current status
  while read -r current; do
    status=$(gh api "repos/$GITHUB_REPOSITORY/compare/$current...$build" --jq .status)
    [[ $status =~ ^(ahead|identical|behind)$ ]] || fail "cannot order the builds $current and $build: $status"
    echo "$status"
  done
}

deployed=$(builds -- "${files[@]}" | compare)
if grep -qx behind <<< "$deployed"; then nothing_to_do "a newer build is deployed"; fi
if ! grep -qvx identical <<< "$deployed"; then nothing_to_do "this build is deployed"; fi
if [[ -n $pending ]]; then
  lines=$(git grep -hE "$pattern" "$pending" -- '*.yml' '*.yaml') || fail "the open pull request pins no build"
  # The same build goes on: an earlier run may have failed before it switched auto-merge on
  proposed=$(builds <<< "$lines" | compare)
  if grep -qx behind <<< "$proposed"; then nothing_to_do "a newer build is proposed"; fi
fi

sed -i -E "\\#$pattern#s#ghcr\\.io/.*#$reference#" -- "${files[@]}"
