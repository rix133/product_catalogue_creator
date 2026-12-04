# Product Timeline

This file is the source of truth for progress.

Rules:

1. Start every PR by reading this file.
2. Work on the first unchecked item unless the user explicitly overrides it.
3. Keep items unchecked until a PR is opened.
4. After opening a PR, change only its completed item to `[x]` and append the PR
   number, for example `(#12)`.
5. Leave the next unchecked item visible in every final summary.

Current user override: implement the agreed local-first workflow in the current
working tree. No branch or PR was requested, so completed local work remains
unchecked until it is assigned a PR number.

## Phase 0: Project Rails

Goal:

> Make the existing project understandable before extending it.

- [ ] Replace the generic README with the product-specific overview.
- [ ] Add project blueprint, roadmap, architecture, decisions, and workflow docs.
- [ ] Add root agent instructions and verification rules.
- [ ] Record the deferred optional Firebase/Google sign-in direction.

Exit criteria:

- A contributor can identify the first user, MVP, boundaries, and next task.
- Durable decisions are recorded instead of repeatedly inferred.

## Phase 1: Safe Catalogue Foundation

Goal:

> Establish a versioned, testable record for each physical copy.

- [ ] Add the immutable `BookCopy` model and backward-compatible JSON migration.
- [ ] Add ISBN/EAN cleanup, checksum validation, and ISBN-10/13 conversion tests.
- [ ] Reject scan cancellation and invalid scan results without creating records.
- [ ] Load the CSV watchlist and configurable heuristic rules at runtime.
- [ ] Add the `9780747532743` high-value-variant regression test.
- [ ] Add a storage abstraction that compiles on mobile and Flutter web.

Exit criteria:

- Old data migrates safely.
- Risk screening is independent from metadata and price.
- Foundation tests and a Flutter web build pass.

## Phase 2: Accessible Listing Preparation

Goal:

> Let the first user turn a scan into an understandable listing draft.

- [ ] Add asynchronous ISBN metadata lookup with provenance and manual fallback.
- [ ] Add large-text accessible catalogue cards and labelled primary controls.
- [ ] Add a per-copy editor for metadata, condition, seller price, and readiness.
- [ ] Add persistent role-labelled photos of the physical copy.
- [ ] Add a user-initiated AbeBooks ISBN comparison button.
- [ ] Add actionable high-risk physical-inspection prompts.

Exit criteria:

- The fast scan path remains usable offline.
- Metadata never silently overwrites a user's edits.
- The first user can prepare an ordinary book and a flagged book.

## Phase 3: Safe Adoption, Local Transfer, And WooCommerce Export

Goal:

> Let the first user test safely alongside the original scanner, send readable
> lists to a computer, move local work between devices, and prepare store
> imports.

- [ ] Configure side-by-side install identity (`Book Catalogue 2`, distinct Android application ID, and new icon).
- [ ] Add an isolated Test / Practice database mode with sample books and safe reset.
- [ ] Export a readable UTF-8 CSV spreadsheet of all copies for easy computer viewing.
- [ ] Define and test the portable catalogue ZIP manifest and photo layout.
- [ ] Export a portable catalogue ZIP from mobile and web.
- [ ] Import/merge a validated catalogue ZIP in Flutter web.
- [ ] Generate WooCommerce core CSV rows per physical copy.
- [ ] Export a WooCommerce CSV/photo ZIP with computer upload instructions.
- [ ] Add fixture-based round-trip and CSV tests.

Exit criteria:

- `Book Catalogue 2` installs on Android without overwriting the original scanner.
- Test Mode scans, sample loads, and resets never affect the Real library.
- A single CSV file of all scanned books can be shared from the phone and opened cleanly on a computer.
- Phone records and photos survive a web import round trip.
- The Woo bundle uses unique filenames and draft product rows.
- No WooCommerce or cloud credentials are required.

## Phase 4: Later, Explicitly Optional

Goal:

> Add convenience integrations only after the local workflow is trusted.

- [ ] Evaluate optional Google sign-in behind a feature boundary.
- [ ] Implement an optional Firebase repository adapter and conflict policy.
- [ ] Evaluate direct WordPress/WooCommerce upload as a separate integration.
- [ ] Evaluate OCR-assisted edition-page review.

Exit criteria:

- Local-only operation remains fully supported.
- Cloud features require explicit opt-in and never contain bundled secrets.
