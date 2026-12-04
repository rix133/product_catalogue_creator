# Roadmap

Use [`PRODUCT_TIMELINE.md`](./PRODUCT_TIMELINE.md) for PR-sized tracking.

## Milestone 0: Project Rails

Document the first user, scope, architecture boundaries, verification rules, and
the local-first decision before changing product behavior.

## Milestone 1: Safe Catalogue Foundation

Introduce physical-copy identity, compatible data migration, ISBN normalization,
watchlist-backed collectible warnings, configurable rules, and reliable tests.

## Milestone 2: Accessible Listing Preparation

Provide a large-text interface for metadata review, condition, seller price,
role-labelled photographs, risk inspection, and manual AbeBooks comparison.

## Milestone 3: Safe Adoption, Test Mode, And Local Phone-To-Computer Transfer

- Ship `Book Catalogue 2` with a distinct Android application ID, label, and
  icon so it installs side-by-side without overwriting the original scanner.
- Provide an isolated Test / Practice database (`book_catalogue_test`) with
  sample books and safe reset so the user can test scanning and risk warnings
  before touching the real library.
- Provide a one-tap UTF-8 CSV spreadsheet export of all scanned copies (drafts
  and ready) for easy emailing/sharing and viewing on a computer.
- Create a versioned portable ZIP that can be exported on the phone and validated,
  merged, and reviewed in Flutter web without a cloud account.

## Milestone 4: WooCommerce Draft Export

Generate a WooCommerce core CSV and uniquely named photos, with a two-step
computer workflow: upload images first, then import draft product rows.

## Later

- Optional Google sign-in and Firebase sync.
- Direct WordPress/WooCommerce integration.
- OCR/image-assisted physical-edition verification.
- Licensed specialist-market comparison integrations.
