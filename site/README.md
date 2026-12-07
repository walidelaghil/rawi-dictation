# Rawi landing site

Plain static HTML, CSS and JS. No build step.

| File | Role |
|---|---|
| `index.html` | Markup |
| `styles.css` | Styles |
| `engine.js` | The demo's cleanup engine (tested) |
| `copy.js` | All Arabic and English copy, plus demo data |
| `waitlist.js` | Waiting-list pop-up: one question per screen, saves through `/api/waitlist` (tested) |
| `app.js` | UI: demo, tabs, pop-up, language toggle. `MODE` picks the waiting-list or the pre-sale pop-up |
| `_headers` | Cloudflare Pages headers. Security headers; the microphone is turned off |

## Run locally

```bash
python3 -m http.server 8787 --directory site
```

Open http://localhost:8787/. Run the tests with `node --test site/test/*.mjs` (engine, waiting-list logic, and the `/api/waitlist` function with a fake database).
The function does not run under `http.server`, so the pop-up will show its save error locally.

## Deploy to rawi.waleedelaghil.com (Cloudflare Pages, like Salasa)

1. Cloudflare dashboard, Workers & Pages, Create, Pages, connect `walidelaghil/rawi-dictation`.
2. Framework preset: None. Build command: empty. Build output directory: `site`.
3. After the first deploy, Custom domains, add `rawi.waleedelaghil.com`. Cloudflare creates the CNAME to the `*.pages.dev` host, since `waleedelaghil.com` is already on Cloudflare.
4. Open the live URL, pick a sample in the hero demo and confirm the cleaned text appears.

## Waiting list (now live instead of the pre-sale)

`MODE='waitlist'` in `app.js`. Signups are saved to the D1 database `rawi-waitlist` by `functions/api/waitlist.js`,
which needs a D1 binding named `DB` on the Pages project. Setup, where the data is and how to get the emails: `docs/waitlist-setup.md`.
To bring payments back: `docs/PAYMENTS.md`.

## Still open (applies once `MODE='checkout'`)

- The "Reserve my copy for $29" button is inert. Put the checkout link in `app.js`: search for `href="#buy"` and replace it, then remove `aria-disabled` and the `#buy` branch of the click handler.
- Build and maintenance hours in the pop-up calculator (`BUILD=90, MAINT=30` in `app.js`) are estimates. Replace them with real numbers.
- The Vibe button opens `https://github.com/walidelaghil/rawi-dictation` in a new tab.
