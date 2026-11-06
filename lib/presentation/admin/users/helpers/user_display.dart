import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:flutter/widgets.dart';

/// Display values of a user on the admin screens.
extension AdminUserDisplay on AdminUserEntity {

  /// "First Last", or an empty string when the profile has no name.
  String get displayName => '${firstName.trim()} ${lastName.trim()}'.trim();

  /// The name, else the email, else "Unnamed user".
  String get title {
    var name = displayName;
    if (name.isNotEmpty) return name;
    var mail = email.trim();
    return mail.isNotEmpty ? mail : 'Unnamed user';
  }

  /// [title], or "Deleted account" for a deleted account's tombstone (which
  /// keeps no personal data).
  String get headline => isDeleted && displayName.isEmpty && email.trim().isEmpty ? 'Deleted account' : title;

  /// Up to two initials for the avatar.
  String get initials {
    String first(String value) {
      var text = value.trim();
      return text.isEmpty ? '' : text.characters.first.toUpperCase();
    }
    var letters = first(firstName) + first(lastName);
    if (letters.isEmpty) letters = first(email);
    return letters.isEmpty ? '?' : letters;
  }

  /// Profile photo URL, or null when there is none (or it is not a web URL).
  /// Profile photo URL, only when it is served by Firebase Storage. The
  /// field is written by the customer's app, so an arbitrary URL could be a
  /// tracking pixel that reveals when an admin opens the profile.
  String ? get imageUrl {
    var uri = Uri.tryParse(image?.trim() ?? '');
    if (uri == null || uri.scheme != 'https') return null;
    var host = uri.host.toLowerCase();
    var trusted = host == 'firebasestorage.googleapis.com' || host.endsWith('.firebasestorage.app');
    return trusted ? uri.toString() : null;
  }

  String get ageLabel {
    var value = age?.trim() ?? '';
    return value.isEmpty ? 'Not set' : value;
  }

  bool get isDeleted => accountStatus == AccountStatus.deleted;

  /// What the admin types to confirm deleting the account: the email, or
  /// the user ID when the profile has no email.
  String get deleteConfirmationText {
    var mail = email.trim();
    return mail.isNotEmpty ? mail : userId;
  }
}

/// Wording of the admin actions that set an [AccountStatus].
extension AccountStatusActions on AccountStatus {

  String get actionLabel {
    switch (this) {
      case AccountStatus.active:
        return 'Restore access';
      case AccountStatus.restricted:
        return 'Restrict';
      case AccountStatus.disabled:
        return 'Deactivate';
      case AccountStatus.deleted:
        return 'Delete';
    }
  }

  String confirmTitle(String name) {
    switch (this) {
      case AccountStatus.active:
        return 'Restore full access for $name?';
      case AccountStatus.restricted:
        return 'Restrict $name?';
      case AccountStatus.disabled:
        return 'Deactivate $name?';
      case AccountStatus.deleted:
        return 'Delete $name?';
    }
  }

  /// What changes for the customer when moving from [from] to this status.
  String confirmMessage(AccountStatus from) {
    switch (this) {
      case AccountStatus.active:
        return 'They will have full access to the store again, including placing orders.';
      case AccountStatus.restricted:
        return from == AccountStatus.disabled
          ? "They will be able to use their cart and favorites again, but can't place orders "
            'until you restore full access.'
          : "They can still browse and use their cart, but can't place orders until you restore "
            'full access.';
      case AccountStatus.disabled:
        return 'They will be signed out and blocked from their cart, favorites and orders. When the '
          'admin Cloud Functions are deployed, their Firebase sign-in account is disabled too. '
          'You can restore access later.';
      case AccountStatus.deleted:
        return AccountStatus.deleted.description;
    }
  }

  /// Snackbar text for a change that only reached Firestore (see
  /// [storeOnlyMessage] for the full explanation).
  String get storeOnlyShortMessage {
    switch (this) {
      case AccountStatus.active:
        return 'Full access restored in the store. The sign-in account was not updated.';
      case AccountStatus.restricted:
        return 'Restricted in the store. The sign-in account was not updated.';
      case AccountStatus.disabled:
        return 'Deactivated in the store, but the sign-in account is still enabled. '
          'See Account status.';
      case AccountStatus.deleted:
        return AccountStatus.deleted.description;
    }
  }

  /// Success message when the change reached the sign-in account as well.
  String successMessage(String name) {
    switch (this) {
      case AccountStatus.active:
        return 'Full access restored for $name.';
      case AccountStatus.restricted:
        return '$name can no longer place orders.';
      case AccountStatus.disabled:
        return "$name's account was deactivated and their sign-in was disabled.";
      case AccountStatus.deleted:
        return "$name's account was deleted.";
    }
  }

  /// Title of the note shown when only the Firestore status was saved
  /// because the admin Cloud Functions are not deployed.
  String get storeOnlyTitle {
    return this == AccountStatus.disabled ? 'Sign-in account not disabled' : 'Saved in the store only';
  }

  /// Explains what a Firestore-only status change does and does not do.
  String get storeOnlyMessage {
    switch (this) {
      case AccountStatus.active:
        return 'The account has full store access again. The Firebase sign-in account was not '
          'updated because the admin Cloud Functions are not deployed. If it was disabled '
          'earlier, re-enable it in the Firebase console (Authentication).';
      case AccountStatus.restricted:
        return 'Firestore security rules now stop this account from placing orders. The Firebase '
          'sign-in account was not updated because the admin Cloud Functions are not deployed.';
      case AccountStatus.disabled:
        return "The store now blocks this account's cart, favorites and orders (Firestore security "
          'rules), but the Firebase sign-in account itself was not disabled because the admin '
          'Cloud Functions are not deployed.';
      case AccountStatus.deleted:
        return AccountStatus.deleted.description;
    }
  }
}
