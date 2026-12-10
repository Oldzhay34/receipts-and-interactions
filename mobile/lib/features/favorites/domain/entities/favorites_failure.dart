enum FavoritesFailureKind { unauthorized, network, unavailable, unknown }

/// Failure of the favourites feature, independent of Dio.
class FavoritesFailure implements Exception {
  const FavoritesFailure(this.kind, this.message);

  final FavoritesFailureKind kind;

  /// User-facing text.
  final String message;

  @override
  String toString() => 'FavoritesFailure($kind, $message)';
}
