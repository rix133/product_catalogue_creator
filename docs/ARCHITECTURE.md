# Architecture

## Current Shape

The repository is a Flutter application targeting mobile, desktop, and web.
`lib/main.dart` launches a single `HomeScreen`. The legacy implementation keeps
UI state, JSON file persistence, and mutation logic together, while widgets own
parts of the domain model and export behavior.

The target shape keeps Flutter but introduces small explicit boundaries:

```text
UI screens/widgets
    -> catalogue controller
        -> BookRepository (local IO or browser implementation)
        -> IsbnMetadataProvider (network, optional)
        -> CollectibleRiskService (local/deterministic)
        -> PhotoStore (local IO or browser implementation)
        -> CatalogueBundleService / WooExportService
```

There are no background jobs. Metadata lookup occurs only after a user scan or
explicit retry. AbeBooks opens externally and is not a data provider.

## Data Model

### BookCopy

- immutable copy ID and SKU;
- raw barcode plus normalized identifier type, ISBN-10, and ISBN-13;
- editable title, authors, publisher, publication date, language, format, and
  bibliographic source/provenance;
- location, quantity, notes, condition, seller price, and currency;
- risk level, risk reasons, watchlist match, and physical-check requirement;
- photos belonging to this physical copy;
- draft/ready/exported state and timestamps.

### BookPhoto

- immutable photo ID;
- role such as front, rear, spine, edition page, title page, jacket, or other;
- stable exported filename;
- storage reference owned by the platform-specific photo store;
- optional caption and created timestamp.

Reference cover URLs are metadata hints, not `BookPhoto` records.

## Storage

Persistence is accessed through `BookRepository`. The current local adapter uses
one Drift/SQLite schema on native platforms and in Flutter web. Two isolated
databases are supported via `CatalogueWorkspace`: `book_catalogue` for the Real
library and `book_catalogue_test` for safe Test/Practice mode. Web ships the
pinned `sqlite3.wasm` and `drift_worker.js` runtime files and selects the best
browser-local storage implementation available. Native platforms transactionally
migrate any existing application-documents `books.json` only in Real library
mode without deleting it.

Three explicit local export formats are supported:

1. **Readable CSV spreadsheet** (`ReadableCatalogueCsvService`): one UTF-8 with
   BOM `.csv` file containing all copies in the active workspace (including
   drafts) for quick viewing on a computer in Excel or LibreOffice Calc.
2. **Portable catalogue ZIP** (`CatalogueBundleService`): versioned JSON
   manifest plus full physical-copy photos for backup and phone-to-web transfer.
3. **WooCommerce draft ZIP** (`WooCommerceBundleService`): core importer CSV
   (only complete, ready copies exported as unpublished drafts), uniquely named
   store photos, and step-by-step upload instructions.

Bundle readers validate schema, sizes, names, and paths. On Android, the app
uses application ID `ee.trakpen.book_catalogue_v2` and display name
`Book Catalogue 2` so it installs side-by-side with the legacy scanner.

Photographs are stored in a child table instead of inside catalogue list rows.
Book updates use SQL upsert rather than SQLite `REPLACE`, because replacing a
parent row would trigger the photo foreign key's delete cascade.

The portable bundle contains a versioned JSON manifest and photo files. The
WooCommerce bundle is a different output containing a CSV, photos, and human
upload instructions. Bundle readers validate schema, sizes, names, and paths.

## Network Integrations

- Bibliographic lookup uses a replaceable provider interface and preserves source
  and retrieval time. Failure never prevents local scanning.
- AbeBooks is a labelled external comparison action for a normalized ISBN.
- Firebase and Google sign-in are not dependencies of the current app.

## Accessibility

- Default body text targets at least 18 logical pixels and primary labels are
  larger where space permits.
- Interactive targets are at least 48 by 48 logical pixels.
- Controls have text labels instead of unexplained icon-only actions.
- Layouts reflow on narrow phones and larger browser windows.
- System text scaling is respected rather than disabled.

## Boundaries

- Do not upload records or photos without an explicit user action.
- Do not store API secrets in the client repository.
- Do not scrape marketplace pages.
- Do not bind domain models directly to Firebase or WooCommerce schemas.
- Do not overwrite user-edited metadata with a later network response.
- Do not import unvalidated archives.
- Treat browser storage as device/profile-local and encourage regular portable
  ZIP backups; clearing site data can remove it.

## Decisions

Durable choices are recorded in [`DECISIONS.md`](./DECISIONS.md).

## Out Of Scope

- Mandatory authentication or hosted collaboration.
- Fully automatic valuation or edition verification.
- Automatic store publishing.
- Background synchronization.
