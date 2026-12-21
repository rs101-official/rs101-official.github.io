#!/bin/sh
# Publish the generated RS101 page to the rs101-official GitHub Pages repository.
# Usage: TOKEN=<approved token> sh publish.sh /path/to/index.html
# The token is limited to Contents read/write for rs101-official/rs101-official.github.io.
set -eu

FILE=${1:?usage: publish.sh /path/to/index.html}
if [ ! -s "$FILE" ]; then
  echo "PUBLISH FAILED: input HTML is missing or empty" >&2
  exit 1
fi
: "${TOKEN:?set TOKEN to the GitHub token}"

API=https://api.github.com/repos/rs101-official/rs101-official.github.io/contents/index.html
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' 0
trap 'exit 1' HUP INT TERM
GET_RESPONSE="$TMP_DIR/get.json"
PAYLOAD="$TMP_DIR/payload.json"
PUT_RESPONSE="$TMP_DIR/put.json"

if ! GET_HTTP_STATUS=$(curl --fail --silent --show-error --max-time 30 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "$API" -o "$GET_RESPONSE" -w '%{http_code}'); then
  echo "PUBLISH FAILED: could not read current index.html from GitHub" >&2
  exit 1
fi
if [ "$GET_HTTP_STATUS" != 200 ]; then
  echo "PUBLISH FAILED: unexpected GitHub read status $GET_HTTP_STATUS" >&2
  exit 1
fi
if ! SHA=$(python3 - "$GET_RESPONSE" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(1)
print(data.get("sha", ""))
PY
); then
  echo "PUBLISH FAILED: GitHub returned an unreadable current-file response" >&2
  exit 1
fi
if [ -z "$SHA" ]; then
  echo "PUBLISH FAILED: current index.html blob SHA is missing" >&2
  exit 1
fi

if ! python3 - "$FILE" "$SHA" > "$PAYLOAD" <<'PY'
import base64, json, sys
with open(sys.argv[1], "rb") as f:
    content = base64.b64encode(f.read()).decode("ascii")
payload = {
    "message": "Update reported-numbers page",
    "content": content,
    "branch": "main",
    "sha": sys.argv[2],
}
print(json.dumps(payload))
PY
then
  echo "PUBLISH FAILED: could not prepare GitHub update payload" >&2
  exit 1
fi

if ! HTTP_STATUS=$(curl --fail --silent --show-error --max-time 30 \
  --request PUT "$API" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  --data-binary @"$PAYLOAD" \
  -o "$PUT_RESPONSE" -w '%{http_code}'); then
  echo "PUBLISH FAILED: GitHub rejected the update request (HTTP ${HTTP_STATUS:-unknown})" >&2
  exit 1
fi
case "$HTTP_STATUS" in
  200|201) ;;
  *)
    echo "PUBLISH FAILED: unexpected GitHub write status $HTTP_STATUS" >&2
    exit 1
    ;;
esac

if ! COMMIT_SHA=$(python3 - "$PUT_RESPONSE" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(1)
print(((data.get("commit") or {}).get("sha")) or "")
PY
); then
  echo "PUBLISH FAILED: GitHub returned an unreadable commit response" >&2
  exit 1
fi
if [ -z "$COMMIT_SHA" ]; then
  echo "PUBLISH FAILED: GitHub response did not include a commit SHA" >&2
  exit 1
fi
SIZE=$(python3 - "$PUT_RESPONSE" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("unknown")
else:
    print(((data.get("content") or {}).get("size")) or "unknown")
PY
)
printf 'PUBLISHED http=%s commit=%s size=%s\n' "$HTTP_STATUS" "$COMMIT_SHA" "$SIZE"
