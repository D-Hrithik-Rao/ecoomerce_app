/// Result of checking the signed-in user's session: the ID token is
/// refreshed with the server, then the role is read from documents
/// (MULTI_BUSINESS_SPEC.md §0; custom claims are ignored).
enum SessionCheck {
  /// `Businesses/{bid}/Users/{uid}.role == 'admin'` and the business is not
  /// locked.
  admin,

  /// Valid session without an admin role (also when the role documents
  /// could not be read).
  customer,

  /// Firebase Authentication reports the account as disabled.
  disabled,

  /// The session is no longer valid: the user was deleted, their sessions
  /// were revoked, or nobody is signed in.
  expired,

  /// A platform Super Admin (`PlatformAdmins/{uid}.active`) signed in to a
  /// store app.
  superAdminInStoreApp,

  /// An admin of a business the Super Admin has locked
  /// (`Public/profile.status == 'locked'`).
  adminLocked,

  /// A shopper while the store is locked for everyone
  /// (`status == 'locked'` and `lockMode == 'all'`).
  storeUnavailable,
}
