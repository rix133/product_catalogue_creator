# Decisions

## Accepted Decisions

### Decision: Install Book Catalogue 2 Side-By-Side With The Legacy Scanner

Date: 2026-12-04

Status: accepted.

Context:

- The first user relies on the original scanner already installed on his phone
  (`ee.trakpen.product_catalogue_creator`) and wants to test the new app without
  replacing or risking his familiar tool.

Decision:

- Give the new build a distinct Android `applicationId`
  (`ee.trakpen.book_catalogue_v2`), display name (`Book Catalogue 2`), and
  visually distinct forest-green/terracotta book icon (`assets/icon_v2.png`).
- Keep Android `namespace` (`ee.trakpen.product_catalogue_creator`) aligned with
  `MainActivity.kt` so existing code compiles cleanly while Android installs the
  app as a completely separate package with its own storage and `FileProvider`
  authority.

Consequences:

- Both the original scanner and `Book Catalogue 2` can remain installed on the
  same Android phone at the same time.
- Because the app data directories are separate, legacy `books.json` inside the
  old app is untouched; moving data remains an explicit export/import step.

### Decision: Provide An Isolated Test / Practice Database Mode

Date: 2026-12-04

Status: accepted.

Context:

- Before scanning real inventory, the first user wants to scan random books and
  observe metadata lookup, collectible warnings, photos, and exports safely.

Decision:

- Add `CatalogueWorkspace.real` (`book_catalogue`) and
  `CatalogueWorkspace.test` (`book_catalogue_test`) as two separate local Drift
  databases across mobile and web.
- Show a persistent high-contrast amber Test Mode banner on both the catalogue
  screen and book editor when Test Mode is active.
- Restrict sample-book seeding and full catalogue reset strictly to Test Mode
  both in UI and in `CatalogueController`.
- Tag exported filenames with `library` or `TEST` so practice files are never
  confused with real inventory exports.

Consequences:

- Practice scans, edits, photos, and resets cannot affect the real library.
- Legacy `books.json` migration never runs inside the Test Mode database.

### Decision: Provide A Readable CSV Spreadsheet Export For Computer Viewing

Date: 2026-12-04

Status: accepted.

Context:

- The first user is accustomed to sending a single file from his phone to his
  computer to inspect scanned books quickly in a spreadsheet without unzipping a
  bundle or marking listings WooCommerce-ready first.

Decision:

- Add `ReadableCatalogueCsvService` and `BundleFileService.saveCsv` to export
  all copies in the active workspace (including drafts) into one UTF-8 with BOM
  `.csv` file suitable for Excel, LibreOffice Calc, and Google Sheets.
- Keep WooCommerce draft export separate so incomplete drafts are never mixed
  into store product imports.

Consequences:

- The user has three clear export options: simple computer-viewing CSV (all
  copies), full backup Catalogue ZIP (copies + photos), and WooCommerce draft
  ZIP (ready listings + store photos).

### Decision: Use One Drift Repository Across Native And Web

Date: 2026-08-31

Status: accepted.

Context:

- The app needs durable local records and photo bytes on phones and Flutter web.
- A browser store and a native JSON file would otherwise develop different
  behavior and migrations.

Decision:

- Use Drift with SQLite natively and its pinned WASM/worker runtime on web.
- Keep photos in a child table and use true upsert for book updates.
- Keep all persistence behind `BookRepository` so an optional Firebase adapter
  can be added later without changing the domain model.

Consequences:

- `web/sqlite3.wasm` and `web/drift_worker.js` must match the pinned Drift
  release and ship with every web build.
- Browser storage remains local to an origin/browser profile and can be removed
  when site data is cleared, so portable ZIP backup stays prominent.
- Migrations and imports must be transactional and preserve physical-copy photo
  relationships.

### Decision: Local-First Is The Default

Date: 2026-08-27

Status: accepted.

Context:

- The first user wants records and photographs to remain local.
- Mobile and web stores cannot implicitly share local data.

Decision:

- The complete MVP works without an account or hosted backend.
- A versioned ZIP is the explicit phone-to-web transfer mechanism.
- Optional Google sign-in/Firebase sync is deferred behind repository interfaces.

Consequences:

- Users intentionally export and import between devices.
- Cloud convenience can be added later without replacing domain models.

### Decision: One Record Per Physical Copy

Date: 2026-08-27

Status: accepted.

Context:

- Copies sharing an ISBN can have different printing, condition, photos, and
  prices.

Decision:

- Every physical copy has an immutable internal ID and unique WooCommerce SKU.
- Quantity defaults to one. Multiple quantity is allowed only for genuinely
  interchangeable stock sharing condition and photographs.

Consequences:

- ISBN is searchable metadata, never the primary record key.
- Photos and collectible evidence remain attached to the correct copy.

### Decision: Metadata And Marketplace Comparison Are Separate

Date: 2026-08-27

Status: accepted.

Context:

- Bibliographic facts can be looked up by ISBN.
- Marketplace descriptions and asking prices have different reliability and
  licensing constraints.

Decision:

- Use replaceable bibliographic providers for editable factual fields.
- Provide a user-initiated AbeBooks ISBN search button.
- Do not scrape, cache, or export AbeBooks listings.
- The seller sets the WooCommerce price explicitly.

Consequences:

- The app stays useful when comparison services change.
- Asking prices cannot silently become valuations or store prices.

### Decision: Collectible Risk Is Independent

Date: 2026-08-27

Status: accepted.

Context:

- ISBN identifies an edition family and cannot prove a printing/state.

Decision:

- Run local exact-watchlist and configurable heuristic checks independently from
  metadata and price.
- A watchlist match prompts inspection but never asserts that the copy is
  valuable.

Consequences:

- A low ordinary price cannot suppress a high-risk warning.
- False-positive inspection prompts are acceptable.

### Decision: Export WooCommerce Drafts In Two Steps

Date: 2026-08-27

Status: accepted.

Context:

- WooCommerce CSV cannot embed phone-local images.
- The first user prefers computer upload and no stored store credentials.

Decision:

- Export a ZIP containing UTF-8 WooCommerce CSV, uniquely named photos, and
  instructions.
- On the computer, upload photos to WordPress Media Library first, then import
  product rows as drafts.

Consequences:

- No WooCommerce credentials are kept in the app.
- Image filenames must be stable and collision-resistant.

### Decision: Accessibility Is A Product Requirement

Date: 2026-08-27

Status: accepted.

Context:

- The first user is over 60 and requested large text throughout the app.

Decision:

- Use a large default typography scale, labelled actions, high contrast, generous
  spacing, and at least 48-by-48 logical-pixel interaction targets.
- Respect system text scaling and use responsive layouts.

Consequences:

- Dense layouts and unexplained icon-only actions are unacceptable.
- Accessibility is verified on both narrow mobile and web layouts.
