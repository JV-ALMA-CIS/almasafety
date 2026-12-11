import '../../../core/constants/firestore_paths.dart';
import '../../../core/services/firestore_repository.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/merge_streams.dart';
import '../domain/safety_meeting.dart';

/// Reads the weekly employee and monthly supervisory safety meetings of one
/// organization. Read-only: meetings are recorded through
/// [SafetyMeetingService].
class SafetyMeetingRepository {
  SafetyMeetingRepository({
    required FirestoreService firestoreService,
    required String organizationId,
  }) : _organizationId = organizationId,
       _meetings = FirestoreRepository<SafetyMeeting>(
         firestoreService: firestoreService,
         collectionPath: FirestorePaths.safetyMeetingsCollection(
           organizationId,
         ),
         fromFirestore: SafetyMeeting.fromFirestore,
         toFirestore: (_) =>
             throw UnsupportedError('Safety meetings are written server-side.'),
       );

  final String _organizationId;
  final FirestoreRepository<SafetyMeeting> _meetings;

  String get organizationId => _organizationId;

  /// Every meeting, most recent first.
  ///
  /// [siteIds] null reads the whole organization. A Foreman passes their
  /// own `siteIds`: their sites' meetings plus the all-sites monthly
  /// supervisory meetings (`siteId` null), sorted on the client.
  Stream<List<SafetyMeeting>> watchMeetings({List<String>? siteIds}) {
    if (siteIds != null) {
      return combineLatestLists(
        [
          for (final siteId in siteIds)
            _meetings.watchCollection(
              queryBuilder: (query) => query.where('siteId', isEqualTo: siteId),
            ),
          _meetings.watchCollection(
            queryBuilder: (query) => query.where('siteId', isNull: true),
          ),
        ],
        keyOf: (meeting) => meeting.id,
        compare: (a, b) => b.date.compareTo(a.date),
      );
    }
    return _meetings.watchCollection(
      queryBuilder: (query) => query.orderBy('date', descending: true),
    );
  }
}
