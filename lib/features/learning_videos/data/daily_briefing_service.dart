import 'package:cloud_functions/cloud_functions.dart';

import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';

class DailyBriefing {
  const DailyBriefing({
    required this.id,
    required this.day,
    this.activityItemId = '',
    required this.activityName,
    required this.status,
    required this.english,
    required this.kiswahili,
    required this.visualMappings,
    required this.acknowledged,
    required this.acknowledgedCount,
    required this.recipientCount,
    required this.recipientStatus,
    this.reviewNote,
  });

  final String id;
  final String day;
  final String activityItemId;
  final String activityName;
  final String status;
  final String english;
  final String kiswahili;
  final List<({String visualId, String control})> visualMappings;
  final bool acknowledged;
  final int acknowledgedCount;
  final int recipientCount;
  final List<({String name, bool acknowledged})> recipientStatus;
  final String? reviewNote;

  factory DailyBriefing.fromMap(Map<Object?, Object?> map) => DailyBriefing(
    id: map['id'] as String? ?? '',
    day: map['day'] as String? ?? '',
    activityItemId: map['activityItemId'] as String? ?? '',
    activityName: map['activityName'] as String? ?? 'Scheduled activity',
    status: map['status'] as String? ?? 'proposed',
    english: map['english'] as String? ?? '',
    kiswahili: map['kiswahili'] as String? ?? '',
    visualMappings: (map['visualMappings'] as List<Object?>? ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map(
          (item) => (
            visualId: item['visualId'] as String? ?? 'work_area',
            control: item['control'] as String? ?? '',
          ),
        )
        .toList(),
    acknowledged: map['acknowledged'] as bool? ?? false,
    acknowledgedCount: map['acknowledgedCount'] as int? ?? 0,
    recipientCount: map['recipientCount'] as int? ?? 0,
    recipientStatus: (map['recipientStatus'] as List<Object?>? ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map(
          (value) => (
            name: value['name'] as String? ?? 'Crew member',
            acknowledged: value['acknowledged'] as bool? ?? false,
          ),
        )
        .toList(),
    reviewNote: map['reviewNote'] as String?,
  );
}

class DailyBriefingService {
  DailyBriefingService({this._functions});

  final FirebaseFunctions? _functions;

  Future<List<DailyBriefing>> list(String organizationId, String siteId) async {
    final result = await _call('getDailyBriefings', {
      'organizationId': organizationId,
      'siteId': siteId,
    });
    final rows = result['briefings'] as List<Object?>? ?? const [];
    return rows
        .whereType<Map<Object?, Object?>>()
        .map(DailyBriefing.fromMap)
        .toList();
  }

  Future<void> review({
    required String organizationId,
    required String siteId,
    required String briefingId,
    required String decision,
    String? note,
    String? english,
    String? kiswahili,
  }) async => _call('reviewDailyBriefing', {
    'organizationId': organizationId,
    'siteId': siteId,
    'briefingId': briefingId,
    'decision': decision,
    'note': ?note,
    'english': ?english,
    'kiswahili': ?kiswahili,
  });

  Future<void> acknowledge({
    required String organizationId,
    required String siteId,
    required String briefingId,
  }) async => _call('acknowledgeDailyBriefing', {
    'organizationId': organizationId,
    'siteId': siteId,
    'briefingId': briefingId,
  });

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    try {
      final functions = _functions ?? FirebaseFunctions.instance;
      final result = await functions.httpsCallable(name).call(data);
      final value = result.data;
      if (value is Map) return Map<Object?, Object?>.from(value);
      return const {};
    } on FirebaseFunctionsException catch (error) {
      throw OrganizationAdminService.mapCallableError(error);
    } catch (error) {
      throw DataException('Could not load daily briefings: $error');
    }
  }
}
