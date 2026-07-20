#!/usr/bin/env bash
# publish-graph.sh — publish an HTML file to the user's OneDrive via Microsoft Graph.
# NOTE: graph.microsoft.com routes to whichever SPO farm holds the caller's OneDrive (based on the
# token) — including dogfood rings like *.sharepoint-df.com — so Graph "just works" for own-drive
# uploads. Use Vroom (_api/v2.0) only when you hold a SharePoint-audience token or want to target a
# specific SharePoint site directly (see references/api.md).
#
# Usage:
#   export GRAPH_TOKEN="<delegated access token with Files.ReadWrite>"
#   ./publish-graph.sh <file.html> ["Agent HTML/<name>.html"]
#
# The 2nd arg is the drive-root-relative dest path (default: Agent HTML/<file>). Do NOT prefix
# it with "Documents/" — /me/drive/root already IS the user's Documents library.
# On success it prints the returned webUrl. Files must be <= 4 MB (use an upload session
# otherwise — see references/api.md). ALWAYS confirm the destination with the user first.

set -euo pipefail

FILE="${1:?usage: publish-graph.sh <file.html> [dest-path]}"
[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 1; }
: "${GRAPH_TOKEN:?set GRAPH_TOKEN to a delegated Graph token with Files.ReadWrite}"

BASENAME="$(basename "$FILE")"
DEST="${2:-Agent HTML/$BASENAME}"

# URL-encode the destination path segments (spaces -> %20, etc.), preserving slashes.
ENCODED_DEST="$(printf '%s' "$DEST" | sed 's/ /%20/g')"

echo "Publishing '$FILE' -> OneDrive:/$DEST" >&2
read -r -p "Proceed? This writes to the signed-in user's drive [y/N] " ans
[ "$ans" = "y" ] || [ "$ans" = "Y" ] || { echo "aborted." >&2; exit 1; }

RESP="$(curl -sS -X PUT \
  "https://graph.microsoft.com/v1.0/me/drive/root:/${ENCODED_DEST}:/content" \
  -H "Authorization: Bearer ${GRAPH_TOKEN}" \
  -H "Content-Type: text/html" \
  --data-binary "@${FILE}")"

# Print the webUrl if jq is available; otherwise dump the response.
if command -v jq >/dev/null 2>&1; then
  URL="$(printf '%s' "$RESP" | jq -r '.webUrl // empty')"
  if [ -n "$URL" ]; then
    # ?web=1 makes the browser open the OneUp viewer; the bare webUrl downloads the .html.
    case "$URL" in *\?*) SEP='&';; *) SEP='?';; esac
    echo "Published. Open in the OneUp viewer at:"
    echo "  ${URL}${SEP}web=1"
  else
    echo "Unexpected response:" >&2
    printf '%s\n' "$RESP" >&2
    exit 1
  fi
else
  printf '%s\n' "$RESP"
fi
