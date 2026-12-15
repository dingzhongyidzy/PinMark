#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
[[ "$repo" == */PinMark || "$repo" == */pinmark ]] || {
  echo "Run this in the published PinMark repository." >&2
  exit 1
}
echo '👍   Issue   Request'
gh api --paginate "repos/$repo/issues?state=open&labels=enhancement&per_page=100" \
  --jq '.[] | select(.pull_request == null) | [.reactions["+1"], .number, .title] | @tsv' | sort -k1,1nr -k2,2n
