#!/bin/sh
# Publish a new copy of the RS101 reported-numbers page to GitHub Pages.
# Usage (in the workspace box, which has network access):
#   TOKEN=github_pat_... sh publish.sh /path/to/index.html
# The token is the fine-grained one owned by the rs101-official org, named "GitHub rs101-official publish token"
# (Contents: read and write, repo rs101-official/rs101-official.github.io only, expires 20 Dec 2027).
set -e
FILE="${1:?usage: publish.sh /path/to/index.html}"
[ -s "$FILE" ] || { echo "refusing to publish an empty file"; exit 1; }
: "${TOKEN:?set TOKEN to the GitHub token}"
API=https://api.github.com/repos/rs101-official/rs101-official.github.io/contents/index.html
SHA=$(curl -sS -m 30 -H "Authorization: Bearer $TOKEN" "$API" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("sha",""))')
PAYLOAD=$(mktemp)
python3 - "$FILE" "$SHA" > "$PAYLOAD" <<'PY'
import base64, json, sys
data = open(sys.argv[1], 'rb').read()
p = {"message": "Update reported-numbers page", "content": base64.b64encode(data).decode(), "branch": "main"}
if sys.argv[2]:
    p["sha"] = sys.argv[2]
print(json.dumps(p))
PY
curl -sS -m 30 -X PUT "$API" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  --data-binary @"$PAYLOAD" -o /tmp/rs101-publish-result.json -w 'http=%{http_code}\n'
rm -f "$PAYLOAD"
python3 - <<'PY'
import json
d = json.load(open('/tmp/rs101-publish-result.json'))
print("commit", (d.get("commit") or {}).get("sha"), "size", (d.get("content") or {}).get("size"), d.get("message", ""))
PY
