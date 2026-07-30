#!/usr/bin/env bash
# preflight.sh - static compliance check for a OneUp HTML file BEFORE publishing.
#
# The top failure mode is "renders blank with no error" (the CSP + sandbox fail silently), so catch
# the common causes here: external resources, runtime network, storage, and - for LiveData - a FILE
# manifest item missing its fileName (which makes the host mis-decode the file). kind:"list" items are
# checked for webUrl + listId instead (they carry no fileName).
#
# Usage:  ./preflight.sh <file.html>
# Exit 0 = passed (warnings allowed); non-zero = a hard failure to fix before publishing.
# Requires: grep. (No network, no tokens.)

FILE="${1:?usage: preflight.sh <file.html>}"
[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 1; }

fail=0

# FAIL if the pattern is found.
check() {
  if grep -nEi "$2" "$FILE" >/dev/null 2>&1; then
    echo "FAIL  $1"
    grep -nEi "$2" "$FILE" 2>/dev/null | head -3 | sed 's/^/        /'
    fail=$((fail + 1))
  else
    echo "ok    $1"
  fi
}

echo "Preflight: $FILE"
check "no <script src=> (inline scripts only)"            '<script[^>]*[[:space:]]src='
check "no <link> (inline <style> only)"                   '<link[[:space:]]'
check "no external src=http(s)"                           'src[[:space:]]*=[[:space:]]*["'"'"']?https?:'
check "no @import"                                        '@import'
check "no url(http(s):) in CSS"                           'url\([[:space:]]*["'"'"']?https?:'
check "no fetch("                                         '\bfetch[[:space:]]*\('
check "no new XMLHttpRequest"                             'new[[:space:]]+XMLHttpRequest'
check "no new WebSocket"                                  'new[[:space:]]+WebSocket'
check "no new EventSource"                                'new[[:space:]]+EventSource'
check "no sendBeacon("                                    'sendBeacon[[:space:]]*\('
check "no storage (localStorage/sessionStorage/indexedDB/cookie)" 'localStorage|sessionStorage|indexedDB|document\.cookie'
check "no <form>"                                         '<form[[:space:]>]'

# Soft warning: innerHTML is fine for static author content, unsafe for fetched/LiveData data.
if grep -nE '\.innerHTML[[:space:]]*=' "$FILE" >/dev/null 2>&1; then
  echo "warn  innerHTML assignment found - fine for static author content, but NEVER for LiveData/fetched values (use textContent)"
fi

# LiveData manifest checks.
if grep -q 'ka-livedata-manifest' "$FILE"; then
  echo "-- LiveData manifest detected --"
  if grep -q '"spItemUrl"' "$FILE"; then
    echo "ok    manifest has spItemUrl"
  else
    echo "FAIL  manifest missing spItemUrl"; fail=$((fail + 1))
  fi
  # A kind:"list" item points at a SharePoint list; it carries webUrl + listId instead of a fileName.
  if grep -qE '"kind"[[:space:]]*:[[:space:]]*"list"' "$FILE"; then
    echo "ok    manifest has a kind:\"list\" item (SharePoint list)"
    if grep -q '"webUrl"' "$FILE" && grep -q '"listId"' "$FILE"; then
      echo "ok    list item has webUrl + listId"
    else
      echo "FAIL  kind:\"list\" item missing webUrl and/or listId - the host cannot resolve the list."
      fail=$((fail + 1))
    fi
  else
    # File manifest: fileName is the decoder selector.
    if grep -q '"fileName"' "$FILE"; then
      echo "ok    manifest has fileName (decoder selector)"
    else
      echo "FAIL  file manifest missing fileName - the host will mis-decode the file. Add fileName WITH the real extension."
      fail=$((fail + 1))
    fi
  fi
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "PREFLIGHT PASSED"
else
  echo "PREFLIGHT FAILED: $fail issue(s) to fix before publishing."
  exit 2
fi
