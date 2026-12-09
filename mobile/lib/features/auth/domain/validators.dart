/// Input rules of the API contract (api/openapi.json 0.1.0):
/// RegisterRequest.password 8..128, display_name 1..100, email format;
/// LoginRequest.password 1..128.
class AuthValidators {
  const AuthValidators._();

  static const int passwordMin = 8;
  static const int passwordMax = 128;
  static const int displayNameMax = 100;

  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Error text, or null when valid.
  static String? email(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'Enter your email.';
    if (!_email.hasMatch(v)) return 'Enter a valid email address.';
    return null;
  }

  static String? loginPassword(String value) {
    if (value.isEmpty) return 'Enter your password.';
    if (value.length > passwordMax) return 'Password is too long.';
    return null;
  }

  static String? newPassword(String value) {
    if (value.length < passwordMin) {
      return 'Use at least $passwordMin characters.';
    }
    if (value.length > passwordMax) return 'Password is too long.';
    return null;
  }

  static String? displayName(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'Enter your name.';
    if (v.length > displayNameMax) return 'Name is too long.';
    return null;
  }
}
