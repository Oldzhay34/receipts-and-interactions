/// Why an auth action failed, in domain terms (no HTTP or Dio types).
enum AuthFailureKind {
  invalidInput,
  invalidCredentials,
  emailTaken,
  tooManyAttempts,
  network,
  unknown,
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind, this.message);

  final AuthFailureKind kind;

  /// Text that can be shown to the user.
  final String message;

  @override
  String toString() => 'AuthFailure($kind, $message)';
}
