import '../../pre_start_checks/presentation/pre_start_outcome_style.dart';
import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../pre_start_checks/domain/pre_start_outcome.dart';
import '../data/daily_safety_meeting_repository.dart';
import '../data/daily_safety_meeting_service.dart';
import '../data/field_day_service.dart';
import '../data/meeting_attendance_repository.dart';
import '../data/meeting_attendance_service.dart';
import '../data/meeting_concern_service.dart';
import '../data/meeting_evidence_repository.dart';
import '../data/meeting_foreman_point_repository.dart';
import '../domain/daily_safety_meeting.dart';
import '../domain/daily_safety_meeting_status.dart';
import '../domain/field_day.dart';
import '../domain/meeting_attendance.dart';
import '../domain/meeting_attendance_status.dart';
import '../domain/meeting_concern_category.dart';
import '../domain/meeting_evidence.dart';
import '../domain/meeting_evidence_type.dart';
import '../domain/meeting_foreman_point.dart';
import '../../../core/widgets/async_error_view.dart';
import 'meeting_files.dart';
import 'meeting_recorder.dart';

// P5 — the Foreman's field day from the weekly schedule. Every status shown
// is RECORD-ONLY (briefings, Pre-Start outcomes, Stop Work, open hazards):
// nothing here clears or blocks work.

/// The services the field-day screens use (all injectable for tests).
class FieldDayServices {
  FieldDayServices({
    FieldDayService? fieldDay,
    MeetingAttendanceService? attendance,
    DailySafetyMeetingService? meeting,
    MeetingConcernService? concerns,
    this.data,
  }) : fieldDay = fieldDay ?? FieldDayService(),
       attendance = attendance ?? MeetingAttendanceService(),
       meeting = meeting ?? DailySafetyMeetingService(),
       concerns = concerns ?? MeetingConcernService();

  final FieldDayService fieldDay;
  final MeetingAttendanceService attendance;
  final DailySafetyMeetingService meeting;
  final MeetingConcernService concerns;

  /// The live meeting data; null = Firestore.
  final ScheduledMeetingData? data;
}

/// Live data of one schedule-linked meeting.
abstract class ScheduledMeetingData {
  Stream<DailySafetyMeeting?> meeting(String organizationId, String id);
  Stream<List<MeetingAttendance>> attendance(String organizationId, String id);
  Stream<List<MeetingForemanPoint>> topics(String organizationId, String id);
  Stream<List<MeetingEvidence>> evidence(String organizationId, String id);
}

class _FirestoreMeetingData implements ScheduledMeetingData {
  final _firestore = FirestoreService();

  @override
  Stream<DailySafetyMeeting?> meeting(String org, String id) =>
      DailySafetyMeetingRepository(
        firestoreService: _firestore,
        organizationId: org,
      ).watchById(id);

  @override
  Stream<List<MeetingAttendance>> attendance(String org, String id) =>
      MeetingAttendanceRepository(
        firestoreService: _firestore,
        organizationId: org,
        meetingId: id,
      ).watchAll();

  @override
  Stream<List<MeetingForemanPoint>> topics(String org, String id) =>
      MeetingForemanPointRepository(
        firestoreService: _firestore,
        organizationId: org,
        meetingId: id,
      ).watchAll();

  @override
  Stream<List<MeetingEvidence>> evidence(String org, String id) =>
      MeetingEvidenceRepository(
        firestoreService: _firestore,
        organizationId: org,
        meetingId: id,
      ).watchAll();
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Runs [action]; shows "saved offline" or the server's refusal.
Future<bool> _attempt(
  BuildContext context,
  String done,
  Future<void> Function() action,
) async {
  try {
    await action();
    if (context.mounted) _snack(context, done);
    return true;
  } on SavedOfflineException {
    if (context.mounted) {
      _snack(context, context.l10n.fdSavedOffline);
    }
    return true;
  } on AppException catch (e) {
    if (context.mounted) _snack(context, localizedError(context.l10n, e));
    return false;
  }
}

/// Shown above the Foreman's meeting tools when the weekly schedule has
/// work for them today. Hidden otherwise (and whenever it cannot load), so
/// the existing meeting screen is unchanged.
class ScheduledFieldDayBanner extends StatefulWidget {
  const ScheduledFieldDayBanner({
    super.key,
    required this.organizationId,
    this.services,
  });

  final String organizationId;
  final FieldDayServices? services;

  @override
  State<ScheduledFieldDayBanner> createState() =>
      _ScheduledFieldDayBannerState();
}

class _ScheduledFieldDayBannerState extends State<ScheduledFieldDayBanner> {
  // Only the field-day client is needed until the Foreman opens it.
  late final FieldDayService _fieldDay =
      widget.services?.fieldDay ?? FieldDayService();
  FieldDay? _day;

  @override
  void initState() {
    super.initState();
    _fieldDay
        .myFieldDay(widget.organizationId)
        .then((day) {
          if (mounted) setState(() => _day = day);
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    if (day == null || day.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        0,
      ),
      child: AccentCard(
        color: AppColors.meetings,
        icon: Icons.event_available,
        title:
            "Today's scheduled work: ${day.entryCount} "
            "activit${day.entryCount == 1 ? 'y' : 'ies'}",
        body:
            'From the issued weekly schedule. Run today\'s meeting for '
            'these activities and their crews.',
        actions: [
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ScheduledFieldDayScreen(
                  organizationId: widget.organizationId,
                  services:
                      widget.services ?? FieldDayServices(fieldDay: _fieldDay),
                ),
              ),
            ),
            icon: const Icon(Icons.groups),
            label: const Text('Open'),
          ),
        ],
      ),
    );
  }
}

/// The Foreman's scheduled activities today, their crews and statuses, and
/// the start of today's schedule-linked meeting. A Safety Officer records
/// their own meeting the same way (and gets [onReviewMeetings] to reach
/// the submitted meetings awaiting their review).
class ScheduledFieldDayScreen extends StatefulWidget {
  const ScheduledFieldDayScreen({
    super.key,
    required this.organizationId,
    this.services,
    this.onReviewMeetings,
  });

  final String organizationId;
  final FieldDayServices? services;

  /// Safety Officer only: opens the review list of submitted meetings.
  final Future<void> Function()? onReviewMeetings;

  @override
  State<ScheduledFieldDayScreen> createState() =>
      _ScheduledFieldDayScreenState();
}

class _ScheduledFieldDayScreenState extends State<ScheduledFieldDayScreen> {
  late final FieldDayServices _services = widget.services ?? FieldDayServices();
  late Future<FieldDay> _day = _services.fieldDay.myFieldDay(
    widget.organizationId,
  );
  bool _busy = false;

  Future<void> _open(FieldSite site) async {
    setState(() => _busy = true);
    try {
      final started = await _services.fieldDay.startScheduledMeeting(
        organizationId: widget.organizationId,
        siteId: site.siteId,
        entries: site.entries,
      );
      if (!mounted) return;
      if (started.savedOffline) {
        _snack(context, context.l10n.fdStartedOffline);
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ScheduledMeetingWorkspace(
            organizationId: widget.organizationId,
            meetingId: started.id,
            site: site,
            services: _services,
            startedOffline: started.savedOffline,
          ),
        ),
      );
    } on AppException catch (e) {
      if (mounted) _snack(context, localizedError(context.l10n, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _day = _services.fieldDay.myFieldDay(widget.organizationId);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.fdTodaysWork),
        actions: [
          if (widget.onReviewMeetings != null)
            IconButton(
              icon: const Icon(Icons.rate_review_outlined),
              tooltip: context.l10n.fdReviewMeetings,
              onPressed: widget.onReviewMeetings,
            ),
        ],
      ),
      body: FutureBuilder<FieldDay>(
        future: _day,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(
                snapshot.error is AppException
                    ? localizedError(
                        context.l10n,
                        snapshot.error as AppException,
                      )
                    : context.l10n.fdLoadFailed,
              ),
            );
          }
          final day = snapshot.data;
          if (day == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              FeatureHeader(
                title: context.l10n.fdTodaysWork,
                subtitle: day.date,
                icon: Icons.event_available,
                color: AppColors.meetings,
              ),
              if (day.isEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Text(context.l10n.fdNothingToday),
              ],
              for (final site in day.sites) ...[
                const SizedBox(height: AppSpacing.md),
                AccentCard(
                  color: AppColors.projects,
                  icon: Icons.location_on,
                  title: site.siteName,
                  details: [
                    AccentDetail(
                      icon: Icons.report_problem_outlined,
                      text: context.l10n.fdOpenHazards(site.openHazards),
                    ),
                  ],
                  actions: [
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _open(site),
                      icon: const Icon(Icons.record_voice_over),
                      label: Text(
                        site.meeting == null
                            ? context.l10n.fdStartMeeting
                            : site.meeting!.inProgress
                            ? context.l10n.fdContinueMeeting
                            : context.l10n.fdViewMeeting,
                      ),
                    ),
                  ],
                ),
                for (final e in site.entries) ...[
                  const SizedBox(height: AppSpacing.sm),
                  FieldEntryCard(entry: e),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// One scheduled activity with its plan content and crew (record-only).
class FieldEntryCard extends StatelessWidget {
  const FieldEntryCard({super.key, required this.entry});

  final FieldEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final l10n = context.l10n;
    String preStart(String? id) {
      if (id == null) return l10n.fdPreStartNotDone;
      final outcome = PreStartOutcome.tryFromId(id);
      return l10n.fdPreStart(
        outcome == null ? id : localizedOutcomeLabel(l10n, outcome),
      );
    }

    return AccentCard(
      color: e.stopWorkActive
          ? AppColors.stop
          : e.isMakeSafe
          ? AppColors.hazards
          : AppColors.meetings,
      icon: Icons.construction,
      title: e.activityName,
      badges: [
        if (e.stopWorkActive)
          AccentBadge(label: l10n.fdStopWorkActive, color: AppColors.stop),
        if (e.isMakeSafe)
          AccentBadge(label: l10n.fdMakeSafeOnly, color: AppColors.hazards),
      ],
      details: [
        for (final a in e.ahas)
          AccentDetail(icon: Icons.assignment, text: l10n.fdAha(a.title)),
        if (e.ppe.isNotEmpty)
          AccentDetail(icon: Icons.masks, text: l10n.fdPpe(e.ppe.join(', '))),
        for (final c in e.crew)
          AccentDetail(
            icon: Icons.person,
            text:
                '${c.name} · ${localizedBriefingLabel(l10n, c.briefing)} · '
                '${preStart(c.preStartOutcome)}',
          ),
      ],
    );
  }
}

/// Today's schedule-linked meeting: attendance of the scheduled crew, plan
/// AHAs covered, topics, supplementary briefings, concerns, completion.
class ScheduledMeetingWorkspace extends StatefulWidget {
  const ScheduledMeetingWorkspace({
    super.key,
    required this.organizationId,
    required this.meetingId,
    required this.site,
    this.services,
    this.startedOffline = false,
    this.record = recordMeeting,
  });

  final String organizationId;
  final String meetingId;

  /// Injected in tests, which have no microphone.
  final Future<MeetingFile?> Function(BuildContext context) record;

  /// The start is still waiting on this phone (no signal): the workspace
  /// shows the meeting from today's schedule until it syncs.
  final bool startedOffline;

  /// Today's field day at the meeting's site (crew names and statuses).
  final FieldSite site;
  final FieldDayServices? services;

  @override
  State<ScheduledMeetingWorkspace> createState() =>
      _ScheduledMeetingWorkspaceState();
}

class _ScheduledMeetingWorkspaceState extends State<ScheduledMeetingWorkspace> {
  late final FieldDayServices _s = widget.services ?? FieldDayServices();
  late final ScheduledMeetingData _data = _s.data ?? _FirestoreMeetingData();
  late final Stream<DailySafetyMeeting?> _meeting = _data.meeting(
    widget.organizationId,
    widget.meetingId,
  );
  late final Stream<List<MeetingAttendance>> _attendance = _data.attendance(
    widget.organizationId,
    widget.meetingId,
  );
  late final Stream<List<MeetingForemanPoint>> _topics = _data.topics(
    widget.organizationId,
    widget.meetingId,
  );

  /// A file that did not reach the server: kept, because a recording cannot
  /// be made again.
  MeetingFile? _unsent;
  bool _sending = false;
  bool _hasAudio = false;

  late final Stream<List<MeetingEvidence>> _evidence = _data.evidence(
    widget.organizationId,
    widget.meetingId,
  );

  String get _org => widget.organizationId;
  String get _id => widget.meetingId;

  Map<String, String> get _names => {
    for (final e in widget.site.entries)
      for (final c in e.crew) c.uid: c.name,
  };

  /// The meeting as this phone knows it while its start waits to sync.
  DailySafetyMeeting get _localMeeting => DailySafetyMeeting(
    id: _id,
    organizationId: _org,
    projectId: '',
    siteId: widget.site.siteId,
    date: FieldDayService.localDay(),
    foremanId: '',
    status: DailySafetyMeetingStatus.inProgress,
    source: 'schedule',
    scheduleLinks: [
      for (final e in widget.site.entries)
        ScheduleLink(
          scheduleId: e.scheduleId,
          entryId: e.entryId,
          activityName: e.activityName,
          crewUids: [for (final c in e.crew) c.uid],
          ahas: e.ahas,
          ppe: e.ppe,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.fdTodaysMeeting)),
      body: StreamBuilder<DailySafetyMeeting?>(
        stream: _meeting,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AsyncErrorView(error: snapshot.error);
          }
          final waiting = snapshot.data == null && widget.startedOffline;
          final m = snapshot.data ?? (waiting ? _localMeeting : null);
          if (m == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final open = !m.isCompleted;
          // After submission the recorder (or the Safety Officer) may
          // still correct the summary, topics and attachments — until
          // the meeting is accepted, which freezes it.
          final editable =
              open ||
              m.reviewState == 'submitted' ||
              m.reviewState == 'returned';
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              FeatureHeader(
                title: l10n.fdTodaysMeetingAt(widget.site.siteName),
                subtitle: waiting
                    ? l10n.fdWaitingSignal
                    : m.isReturned
                    ? l10n.fdReturned
                    : open
                    ? '${l10n.fdInProgress}${m.startedLocalTime == null ? '' : ' · ${l10n.fdStartedAt(m.startedLocalTime!)}'}'
                    : '${l10n.fdCompletedState}${m.submissionCount > 1 ? ' · ${l10n.fdSubmission(m.submissionCount)}' : ''}'
                          '${m.reviewState == 'accepted' ? ' · ${l10n.fdAccepted}' : ''}',
                icon: Icons.record_voice_over,
                color: AppColors.meetings,
              ),
              const SizedBox(height: AppSpacing.sm),
              AccentCard(
                color: AppColors.info,
                icon: Icons.groups_outlined,
                title: l10n.fdLedTitle,
                body:
                    '${l10n.fdLedBody}'
                    '${localizedRecorderDesignation(l10n, m.recorderDesignation).isEmpty ? '' : '\n${localizedRecorderDesignation(l10n, m.recorderDesignation)}'}',
              ),
              if (waiting) ...[
                const SizedBox(height: AppSpacing.md),
                AccentCard(
                  color: AppColors.warning,
                  icon: Icons.cloud_off,
                  title: l10n.fdNotYetSent,
                  body: l10n.fdNotYetSentBody,
                ),
              ],
              if (m.isReturned) ...[
                const SizedBox(height: AppSpacing.md),
                AccentCard(
                  key: const ValueKey('correction'),
                  color: AppColors.stop,
                  icon: Icons.undo,
                  title: l10n.fdReturned,
                  body: m.correction!.reason,
                  details: [
                    AccentDetail(
                      icon: Icons.history,
                      text: l10n.fdResubmitNote(m.correction!.submissionNumber),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _summaryCard(m, editable),
              const SizedBox(height: AppSpacing.md),
              _ahaCard(m, open),
              const SizedBox(height: AppSpacing.md),
              StreamBuilder<List<MeetingAttendance>>(
                stream: _attendance,
                builder: (context, a) => _crewCard(m, a.data ?? const [], open),
              ),
              const SizedBox(height: AppSpacing.md),
              StreamBuilder<List<MeetingForemanPoint>>(
                stream: _topics,
                builder: (context, t) =>
                    _topicsCard(m, t.data ?? const [], editable),
              ),
              const SizedBox(height: AppSpacing.md),
              _evidenceCard(m, editable),
              const SizedBox(height: AppSpacing.md),
              _briefingsCard(m),
              const SizedBox(height: AppSpacing.md),
              AccentCard(
                color: AppColors.hazards,
                icon: Icons.report,
                title: l10n.fdConcerns,
                body: l10n.fdConcernsRecorded(m.concernCount ?? 0),
                actions: [
                  TextButton(
                    onPressed: () => _addConcern(m),
                    child: Text(l10n.fdAddConcern),
                  ),
                ],
              ),
              if (open) ...[
                const SizedBox(height: AppSpacing.lg),
                FilledButton.icon(
                  onPressed: () => _complete(m),
                  icon: const Icon(Icons.check_circle),
                  label: Text(context.l10n.fdCompleteMeeting),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _summaryCard(DailySafetyMeeting m, bool open) => AccentCard(
    color: AppColors.meetings,
    icon: Icons.notes,
    title: context.l10n.fdSummary,
    body: m.summary ?? context.l10n.fdSummaryEmpty,
    actions: [
      if (open)
        TextButton(
          onPressed: () => _editSummary(m),
          child: Text(
            m.summary == null
                ? context.l10n.fdAddSummary
                : context.l10n.fdEditSummary,
          ),
        ),
    ],
  );

  Future<void> _editSummary(DailySafetyMeeting m) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _SummaryDialog(initial: m.summary ?? ''),
    );
    if (text == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdSummarySaved,
      () => _s.meeting.setMeetingSummary(
        organizationId: _org,
        meetingId: _id,
        summary: text,
      ),
    );
  }

  Widget _ahaCard(DailySafetyMeeting m, bool open) {
    final covered = m.baselineAhaIds.toSet();
    return AccentCard(
      color: AppColors.riskAssessments,
      icon: Icons.assignment_turned_in,
      title: context.l10n.fdAhaTitle,
      body: context.l10n.fdAhaBody,
      details: [
        for (final l in m.scheduleLinks)
          AccentDetail(icon: Icons.construction, text: l.activityName),
      ],
      actions: [
        for (final l in m.scheduleLinks)
          for (final a in l.ahas)
            _ToggleChip(
              label: a.title,
              selected: covered.contains(a.id),
              onTap: !open
                  ? null
                  : () {
                      final next = {...covered};
                      next.contains(a.id) ? next.remove(a.id) : next.add(a.id);
                      _attempt(
                        context,
                        context.l10n.fdAhaSaved,
                        () => _s.fieldDay.setAhaCoverage(
                          organizationId: _org,
                          meetingId: _id,
                          ahaItemIds: next.toList(),
                        ),
                      );
                    },
            ),
      ],
    );
  }

  Widget _crewCard(
    DailySafetyMeeting m,
    List<MeetingAttendance> records,
    bool open,
  ) {
    final byWorker = {for (final r in records) r.workerId: r};
    final crew = <String>{for (final l in m.scheduleLinks) ...l.crewUids};
    return AccentCard(
      color: AppColors.people,
      icon: Icons.groups,
      title: context.l10n.fdCrew,
      body: context.l10n.fdCrewAttended(
        records.where((r) => r.attended).length,
        crew.length,
      ),
      details: [
        for (final uid in crew)
          AccentDetail(
            icon: byWorker[uid] == null
                ? Icons.radio_button_unchecked
                : byWorker[uid]!.attended
                ? Icons.check_circle
                : Icons.cancel,
            text:
                '${_names[uid] ?? uid}: '
                '${byWorker[uid] == null ? context.l10n.fdNotRecorded : localizedAttendanceStatus(context.l10n, byWorker[uid]!.status)}'
                '${byWorker[uid]?.note == null ? '' : ' — ${byWorker[uid]!.note}'}',
          ),
      ],
      actions: [
        if (open)
          for (final uid in crew)
            TextButton(
              onPressed: () =>
                  _recordAttendance(uid, byWorker[uid]?.status.id ?? 'none'),
              child: Text(context.l10n.fdRecordPerson(_names[uid] ?? uid)),
            ),
        if (open &&
            records.any((r) => r.status == MeetingAttendanceStatus.late))
          OutlinedButton.icon(
            onPressed: () => _briefLate(m, {
              for (final r in records)
                if (r.status == MeetingAttendanceStatus.late) r.workerId,
            }),
            icon: const Icon(Icons.schedule),
            label: Text(context.l10n.fdBriefLate),
          ),
      ],
    );
  }

  Widget _topicsCard(
    DailySafetyMeeting m,
    List<MeetingForemanPoint> points,
    bool editable,
  ) {
    final names = {for (final l in m.scheduleLinks) l.entryId: l.activityName};
    return AccentCard(
      color: AppColors.learning,
      icon: Icons.topic,
      title: context.l10n.fdTopics,
      details: [
        for (final p in points) ...[
          AccentDetail(
            icon: Icons.chat_bubble_outline,
            text:
                '${p.title}${p.activityId == null ? '' : ' (${names[p.activityId] ?? p.activityId})'}'
                '${p.note == null ? '' : ' — ${p.note}'}',
          ),
          for (final sub in p.subPoints)
            AccentDetail(icon: Icons.subdirectory_arrow_right, text: sub),
        ],
      ],
      actions: [
        if (editable)
          for (final p in points) ...[
            TextButton(
              onPressed: () => _addTopic(m, existing: p),
              child: Text('${context.l10n.fdEditTopic}: ${p.title}'),
            ),
            TextButton(
              onPressed: () => _removeTopic(p),
              child: Text('${context.l10n.smRemove}: ${p.title}'),
            ),
          ],
        if (editable)
          TextButton(
            onPressed: () => _addTopic(m),
            child: Text(context.l10n.fdAddTopic),
          ),
      ],
    );
  }

  Widget _evidenceCard(DailySafetyMeeting m, bool editable) {
    final l10n = context.l10n;
    return StreamBuilder<List<MeetingEvidence>>(
      stream: _evidence,
      builder: (context, snapshot) {
        final files = snapshot.data ?? const <MeetingEvidence>[];
        _hasAudio = files.any((e) => e.isAudio);
        final unsent = _unsent;
        Widget add(
          String key,
          IconData icon,
          String label,
          Future<MeetingFile?> Function() choose,
        ) => OutlinedButton.icon(
          key: ValueKey(key),
          onPressed: _sending || unsent != null
              ? null
              : () async => _addEvidence(m, await choose()),
          icon: Icon(icon),
          label: Text(label),
        );
        return AccentCard(
          color: AppColors.reports,
          icon: Icons.attach_file,
          title: l10n.smAttachmentsTitle,
          body: l10n.mrEvidenceBody,
          details: [
            if (_sending)
              AccentDetail(
                icon: Icons.cloud_upload_outlined,
                text: l10n.ovFilesUploading,
              ),
            for (final e in files)
              AccentDetail(
                icon: meetingFileIcon(e),
                text: e.storagePath.split('/').last,
              ),
          ],
          actions: [
            for (final e in files)
              TextButton(
                onPressed: () => openMeetingFile(context, e),
                child: Text(e.storagePath.split('/').last),
              ),
            if (unsent != null && !_sending)
              FilledButton.icon(
                key: const ValueKey('evidence-send-again'),
                onPressed: () => _addEvidence(m, unsent),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.mrSendAgain(unsent.name)),
              ),
            add(
              'evidence-photo',
              Icons.photo_camera,
              l10n.mrTakePhoto,
              () => takeMeetingPhoto(context),
            ),
            add(
              'evidence-record',
              Icons.mic,
              l10n.mrTitle,
              () => widget.record(context),
            ),
            add(
              'evidence-audio',
              Icons.audio_file_outlined,
              l10n.mrAudioFile,
              () => pickMeetingFile(context, audio: true),
            ),
            add(
              'evidence-file',
              Icons.attach_file,
              l10n.smAddAttachment,
              () => pickMeetingFile(context, audio: false),
            ),
            if (editable)
              for (final e in files)
                TextButton(
                  onPressed: () => _removeEvidence(e),
                  child: Text(
                    '${l10n.smRemove} ${e.storagePath.split('/').last}',
                  ),
                ),
          ],
        );
      },
    );
  }

  Future<void> _addEvidence(DailySafetyMeeting m, MeetingFile? file) async {
    if (file == null || !mounted) return;
    setState(() {
      _unsent = file;
      _sending = true;
    });
    final sent = await _attempt(
      context,
      context.l10n.fdAttachmentAdded,
      () async {
        await _s.meeting.uploadMeetingEvidence(
          organizationId: _org,
          meetingId: _id,
          evidenceType: MeetingEvidenceType.document,
          fileName: file.name,
          bytes: file.bytes,
          fileType: file.contentType,
        );
      },
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (sent) _unsent = null;
    });
    // Not everyone speaks the crew's language: ask for the summary at once.
    if (sent &&
        file.contentType.startsWith('audio/') &&
        (m.summary ?? '').trim().isEmpty) {
      await _editSummary(m);
    }
  }

  Future<void> _removeEvidence(MeetingEvidence e) async {
    await _attempt(
      context,
      context.l10n.fdTopicRemoved,
      () => _s.meeting.removeMeetingEvidence(
        organizationId: _org,
        meetingId: _id,
        evidenceId: e.id,
      ),
    );
  }

  Widget _briefingsCard(DailySafetyMeeting m) {
    return AccentCard(
      color: AppColors.teamMeetings,
      icon: Icons.campaign,
      title: context.l10n.fdSupp,
      body: context.l10n.fdSuppBody,
      details: [
        for (final b in m.supplementaryBriefings)
          AccentDetail(
            icon: Icons.campaign_outlined,
            text:
                '${b.lateArrival ? '${context.l10n.fdLateArrivals} · ' : ''}'
                '${b.activityName}: ${b.topic} — '
                '${b.workerUids.map((u) => _names[u] ?? u).join(', ')}',
          ),
      ],
      actions: [
        TextButton(
          onPressed: () => _addBriefing(m),
          child: Text(context.l10n.fdRecordBriefing),
        ),
      ],
    );
  }

  Future<void> _recordAttendance(String uid, String basis) async {
    final result = await showDialog<(MeetingAttendanceStatus, String?)>(
      context: context,
      builder: (_) => _AttendanceDialog(name: _names[uid] ?? uid),
    );
    if (result == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdAttendanceRecorded,
      () => _s.attendance.recordMeetingAttendance(
        organizationId: _org,
        meetingId: _id,
        workerId: uid,
        status: result.$1.id,
        note: result.$2,
        basisStatus: basis,
      ),
    );
  }

  Future<void> _addTopic(
    DailySafetyMeeting m, {
    MeetingForemanPoint? existing,
  }) async {
    final r = await showDialog<_TextChoice>(
      context: context,
      builder: (_) => _TextChoiceDialog(
        title: existing == null
            ? context.l10n.fdAddATopic
            : context.l10n.fdEditTopic,
        textLabel: context.l10n.fdTopic,
        noteLabel: context.l10n.fdTopicNote,
        links: m.scheduleLinks,
        withSubPoints: true,
        initialText: existing?.title,
        initialNote: existing?.note,
        initialEntryId: existing?.activityId,
        initialSubPoints: existing?.subPoints ?? const [],
      ),
    );
    if (r == null || !mounted) return;
    await _attempt(
      context,
      existing == null
          ? context.l10n.fdTopicAdded
          : context.l10n.fdTopicUpdated,
      () => _s.meeting.saveMeetingForemanPoint(
        organizationId: _org,
        meetingId: _id,
        pointId: existing?.id ?? DailySafetyMeetingService.newForemanPointId(),
        title: r.text,
        note: r.note,
        subPoints: r.subPoints,
        activityId: r.entryId,
      ),
    );
  }

  Future<void> _removeTopic(MeetingForemanPoint point) async {
    await _attempt(
      context,
      context.l10n.fdTopicRemoved,
      () => _s.meeting.removeMeetingForemanPoint(
        organizationId: _org,
        meetingId: _id,
        pointId: point.id,
      ),
    );
  }

  Future<void> _addConcern(DailySafetyMeeting m) async {
    final r = await showDialog<_TextChoice>(
      context: context,
      builder: (_) => _TextChoiceDialog(
        title: context.l10n.fdAddAConcern,
        textLabel: context.l10n.fdConcern,
        links: m.scheduleLinks,
        withCategory: true,
      ),
    );
    if (r == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdConcernAdded,
      () => _s.concerns.addMeetingConcernOffline(
        organizationId: _org,
        meetingId: _id,
        description: r.text,
        category: r.category ?? MeetingConcernCategory.safety.name,
        entryId: r.entryId,
      ),
    );
  }

  Future<void> _addBriefing(DailySafetyMeeting m) async {
    final r = await showDialog<_TextChoice>(
      context: context,
      builder: (_) => _TextChoiceDialog(
        title: context.l10n.fdRecordSupp,
        textLabel: context.l10n.fdWhatBriefed,
        noteLabel: context.l10n.mtgNotesOptional,
        links: m.scheduleLinks,
        requireLink: true,
        crewNames: _names,
      ),
    );
    if (r == null || r.entryId == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdBriefingRecorded,
      () => _s.fieldDay.recordSupplementaryBriefing(
        organizationId: _org,
        meetingId: _id,
        entryId: r.entryId!,
        topic: r.text,
        note: r.note,
        workerUids: r.workers,
      ),
    );
  }

  /// A supplementary briefing for people marked LATE, linked to their
  /// late attendance (still a meeting record, never learning evidence).
  Future<void> _briefLate(DailySafetyMeeting m, Set<String> late) async {
    final links = [
      for (final l in m.scheduleLinks)
        if (l.crewUids.any(late.contains))
          ScheduleLink(
            scheduleId: l.scheduleId,
            entryId: l.entryId,
            activityName: l.activityName,
            crewUids: [
              for (final u in l.crewUids)
                if (late.contains(u)) u,
            ],
            ahas: l.ahas,
            ppe: l.ppe,
          ),
    ];
    final r = await showDialog<_TextChoice>(
      context: context,
      builder: (_) => _TextChoiceDialog(
        title: context.l10n.fdBriefLate,
        textLabel: context.l10n.fdWhatMissed,
        noteLabel: context.l10n.mtgNotesOptional,
        links: links,
        requireLink: true,
        crewNames: _names,
      ),
    );
    if (r == null || r.entryId == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdLateRecorded,
      () => _s.fieldDay.recordSupplementaryBriefing(
        organizationId: _org,
        meetingId: _id,
        entryId: r.entryId!,
        topic: r.text,
        note: r.note,
        workerUids: r.workers,
        lateArrival: true,
      ),
    );
  }

  Future<void> _complete(DailySafetyMeeting m) async {
    if (_hasAudio && (m.summary ?? '').trim().isEmpty) {
      _snack(context, context.l10n.mrSummaryNeeded);
      return _editSummary(m);
    }
    final r = await showDialog<(PreStartOutcome, String?)>(
      context: context,
      builder: (_) => const _CompleteDialog(),
    );
    if (r == null || !mounted) return;
    await _attempt(
      context,
      context.l10n.fdMeetingCompleted,
      () => _s.meeting.completeDailySafetyMeeting(
        _org,
        _id,
        crewOutcome: r.$1,
        crewOutcomeNote: r.$2,
      ),
    );
  }
}

/// The meeting summary (at most 2000 characters).
class _SummaryDialog extends StatefulWidget {
  const _SummaryDialog({required this.initial});
  final String initial;

  @override
  State<_SummaryDialog> createState() => _SummaryDialogState();
}

class _SummaryDialogState extends State<_SummaryDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.fdSummaryTitle),
    content: SizedBox(
      width: 480,
      child: TextField(
        controller: _text,
        maxLines: 6,
        maxLength: 2000,
        decoration: InputDecoration(labelText: context.l10n.fdSummaryLabel),
        onChanged: (_) => setState(() {}),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed: _text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _text.text.trim()),
        child: Text(context.l10n.actionSave),
      ),
    ],
  );
}

/// A coloured on/off chip (not a checkbox).
class _ToggleChip extends StatelessWidget {
  const _ToggleChip({required this.label, required this.selected, this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(label),
    selected: selected,
    showCheckmark: true,
    selectedColor: AppColors.success.withValues(alpha: 0.2),
    onSelected: onTap == null ? null : (_) => onTap!(),
  );
}

class _AttendanceDialog extends StatefulWidget {
  const _AttendanceDialog({required this.name});

  final String name;

  @override
  State<_AttendanceDialog> createState() => _AttendanceDialogState();
}

class _AttendanceDialogState extends State<_AttendanceDialog> {
  MeetingAttendanceStatus? _status;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChoiceList<MeetingAttendanceStatus>(
              items: [
                for (final s in MeetingAttendanceStatus.values)
                  ChoiceItem(
                    value: s,
                    title: localizedAttendanceStatus(context.l10n, s),
                    color: switch (s) {
                      MeetingAttendanceStatus.present => AppColors.go,
                      MeetingAttendanceStatus.late => AppColors.warning,
                      MeetingAttendanceStatus.absent => AppColors.stop,
                    },
                  ),
              ],
              selected: _status,
              allowDeselect: false,
              onChanged: (v) => setState(() => _status = v),
            ),
            if (_status != null &&
                _status != MeetingAttendanceStatus.present) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _note,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: _status == MeetingAttendanceStatus.late
                      ? context.l10n.fdHowLate
                      : context.l10n.fdWhyAbsent,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed: _status == null
            ? null
            : () => Navigator.pop(context, (
                _status!,
                _note.text.trim().isEmpty ? null : _note.text.trim(),
              )),
        child: Text(context.l10n.actionSave),
      ),
    ],
  );
}

class _TextChoice {
  const _TextChoice({
    required this.text,
    this.note,
    this.entryId,
    this.category,
    this.workers = const [],
    this.subPoints = const [],
  });

  final String text;
  final String? note;
  final String? entryId;
  final String? category;
  final List<String> workers;

  /// Typed subsections under [text] (topics only).
  final List<String> subPoints;
}

class _TextChoiceDialog extends StatefulWidget {
  const _TextChoiceDialog({
    required this.title,
    required this.textLabel,
    required this.links,
    this.noteLabel,
    this.withCategory = false,
    this.requireLink = false,
    this.crewNames,
    this.withSubPoints = false,
    this.initialText,
    this.initialNote,
    this.initialEntryId,
    this.initialSubPoints = const [],
  });

  final String title;
  final String textLabel;
  final String? noteLabel;
  final List<ScheduleLink> links;
  final bool withCategory;
  final bool requireLink;

  /// When set, the crew of the chosen activity can be picked (briefings).
  final Map<String, String>? crewNames;

  /// Shows the typed-subsections editor under the note (topics).
  final bool withSubPoints;

  /// Prefill when editing an existing topic.
  final String? initialText;
  final String? initialNote;
  final String? initialEntryId;
  final List<String> initialSubPoints;

  @override
  State<_TextChoiceDialog> createState() => _TextChoiceDialogState();
}

class _TextChoiceDialogState extends State<_TextChoiceDialog> {
  late final _text = TextEditingController(text: widget.initialText);
  late final _note = TextEditingController(text: widget.initialNote);
  late String? _entry = widget.initialEntryId;
  String? _category;
  final _workers = <String>{};
  final _subPointCtrl = TextEditingController();
  late final List<String> _subPoints = [...widget.initialSubPoints];

  @override
  void dispose() {
    _text.dispose();
    _note.dispose();
    _subPointCtrl.dispose();
    super.dispose();
  }

  void _addSubPoint() {
    final text = _subPointCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _subPoints.add(text);
      _subPointCtrl.clear();
    });
  }

  ScheduleLink? get _link {
    for (final l in widget.links) {
      if (l.entryId == _entry) return l;
    }
    return null;
  }

  bool get _ready =>
      _text.text.trim().isNotEmpty &&
      (!widget.requireLink || _entry != null) &&
      (widget.crewNames == null || _workers.isNotEmpty);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _text,
              decoration: InputDecoration(labelText: widget.textLabel),
              onChanged: (_) => setState(() {}),
            ),
            if (widget.noteLabel != null)
              TextField(
                controller: _note,
                decoration: InputDecoration(labelText: widget.noteLabel),
                maxLines: 2,
              ),
            if (widget.withSubPoints) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.l10n.fdSubsections,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final sub in _subPoints)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.subdirectory_arrow_right, size: 18),
                  title: Text(sub),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _subPoints.remove(sub)),
                  ),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _subPointCtrl,
                    decoration: InputDecoration(
                      labelText: context.l10n.fdSubsectionHint,
                    ),
                    onSubmitted: (_) => _addSubPoint(),
                  ),
                  TextButton(
                    onPressed: _addSubPoint,
                    child: Text(context.l10n.fdAddSubsection),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            ChoiceList<String>(
              label: widget.requireLink
                  ? context.l10n.fdWhichActivity
                  : context.l10n.fdActivityOptional,
              items: [
                for (final l in widget.links)
                  ChoiceItem(value: l.entryId, title: l.activityName),
              ],
              selected: _entry,
              onChanged: (v) => setState(() {
                _entry = v;
                _workers.clear();
              }),
            ),
            if (widget.withCategory) ...[
              const SizedBox(height: AppSpacing.sm),
              ChoiceList<String>(
                label: context.l10n.ptCategory,
                items: [
                  for (final c in MeetingConcernCategory.values)
                    ChoiceItem(
                      value: c.name,
                      title: localizedConcernCategory(context.l10n, c),
                    ),
                ],
                selected: _category,
                onChanged: (v) => setState(() => _category = v),
              ),
            ],
            if (widget.crewNames != null && _link != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(context.l10n.fdWhoBriefed),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final uid in _link!.crewUids)
                    _ToggleChip(
                      label: widget.crewNames![uid] ?? uid,
                      selected: _workers.contains(uid),
                      onTap: () => setState(
                        () => _workers.contains(uid)
                            ? _workers.remove(uid)
                            : _workers.add(uid),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed: !_ready
            ? null
            : () => Navigator.pop(
                context,
                _TextChoice(
                  text: _text.text.trim(),
                  note: _note.text.trim().isEmpty ? null : _note.text.trim(),
                  entryId: _entry,
                  category: _category,
                  workers: _workers.toList(),
                  subPoints: widget.withSubPoints
                      ? List.unmodifiable(_subPoints)
                      : const [],
                ),
              ),
        child: Text(context.l10n.actionSave),
      ),
    ],
  );
}

class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog();

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  PreStartOutcome? _outcome;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.fdCompleteMeeting),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChoiceList<PreStartOutcome>(
              label: context.l10n.fdCrewOutcome,
              items: [
                for (final o in PreStartOutcome.values)
                  ChoiceItem(
                    value: o,
                    title: localizedOutcomeLabel(context.l10n, o),
                    subtitle: localizedOutcomeDescription(context.l10n, o),
                    color: switch (o) {
                      PreStartOutcome.go => AppColors.go,
                      PreStartOutcome.goCorrected => AppColors.goCorrected,
                      PreStartOutcome.stop => AppColors.stop,
                    },
                  ),
              ],
              selected: _outcome,
              allowDeselect: false,
              onChanged: (v) => setState(() => _outcome = v),
            ),
            if (_outcome != null && _outcome != PreStartOutcome.go)
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: context.l10n.fdWhatHappened,
                ),
                onChanged: (_) => setState(() {}),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed:
            _outcome == null ||
                (_outcome != PreStartOutcome.go && _note.text.trim().isEmpty)
            ? null
            : () => Navigator.pop(context, (
                _outcome!,
                _note.text.trim().isEmpty ? null : _note.text.trim(),
              )),
        child: Text(context.l10n.fdComplete),
      ),
    ],
  );
}
