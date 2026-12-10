import '../entities/history_entry.dart';

/// Reads the signed-in user's rating history, newest first. Failures are
/// thrown as `HistoryFailure`.
abstract interface class HistoryRepository {
  Future<HistoryEntriesPage> page({required int offset, required int limit});
}
