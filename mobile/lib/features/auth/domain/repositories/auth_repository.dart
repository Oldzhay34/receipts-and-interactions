import '../entities/app_user.dart';

/// Account and session operations. Implemented in the data layer; failures
/// are thrown as `AuthFailure`.
abstract interface class AuthRepository {
  /// The user of a stored session, or null if there is none / it expired.
  Future<AppUser?> restoreSession();

  Future<AppUser> login({required String email, required String password});

  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  });

  /// Forgets the stored session.
  Future<void> logout();

  /// Deletes the account and all its data on the server, then forgets the
  /// session (constitution 8.5).
  Future<void> deleteAccount();
}
