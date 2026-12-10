enum HistoryFailureKind { unauthorized, network, unavailable, unknown }

/// Failure of the history feature, independent of Dio.
class HistoryFailure implements Exception {
  const HistoryFailure(this.kind, this.message);

  final HistoryFailureKind kind;

  /// User-facing text.
  final String message;

  @override
  String toString() => 'HistoryFailure($kind, $message)';
}
