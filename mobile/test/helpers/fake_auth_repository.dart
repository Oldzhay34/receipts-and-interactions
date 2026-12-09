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
  int logoutCalls = 0;
  int registerCalls = 0;

  /// Thrown by [deleteAccount] when set (the user stays signed in).
  AuthFailure? deleteError;

  /// Thrown by [login] when set (any object, e.g. a storage error).
  Object? loginError;

  /// Thrown by [logout] when set (any object, e.g. a storage error).
  Object? logoutError;

  /// Thrown by [register] when set.
  AuthFailure? registerError;

  /// When set, [login] waits for it (to observe the loading state).
  Future<void>? loginGate;

  /// When set, [deleteAccount] waits for it (to observe the loading state).
  Future<void>? deleteGate;

  @override
  Future<AppUser?> restoreSession() async => _user;

  @override
  Future<AppUser> login({
    required String email,
    required String password,
  }) async {
    await loginGate;
    if (loginError != null) throw loginError!;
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
  }) async {
    registerCalls++;
    if (registerError != null) throw registerError!;
    return _user = testUser;
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
    if (logoutError != null) throw logoutError!;
    _user = null;
  }

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    await deleteGate;
    if (deleteError != null) throw deleteError!;
    _user = null;
  }
}
