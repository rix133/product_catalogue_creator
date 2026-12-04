# Deferred Optional Google Sign-In And Firebase Sync

Date: 2026-08-27

Status: explicitly deferred; do not implement in the local-first MVP.

## Requested Direction

The app may later offer optional Google sign-in in Settings. When the user signs
in and separately enables cloud sync, catalogue records and photos could be saved
to a Firebase backend so phone and web see the same collection without ZIP
transfer.

The current first user wants all data kept local. Local storage, portable ZIP
transfer, and WooCommerce export must therefore remain complete without an
account.

## Architecture Boundary To Preserve Now

- UI/controllers depend on `BookRepository` and `PhotoStore` interfaces.
- Local native and browser implementations are the defaults.
- A future `FirebaseBookRepository` and cloud photo store may implement the same
  contracts without changing `BookCopy`.
- Authentication state must not be embedded in domain records.
- ZIP import/export remains available even when sync exists.

## Future Product Flow

1. Settings explains what data would be uploaded.
2. User chooses **Sign in with Google**.
3. Sign-in alone does not upload anything.
4. User explicitly enables **Cloud sync**.
5. The app asks whether to merge local and cloud data, keep local, or keep cloud.
6. Sync status, last successful time, errors, and sign-out/delete controls remain
   visible.

## Questions That Must Be Decided Before Implementation

- Firebase project ownership, regions, billing alerts, and retention.
- Firestore and Storage security rules and automated rules tests.
- Conflict policy for edits made on phone and web.
- Stable user/copy/photo identifiers and deletion semantics.
- Offline queue behavior and large-photo compression limits.
- Account deletion and export requirements.
- Whether App Check is required for the intended distribution.
- Privacy notice and consent wording.

## Security Requirements

- Never commit service-account credentials or unrestricted API keys.
- Client Firebase configuration is environment-specific, not a secret substitute
  for security rules.
- Users access only their own records and photos.
- Cloud upload is opt-in and can be disabled without losing local use.
- Destructive merge/delete actions require confirmation and recovery guidance.

## Suggested Later Implementation Slices

1. Add authentication interfaces and a disabled settings section.
2. Configure separate development Firebase project and emulator tests.
3. Implement Firestore/Storage adapters behind existing repository contracts.
4. Add explicit one-way backup before attempting two-way sync.
5. Define and test conflict resolution.
6. Release as an opt-in beta while retaining ZIP transfer.
