/// What the "Activate with key" screen submits.
class AdminKeyActivationReq {
  final String key;
  final String name;
  final String email;
  final String password;

  const AdminKeyActivationReq({
    required this.key,
    required this.name,
    required this.email,
    required this.password,
  });

  /// [name] split for the signup profile: the first word, then the rest.
  ({String firstName, String lastName}) get nameParts {
    var words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return (firstName: '', lastName: '');
    return (firstName: words.first, lastName: words.skip(1).join(' '));
  }

  /// The first problem with the form, or null when every field is filled in.
  String ? validationError() {
    if (name.trim().isEmpty) return 'Enter your name.';
    if (name.trim().length > 256) return 'The name is too long.';
    var mail = email.trim();
    if (mail.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) return 'Enter a valid email address.';
    if (password.length < 6) return 'The password must have at least 6 characters.';
    return null;
  }
}
