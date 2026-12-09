import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/app/router_provider.dart';
import 'package:food_recsys/core/router/app_router.dart';
import 'package:food_recsys/features/auth/domain/entities/app_user.dart';

import '../../helpers/fake_auth_repository.dart';

void main() {
  group('authRedirect', () {
    test('restoring: everything goes to splash', () {
      expect(authRedirect(signedIn: null, location: AppRoutes.home), AppRoutes.splash);
      expect(authRedirect(signedIn: null, location: AppRoutes.splash), isNull);
    });

    test('signed out: private pages go to login, public pages stay', () {
      expect(authRedirect(signedIn: false, location: AppRoutes.home), AppRoutes.login);
      expect(authRedirect(signedIn: false, location: AppRoutes.profile), AppRoutes.login);
      expect(authRedirect(signedIn: false, location: AppRoutes.splash), AppRoutes.login);
      expect(authRedirect(signedIn: false, location: AppRoutes.login), isNull);
      expect(authRedirect(signedIn: false, location: AppRoutes.register), isNull);
    });

    test('signed in: splash and public pages go home, private pages stay', () {
      expect(authRedirect(signedIn: true, location: AppRoutes.splash), AppRoutes.home);
      expect(authRedirect(signedIn: true, location: AppRoutes.login), AppRoutes.home);
      expect(authRedirect(signedIn: true, location: AppRoutes.register), AppRoutes.home);
      expect(authRedirect(signedIn: true, location: AppRoutes.home), isNull);
      expect(authRedirect(signedIn: true, location: AppRoutes.profile), isNull);
    });
  });

  test('signedInOf maps the session state', () {
    expect(signedInOf(const AsyncLoading<AppUser?>()), isNull);
    expect(signedInOf(const AsyncData<AppUser?>(null)), isFalse);
    expect(signedInOf(AsyncData<AppUser?>(testUser)), isTrue);
  });
}
