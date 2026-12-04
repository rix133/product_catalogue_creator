
# Book Catalogue 2 — Book Scanner and Catalogue Creator

A local-first Flutter app for scanning physical books, checking collectible risk,
photographing the actual copy, sending readable spreadsheets to a computer, and
preparing draft WooCommerce listings.

## Side-By-Side Installation & Safe Test Mode

- **Installs separately:** On Android, `Book Catalogue 2` uses application ID
  `ee.trakpen.book_catalogue_v2` and a distinct forest-green/terracotta book
  icon, so it installs **side-by-side** without overwriting the older scanner
  app (`ee.trakpen.product_catalogue_creator`).
- **Safe Test Mode:** Tap the library switcher in the top bar to switch between
  **Real library** (`book_catalogue`) and **Test mode** (`book_catalogue_test`).
  Test Mode uses a completely separate database, shows a prominent amber banner,
  includes a **Load 3 sample books** button (including the Harry Potter
  high-risk watchlist example), and can be cleared anytime without touching the
  real library.

## Status

Current stage: local-first MVP implemented in the working tree; device release
QA and packaging remain.

The app now validates ISBNs, saves one record per physical copy, retrieves
editable metadata, screens collectible risk, captures role-labelled photos,
records condition and seller price, runs on Flutter web, transfers catalogues by
ZIP, and creates WooCommerce draft-import packages.

## Why This Exists

An ISBN identifies an edition family, not necessarily a particular printing or
physical copy. A generic used-book price can therefore hide a valuable variant.
The app keeps ordinary listing work fast while making risky books visibly require
physical inspection.

The first user also needs large, readable controls and a workflow that does not
require a cloud account: scan and photograph on a phone, transfer a ZIP to a
computer, review it in the web app, and prepare WooCommerce drafts.

## Core Workflow

1. Scan or type and validate an ISBN.
2. Save the local draft immediately, then retrieve editable bibliographic facts
   from Open Library. Network failure does not lose the scan.
3. Show ordinary listing fields and collectible-risk warnings separately.
4. Record condition, the seller's price, and photos of the actual copy.
5. From the **Export** tab, choose the handoff format you need:
   - **Send CSV list to computer:** exports *all* books in the active library
     (including drafts, warnings, shelves, prices, and notes) as a single UTF-8
     spreadsheet for Excel or LibreOffice Calc.
   - **Export catalogue ZIP:** exports all books *and* physical-copy photos for
     backup or phone-to-web transfer (merges by immutable copy ID, never ISBN).
   - **Export WooCommerce ZIP:** exports complete, ready listings as unpublished
     drafts with uniquely named store photos and upload instructions.

## Important Boundaries

- Local-only operation is the default.
- Google sign-in and Firebase sync are future, optional features and are not part
  of the current implementation.
- AbeBooks is opened as a user-initiated comparison search. Its listings are not
  scraped or copied into WooCommerce records.
- Publisher/reference cover images are never substituted for photos of the
  physical item being sold.
- WooCommerce products are exported as drafts for human review.
- Browser data belongs to that browser profile and site origin. Clearing site
  data can remove it, so export catalogue ZIP backups regularly.

## Listing Requirements

A WooCommerce-ready record needs a title, assessed condition, seller-set price,
quantity of at least one, and a front-cover photo of the actual copy. A flagged
record also needs the physical-edition inspection checkbox completed. Reference
covers and title/edition-page evidence photos are not exported as store images.

## Quick Start

```bash
flutter pub get
flutter run
```

Run the web version with:

```bash
flutter run -d chrome
```

The checked-in `web/sqlite3.wasm` and `web/drift_worker.js` files are pinned to
Drift 2.34.3 and must ship beside the compiled web app.

Open Library works without a client key. An optional restricted Google Books
fallback key can be supplied at build time without committing it:

```bash
flutter run --dart-define=GOOGLE_BOOKS_API_KEY=your_restricted_key
```

Verify changes with:

```bash
flutter analyze
flutter test
flutter build web
```

Camera, gallery, permission, mobile share-sheet, and real WooCommerce-import
flows still require manual checks on the intended Android/iOS devices and store
before release.

## Project Docs

- [Project blueprint](./docs/PROJECT_BLUEPRINT.md)
- [Product timeline](./docs/PRODUCT_TIMELINE.md)
- [Roadmap](./docs/ROADMAP.md)
- [Architecture](./docs/ARCHITECTURE.md)
- [Development cycle](./docs/DEVELOPMENT_CYCLE.md)
- [Decisions](./docs/DECISIONS.md)
- [Original scanner handoff](./development_info/BOOK_SCANNER_CONTEXT.md)
- [Deferred Firebase sync](./development_info/FUTURE_FIREBASE_SYNC.md)


