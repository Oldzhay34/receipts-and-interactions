enum RecommendationFailureKind {
  /// The input is not valid (empty list, too many ingredients).
  invalidInput,

  /// No connection or timeout.
  network,

  /// The server has no model loaded (503).
  unavailable,

  /// The session is no longer valid (401 after a failed refresh).
  unauthorized,
  unknown,
}

/// Failure of the recommendation feature, independent of Dio.
class RecommendationFailure implements Exception {
  const RecommendationFailure(this.kind, this.message);

  final RecommendationFailureKind kind;

  /// User-facing text.
  final String message;

  @override
  String toString() => 'RecommendationFailure($kind, $message)';
}
