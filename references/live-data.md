# LiveData protocol — render live SharePoint file data in the OneUp HTML viewer

Runtime network APIs (`fetch`, `XMLHttpRequest`, `WebSocket`, `sendBeacon`, `EventSource`) are
blocked by the viewer CSP. **LiveData is the only way to show SharePoint file content at view time.**
You *declare* the files your page needs in a manifest; the OneUp host prefetches each one
**server-side with the viewing user's credentials** and injects the results into your iframe as
`window.__LD_RESULTS__` **before any of your scripts run**. Your script reads that global — it never
fetches anything itself.

This document is self-contained: you do not need the viewer source to build a working dashboard.

---

## 1. Declare a manifest

```html
<script type="application/json" class="ka-livedata-manifest">
[
  { "spItemUrl": "https://{host}/_api/v2.0/drives/{driveId}/items/{itemId}", "fileName": "data.csv" }
]
</script>
```

Multiple manifest blocks are allowed; the host **unions and de-dupes** them by `spItemUrl`.

**Item fields:**

| Field | Required | Meaning |
| :--- | :--- | :--- |
| `spItemUrl` | **Yes** | The file's driveItem URL. **MUST contain `/drives/{driveId}/items/{itemId}`.** The host reads **only** `driveId` + `itemId` and re-issues the fetch against the *viewer's own session* — the URL host/origin is **ignored** (security: a manifest cannot point at another tenant to leak the token). |
| `fileName` | **In practice, yes** | File name **with extension**. The host picks the decoder (`csv` / `xlsx-sheets` / `text`) **from this extension**. Omit it and the file is decoded as plain `text` — an `.xlsx` comes back as unreadable bytes and a `.csv` is not parsed as csv. **Always include it.** |
| `filePath` | No | Server-relative path; used as an extension fallback when `fileName` is absent. |
| `uniqueId` | No | SharePoint item GUID; forwarded for attribution. |
| `label` | No | Display label passed through to your code. |

### SharePoint **list** items (`kind:"list"`)

Instead of a file, a manifest item can point at a **SharePoint list**. The host renders the list
server-side (the same engine the Lists UI uses), flattens every column to a display string, and injects
it as **`format:"rows"`** (see §3/§4). Use this for list-backed dashboards.

```html
<script type="application/json" class="ka-livedata-manifest">
[
  {
    "kind": "list",
    "spItemUrl": "list:{webUrl}/{listId}",
    "webUrl": "https://{tenant}.sharepoint.com/teams/{site}",
    "listId": "{list-guid}",
    "listServerRelativeUrl": "/teams/{site}/Lists/{list}",
    "select": ["Title", "Amount", "Region"]
  }
]
</script>
```

| Field | Required | Meaning |
| :--- | :--- | :--- |
| `kind` | **Yes** | Must be `"list"`. Omit (or `"file"`) selects the file path above. |
| `spItemUrl` | **Yes** | A **synthetic** key `list:{webUrl}/{listId}` — the de-dupe id and `__LD_RESULTS__` key. It is **never fetched**; the fetch identity is `webUrl` + `listId`. |
| `webUrl` | **Yes** | Absolute web URL of the site the list lives on. **Host-validated** against the tenant allowlist before any credentialed fetch (the trust boundary). |
| `listId` | **Yes** | The list GUID. |
| `listServerRelativeUrl` | No | Server-relative list URL; preferred fetch identity when known. |
| `viewId` | No | Render a specific view's columns. |
| `select` | No | Array of **INTERNAL** column names to fetch (never display names); they become the result `headers`. |
| `top` | No | Row-count hint; the host clamps it to its own ceiling. |
| `label` | No | Display label passed through to your code. |

**How to get `listId` + INTERNAL column names** (at authoring time, as the signed-in user). The site
(web) URL is everything in the list URL **before** `/Lists/`. Either API works:

- **SharePoint REST** (one hop; send `Accept: application/json;odata=nometadata`):
  - `GET {webUrl}/_api/web/lists/getbytitle('{ListDisplayName}')?$select=Id&$expand=RootFolder`
    → `Id` (the `listId`) + `RootFolder/ServerRelativeUrl` (the `listServerRelativeUrl`).
  - `GET {webUrl}/_api/web/lists/getbytitle('{ListDisplayName}')/fields?$select=InternalName,Title,TypeAsString&$filter=Hidden eq false`
    → columns. Put **`InternalName`** in `select` (`TypeAsString` tells you numeric vs choice vs date).
  - Docs: <https://learn.microsoft.com/en-us/sharepoint/dev/sp-add-ins/working-with-lists-and-list-items-with-rest>
- **Microsoft Graph** equivalent (needs a site-id hop first):
  - `GET /sites/{hostname}:/{server-relative-path}?$select=id` → site-id
  - `GET /sites/{site-id}/lists/{list-id}/columns` (schema; `name` = internal, `displayName` = title)
  - `GET /sites/{site-id}/lists/{list-id}/items?$expand=fields` (data)
  - Docs: <https://learn.microsoft.com/en-us/graph/api/list-list-columns?view=graph-rest-1.0>

> **The internal name can differ from the display Title** — e.g. a column shown as "City" may have
> `InternalName` `Ciity` (SharePoint keeps the original internal name after a rename). Always drive
> `select` (and your result-reading code) from `InternalName`. These resolve steps run in **your agent**
> at authoring time, not in the generated HTML — the page only ever reads `window.__LD_RESULTS__`.

---

## 2. How to get the `spItemUrl`

> This section is for **file** items. **List** items (`kind:"list"`) don't use a driveItem `spItemUrl` —
> see *SharePoint list items* in §1 for how to resolve `webUrl` + `listId` + column names instead.

It only needs to embed the file's `driveId` + `itemId`. As the signed-in user, resolve the file once:

- **From a file or sharing URL** (Shares API): `GET /shares/{u!token}/driveItem?$select=id,parentReference`
  → read `parentReference.driveId` and `id`. Encode the URL as `u!` + unpadded base64url (base64, strip
  `=`, `/`→`_`, `+`→`-`).
- **From Graph/Vroom by path:** `GET /me/drive/root:/path/file.csv?$select=id,parentReference`
  (or `/sites/{site-id}/drive/root:/path:` / `/drives/{driveId}/items/{itemId}`).

Then build: `https://{host}/_api/v2.0/drives/{driveId}/items/{itemId}` **or**
`https://graph.microsoft.com/v1.0/drives/{driveId}/items/{itemId}`. Either works — only `driveId`
+ `itemId` are read.

> **Two gotchas when resolving.** (1) Set `fileName` from the **resolved** `name`/extension, **not** from
> the sharing-URL prefix — a `:x:`/`:w:`/`:p:` link prefix indicates the Office app, not the file type (an
> `:x:` link is often a real `.csv`), and the wrong extension picks the wrong decoder. Add `name,file` to
> your `$select`. (2) If you download the file to inspect it, `GET …/items/{itemId}/content` returns a
> **302** to a pre-authenticated URL — follow redirects (`fetch` does automatically; `curl` needs `-L`).

---

## 3. Read the injected results

Before your scripts run, the host defines this global, keyed by the **exact** `spItemUrl` you declared:

```js
window.__LD_RESULTS__ = {
  "<spItemUrl>": {
    spItemUrl: "<same string you declared>",
    format:    "csv" | "text" | "xlsx-sheets" | "rows",  // decoder used; "rows" = SharePoint list (JSON {headers,rows})
    content:   "<decoded string>",               // present on SUCCESS (see §4)
    metadata:  { fileName, extension },
    error:     "<message>",                       // present on FAILURE, instead of content
    errorCode: "invalid-request" | "parse-failed" | "fetch-failed" | "decode-failed"
             | "access-denied" | "not-found" | "protected",
    warning:   "<caution>"                        // optional; content still present (best-effort)
  }
}
```

**Reading rules:**

1. Key by the `spItemUrl` — **derive it from the injected map** (`Object.keys(window.__LD_RESULTS__)[0]`
   for a single item, or read the manifest `<script>` JSON for many) instead of duplicating the manifest
   string in code.
2. If `window.__LD_RESULTS__` **or your entry** is missing → you are **not** inside the viewer (the page
   is also opened directly while authoring). Render a friendly placeholder; do not crash.
3. If `entry.error` is set → show it. Note: **access-denied is sometimes reported as `not-found`.**
4. Otherwise parse `entry.content` according to `entry.format`.

---

## 4. `content` per format

- **`csv`** → the raw CSV text exactly as stored. Parse it yourself (split lines, split on commas,
  handle `"quoted"` fields).
- **`text`** → the raw file text.
- **`xlsx-sheets`** → every sheet as text, each wrapped in a tag block, blocks separated by a blank line:

  ```
  <sheet name="Sheet1">
  a,b,c
  1,2,3
  </sheet>

  <sheet name="Sheet2">
  ...
  </sheet>
  ```

  Split on the `<sheet name="...">` … `</sheet>` blocks; the text between the tags is **CSV** (or the
  literal `(empty sheet)`).
- **`rows`** (SharePoint **lists**) → `content` is a JSON string `{ "headers": string[], "rows": string[][] }`,
  already flattened to display strings host-side (`headers` are the **INTERNAL** column names; each
  `rows[i]` is aligned to `headers`). `JSON.parse(content)` — no CSV parsing needed. Example:

  ```js
  var data = JSON.parse(entry.content);        // { headers, rows }
  var obj = {};                                // re-key one row by header
  data.headers.forEach(function (h, i) { obj[h] = data.rows[0][i]; });
  ```

---

## 5. Limits (fail-closed)

- **Max 32 items per page** (union of all manifests). Exceeding it **drops ALL results** (every fragment
  renders empty) — keep manifests small (5 or fewer files is typical).
- **Max 50 MB per item.** An item with no `Content-Length` header or over the cap is refused
  (`errorCode: "fetch-failed"`). Files only.
- **SharePoint list items: max 100,000 rows.** A larger list is truncated to the cap and **still renders**,
  with a non-blocking `warning` (not an error) — surface it if you compute totals/counts.
- Fetches bypass the HTTP cache, so a refresh always reflects the latest saved file.

---

## 6. Refresh (live updates)

- Ask the host to re-pull: `parent.postMessage({ type: 'ka-html-viewer-refresh' }, '*')`.
- **Debounced to one accepted refresh per 5000 ms** (extra calls are silently dropped).
- On an accepted refresh the host **re-prefetches and RELOADS your iframe** — your page simply runs
  again with a fresh `window.__LD_RESULTS__`. **There is no inbound "updated" message; do not wait for
  one.**

---

## 7. Safety

- **LiveData content is untrusted.** Never inject it via `innerHTML` or into `on*=` handlers (XSS sink).
  Build DOM with `textContent` / `createElement`, or escape.
- Runtime network APIs stay blocked — LiveData is the only data path. Never put secrets in the page.

> **Preflight before publishing.** Run `scripts/preflight.sh <file.html>` — it greps for forbidden APIs
> and checks manifest items (file items need `spItemUrl` + `fileName`; `kind:"list"` items need `spItemUrl`
> + `webUrl` + `listId`). "Renders blank with no error" is the top failure mode; catch it statically.

---

## 8. Complete worked example — a CSV analytics dashboard

Parses a `Name,Score`-style CSV, computes summary stats, and renders KPIs + a ranked bar list + a
table. Everything is inline and built with `textContent` (safe for untrusted data).

```html
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<title>Live Analytics</title>
<!-- Replace with your file's spItemUrl + fileName (see §2). -->
<script type="application/json" class="ka-livedata-manifest">
[{ "spItemUrl": "https://contoso.sharepoint.com/_api/v2.0/drives/{driveId}/items/{itemId}", "fileName": "data.csv" }]
</script>
<style>
  body{font:15px system-ui,sans-serif;margin:24px;background:#0f1420;color:#eef2f8}
  .kpis{display:flex;gap:12px;flex-wrap:wrap;margin:16px 0}
  .kpi{background:#171e2e;border:1px solid #2b3547;border-radius:12px;padding:12px 16px;min-width:120px}
  .kpi .k{color:#93a1b8;font-size:12px;text-transform:uppercase}
  .kpi .v{font-size:24px;font-weight:700}
  .bar{display:grid;grid-template-columns:100px 1fr 48px;gap:8px;align-items:center;margin:5px 0}
  .track{background:#1d2536;border-radius:6px;height:18px}
  .fill{height:100%;border-radius:6px;background:#5b8cff}
  table{width:100%;border-collapse:collapse;margin-top:16px}
  th,td{padding:8px;border-bottom:1px solid #2b3547;text-align:left}
</style>
</head>
<body>
<h1 id="title">Live Analytics</h1>
<div id="root">Loading live data…</div>
<button id="refresh" type="button">Refresh</button>
<script>
  // No hard-coded key: derive it from the injected results (avoids drift with the manifest).

  function el(tag, text) { var e = document.createElement(tag); if (text != null) e.textContent = String(text); return e; }

  function parseCsv(t) {
    return t.trim().split(/\r?\n/).map(function (line) { return line.split(",").map(function (c) { return c.trim(); }); });
  }

  function render() {
    var root = document.getElementById("root");
    root.textContent = "";
    var results = window.__LD_RESULTS__ || {};
    var KEY = Object.keys(results)[0]; // single-item manifest; for many, read the manifest <script> JSON
    var r = KEY ? results[KEY] : null;
    if (!r) { root.textContent = "Open this file in SharePoint's OneUp viewer to see live data."; return; }
    if (r.error) { root.textContent = "Could not load data: " + r.error; return; }

    var rows = parseCsv(r.content);
    var headers = rows[0], body = rows.slice(1);
    // pick the first numeric column as the measure, the first other column as the label
    var mCol = -1;
    for (var j = 0; j < headers.length; j++) {
      var ok = body.filter(function (row) { return isFinite(parseFloat(row[j])); }).length;
      if (ok >= body.length * 0.6) { mCol = j; break; }
    }
    if (mCol === -1) { root.textContent = "No numeric column to analyze."; return; }
    var lCol = mCol === 0 ? 1 : 0;

    var items = body.map(function (row) { return { label: row[lCol], value: parseFloat(row[mCol]) }; })
                    .filter(function (d) { return isFinite(d.value); });
    var vals = items.map(function (d) { return d.value; });
    var sum = vals.reduce(function (a, b) { return a + b; }, 0);
    var mean = sum / vals.length, max = Math.max.apply(null, vals), min = Math.min.apply(null, vals);
    document.getElementById("title").textContent = headers[mCol] + " by " + headers[lCol];

    var kpis = el("div"); kpis.className = "kpis";
    [["Records", vals.length], ["Average", (mean).toFixed(1)], ["Max", max], ["Min", min]].forEach(function (p) {
      var c = el("div"); c.className = "kpi"; c.appendChild(el("div", p[0])).className = "k";
      var v = el("div", p[1]); v.className = "v"; c.appendChild(v); kpis.appendChild(c);
    });
    root.appendChild(kpis);

    items.slice().sort(function (a, b) { return b.value - a.value; }).forEach(function (d) {
      var row = el("div"); row.className = "bar";
      row.appendChild(el("div", d.label));
      var track = el("div"); track.className = "track";
      var fill = el("div"); fill.className = "fill"; fill.style.width = (max ? d.value / max * 100 : 0) + "%";
      track.appendChild(fill); row.appendChild(track);
      row.appendChild(el("div", d.value));
      root.appendChild(row);
    });
  }

  document.getElementById("refresh").addEventListener("click", function () {
    try { parent.postMessage({ type: "ka-html-viewer-refresh" }, "*"); } catch (e) {}
  });

  render();
</script>
</body>
</html>
```

See also [`../assets/templates/livedata-dashboard.html`](../assets/templates/livedata-dashboard.html)
for a table-only starting point, and
[`../assets/templates/livedata-list-dashboard.html`](../assets/templates/livedata-list-dashboard.html)
for a **SharePoint list** (`kind:"list"`) dashboard.
