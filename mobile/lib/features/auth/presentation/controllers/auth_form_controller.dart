import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/auth_failure.dart';
import '../../domain/validators.dart';
import 'auth_controller.dart';

/// State of the login / register forms (no logic in the widgets).
@immutable
class AuthFormState {
  const AuthFormState({
    this.email = '',
    this.password = '',
    this.displayName = '',
    this.submitting = false,
    this.fieldErrors = const <String, String>{},
    this.failure,
  });

  final String email;
  final String password;
  final String displayName;
  final bool submitting;

  /// Field name ('email', 'password', 'displayName') -> error text.
  final Map<String, String> fieldErrors;

  /// Server or network error to show above the button.
  final String? failure;

  AuthFormState copyWith({
    String? email,
    String? password,
    String? displayName,
    bool? submitting,
    Map<String, String>? fieldErrors,
    String? failure,
    bool clearFailure = false,
  }) {
    return AuthFormState(
      email: email ?? this.email,
      password: password ?? this.password,
      displayName: displayName ?? this.displayName,
      submitting: submitting ?? this.submitting,
      fieldErrors: fieldErrors ?? this.fieldErrors,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }
}

enum AuthFormMode { login, register }

final loginFormProvider =
    NotifierProvider.autoDispose<AuthFormController, AuthFormState>(
  () => AuthFormController(AuthFormMode.login),
);

final registerFormProvider =
    NotifierProvider.autoDispose<AuthFormController, AuthFormState>(
  () => AuthFormController(AuthFormMode.register),
);

class AuthFormController extends AutoDisposeNotifier<AuthFormState> {
  AuthFormController(this.mode);

  final AuthFormMode mode;

  @override
  AuthFormState build() => const AuthFormState();

  void setEmail(String value) => state = state.copyWith(
        email: value,
        fieldErrors: _without('email'),
        clearFailure: true,
      );

  void setPassword(String value) => state = state.copyWith(
        password: value,
        fieldErrors: _without('password'),
        clearFailure: true,
      );

  void setDisplayName(String value) => state = state.copyWith(
        displayName: value,
        fieldErrors: _without('displayName'),
        clearFailure: true,
      );

  Map<String, String> _without(String field) =>
      Map<String, String>.of(state.fieldErrors)..remove(field);

  Map<String, String> _validate() {
    final errors = <String, String>{};
    final email = AuthValidators.email(state.email);
    if (email != null) errors['email'] = email;
    final password = mode == AuthFormMode.login
        ? AuthValidators.loginPassword(state.password)
        : AuthValidators.newPassword(state.password);
    if (password != null) errors['password'] = password;
    if (mode == AuthFormMode.register) {
      final name = AuthValidators.displayName(state.displayName);
      if (name != null) errors['displayName'] = name;
    }
    return errors;
  }

  /// Validates, then signs in / registers through [AuthController].
  /// Navigation happens through the router guard once the session changes.
  Future<void> submit() async {
    if (state.submitting) return;
    final errors = _validate();
    if (errors.isNotEmpty) {
      state = state.copyWith(fieldErrors: errors, clearFailure: true);
      return;
    }
    state = state.copyWith(submitting: true, clearFailure: true);
    final auth = ref.read(authControllerProvider.notifier);
    try {
      if (mode == AuthFormMode.login) {
        await auth.login(email: state.email, password: state.password);
      } else {
        await auth.register(
          email: state.email,
          password: state.password,
          displayName: state.displayName,
        );
      }
      state = state.copyWith(submitting: false);
    } on AuthFailure catch (failure) {
      // "Email already registered" belongs to the email field; everything
      // else (wrong password, rate limit, network) goes above the button.
      state = failure.kind == AuthFailureKind.emailTaken
          ? state.copyWith(
              submitting: false,
              fieldErrors: <String, String>{
                ...state.fieldErrors,
                'email': failure.message,
              },
            )
          : state.copyWith(submitting: false, failure: failure.message);
    } on Object {
      // e.g. secure storage failing while the tokens are saved: never leave
      // the form locked in the submitting state.
      state = state.copyWith(submitting: false, failure: 'Something went wrong. Please try again.');
    }
  }
}
