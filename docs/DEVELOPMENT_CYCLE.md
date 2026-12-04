# Development Cycle

## Before Work

1. Inspect `git status` and preserve existing changes.
2. Read `docs/PRODUCT_TIMELINE.md`.
3. Select one unchecked item unless the user explicitly overrides it.
4. Confirm the relevant decision and architecture boundaries.
5. Create a branch only when the user requests a PR workflow.

## During Work

1. Keep the change focused and migration-safe.
2. Add tests before or with executable behavior.
3. Update docs when scope, behavior, or architecture changes.
4. Keep network calls behind interfaces and make offline failure understandable.
5. Test narrow-phone, enlarged-text, and browser layouts for UI work.

## Verification

Run the applicable checks:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web
```

Camera, barcode, share-sheet, file import, and file export behavior additionally
need device/browser manual checks because automated widget tests cannot prove the
native integrations.

## PR Workflow

Only create branches, commits, push, or open a PR when the user asks and the
remote is configured.

After a PR is opened:

1. Mark exactly its completed timeline item `[x]`.
2. Append the PR number.
3. Push the tracker update if authorized.
4. Report verification evidence and the next unchecked item.

## Completion Evidence

- Exact commands and results.
- Any manual checks still required.
- Migration or compatibility notes.
- No unintended working-tree changes.
- The next unchecked timeline item.
