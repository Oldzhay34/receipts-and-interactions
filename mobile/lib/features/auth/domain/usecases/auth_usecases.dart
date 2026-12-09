import '../entities/app_user.dart';
import '../entities/auth_failure.dart';
import '../repositories/auth_repository.dart';
import '../validators.dart';

/// Checks the input against the contract before calling the repository, so
/// obviously invalid requests never reach the server.
class LoginUseCase {
  const LoginUseCase(this._repository);

  final AuthRepository _repository;

  Future<AppUser> call({
    required String email,
    required String password,
  }) async {
    final error =
        AuthValidators.email(email) ?? AuthValidators.loginPassword(password);
    if (error != null) {
      throw AuthFailure(AuthFailureKind.invalidInput, error);
    }
    return _repository.login(email: email.trim(), password: password);
  }
}

class RegisterUseCase {
  const RegisterUseCase(this._repository);

  final AuthRepository _repository;

  Future<AppUser> call({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final error = AuthValidators.displayName(displayName) ??
        AuthValidators.email(email) ??
        AuthValidators.newPassword(password);
    if (error != null) {
      throw AuthFailure(AuthFailureKind.invalidInput, error);
    }
    return _repository.register(
      email: email.trim(),
      password: password,
      displayName: displayName.trim(),
    );
  }
}

class RestoreSessionUseCase {
  const RestoreSessionUseCase(this._repository);

  final AuthRepository _repository;

  Future<AppUser?> call() => _repository.restoreSession();
}

class LogoutUseCase {
  const LogoutUseCase(this._repository);

  final AuthRepository _repository;

  Future<void> call() => _repository.logout();
}

class DeleteAccountUseCase {
  const DeleteAccountUseCase(this._repository);

  final AuthRepository _repository;

  Future<void> call() => _repository.deleteAccount();
}
