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

## Notes

- **`dashboard.html`** — static data baked into the page; edit the KPI cards, table rows,
  and the `data` array in the inline script.
- **`livedata-dashboard.html`** — put the SharePoint item's `spItemUrl` in the
  `ka-livedata-manifest` block, and adapt `renderFromResult()` to your data's shape. Live
  content only appears **inside** the OneUp viewer, where the host injects
  `window.__LD_RESULTS__`.

Contributions welcome — keep every template single-file and CSP-compliant.
