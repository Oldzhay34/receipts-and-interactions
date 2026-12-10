import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

/// Route paths of the app.
abstract final class AppRoutes {
  static const splash = '/splash';
  static const login = '/login';
  static const register = '/register';
  static const home = '/home';
  static const favorites = '/favorites';
  static const history = '/history';
  static const profile = '/profile';

  /// Reachable without a session.
  static const public = <String>{login, register};
}

/// Auth guard as a pure function (unit-tested).
///
/// [signedIn] is null while the stored session is being restored.
/// * restoring -> splash
/// * signed out -> login (public pages stay reachable)
/// * signed in on splash / a public page -> home
String? authRedirect({required bool? signedIn, required String location}) {
  if (signedIn == null) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }
  final isPublic = AppRoutes.public.contains(location);
  if (!signedIn) return isPublic ? null : AppRoutes.login;
  if (isPublic || location == AppRoutes.splash) return AppRoutes.home;
  return null;
}

/// Builds the router; [session] notifies whenever the session changes and
/// holds the current `signedIn` value (null = restoring).
GoRouter buildRouter({
  required ValueListenable<bool?> session,
  required List<RouteBase> routes,
  String initialLocation = AppRoutes.splash,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: session,
    routes: routes,
    redirect: (context, state) => authRedirect(
      signedIn: session.value,
      location: state.matchedLocation,
    ),
  );
}
