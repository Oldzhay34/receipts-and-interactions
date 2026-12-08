import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'network/api_client.dart';
import 'storage/token_store.dart';

/// App-wide infrastructure. Tests override these with fakes
/// (`ProviderScope(overrides: [...])`).
final appConfigProvider = Provider<AppConfig>((ref) => AppConfig.fromEnvironment());

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Replaces the HTTP adapter of every client (tests only; null = real network).
final httpAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

final apiClientFactoryProvider = Provider<ApiClientFactory>(
  (ref) => ApiClientFactory(
    ref.watch(appConfigProvider),
    adapter: ref.watch(httpAdapterProvider),
  ),
);

/// Dio without authentication (refresh, retries).
final plainDioProvider = Provider<Dio>(
  (ref) => ref.watch(apiClientFactoryProvider).plain(),
);
