# CLAUDE.md

## Project
TIES (Tactical Intelligence Explainability System) – a semester MVP prototype. A tactical commander picks a start and target, gets 2 route options with an explainable risk comparison, approves via a KAMAN (intelligence officer) gate, reports field feedback with one tap, and a debrief updates trust weights. **All threat data is mock.** Two areas (header selector):
- **schematic** – hand-made 30×20 grid, scenario מבצע ״חומת אש״ (Alpha → Bravo, 600 m).
- **khan** – real street/building layout of central Khan Younis from OpenStreetMap, with mock threats.

Repo: https://github.com/bvidomlanski-crypto/TIES (public). Work on `dev`, merge to `main` when stable.

## Run
No build, no npm, no CDN – keep it that way (plain `fetch`, no SDKs). **Login is required** (user's decision: open sign-up, all users equal, network always needed), so the page must be served over http(s): the live site, or `preview_start` "ties" (localhost:8765). Opened from `file://` the login screen explains this and stays disabled (credentialed CORS can't work from `file://`). Real-map data is loaded with a plain `<script src="data/khan-younis.js">`.
- The satellite background (Esri World Imagery XYZ tiles as SVG `<image>`) is the other network use. It's **on by default** in vector areas (`satOn()`; the user can turn it off with the "🛰 תצ״א" button on the map → `S.persist.satOff`), hidden when the simulated network is offline, and `watchTiles()` shows a message if all tiles fail to load. Default area for new users is `khan`.
- Live site: https://bvidomlanski-crypto.github.io/TIES/ (GitHub Pages from `main`, root) – every merge into `main` redeploys it.
- Railway copy: https://web-production-15389af6.up.railway.app (Railway project `TIES`, service `web`, static site served by Railpack). It is uploaded from the local folder, not from GitHub – redeploy with `railway up --service web --detach` and wait for `SUCCESS` in `railway deployment list --service web --json`. `.railwayignore` keeps `db/*.local.txt` and `.claude/` out of the upload. The Railway address is a trusted domain in Neon Auth (dev branch); a new domain must be added there too, or sign-in fails with `INVALID_ORIGIN`.
- Claude's browser preview loads pages as `data:` URLs, so relative scripts don't load there – use `.claude/launch.json` (local static server, not committed) and `preview_start`.

## Structure
Everything is in `index.html` (inline CSS + JS), sectioned by `/* ==== ... ==== */` comments:
- **Terrain/threat types** – `TER_BASE` (per-terrain `spm` = seconds per meter, `exposed` = line-of-sight exposure; `#` building, `=` main road, `.` street, `c` courtyard/open, `J` jump house), `BREACH` (s to breach a building), `TYPES` (`kind` point/los/area, `rm` radius in meters), `PRIOR` (Beta α/β for indicators and source types).
- **Areas** – `AREAS[id] = {cell, map (array of strings), bid (building id per cell or null), breach, ter overrides, origin, dest, threats, live, labels, vector?, bbox?, mission}`. `setArea(id)` sets the active globals `A, MAP, W, H, CELL, BID, TER` and resets the mission.
  - Schematic: `SCHEM_MAP`, `SCHEM_THREATS` (T1–T8 relevant, T9–T16 deliberate noise), `SCHEM_LIVE`.
  - Khan Younis: `rasterize(D, 5)` turns OSM vectors into a 5 m grid (buildings via point-in-polygon, roads buffered by `ROAD_CLS` width). `KHAN_THREATS` (K1–K16) use `pos:[x,y]` in meters; `bld:true` binds a threat to the building under it (`t.bid`). `streetLabels()` + `STREET_HE` for Hebrew street names. Buildings are breachable only in the covered profile (`breach:true`).
- **State** – global `S`; `S.persist` (learning weights, reports, sync log, area, sat) in `localStorage` key `ties.mvp.v1` (bump if the shape changes incompatibly). Storage access is wrapped in try/catch.
- **Route engine** – `dijkstra()` with a binary heap on cell indices; `stepSec()` = terrain time + breach cost. `planRoutes()` = fast route A + covered route B (exposure penalty, penalty on A's cells, may breach buildings); B dropped if overlap ≥ 85%.
- **Trust/explainability engine** – `conf()` (source type trust × quality × age decay), `prob()`, `exposure()` (normalized per 20 m so cell size doesn't change risk), `filterThreats()`, `evalRoute()` (rifles cover top LOS threats ×0.25, engineering clears door IED ×0.15 +240 s), `evaluate()` picks `S.rec` by `risk + 0.15·time/maxTime`. Texts: `recText()`, `routeWhy()`, `altSuggestion()`, `confInfo()`.
- **Feedback & sync** – `buildSegs()`, `report()`, `trySync()` (Delta payload = unsynced reports only), `setOnline()`.
- **Debrief** – `processDebrief()` Bayesian update, `simulateNeighbors()`.
- **Render** – `renderMap()` draws cells as rects (schematic) or OSM polygons/polylines (vector areas); sizes scale with `U()`. `missionHTML()` switches on `S.stage`: `plan → pending → approved → moving → arrived`. Delegated `data-act` click handler.

## Login and intelligence database (Neon)
- Neon project `shiny-dust-13991296` (org `org-patient-credit-59985121`, owner GitHub bvidomlanski-crypto), branch **`dev`** = `br-polished-math-bg2plkyn`. Production branch `br-wild-mode-bgb3flr6` is still empty. The Claude Neon connector reaches this org via an invite to the user's university account.
- **Neon Auth** (Managed Better Auth, email+password, sign-up open) and **Data API** (PostgREST, exposes schema `ties` only, CORS: github.io + localhost:8765). URLs are in `NEON` in `index.html` – public values, no secrets. Nothing is granted to `anonymous`.
- `index.html` section `/* ==== הזדהות ומסד המודיעין ==== */`: `authPost()` (`/sign-in/email`, `/sign-up/email`, `/sign-out`, cookie via `credentials:"include"`), `getJwt()` (`GET /token` → JWT, cached until ~1 min before `exp`), `api()` (Data API with `Authorization: Bearer`). `boot()` checks `/get-session`, else `showLogin()`; `body.locked` hides the app.
- `loadIntel()` replaces `AREAS[*].threats/live` and `S.persist.ind/src` with DB rows (`AUTH.src="db"`). Source ages are measured relative to the newest observation in the DB, so the demo stays stable over time. If loading fails, the built-in mock threats are used (`AUTH.src="builtin"`) – the user wants them kept in the code.
- `trySync()` → `pushReports()` (`sync_batches`, `field_reports` with `reported_by` = auth.uid(), `report_threats`); reports are marked synced only after the DB accepts them. `processDebrief()` → `saveDebrief()` (`debriefs`, `trust_updates`, PATCH α/β in `indicators`/`source_types`, mark reports processed).
- SQL in `db/`, run in order: `schema.sql` → `seed_mock_threats.sql` → `002_auth_rls.sql` (grants + RLS). The Data API caches the schema: after DDL, refresh it (`update_data_api` / Console). A test user for the dev branch is in `db/test-user.local.txt` (gitignored – never commit or print it).

## Data file
`data/khan-younis.js` is generated from OpenStreetMap (ODbL – keep the attribution). bbox S,W,N,E = 31.3416,34.2982,31.3474,34.3088 (~1008×641 m). Coordinates are local meters (x east, y south from the NW corner, equirectangular around the bbox centre). To regenerate: Overpass query `way["building"](bbox); way["highway"](bbox); out geom;` then convert to the same compact format (`buildings:[[x,y,...]]`, `roads:[{c:highway,n:name,p:[x,y,...]}]`). Changing the bbox/data moves the grid – re-check `KHAN_THREATS` positions and the default origin/dest.

## Conventions
- UI is Hebrew, RTL. In JS strings use `׳` `״` (e.g. `קמ״ן`, `א׳`) instead of ASCII quotes.
- The fighter-facing UI must **never reveal source types** (VISINT/HUMINT/SIGINT/ALGO) – only abstract reliability. Source-type trust appears only in the debrief (KAMAN/server) view.
- Each displayed threat has exactly 3 reasons (`pattern` / `anomaly` / `terrain`). Mock threats must stay clearly labelled as mock (attribution line under the map).
- Colors are CSS tokens on `:root`; layout stacks under 900px; touch targets ≥ 44px.

## Accessibility (Israeli Standard 5568 / WCAG 2.0 AA – required by law)
Keep these when adding or changing UI:
- Every control has an accessible name (visible text, `<label>`, or `aria-label`); emoji are decorative – wrap with `ic()` (`aria-hidden`) and keep a text label. Use `stl()`/`sth()` for field-report labels (plain text vs. HTML).
- Panel sections use `<h2>` (page `<h1>` is the logo); tables need `<th scope>` and a `<caption>`.
- Everything must work by keyboard: map threat markers are `role=button tabindex=0`; point picking supports arrows/Enter/Esc (`S.kc`, `setPoint()`); `renderPanel()` moves focus to the new heading when the stage changes, and otherwise restores focus to the same control (by `id` or `data-act`/`data-id`/`data-st`) – give new panel controls one of those.
- Street names: add Hebrew names to `STREET_HE`; untranslated names are rendered with `lang="en"` (`streetsOf()`, map labels).
- Announce state via `toast()` (`role=status` live region) or `say()` (screen-reader only). Info never by color alone.
- Text contrast ≥ 4.5:1 (check new colors). Font sizes in `rem` (the A+/A− buttons scale the root). Respect `prefers-reduced-motion` (`reduceMotion()`).
- The map has a text alternative: `routeDesc()` ("תיאור הציר במילים") and `mapSummary()` (SVG `aria-label`) – update them if the map gains information.
- `accessibility.html` is the legally required accessibility statement – update it (date, what's accessible, known limitations) with every accessibility-relevant change. Contact details there are placeholders to be filled in.

## Expected demo numbers (sanity check after engine changes)
3 rifles, no engineering:
- Schematic: A (main street) ≈ 56% / 4 min → **recommended**; B (courtyards + jump house) ≈ 85% / 9 min. With engineering: B ≈ 42% / 13 min → recommended. Filter shows 9 of 16 (9 of 14 with DB data – the empty noise items T12/T16 are not in the DB).
- Khan Younis: A (Al-Bahr → Jamal Abd al-Nasser → Al-Sonya) ≈ 56% / 5 min → **recommended**; B (alleys + jump house K1) ≈ 90% / 11 min. With engineering: B ≈ 47% / 15 min (A still recommended on time). Filter shows 8 of 16 (8 of 14 with DB data). Planning ≈ 0.1 s.
These hold with the seed trust weights; every debrief on the DB changes the weights (by design), which shifts the numbers.

## Verify
Start the preview server, open the page, sign in with the test user (the page can read `db/test-user.local.txt` from the local server; don't echo it), check `AUTH.src==="db"`, then drive it via JS: `setArea('khan'); render();` then click `[data-act=plan]`, `[data-act=approve]`, inspect `S.rec`, `S.routes`, `S.filt`; run `choose` → 3× `fb` → debrief `process`. Check for console errors and that the schematic numbers above are unchanged. Confirm the rows in `ties.field_reports` / `trust_updates` on the dev branch (`run_sql`).
