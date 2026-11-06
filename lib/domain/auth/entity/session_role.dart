/// Where a signed-in user is allowed to go.
///
/// [admin] comes from the `admin` custom claim on the Firebase ID token, which
/// only trusted server code (Admin SDK) can set. It is used for routing only;
/// Firestore/Storage rules and Cloud Functions enforce the same claim.
enum SessionRole {
  customer,
  admin,

  /// The account was deactivated; the user has been signed out.
  disabled,

  /// The session is no longer valid (account deleted or sessions revoked);
  /// the user has been signed out and must sign in again.
  signedOut
}
