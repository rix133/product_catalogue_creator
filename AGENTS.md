# Agent Instructions

This project uses Vibe Code Common Sense.

## Required Workflow

1. Read `docs/PRODUCT_TIMELINE.md` before starting.
2. Select the first unchecked item unless the user explicitly overrides it.
3. Keep each change PR-sized and focused.
4. Preserve user changes and inspect `git status` before editing.
5. Do not silently invent architecture; update `docs/DECISIONS.md` when a
   boundary or durable choice changes.
6. Add or update tests for executable behavior.
7. Run the relevant verification commands before claiming completion.
8. Update `docs/PRODUCT_TIMELINE.md` only when a PR is opened, mark exactly the
   completed item `[x]`, and append the PR number.
9. Mention the next unchecked item in the final summary.

## Product Rules

- One physical copy is one inventory/listing record with an immutable copy ID.
- ISBN metadata, collectible risk, physical-variant evidence, condition, and the
  seller's price are separate concepts.
- Never infer collectible value from ISBN or asking prices alone.
- Never export a third-party/reference cover as a photo of the physical copy.
- Do not scrape AbeBooks or persist its listing data. Open a user-initiated ISBN
  search instead unless a future licensed integration is documented.
- Keep the fast scan path usable when metadata services are offline.
- Local-only storage is the default. Cloud authentication and Firebase sync must
  remain optional and behind a documented adapter boundary.
- Import ZIP files defensively: reject path traversal, oversized archives,
  unsupported schema versions, and unrecognized files.
- WooCommerce exports create drafts by default.
- Optimize the UI for older users: readable text, clear labels, strong contrast,
  large touch targets, and support for system text scaling.

## Do Not

- Do not skip the tracker.
- Do not bundle unrelated cleanup with a feature.
- Do not overwrite existing catalogue data without a migration path.
- Do not commit secrets, Firebase configuration, API keys, or store credentials.
- Do not claim completion without verification evidence.
- Do not create branches, commits, PRs, or push unless the user asks.

## Verification Standard

Use the smallest relevant set and report exact outcomes:

```bash
flutter analyze
flutter test
flutter build web
```

Device-only camera and barcode flows also require a documented Android/iOS
manual check before release.
