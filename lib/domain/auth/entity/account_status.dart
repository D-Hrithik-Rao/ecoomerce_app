/// Admin-controlled state of a customer account, stored as `accountStatus` on
/// the user's `Users/{uid}` document. A missing value means [active].
///
/// Firestore security rules enforce it: restricted accounts cannot place
/// orders, disabled accounts cannot write anything. Admins can set active,
/// restricted or disabled; [deleted] marks a profile tombstone written by the
/// deleteUserAccount Cloud Function.
enum AccountStatus {
  active,
  restricted,
  disabled,
  deleted;

  /// Statuses an admin can choose for a customer.
  static const assignable = [AccountStatus.active, AccountStatus.restricted, AccountStatus.disabled];

  static AccountStatus fromValue(Object ? value) {
    switch (value) {
      case 'restricted':
        return AccountStatus.restricted;
      case 'disabled':
        return AccountStatus.disabled;
      case 'deleted':
        return AccountStatus.deleted;
      default:
        return AccountStatus.active;
    }
  }

  /// The value stored in Firestore.
  String get value => name;

  String get label {
    switch (this) {
      case AccountStatus.active:
        return 'Active';
      case AccountStatus.restricted:
        return 'Restricted';
      case AccountStatus.disabled:
        return 'Deactivated';
      case AccountStatus.deleted:
        return 'Deleted';
    }
  }

  String get description {
    switch (this) {
      case AccountStatus.active:
        return 'Full access to the store.';
      case AccountStatus.restricted:
        return 'Can browse and use the cart, but cannot place orders.';
      case AccountStatus.disabled:
        return 'Signed out and blocked from cart, favorites and orders.';
      case AccountStatus.deleted:
        return 'Account deleted. Only the order history is kept.';
    }
  }
}
