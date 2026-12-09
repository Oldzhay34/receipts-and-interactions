enum RecipeFailureKind {
  /// The recipe does not exist (404).
  notFound,

  /// The session is no longer valid (401 after a failed refresh).
  unauthorized,

  /// No connection or timeout.
  network,

  /// The server has no model loaded (503).
  unavailable,
  invalidInput,
  unknown,
}

/// Failure of the recipe feature, independent of Dio.
class RecipeFailure implements Exception {
  const RecipeFailure(this.kind, this.message);

  final RecipeFailureKind kind;

  /// User-facing text.
  final String message;

  @override
  String toString() => 'RecipeFailure($kind, $message)';
}
