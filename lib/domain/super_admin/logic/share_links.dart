import '../entities/business.dart';
import '../entities/records.dart';
import 'amc_logic.dart';

/// Pre-filled email and WhatsApp links (opened with url_launcher). Nothing is
/// sent by the platform itself in Spark mode.
class ShareLinks {
  ShareLinks._();

  /// `mailto:` link; [to] may be empty (the mail app asks).
  static Uri email({String to = '', required String subject, required String body}) {
    // Uri(queryParameters:) encodes spaces as '+', which mail apps show
    // literally, so encode with %20.
    var query = 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';
    return Uri.parse('mailto:${Uri.encodeComponent(to.trim()).replaceAll('%40', '@')}?$query');
  }

  /// `https://wa.me/{number}?text=…`; without a usable number the person
  /// picks the chat. A 10-digit Indian number gets the 91 prefix.
  static Uri whatsApp({String phone = '', required String text}) {
    var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10) digits = '91$digits';
    if (digits.length < 8) digits = '';
    return Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');
  }

  /// Message that hands an admin their licence key.
  static String keyMessage({
    required String businessName,
    required String key,
    required DateTime ? expiresAt,
    required String platformName,
    String boundEmail = '',
  }) {
    var lines = <String>[
      'Your admin licence key for $businessName:',
      '',
      key,
      '',
      'Open the $businessName app and, on the sign-in screen, tap "Admin? Activate with key". '
        'Enter this key with your email and a password (your existing password if you already shop there). '
        'If you are already signed in, sign out first.',
      if (boundEmail.isNotEmpty)
        'The key works only for the account $boundEmail, once you confirm that address with the link the app emails you.',
      if (expiresAt != null) 'It can be used once and expires on ${_date(expiresAt)}.',
      '',
      'Keep it private. - $platformName',
    ];
    return lines.join('\n');
  }

  /// AMC reminder text for [business] about [period] (null: no period yet).
  static ({String subject, String body}) amcReminder({
    required BusinessRecord business,
    required AmcPeriod ? period,
    required DateTime today,
    required PlatformBranding branding,
  }) {
    var name = business.name;
    if (period == null) {
      return (
        subject: '$name: annual maintenance contract',
        body: 'Hello ${business.profile.contact.name.isEmpty ? name : business.profile.contact.name},\n\n'
          'This is a reminder to set up the annual maintenance contract for $name.\n\n'
          'Regards,\n${branding.platformName}${_support(branding)}',
      );
    }
    var left = AmcLogic.daysLeft(period.endDate, today) ?? 0;
    var end = AmcLogic.parseDate(period.endDate);
    var when = left < 0
      ? 'expired on ${_date(end)}'
      : left == 0 ? 'expires today' : 'expires on ${_date(end)} (in $left ${left == 1 ? 'day' : 'days'})';
    var due = period.outstanding;
    var lines = <String>[
      'Hello ${business.profile.contact.name.isEmpty ? name : business.profile.contact.name},',
      '',
      'The annual maintenance contract for $name $when.',
      if (due > 0) 'Amount due: ${_rupees(due)} (period ${period.startDate} to ${period.endDate}).',
      if (due > 0 && period.paymentLinkUrl.isNotEmpty) 'Pay online: ${period.paymentLinkUrl}',
      if (due <= 0) 'Thank you, the payment for this period has been received.',
      '',
      'Regards,',
      '${branding.platformName}${_support(branding)}',
    ];
    return (subject: '$name: AMC ${left < 0 ? 'expired' : 'renewal reminder'}', body: lines.join('\n'));
  }

  static String _support(PlatformBranding branding) {
    var parts = [branding.supportEmail, branding.supportPhone].where((p) => p.trim().isNotEmpty);
    return parts.isEmpty ? '' : '\n${parts.join(' · ')}';
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String _date(DateTime ? d) => d == null ? '' : '${d.day} ${_months[d.month - 1]} ${d.year}';

  static String _rupees(num amount) {
    var whole = amount.truncate() == amount ? amount.toInt().toString() : amount.toStringAsFixed(2);
    return 'Rs. $whole';
  }
}
