/// Where a signed-in user is allowed to go. SessionResolver
/// (lib/presentation/session/session_resolver.dart) maps each value to a
/// screen.
///
/// [admin] comes from `Businesses/{bid}/Users/{uid}.role == 'admin'` (no
/// custom claims; see AuthFirebaseService.checkSession). It is used for
/// routing only; firestore.rules check the same document.
enum SessionRole {
  customer,
  admin,

  /// The account was deactivated; the user has been signed out.
  disabled,

  /// The session is no longer valid (account deleted or sessions revoked),
  /// or nobody is signed in; the user must sign in again.
  signedOut,

  /// A platform Super Admin in a store app: shown a blocked screen.
  superAdminInStoreApp,

  /// An admin of a locked business: shown a blocked screen.
  adminLocked,

  /// The store is locked for everyone: shown a blocked screen.
  storeUnavailable,
}
