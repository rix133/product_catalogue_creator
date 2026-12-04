# Project Blueprint

## One-Line Idea

A local-first mobile and web catalogue tool that turns scans and photographs of
physical books into safer, editable WooCommerce draft listings.

## Problem

The current scanner records only a raw barcode. It does not retrieve book facts,
validate ISBNs, distinguish collectible variants, retain photos, record a seller
price, or produce WooCommerce-compatible listings.

ISBN-only valuation is especially unsafe because multiple printings and physical
states can share an identifier. Missing a valuable printing is materially worse
than asking the user to inspect some ordinary books.

The first user is over 60 and needs large, legible text and controls. The user
also wants to keep data local: phone scanning and photography should transfer to
a computer/web browser without requiring an account.

## First User

An individual bookseller cataloguing a mainly European collection of ordinary,
art/design, out-of-print, and occasionally collectible books.

## Goals

- Preserve a fast barcode-scanning workflow, including offline use.
- Automatically populate editable bibliographic facts where possible.
- Warn when a valuable physical variant may share the scanned ISBN.
- Store condition, seller price, and photographs per physical copy.
- Provide an accessible large-text UI on phone and web.
- Transfer a complete local catalogue between phone and web using ZIP files.
- Export draft WooCommerce products and their photos without store credentials.

## Non-Goals

- Fully automatic collectible valuation.
- Treating marketplace asking prices as realized values.
- Scraping or copying AbeBooks listings, descriptions, or seller images.
- Direct WooCommerce publishing in the first local-only release.
- Mandatory accounts, Google sign-in, Firebase, or cross-device live sync.
- OCR-based physical-variant verification in the first implementation slice.

## MVP

The smallest useful version lets the first user:

1. scan or manually enter a valid ISBN/EAN;
2. retain the scan immediately and enrich it asynchronously;
3. see and act on a collectible-risk warning;
4. edit bibliographic facts, condition, price, and quantity;
5. take labelled photographs of the actual copy;
6. transfer records and photos to Flutter web in a portable ZIP;
7. export a WooCommerce draft CSV plus upload-ready photos.

## Core Workflows

### Fast scan

Scan -> normalize -> save local draft -> run risk rules -> attempt metadata
lookup -> show result without blocking the next scan.

### Prepare a listing

Open a copy -> review metadata -> inspect any risk warning -> set condition and
price -> take front/rear/spine or edition-page photos -> mark ready.

### Transfer and publish

Export a portable catalogue ZIP on the phone -> import it into the web app ->
review -> export a WooCommerce bundle -> upload photos to Media Library -> import
CSV as draft products.

## Trust And Safety Boundaries

- Records and photos stay on the device/browser unless the user explicitly
  exports them.
- Network metadata calls send only the normalized identifier required for lookup.
- Marketplace browsing is user initiated.
- Imported archives are treated as untrusted input.
- Publishing and cloud sync require separate explicit user actions.

## Success Criteria

- ISBN `9780747532743` always shows `HIGH-VALUE VARIANT POSSIBLE`, regardless of
  generic metadata or ordinary price.
- Cancelling a scan never creates a record.
- Existing `books.json` entries load without data loss after schema migration.
- The first user can read and operate all primary controls at default settings.
- A phone export can be imported into Flutter web with records and photos intact.
- WooCommerce's core importer accepts the generated CSV after images are uploaded.
- `flutter analyze`, `flutter test`, and `flutter build web` pass.
