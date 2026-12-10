import '../entities/history_entry.dart';
import '../repositories/history_repository.dart';

class GetHistoryPageUseCase {
  const GetHistoryPageUseCase(this._repository);

  final HistoryRepository _repository;

  Future<HistoryEntriesPage> call({required int offset, required int limit}) {
    if (offset < 0 || limit < 1) {
      throw ArgumentError('offset must be >= 0 and limit >= 1');
    }
    return _repository.page(offset: offset, limit: limit);
  }
}
