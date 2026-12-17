import 'package:cloud_functions/cloud_functions.dart';

import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';

/// One picture card: a hazard of the plan and what controls it. An empty
/// [hazard] holds controls that belong to no single hazard.
typedef BriefingHazard = ({String hazard, List<String> controls});

List<String> _texts(Object? raw) =>
    raw is List ? raw.whereType<String>().toList() : const [];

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
    this.kiswahiliSource,
    this.languageCheck,
    this.languageIssues = const [],
    this.hazards = const [],
    this.ppe = const [],
  });

  /// The plan's own hazards, controls and PPE, for the picture cards.
  final List<BriefingHazard> hazards;
  final List<String> ppe;

  /// The cards to show; a briefing without them uses the controls its
  /// illustrations were chosen for.
  List<BriefingHazard> get hazardCards {
    if (hazards.isNotEmpty) return hazards;
    final controls = [
      for (final m in visualMappings)
        if (m.visualId != 'ppe') m.control,
    ];
    return controls.isEmpty ? const [] : [(hazard: '', controls: controls)];
  }

  List<String> get ppeCards => ppe.isNotEmpty
      ? ppe
      : [
          for (final m in visualMappings)
            if (m.visualId == 'ppe') m.control,
        ];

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

  /// `ai`, or `aiEditedBySafetyOfficer`.
  final String? kiswahiliSource;

  /// The AI language check of exactly this text: `noIssues`, `issues` or
  /// `unavailable`; null when this text has not been checked.
  final String? languageCheck;

  /// What the check found — sent to the reviewers only.
  final List<String> languageIssues;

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
    hazards: [
      for (final h in ((map['cards'] as Map?)?['hazards'] as List?) ?? const [])
        if (h is Map)
          (
            hazard: h['hazard'] as String? ?? '',
            controls: _texts(h['controls']),
          ),
    ],
    ppe: _texts((map['cards'] as Map?)?['ppe']),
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
    kiswahiliSource: map['kiswahiliSource'] as String?,
    languageCheck: _check(map)?['result'] as String?,
    languageIssues: _strings(_check(map)?['issues']),
  );

  static Map<Object?, Object?>? _check(Map<Object?, Object?> map) {
    final check = map['kiswahiliCheck'];
    return check is Map ? check : null;
  }
}

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

class DailyBriefingService {
  DailyBriefingService({this._functions, this._crew = const {}});

  final FirebaseFunctions? _functions;

  /// `CrewSession.payload` for a worker on their Foreman's device.
  final Map<String, Object?> _crew;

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

  /// Safety Officer: `publish` sends it to the crew, with the same work's
  /// other days; `return` has it prepared again.
  ///
  /// `issues` holds the AI language check's findings when there are any and
  /// [confirmLanguageIssues] is false; nothing has been published then.
  /// `days` is how many days were published.
  Future<({List<String> issues, int days})> review({
    required String organizationId,
    required String siteId,
    required String briefingId,
    required String decision,
    String? note,
    String? english,
    String? kiswahili,
    bool confirmLanguageIssues = false,
  }) async {
    final result = await _call('reviewDailyBriefing', {
      'organizationId': organizationId,
      'siteId': siteId,
      'briefingId': briefingId,
      'decision': decision,
      'note': ?note,
      'english': ?english,
      'kiswahili': ?kiswahili,
      if (confirmLanguageIssues) 'confirmLanguageIssues': true,
    });
    return (
      issues: result['status'] == 'languageIssues'
          ? _strings(result['issues'])
          : const <String>[],
      days: (result['days'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> acknowledge({
    required String organizationId,
    required String siteId,
    required String briefingId,
  }) async => _call('acknowledgeDailyBriefing', {
    'organizationId': organizationId,
    'siteId': siteId,
    'briefingId': briefingId,
    'ready': true,
  });

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    try {
      final functions = _functions ?? FirebaseFunctions.instance;
      final result = await functions.httpsCallable(name).call({
        ...data,
        ..._crew,
      });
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
