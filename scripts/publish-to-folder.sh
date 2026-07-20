#!/usr/bin/env bash
# publish-to-folder.sh — publish an HTML file into a SharePoint/OneDrive folder you only have the
# URL for, using the Shares API. Fewest calls: resolve the folder URL to a driveItem, then upload —
# no drive/site/library id lookup, works for the user's OneDrive, any site, and any library.
#
# Usage:
#   export GRAPH_TOKEN="<delegated token: Files.ReadWrite / Sites.ReadWrite.All>"
#   ./publish-to-folder.sh <file.html> "<destination-folder-url>"
# e.g.
#   ./publish-to-folder.sh app.html "https://contoso.sharepoint.com/sites/team/Shared%20Documents/apps"
#
# Prints the file's webUrl; append ?web=1 to render it in the OneUp viewer. ALWAYS confirm the target
# with the user first. Requires: curl, jq, base64.

set -euo pipefail

FILE="${1:?usage: publish-to-folder.sh <file.html> <destination-folder-url>}"
FOLDER_URL="${2:?provide the destination folder URL (percent-encode spaces as %20)}"
[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 1; }
: "${GRAPH_TOKEN:?set GRAPH_TOKEN to a delegated token with Files.ReadWrite / Sites.ReadWrite.All}"

BASE="https://graph.microsoft.com/v1.0"
NAME="$(basename "$FILE")"

# 1) Encode the folder URL as a sharing token: u! + unpadded base64url.
TOKEN="u!$(printf '%s' "$FOLDER_URL" | base64 | tr -d '\n=' | tr '/+' '_-')"

echo "Publish '$NAME' into folder:" >&2
echo "  $FOLDER_URL" >&2
read -r -p "Proceed? This writes to the signed-in user's drive [y/N] " ans
[ "$ans" = "y" ] || [ "$ans" = "Y" ] || { echo "aborted." >&2; exit 1; }

# 2) Resolve the folder to a driveItem (1 call) — read its id + parentReference.driveId.
ITEM="$(curl -sS "${BASE}/shares/${TOKEN}/driveItem?\$select=id,parentReference,folder" \
  -H "Authorization: Bearer ${GRAPH_TOKEN}")"
FID="$(printf '%s' "$ITEM" | jq -r '.id // empty')"
DID="$(printf '%s' "$ITEM" | jq -r '.parentReference.driveId // empty')"
if [ -z "$FID" ] || [ -z "$DID" ]; then
  echo "could not resolve the folder URL:" >&2
  printf '%s\n' "$ITEM" >&2
  exit 1
fi

# 3) Upload the file into that folder (1 call).
RESP="$(curl -sS -X PUT \
  "${BASE}/drives/${DID}/items/${FID}:/${NAME}:/content?@microsoft.graph.conflictBehavior=replace" \
  -H "Authorization: Bearer ${GRAPH_TOKEN}" \
  -H "Content-Type: text/html" \
  --data-binary "@${FILE}")"

URL="$(printf '%s' "$RESP" | jq -r '.webUrl // empty')"
if [ -z "$URL" ]; then
  echo "upload failed:" >&2
  printf '%s\n' "$RESP" >&2
  exit 1
fi

case "$URL" in *\?*) SEP='&';; *) SEP='?';; esac
echo "Published. Open in the OneUp viewer at:"
echo "  ${URL}${SEP}web=1"
