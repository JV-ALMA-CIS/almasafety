import '../../../core/constants/firestore_paths.dart';
import '../../../core/services/firestore_repository.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/merge_streams.dart';
import '../domain/stop_work_event.dart';

/// Reads stops of work from `organizations/{organizationId}/
/// stop_work_events`. Read-only — every write goes through
/// [StopWorkService]'s callables.
class StopWorkRepository {
  StopWorkRepository({
    required FirestoreService firestoreService,
    required this.organizationId,
  }) : _repository = FirestoreRepository<StopWorkEvent>(
         firestoreService: firestoreService,
         collectionPath: FirestorePaths.stopWorkCollection(organizationId),
         fromFirestore: StopWorkEvent.fromFirestore,
         toFirestore: (_) =>
             throw UnsupportedError('Stop Work is written server-side.'),
       );

  final String organizationId;
  final FirestoreRepository<StopWorkEvent> _repository;

  Stream<StopWorkEvent?> watchById(String id) => _repository.watchById(id);

  /// Every stop, newest first. [siteIds] null reads the whole organization
  /// (Safety Officer, Site Manager); a Foreman or Worker passes their own
  /// sites, which is all the rules let them read.
  Stream<List<StopWorkEvent>> watchForOrganization({List<String>? siteIds}) {
    if (siteIds != null) {
      return combineLatestLists(
        [
          for (final siteId in siteIds)
            _repository.watchCollection(
              queryBuilder: (query) => query.where('siteId', isEqualTo: siteId),
            ),
        ],
        keyOf: (event) => event.id,
        compare: (a, b) => newestFirst(a.recordedAt, b.recordedAt),
      );
    }
    return _repository.watchCollection(
      queryBuilder: (query) => query.orderBy('recordedAt', descending: true),
    );
  }
}
