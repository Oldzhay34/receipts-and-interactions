import 'package:food_recsys/features/auth/domain/entities/app_user.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/domain/repositories/auth_repository.dart';

final testUser = AppUser(
  id: 1,
  email: 'ada@example.com',
  displayName: 'Ada',
  createdAt: DateTime.utc(2026, 12, 1),
);

/// In-memory [AuthRepository] for widget tests (no network, no timers).
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({AppUser? signedIn, this.password = 'correct-horse'})
      : _user = signedIn;

  final String password;
  AppUser? _user;
  int deleteCalls = 0;

  @override
  Future<AppUser?> restoreSession() async => _user;

  @override
  Future<AppUser> login({
    required String email,
    required String password,
  }) async {
    if (password != this.password) {
      throw const AuthFailure(
        AuthFailureKind.invalidCredentials,
        'invalid credentials',
      );
    }
    return _user = testUser;
  }

  @override
  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  }) async =>
      _user = testUser;

  @override
  Future<void> logout() async => _user = null;

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    _user = null;
  }
}
