import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/providers.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/features/auth/auth_providers.dart';

import 'fake_auth_repository.dart';

/// Overrides that put [repository] behind the auth providers (no secure
/// storage, no network).
List<Override> authOverrides(FakeAuthRepository repository) => <Override>[
      tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
      authRepositoryProvider.overrideWithValue(repository),
    ];

/// A [ProviderContainer] whose auth repository is [repository], plus
/// [overrides]; disposed when the test ends.
Future<ProviderContainer> authContainer(
  FakeAuthRepository repository, {
  List<Override> overrides = const <Override>[],
}) async {
  final container = ProviderContainer(
    overrides: <Override>[...authOverrides(repository), ...overrides],
  );
  addTearDown(container.dispose);
  return container;
}
