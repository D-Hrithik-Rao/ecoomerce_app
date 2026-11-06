/// Where a signed-in user is allowed to go. SessionResolver
/// (lib/presentation/session/session_resolver.dart) maps each value to a
/// screen.
///
/// [admin] comes from the `admin` custom claim on the Firebase ID token, which
/// only trusted server code (Admin SDK) can set. It is used for routing only;
/// Firestore/Storage rules and Cloud Functions enforce the same claim. (In
/// the multi-business Spark mode, roles will come from Firestore documents
/// instead; see ResolveSessionRoleUseCase.)
enum SessionRole {
  customer,
  admin,

  /// The account was deactivated; the user has been signed out.
  disabled,

  /// The session is no longer valid (account deleted or sessions revoked),
  /// or nobody is signed in; the user must sign in again.
  signedOut,

  /// A platform Super Admin in a store app: shown a blocked screen. Not
  /// produced yet.
  superAdminInStoreApp,

  /// An admin of a locked business: shown a blocked screen. Not produced
  /// yet.
  adminLocked,

  /// The store is locked for everyone: shown a blocked screen. Not produced
  /// yet.
  storeUnavailable,
}
