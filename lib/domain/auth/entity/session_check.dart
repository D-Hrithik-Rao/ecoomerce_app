/// Result of refreshing the signed-in user's ID token with the server.
enum SessionCheck {
  /// Valid session whose token carries the `admin` claim.
  admin,

  /// Valid session without the admin claim. Also used when the server could
  /// not be reached and the cached token has no admin claim.
  customer,

  /// Firebase Authentication reports the account as disabled (deactivated by
  /// an admin through the setUserAccountStatus Cloud Function).
  disabled,

  /// The session is no longer valid: the user was deleted, their sessions
  /// were revoked, or nobody is signed in.
  expired,

  /// A platform Super Admin (no tenant) signed in to a store app. Not
  /// produced yet (multi-business stages).
  superAdminInStoreApp,

  /// An admin of a business the Super Admin has locked. Not produced yet.
  adminLocked,

  /// The store is locked for everyone (`lockMode: 'all'`). Not produced yet.
  storeUnavailable,
}
