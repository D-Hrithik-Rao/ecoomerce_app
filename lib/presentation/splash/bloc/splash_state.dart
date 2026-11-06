abstract class SplashState {}

class DisplaySplash extends SplashState {}

class Authenticated extends SplashState {}

/// Signed in with a verified `admin` custom claim.
class AdminAuthenticated extends SplashState {}

class UnAuthenticated extends SplashState {}

/// The stored session belonged to a deactivated account; it was signed out.
class AccountDisabled extends UnAuthenticated {}

/// The stored session is no longer valid (account deleted or sessions
/// revoked); it was signed out.
class SessionExpired extends UnAuthenticated {}
