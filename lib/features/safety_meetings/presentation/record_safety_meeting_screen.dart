import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../authentication/data/account_approval_service.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../authentication/domain/organization_user.dart';
import '../../authentication/domain/worker_type.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../../work_schedule/data/schedule_service.dart';
import '../data/safety_meeting_service.dart';
import '../domain/safety_meeting.dart';
import 'safety_meeting_style.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../core/widgets/async_error_view.dart';

/// Loads the organization's people for the attendee list. Injected in
/// tests.
typedef PeopleLoader =
    Future<List<OrganizationUser>> Function(String organizationId);

/// Loads the distinct activity names scheduled at one site in the week
/// starting [weekStart] — offered as one-tap subjects for a weekly
/// meeting. Injected in tests.
typedef WeekActivitiesLoader =
    Future<List<String>> Function(
      String organizationId,
      String siteId,
      String weekStart,
    );

/// Records a weekly employee or monthly supervisory safety meeting after it
/// has been held, by the Safety Officer: when, which site, the subjects
/// covered (the recorder's own subjects with their sub-points — there is
/// no predefined checklist; a weekly meeting may start from the week's
/// scheduled activities, a monthly one from the usual minute topics),
/// who attended, concerns and notes (the minutes, for a monthly
/// meeting), plus any attachments (a signed paper attendance form, a
/// photo) and attendee signatures captured in the app — the digital
/// alternative to the paper form. The person recording it is the
/// facilitator. Pops `true` once recorded.
class RecordSafetyMeetingScreen extends StatefulWidget {
  const RecordSafetyMeetingScreen({
    super.key,
    required this.organizationId,
    required this.kind,
    this.service,
    this.siteRepository,
    this.loadPeople,
    this.loadWeekActivities,
    this.now,
  });

  final String organizationId;
  final SafetyMeetingKind kind;

  /// Injected in tests.
  final SafetyMeetingService? service;
  final SiteRepository? siteRepository;
  final PeopleLoader? loadPeople;
  final WeekActivitiesLoader? loadWeekActivities;
  final DateTime Function()? now;

  @override
  State<RecordSafetyMeetingScreen> createState() =>
      _RecordSafetyMeetingScreenState();
}

class _RecordSafetyMeetingScreenState extends State<RecordSafetyMeetingScreen> {
  late final SafetyMeetingService _service =
      widget.service ?? SafetyMeetingService();
  late final DateTime _today = _dayOf((widget.now ?? DateTime.now)());
  late DateTime _date = _today;
  late final Future<List<OrganizationUser>> _people =
      (widget.loadPeople ??
              (id) => AccountApprovalService().listUsers(organizationId: id))(
            widget.organizationId,
          )
          .catchError((Object _) => const <OrganizationUser>[]);

  /// For a monthly supervisory meeting: true = every site.
  bool _allSites = true;
  String? _siteId;
  final List<_SubjectDraft> _subjects = [];
  final _subjectTitle = TextEditingController();
  final Map<String, String> _namesByUid = {};
  final List<_PendingFile> _pendingAttachments = [];
  final Map<String, _PendingSignature> _signatures = {};
  final Set<String> _attendees = {};
  bool _showEveryone = false;
  final List<String> _otherAttendees = [];
  final List<String> _concerns = [];
  final _notes = TextEditingController();

  /// Monthly structured minutes (the secretary's record): agenda
  /// items with discussion/decisions, actions with owner + due
  /// date, matters arising and the next meeting's date.
  final List<_MinutesItemDraft> _minuteItems = [];
  final List<_MinutesActionDraft> _minuteActions = [];
  final _mattersArising = TextEditingController();
  DateTime? _nextMeetingDate;
  bool _isSaving = false;
  String? _errorMessage;

  /// Weekly only: distinct activities scheduled at the chosen site in
  /// the meeting week's issued schedule, offered as one-tap subjects.
  List<String> _weekActivities = const [];
  int _activitiesToken = 0;

  bool get _isMonthly => widget.kind == SafetyMeetingKind.monthlySupervisory;
  String? get _effectiveSiteId => _isMonthly && _allSites ? null : _siteId;
  bool get _hasSite => _isMonthly && _allSites || _siteId != null;
  int get _attendeeCount => _attendees.length + _otherAttendees.length;

  /// The subjects as entered: titled drafts with their sub-points.
  List<SafetyMeetingSubject> get _validSubjects => [
    for (final draft in _subjects)
      if (draft.titleController.text.trim().isNotEmpty)
        SafetyMeetingSubject(
          title: draft.titleController.text.trim(),
          points: [
            for (final p in draft.points)
              if (p.trim().isNotEmpty) p.trim(),
          ],
        ),
  ];

  /// The structured minutes as entered, or null when nothing was
  /// written (only monthly meetings carry minutes).
  SafetyMeetingMinutes? _buildMinutes() {
    if (!_isMonthly) return null;
    final items = [
      for (final d in _minuteItems)
        if (d.title.text.trim().isNotEmpty ||
            d.discussed.text.trim().isNotEmpty ||
            d.decision.text.trim().isNotEmpty)
          SafetyMeetingMinutesItem(
            title: d.title.text.trim(),
            discussed: d.discussed.text.trim().isEmpty
                ? null
                : d.discussed.text.trim(),
            decision: d.decision.text.trim().isEmpty
                ? null
                : d.decision.text.trim(),
          ),
    ];
    final actions = [
      for (final d in _minuteActions)
        if (d.text.text.trim().isNotEmpty && d.ownerKey != null)
          SafetyMeetingMinutesAction(
            text: d.text.text.trim(),
            ownerUid: d.ownerKey!.startsWith('other:')
                ? null
                : d.ownerKey,
            ownerName: d.ownerKey!.startsWith('other:')
                ? d.ownerKey!.substring(6)
                : _namesByUid[d.ownerKey],
            dueDate: d.dueDate == null ? null : meetingDateId(d.dueDate!),
          ),
    ];
    final matters = _mattersArising.text.trim();
    final minutes = SafetyMeetingMinutes(
      items: items,
      actions: actions,
      mattersArising: matters.isEmpty ? null : matters,
      nextMeetingDate: _nextMeetingDate == null
          ? null
          : meetingDateId(_nextMeetingDate!),
    );
    return minutes.isEmpty ? null : minutes;
  }

  /// What is still needed before the meeting can be recorded.
  List<String> _missing(AppLocalizations l10n) => [
    if (!_hasSite) l10n.smMissingSite,
    if (_validSubjects.isEmpty) l10n.smMissingSubject,
    if (_attendeeCount == 0) l10n.smMissingAttendee,
  ];
  bool get _canSave =>
      _hasSite && _validSubjects.isNotEmpty && _attendeeCount > 0 && !_isSaving;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  void dispose() {
    _notes.dispose();
    _mattersArising.dispose();
    for (final draft in _minuteItems) {
      draft.dispose();
    }
    for (final draft in _minuteActions) {
      draft.dispose();
    }
    _subjectTitle.dispose();
    for (final draft in _subjects) {
      draft.titleController.dispose();
    }
    super.dispose();
  }

  void _addSubject([String? presetTitle]) {
    final title = (presetTitle ?? _subjectTitle.text).trim();
    if (title.isEmpty) return;
    if (_subjects.any(
      (d) => d.titleController.text.trim().toLowerCase() == title.toLowerCase(),
    )) {
      return;
    }
    setState(() {
      _subjects.add(_SubjectDraft(title));
      _subjectTitle.clear();
    });
  }

  static String _weekStartOf(DateTime date) {
    final monday = _dayOf(date.subtract(Duration(days: date.weekday - 1)));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${monday.year}-${two(monday.month)}-${two(monday.day)}';
  }

  Future<List<String>> _defaultWeekActivities(
    String organizationId,
    String siteId,
    String weekStart,
  ) async {
    final view = await ScheduleService().weekView(
      organizationId,
      siteId,
      weekStart,
    );
    final seen = <String>{};
    final names = <String>[];
    for (final entry in view.entries) {
      final name = entry.activityName.trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase())) names.add(name);
    }
    return names;
  }

  /// Weekly meetings cover the week's scheduled work at the site:
  /// reloads that week's activity names whenever the site or the
  /// meeting date changes. Suggestions are optional — a load failure
  /// simply leaves the recorder typing their own subjects.
  Future<void> _loadWeekActivities() async {
    final siteId = _siteId;
    final token = ++_activitiesToken;
    if (_isMonthly || siteId == null) {
      setState(() => _weekActivities = const []);
      return;
    }
    final loader = widget.loadWeekActivities ?? _defaultWeekActivities;
    try {
      final activities = await loader(
        widget.organizationId,
        siteId,
        _weekStartOf(_date),
      );
      if (!mounted || token != _activitiesToken) return;
      setState(() => _weekActivities = activities);
    } catch (_) {
      if (!mounted || token != _activitiesToken) return;
      setState(() => _weekActivities = const []);
    }
  }

  void _removeSubject(_SubjectDraft draft) {
    setState(() {
      _subjects.remove(draft);
      draft.titleController.dispose();
    });
  }

  Future<void> _pickAttachments() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      allowMultiple: true,
      withData: true,
    );
    if (result == null || !mounted) return;
    const types = {
      'pdf': 'application/pdf',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
    };
    setState(() {
      for (final file in result.files) {
        final bytes = file.bytes;
        final type = types[file.extension?.toLowerCase()];
        if (bytes == null || type == null) continue;
        if (bytes.length > 10 * 1024 * 1024) {
          _errorMessage = context.l10n.smAttachmentTooLarge;
          continue;
        }
        _pendingAttachments.add(
          _PendingFile(fileName: file.name, bytes: bytes, contentType: type),
        );
      }
    });
  }

  Future<void> _signFor(String key, String name, String? uid) async {
    final bytes = await showDialog<Uint8List>(
      context: context,
      builder: (_) => _SignaturePadDialog(name: name),
    );
    if (bytes == null || !mounted) return;
    setState(() {
      _signatures[key] = _PendingSignature(
        name: name,
        attendeeUid: uid,
        bytes: bytes,
      );
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _today.subtract(const Duration(days: 31)),
      lastDate: _today,
    );
    if (picked != null) {
      setState(() => _date = _dayOf(picked));
      await _loadWeekActivities();
    }
  }

  Future<void> _save() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.smConfirmTitle),
        content: Text(
          context.l10n.smConfirmBody(
            localizedMeetingKind(context.l10n, widget.kind),
            formatMeetingDayFor(context.l10n, _date),
            _attendeeCount,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.smCheckAgain),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.smRecord),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      final notes = _notes.text.trim();
      final subjects = _validSubjects;
      // Attachments and signatures upload into the meeting's own
      // folder first; the callable verifies every file in the bucket
      // before recording it.
      String? meetingId;
      final attachments = <SafetyMeetingAttachment>[];
      if (_pendingAttachments.isNotEmpty || _signatures.isNotEmpty) {
        meetingId = _service.allocateMeetingId(widget.organizationId);
        for (final file in _pendingAttachments) {
          attachments.add(
            await _service.uploadMeetingAttachment(
              organizationId: widget.organizationId,
              meetingId: meetingId,
              fileName: file.fileName,
              bytes: file.bytes,
              contentType: file.contentType,
            ),
          );
        }
        for (final signature in _signatures.values) {
          final slug = signature.name
              .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
              .replaceAll(RegExp(r'^_+|_+$'), '');
          attachments.add(
            await _service.uploadMeetingAttachment(
              organizationId: widget.organizationId,
              meetingId: meetingId,
              fileName: 'signature-$slug.png',
              bytes: signature.bytes,
              contentType: 'image/png',
              kind: 'signature',
              attendeeName: signature.name,
              attendeeUid: signature.attendeeUid,
            ),
          );
        }
      }
      await _service.record(
        organizationId: widget.organizationId,
        kind: widget.kind,
        siteId: _effectiveSiteId,
        date: _date,
        subjects: subjects,
        topics: [for (final s in subjects) s.title],
        attendeeUids: _attendees.toList(),
        otherAttendees: _otherAttendees,
        concerns: _concerns,
        notes: notes.isEmpty ? null : notes,
        minutes: _buildMinutes(),
        meetingId: meetingId,
        attachments: attachments,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = localizedError(context.l10n, e));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Whether [person] is offered as an attendee by default.
  ///
  /// Weekly: the company Safety Officer and Site Manager, the Foreman
  /// of this site and the subcontractor's Safety Officer at this site
  /// (a subcontractor-type Worker), plus Quality Control (carried as a
  /// trade, e.g. "Quality Control"). Monthly (org-wide): the same set
  /// across every site — company employees (Site Manager, Safety
  /// Officer, Quality Control) and the subcontractor team (Foreman and
  /// subcontractor Safety Officer). Everyone else is one tap away
  /// under "show everyone".
  bool _isSuggested(OrganizationUser person) {
    final role = person.role;
    final isManager = role == AppRole.admin || role == AppRole.siteManager;
    final isSafetyOfficer = role == AppRole.safetyOfficer;
    final isSubcontractorSafetyOfficer =
        role == AppRole.worker && person.workerType == WorkerType.subcontractor;
    final isQualityControl =
        person.trade?.toLowerCase().contains('quality') ?? false;
    if (_isMonthly) {
      return isManager ||
          isSafetyOfficer ||
          role == AppRole.foreman ||
          isSubcontractorSafetyOfficer ||
          isQualityControl;
    }
    final siteId = _siteId;
    bool atThisSite(OrganizationUser p) =>
        siteId != null && p.siteIds.contains(siteId);
    return isManager ||
        isSafetyOfficer ||
        (role == AppRole.foreman && atThisSite(person)) ||
        (isSubcontractorSafetyOfficer && atThisSite(person)) ||
        isQualityControl;
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final myUid = session.profile?.uid;
    final color = widget.kind.color;
    final l10n = context.l10n;
    final missing = _missing(l10n);
    final siteIds = reportableSiteIds(
      isPlatformAdministrator:
          session.profile?.isPlatformAdministrator ?? false,
      role: session.activeMembership?.role,
      assignedSiteIds: session.activeMembership?.siteIds ?? const [],
    );
    // One-tap subjects not already entered: this week's scheduled
    // activities (weekly), or the usual minute topics (monthly). Both
    // are only starting points — the recorder types their own too.
    final addedTitles = {for (final s in _validSubjects) s.title.toLowerCase()};
    final activitySuggestions = [
      for (final a in _weekActivities)
        if (!addedTitles.contains(a.toLowerCase())) a,
    ];
    final monthlyTopics = _isMonthly
        ? [
            for (final topic in [
              l10n.smTopicSafetyConcerns,
              l10n.smTopicHazards,
              l10n.smTopicPpe,
              l10n.smTopicActionsTaken,
              l10n.smTopicWorkActivities,
            ])
              if (!addedTitles.contains(topic.toLowerCase())) topic,
          ]
        : const <String>[];

    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.smRecordPageTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        children: [
          FeatureHeader(
            title: l10n.smRecordHeader(
              localizedMeetingKind(l10n, widget.kind).toLowerCase(),
            ),
            subtitle: l10n.smRecordSubtitle(
              localizedMeetingSchedule(l10n, widget.kind),
              localizedMeetingAudience(l10n, widget.kind),
            ),
            icon: widget.kind.icon,
            color: color,
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: AppSpacing.md),
            AuthErrorBanner(message: _errorMessage!),
          ],

          // ---- When ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smWhen,
            icon: Icons.event,
            color: color,
          ),
          const SizedBox(height: AppSpacing.sm),
          ChoiceTile(
            title: formatMeetingDayFor(l10n, _date),
            subtitle: _date == _today ? l10n.smTodayTap : l10n.smTapChange,
            icon: Icons.event,
            color: color,
            selected: true,
            onTap: _pickDate,
          ),

          // ---- Where ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.commonSite,
            icon: Icons.location_city,
            color: AppColors.projects,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_isMonthly) ...[
            ChoiceTile(
              title: l10n.smAllSites,
              subtitle: l10n.smAllSitesSub,
              icon: Icons.domain,
              color: AppColors.projects,
              selected: _allSites,
              onTap: () => setState(() => _allSites = true),
            ),
            ChoiceTile(
              title: l10n.smOneSite,
              icon: Icons.location_city,
              color: AppColors.projects,
              selected: !_allSites,
              onTap: () => setState(() => _allSites = false),
            ),
          ],
          if (!_isMonthly || !_allSites) ...[
            if (_isMonthly) const SizedBox(height: AppSpacing.sm),
            ReportSitePicker(
              organizationId: widget.organizationId,
              siteIds: siteIds,
              selectedSiteId: _siteId,
              onChanged: (id) {
                setState(() => _siteId = id);
                _loadWeekActivities();
              },
              siteRepository: widget.siteRepository,
            ),
          ],

          // ---- Subjects (the recorder's own — no checklist) ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smSubjects,
            icon: Icons.topic_outlined,
            color: color,
            count: _subjects.length,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.smSubjectsOwn, style: AppTextStyles.bodyMedium),
          if (!_isMonthly && activitySuggestions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.smSuggestedActivities, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final activity in activitySuggestions)
                  ActionChip(
                    label: Text(activity),
                    onPressed: () => _addSubject(activity),
                  ),
              ],
            ),
          ],
          if (_isMonthly && monthlyTopics.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final topic in monthlyTopics)
                  ActionChip(
                    label: Text(topic),
                    onPressed: () => _addSubject(topic),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          for (final draft in _subjects) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: draft.titleController,
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: l10n.smAnotherSubject,
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                TextButton(
                  onPressed: () => _removeSubject(draft),
                  child: Text(l10n.smRemoveSubject),
                ),
              ],
            ),
            _EntryList(
              entries: draft.points,
              icon: Icons.subdirectory_arrow_right,
              color: color,
              hint: l10n.smAddPoint,
              addLabel: l10n.smAddPoint,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _subjectTitle,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: l10n.smAnotherSubject,
                    counterText: '',
                  ),
                  onSubmitted: (_) => _addSubject(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              SizedBox(
                height: AppSpacing.minTouchTarget,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, AppSpacing.minTouchTarget),
                  ),
                  onPressed: _addSubject,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.smAddSubject),
                ),
              ),
            ],
          ),

          // ---- Attendees ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smWhoAttended,
            icon: Icons.groups,
            color: AppColors.people,
            count: _attendeeCount,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!_isMonthly && _siteId == null)
            Text(l10n.smChooseSiteFirst, style: AppTextStyles.bodyMedium)
          else
            FutureBuilder<List<OrganizationUser>>(
              future: _people,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AsyncErrorView(error: snapshot.error);
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final everyone = [
                  for (final person
                      in snapshot.data ?? const <OrganizationUser>[])
                    if (person.uid != myUid &&
                        person.organizationId != null &&
                        person.organizationId == widget.organizationId &&
                        person.membershipStatus != MembershipStatus.suspended)
                      person,
                ]..sort((a, b) => a.name.compareTo(b.name));
                _namesByUid.addAll({
                  for (final person in everyone) person.uid: person.name,
                });
                final shown = [
                  for (final person in everyone)
                    if (_showEveryone ||
                        _isSuggested(person) ||
                        _attendees.contains(person.uid))
                      person,
                ];
                final hidden = everyone.length - shown.length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (shown.isEmpty)
                      Text(l10n.smNobody, style: AppTextStyles.bodyMedium)
                    else ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() {
                            final uids = shown.map((p) => p.uid);
                            if (uids.every(_attendees.contains)) {
                              _attendees.removeAll(uids);
                            } else {
                              _attendees.addAll(uids);
                            }
                          }),
                          icon: const Icon(Icons.done_all),
                          label: Text(
                            shown.every((p) => _attendees.contains(p.uid))
                                ? l10n.smClearAll
                                : l10n.smEveryoneAttended,
                          ),
                        ),
                      ),
                      MultiChoiceList<String>(
                        items: [
                          for (final person in shown)
                            ChoiceItem(
                              value: person.uid,
                              title: person.name.trim().isEmpty
                                  ? l10n.smUnknownPerson
                                  : person.name,
                              subtitle: [
                                if (person.role != null)
                                  localizedRole(l10n, person.role!),
                                if (person.trade != null) person.trade!,
                              ].join(' · '),
                              icon: Icons.person,
                              color: AppColors.people,
                            ),
                        ],
                        selected: _attendees,
                        searchHint: l10n.smSearchName,
                        onChanged: (value) => setState(() {
                          _attendees
                            ..clear()
                            ..addAll(value);
                        }),
                      ),
                    ],
                    if (hidden > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _showEveryone = true),
                          icon: const Icon(Icons.person_search),
                          label: Text(l10n.smShowMore(hidden)),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _isMonthly ? l10n.smOthersMonthly : l10n.smOthersWeekly,
            style: AppTextStyles.bodyMedium,
          ),
          _EntryList(
            entries: _otherAttendees,
            icon: Icons.person_add_alt,
            color: AppColors.people,
            hint: l10n.smNameHint,
            addLabel: l10n.smAddPerson,
            onChanged: () => setState(() {}),
          ),

          // ---- Signatures (sign in the app — the digital alternative
          // to the signed paper attendance form attached above) ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smSignaturesTitle,
            icon: Icons.draw,
            color: AppColors.people,
            count: _signatures.length,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_attendeeCount == 0)
            Text(l10n.smMissingAttendee, style: AppTextStyles.bodyMedium)
          else ...[
            for (final uid in _attendees)
              ChoiceTile(
                title: _namesByUid[uid] ?? uid,
                subtitle: _signatures.containsKey(uid) ? l10n.smSigned : null,
                icon: Icons.draw,
                color: AppColors.people,
                selected: _signatures.containsKey(uid),
                multi: true,
                trailingLabel: _signatures.containsKey(uid)
                    ? l10n.smSigned
                    : l10n.smSign,
                onTap: () => _signFor(uid, _namesByUid[uid] ?? uid, uid),
              ),
            for (final name in _otherAttendees)
              ChoiceTile(
                title: name,
                subtitle: _signatures.containsKey('other:$name')
                    ? l10n.smSigned
                    : null,
                icon: Icons.draw,
                color: AppColors.people,
                selected: _signatures.containsKey('other:$name'),
                multi: true,
                trailingLabel: _signatures.containsKey('other:$name')
                    ? l10n.smSigned
                    : l10n.smSign,
                onTap: () => _signFor('other:$name', name, null),
              ),
          ],

          // ---- Attachments ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smAttachmentsTitle,
            icon: Icons.attach_file,
            color: color,
            count: _pendingAttachments.length,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.smAttachmentsHelp, style: AppTextStyles.bodyMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final file in _pendingAttachments)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ChoiceTile(
                title: file.fileName,
                icon: Icons.attach_file,
                color: color,
                selected: true,
                multi: true,
                trailingLabel: l10n.smRemove,
                onTap: () => setState(() => _pendingAttachments.remove(file)),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _pickAttachments,
              icon: const Icon(Icons.upload_file),
              label: Text(l10n.smAddAttachment),
            ),
          ),

          // ---- Monthly minutes (the secretary's record) ----
          if (_isMonthly) ...[
            const SizedBox(height: AppSpacing.md),
            FeatureSectionTitle(
              title: l10n.smMinutesItems,
              icon: Icons.fact_check_outlined,
              color: color,
            ),
            for (final draft in _minuteItems) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: draft.title,
                decoration: InputDecoration(
                  labelText: l10n.smMinutesItemTitle,
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: draft.discussed,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.smMinutesDiscussed,
                ),
              ),
              TextField(
                controller: draft.decision,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.smMinutesDecision,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() {
                    _minuteItems.remove(draft);
                    draft.dispose();
                  }),
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _minuteItems.add(_MinutesItemDraft())),
                icon: const Icon(Icons.add),
                label: Text(l10n.smAddMinutesItem),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FeatureSectionTitle(
              title: l10n.smMinutesActions,
              icon: Icons.assignment_turned_in_outlined,
              color: color,
            ),
            for (final draft in _minuteActions) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: draft.text,
                maxLines: 2,
                decoration: InputDecoration(labelText: l10n.smActionText),
                onChanged: (_) => setState(() {}),
              ),
              ChoiceList<String>(
                label: l10n.smActionOwner,
                allowDeselect: false,
                items: [
                  for (final uid in _attendees)
                    ChoiceItem(
                      value: uid,
                      title: _namesByUid[uid] ?? uid,
                    ),
                  for (final name in _otherAttendees)
                    ChoiceItem(value: 'other:$name', title: name),
                ],
                selected: draft.ownerKey,
                onChanged: (v) => setState(() => draft.ownerKey = v),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: draft.dueDate ?? _today,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        helpText: l10n.smActionDue,
                      );
                      if (picked != null && mounted) {
                        setState(() => draft.dueDate = picked);
                      }
                    },
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      draft.dueDate == null
                          ? l10n.smActionDue
                          : '${l10n.smActionDue}: ${meetingDateId(draft.dueDate!)}',
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() {
                      _minuteActions.remove(draft);
                      draft.dispose();
                    }),
                  ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _minuteActions.add(_MinutesActionDraft())),
                icon: const Icon(Icons.add),
                label: Text(l10n.smAddAction),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _mattersArising,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.smMattersArising,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _nextMeetingDate ?? _today,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      helpText: l10n.smNextMeeting,
                    );
                    if (picked != null && mounted) {
                      setState(() => _nextMeetingDate = picked);
                    }
                  },
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    _nextMeetingDate == null
                        ? l10n.smNextMeeting
                        : '${l10n.smNextMeeting}: ${meetingDateId(_nextMeetingDate!)}',
                  ),
                ),
                if (_nextMeetingDate != null)
                  IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () =>
                        setState(() => _nextMeetingDate = null),
                  ),
              ],
            ),
          ],

          // ---- Concerns & notes ----
          const SizedBox(height: AppSpacing.md),
          FeatureSectionTitle(
            title: l10n.smConcernsRaised,
            icon: Icons.report_problem,
            color: AppColors.hazards,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.smConcernsHelp, style: AppTextStyles.bodyMedium),
          _EntryList(
            entries: _concerns,
            icon: Icons.report_problem,
            color: AppColors.hazards,
            hint: l10n.fdConcern,
            addLabel: l10n.fdAddConcern,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            decoration: InputDecoration(
              labelText: _isMonthly ? l10n.smMinutes : l10n.mtgNotesOptional,
              helperText: _isMonthly ? l10n.smMinutesHint : null,
              alignLabelWithHint: true,
            ),
          ),

          const SizedBox(height: AppSpacing.md),
          if (missing.isNotEmpty && !_isSaving)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                l10n.smToRecord(missing.join(', ')),
                style: AppTextStyles.bodyMedium,
              ),
            ),
          SizedBox(
            height: AppSpacing.minTouchTarget,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
              ),
              onPressed: _canSave ? _save : null,
              icon: const Icon(Icons.save),
              label: Text(l10n.smRecordMeeting),
            ),
          ),
        ],
      ),
    );
  }
}

/// One subject being entered: its title controller and sub-points.
class _SubjectDraft {
  _SubjectDraft(String title)
    : titleController = TextEditingController(text: title);

  final TextEditingController titleController;
  final List<String> points = [];
}

/// One monthly minutes agenda item being drafted.
class _MinutesItemDraft {
  final title = TextEditingController();
  final discussed = TextEditingController();
  final decision = TextEditingController();

  void dispose() {
    title.dispose();
    discussed.dispose();
    decision.dispose();
  }
}

/// One monthly minutes action being drafted. [ownerKey] is an
/// attendee uid, or `other:<name>` for a person without an account.
class _MinutesActionDraft {
  final text = TextEditingController();
  String? ownerKey;
  DateTime? dueDate;

  void dispose() => text.dispose();
}

/// A picked attachment waiting to be uploaded at save time.
class _PendingFile {
  const _PendingFile({
    required this.fileName,
    required this.bytes,
    required this.contentType,
  });

  final String fileName;
  final Uint8List bytes;
  final String contentType;
}

/// An attendee signature captured in the app, waiting to upload.
class _PendingSignature {
  const _PendingSignature({
    required this.name,
    required this.attendeeUid,
    required this.bytes,
  });

  final String name;
  final String? attendeeUid;
  final Uint8List bytes;
}

/// The in-app signature pad: the attendee draws with a finger or
/// mouse; Save returns the drawing as PNG bytes.
class _SignaturePadDialog extends StatefulWidget {
  const _SignaturePadDialog({required this.name});

  final String name;

  @override
  State<_SignaturePadDialog> createState() => _SignaturePadDialogState();
}

class _SignaturePadDialogState extends State<_SignaturePadDialog> {
  final List<List<Offset>> _strokes = [];
  final GlobalKey _boundaryKey = GlobalKey();

  Future<Uint8List?> _capture() async {
    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The pad takes the width actually available (a phone is narrower
    // than the fixed 420px this used to be, which clipped the pad —
    // and strokes drawn on the clipped part — off-screen on site
    // phones). MediaQuery, not LayoutBuilder: a LayoutBuilder inside
    // an AlertDialog breaks the dialog's intrinsic-width measurement.
    final screenWidth = MediaQuery.sizeOf(context).width;
    final padWidth = (screenWidth - 128).clamp(160.0, 420.0).toDouble();
    return AlertDialog(
      title: Text('${l10n.smSignatureTitle} — ${widget.name}'),
      content: SizedBox(
        width: padWidth,
        height: 240,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.textSecondary),
              borderRadius: BorderRadius.circular(AppSpacing.sm),
            ),
            child: GestureDetector(
              // Opaque: without it, pan events over the unpainted
              // parts of the pad are never claimed by the detector
              // (the CustomPaint child only hit-tests where a
              // painter reports a hit), so strokes starting on a
              // blank area were silently lost.
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) =>
                  setState(() => _strokes.add([d.localPosition])),
              onPanUpdate: (d) =>
                  setState(() => _strokes.last.add(d.localPosition)),
              child: CustomPaint(
                painter: _SignaturePainter(_strokes),
                size: Size(padWidth, 240),
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(_strokes.clear),
          child: Text(l10n.smClearSignature),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _strokes.isEmpty
              ? null
              : () async {
                  final navigator = Navigator.of(context);
                  final bytes = await _capture();
                  // A failed capture used to close the pad with
                  // nothing saved — indistinguishable from signing.
                  // Keep the pad open so the signer can retry.
                  if (bytes == null) {
                    if (!mounted || !context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.smSignatureFailed)),
                    );
                    return;
                  }
                  navigator.pop(bytes);
                },
          child: Text(l10n.smSign),
        ),
      ],
    );
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in strokes) {
      if (stroke.length == 1) {
        // A single tap (a dot, an initial) has no segment to draw.
        canvas.drawCircle(stroke.single, paint.strokeWidth / 2, paint);
        continue;
      }
      for (var i = 1; i < stroke.length; i++) {
        canvas.drawLine(stroke[i - 1], stroke[i], paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) =>
      oldDelegate.strokes != strokes;
}

/// A short list of typed entries (extra subjects, people without an
/// account, concerns): each shown with a remove button, plus a text box to
/// add another. Edits [entries] in place and calls [onChanged].
class _EntryList extends StatefulWidget {
  const _EntryList({
    required this.entries,
    required this.icon,
    required this.color,
    required this.hint,
    required this.addLabel,
    required this.onChanged,
  });

  final List<String> entries;
  final IconData icon;
  final Color color;
  final String hint;
  final String addLabel;
  final VoidCallback onChanged;

  @override
  State<_EntryList> createState() => _EntryListState();
}

class _EntryListState extends State<_EntryList> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    if (!widget.entries.contains(value)) widget.entries.add(value);
    _controller.clear();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in widget.entries)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: ChoiceTile(
              title: entry,
              icon: widget.icon,
              color: widget.color,
              selected: true,
              multi: true,
              trailingLabel: context.l10n.smRemove,
              onTap: () {
                widget.entries.remove(entry);
                widget.onChanged();
              },
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: widget.hint,
                  counterText: '',
                ),
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox(
              height: AppSpacing.minTouchTarget,
              child: OutlinedButton.icon(
                // The app theme makes outlined buttons full width; beside a
                // text box in a Row that has no width to fill, so this one
                // takes just the width it needs.
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppSpacing.minTouchTarget),
                ),
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: Text(widget.addLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
