# Templates

Ready-made, **CSP-compliant** HTML templates for the OneUp viewer. Each is fully
self-contained (all CSS/JS inline, no external resources, no runtime fetch), so it publishes
in a single upload and renders on first open. Replace the `<!-- REPLACE: … -->` spots with
the user's real content, verify against [`../../references/contract.md`](../../references/contract.md),
then publish with the [`sharepoint-html`](../../SKILL.md) skill.

| Template | Use it when the user wants to… |
| :------- | :----------------------------- |
| [`dashboard.html`](dashboard.html) | …build a self-contained metrics / status dashboard (KPIs, table, inline bar chart) with no external data. |
| [`livedata-dashboard.html`](livedata-dashboard.html) | …render **live SharePoint file data** (csv / text / xlsx-sheets) via the `ka-livedata-manifest` pattern. |
| [`livedata-list-dashboard.html`](livedata-list-dashboard.html) | …render a **live SharePoint list** (`kind:"list"` → `format:"rows"`) — auto-detects a numeric + a category column for KPIs, a bar chart, and a table. |

## Notes

- **`dashboard.html`** — static data baked into the page; edit the KPI cards, table rows,
  and the `data` array in the inline script.
- **`livedata-dashboard.html`** — put the SharePoint item's `spItemUrl` in the
  `ka-livedata-manifest` block, and adapt `renderFromResult()` to your data's shape. Live
  content only appears **inside** the OneUp viewer, where the host injects
  `window.__LD_RESULTS__`.
- **`livedata-list-dashboard.html`** — put the list's `webUrl` + `listId` (+ `select` of INTERNAL
  column names) in the `kind:"list"` manifest. Resolve those with
  `GET {webUrl}/_api/web/lists/getbytitle('{Name}')/fields` (see
  [`../../references/live-data.md`](../../references/live-data.md)). The list is injected as
  `format:"rows"`; the template auto-detects columns, so it works for most schemas as-is.

Contributions welcome — keep every template single-file and CSP-compliant.
