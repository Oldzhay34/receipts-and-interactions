import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/providers.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/features/auth/auth_providers.dart';

import 'fake_auth_repository.dart';

/// A [ProviderContainer] whose auth repository is [repository]; the session
/// is restored (or not) before it is returned.
Future<ProviderContainer> authContainer(FakeAuthRepository repository) async {
  final container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
      authRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  return container;
}
