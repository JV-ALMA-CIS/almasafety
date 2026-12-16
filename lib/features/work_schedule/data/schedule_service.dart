import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/schedule_models.dart';

/// Thin client for the R3 schedule callables. It holds NO rules: every
/// check (who may schedule, baseline, blocks, Stop Work, make-safe,
/// reasons, briefings, clearance) is made by `schedule_callable.ts`, whose
/// refusals are shown as they are.
class ScheduleService {
  ScheduleService({FirebaseFunctions? functions}) : _injected = functions;

  final FirebaseFunctions? _injected;

  FirebaseFunctions _require() {
    final f =
        _injected ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (f == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return f;
  }

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    try {
      final result = await _require()
          .httpsCallable(name)
          .call<Map<Object?, Object?>>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  Future<ScheduleWeekView> weekView(
    String organizationId,
    String siteId,
    String weekStart,
  ) async => ScheduleWeekView.fromMap(
    await _call('getScheduleWeekView', {
      'organizationId': organizationId,
      'siteId': siteId,
      'weekStart': weekStart,
    }),
  );

  Future<ScheduleCatalogue> catalogue(
    String organizationId,
    String siteId,
  ) async => ScheduleCatalogue.fromMap(
    await _call('getSiteScheduleCatalogue', {
      'organizationId': organizationId,
      'siteId': siteId,
    }),
  );

  Future<List<ProjectPlanCatalogue>> projectPlanCatalogues(
    String organizationId,
  ) async {
    final result = await _call('getOrganizationPublishedPlanCatalogues', {
      'organizationId': organizationId,
    });
    return [
      for (final project in (result['projects'] as List?) ?? const [])
        if (project is Map)
          ProjectPlanCatalogue.fromMap(Map<Object?, Object?>.from(project)),
    ];
  }

  Future<void> openWeek(String org, String siteId, String weekStart) => _call(
    'createScheduleWeek',
    {'organizationId': org, 'siteId': siteId, 'weekStart': weekStart},
  );

  Future<void> issueWeek(String org, String scheduleId) => _call(
    'issueScheduleWeek',
    {'organizationId': org, 'scheduleId': scheduleId},
  );

  Future<void> scheduleActivity({
    required String organizationId,
    required String scheduleId,
    required String activityItemId,
    required List<String> days,
    String? foremanUid,
    String? ganttRunId,
    String? ganttProposalId,
    bool makeSafe = false,
    String? reason,
  }) => _call('scheduleActivity', {
    'organizationId': organizationId,
    'scheduleId': scheduleId,
    'activityItemId': activityItemId,
    'days': days,
    'foremanUid': ?foremanUid,
    // The server fills in the Foreman's own crew.
    'crewUids': const <String>[],
    'crewFromForeman': true,
    'ganttRunId': ?ganttRunId,
    'ganttProposalId': ?ganttProposalId,
    'kind': makeSafe ? 'urgentMakeSafe' : 'normal',
    'reason': ?reason,
  });

  /// Plans several activities on several dates with several Foremen in one
  /// go. Sending the same [submissionId] again adds nothing twice.
  Future<PlannedWorkResult> scheduleWork({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required List<PlannedWork> work,
    required List<String> days,
    required bool urgent,
  }) async => PlannedWorkResult.fromMap(
    await _call('scheduleWork', {
      'organizationId': organizationId,
      'siteId': siteId,
      'submissionId': submissionId,
      'items': [for (final w in work) w.toMap()],
      'days': days,
      'urgent': urgent,
    }),
  );

  /// Every site's week at a glance (Site Manager).
  Future<List<SiteWeekSummary>> overview(
    String organizationId,
    String weekStart,
  ) async {
    final result = await _call('getScheduleOverview', {
      'organizationId': organizationId,
      'weekStart': weekStart,
    });
    return [
      for (final site in (result['sites'] as List?) ?? const [])
        if (site is Map) SiteWeekSummary.fromMap(site),
    ];
  }

  /// Safety Officer: the controls for work that is not in the Safety Plan.
  Future<void> setManualControls({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    required String controls,
  }) => _call('checkManualActivity', {
    'organizationId': organizationId,
    'scheduleId': scheduleId,
    'entryId': entryId,
    'controls': controls,
  });

  /// Sets a Foreman's whole crew at a site: the Site Manager for any
  /// Foreman, a Foreman for their own crew.
  Future<void> setForemanCrew({
    required String organizationId,
    required String siteId,
    required String foremanUid,
    required List<String> workerUids,
  }) => _call('setForemanCrew', {
    'organizationId': organizationId,
    'siteId': siteId,
    'foremanUid': foremanUid,
    'workerUids': workerUids,
  });

  /// The entry's Foreman (or the Site Manager) confirms/adjusts ITS
  /// crew — the planning flow never ticks individual crew members.
  Future<void> confirmCrew({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    required List<String> crewUids,
    String? reason,
  }) => _call('confirmScheduleCrew', {
    'organizationId': organizationId,
    'scheduleId': scheduleId,
    'entryId': entryId,
    'crewUids': crewUids,
    if (reason != null && reason.isNotEmpty) 'reason': reason,
  });

  Future<Map<Object?, Object?>> ganttProposals({
    required String organizationId,
    required String planId,
    required String versionId,
    required String siteId,
  }) => _call('getProjectGanttExtraction', {
    'organizationId': organizationId,
    'planId': planId,
    'versionId': versionId,
    'siteId': siteId,
  });

  /// UPGRADE PHASE 1: the site's current Gantt extraction (Site Manager),
  /// read for the Weekly Planner. Display only: every write is checked
  /// again by the schedule callables.
  Future<Map<Object?, Object?>> siteGantt(
    String organizationId,
    String siteId,
  ) => _call('getProjectGanttExtraction', {
    'organizationId': organizationId,
    'siteId': siteId,
  });

  Future<Map<Object?, Object?>> populateFromGantt({
    required String organizationId,
    required String siteId,
    required String runId,
  }) => _call('populateScheduleFromGantt', {
    'organizationId': organizationId,
    'siteId': siteId,
    'runId': runId,
  });

  Future<void> changeActivity({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    List<String>? days,
    String? foremanUid,
    List<String>? crewUids,
    bool? urgent,
    List<String>? subActivities,
    String? reason,
  }) => _call('updateScheduledActivity', {
    'organizationId': organizationId,
    'scheduleId': scheduleId,
    'entryId': entryId,
    'days': ?days,
    'foremanUid': ?foremanUid,
    'crewUids': ?crewUids,
    'urgent': ?urgent,
    'subActivities': ?subActivities,
    'reason': ?reason,
  });

  Future<void> cancelActivity(
    String org,
    String scheduleId,
    String entryId,
    String reason,
  ) => _call('cancelScheduledActivity', {
    'organizationId': org,
    'scheduleId': scheduleId,
    'entryId': entryId,
    'reason': reason,
  });

  Future<void> resequence(
    String org,
    String scheduleId,
    List<String> orderedEntryIds, {
    String? reason,
  }) => _call('resequenceSchedule', {
    'organizationId': org,
    'scheduleId': scheduleId,
    'orderedEntryIds': orderedEntryIds,
    'reason': ?reason,
  });

  Future<void> retrySwitchOver(String org, String siteId) =>
      _call('retryScheduleRebase', {'organizationId': org, 'siteId': siteId});

  /// UPGRADE PHASE 1: the site's people and primary crews (Site Manager).
  Future<SiteCrews> siteCrews(String organizationId, String siteId) async =>
      SiteCrews.fromMap(
        await _call('getSiteCrews', {
          'organizationId': organizationId,
          'siteId': siteId,
        }),
      );
}
