import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/offline/saved_on_phone_note.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../../work_schedule/data/schedule_service.dart';
import '../../work_schedule/domain/schedule_models.dart';
import '../data/stop_work_service.dart';
import '../domain/stop_work_event.dart';
import 'stop_work_style.dart';

/// Records a stop of work that has already been called on site. Works with
/// no signal: the record then waits on this phone.
class RecordStopWorkScreen extends StatefulWidget {
  const RecordStopWorkScreen({
    super.key,
    this.service,
    this.siteRepository,
    this.scheduleService,
  });

  /// Injected in tests.
  final StopWorkService? service;
  final SiteRepository? siteRepository;
  final ScheduleService? scheduleService;

  @override
  State<RecordStopWorkScreen> createState() => _RecordStopWorkScreenState();
}

class _RecordStopWorkScreenState extends State<RecordStopWorkScreen> {
  late final StopWorkService _service = widget.service ?? StopWorkService();
  late final ScheduleService _schedule =
      widget.scheduleService ?? ScheduleService();

  /// Kept for this form's life: pressing the button again after a failure
  /// can never record the same stop twice.
  final String _submissionId = StopWorkService.newSubmissionId();

  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _location = TextEditingController();
  final _callerName = TextEditingController();
  final _callerCompany = TextEditingController();

  String? _siteId;
  List<CatalogueActivity> _activities = const [];
  String? _activityItemId;
  StopWorkSeverity? _severity;

  /// Null: the person recording called the stop.
  StopWorkCaller? _caller;
  bool _busy = false;
  bool _done = false;
  bool _savedOffline = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _location.dispose();
    _callerName.dispose();
    _callerCompany.dispose();
    super.dispose();
  }

  /// The published activities at the chosen site. Without them (no signal,
  /// no published plan) the stop is for the whole site.
  Future<void> _chooseSite(String organizationId, String? siteId) async {
    setState(() {
      _siteId = siteId;
      _activities = const [];
      _activityItemId = null;
    });
    if (siteId == null) return;
    List<CatalogueActivity> activities;
    try {
      activities = (await _schedule.catalogue(
        organizationId,
        siteId,
      )).activities;
    } on Object {
      return;
    }
    if (mounted && _siteId == siteId) setState(() => _activities = activities);
  }

  String? _text(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  Future<void> _submit(String organizationId) async {
    final siteId = _siteId;
    final severity = _severity;
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid || siteId == null || severity == null) {
      setState(() => _error = context.l10n.hzFillRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.record(
        organizationId: organizationId,
        siteId: siteId,
        submissionId: _submissionId,
        description: _description.text.trim(),
        severity: severity,
        baselineActivityItemId: _activityItemId,
        location: _text(_location),
        calledBy: _caller,
        calledByName: _caller == null ? null : _text(_callerName),
        calledByOrganization: _caller == null ? null : _text(_callerCompany),
      );
      if (mounted) setState(() => _done = true);
    } on SavedOfflineException {
      if (mounted) {
        setState(() {
          _done = true;
          _savedOffline = true;
        });
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _error = localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final organizationId = session.activeOrganizationId;
    final siteIds = reportableSiteIds(
      isPlatformAdministrator: false,
      role: session.activeMembership?.role,
      assignedSiteIds: session.activeMembership?.siteIds ?? const [],
    );
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.stopWorkRecord)),
      body: organizationId == null || (siteIds != null && siteIds.isEmpty)
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  l10n.siteNoneToReport,
                  style: AppTextStyles.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _done
          ? _buildDone()
          : _buildForm(organizationId, siteIds),
    );
  }

  Widget _buildDone() {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        if (_savedOffline)
          SavedOnPhoneNote(text: l10n.stopWorkSavedOffline)
        else
          AccentCard(
            color: AppColors.stop,
            icon: Icons.front_hand,
            title: l10n.stopWorkStatusStopped,
            body: l10n.stopWorkRecorded,
          ),
        const SizedBox(height: AppSpacing.md),
        Text(l10n.stopWorkKeepStopped, style: AppTextStyles.bodyLarge),
        if (!_savedOffline) ...[
          const SizedBox(height: AppSpacing.md),
          Text(l10n.stopWorkNextStep, style: AppTextStyles.bodyLarge),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }

  Widget _buildForm(String organizationId, List<String>? siteIds) {
    final l10n = context.l10n;
    const gap = SizedBox(height: AppSpacing.md);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.stopWorkRecord,
          subtitle: l10n.stopWorkRecordSubtitle,
          icon: Icons.front_hand,
          color: AppColors.stop,
        ),
        gap,
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormSection(
                title: l10n.commonSite,
                icon: Icons.location_city,
                color: AppColors.projects,
                child: ReportSitePicker(
                  organizationId: organizationId,
                  siteIds: siteIds,
                  selectedSiteId: _siteId,
                  onChanged: (id) => _chooseSite(organizationId, id),
                  siteRepository: widget.siteRepository,
                ),
              ),
              if (_activities.isNotEmpty) ...[
                gap,
                FormSection(
                  title: l10n.stopWorkWhatStops,
                  icon: Icons.construction,
                  color: AppColors.hazards,
                  child: ChoiceList<String>(
                    noneLabel: l10n.stopWorkWholeSite,
                    items: [
                      for (final activity in _activities)
                        ChoiceItem(
                          value: activity.activityItemId,
                          title: activity.name,
                        ),
                    ],
                    selected: _activityItemId,
                    onChanged: (id) => setState(() => _activityItemId = id),
                  ),
                ),
              ],
              gap,
              FormSection(
                title: l10n.stopWorkWhy,
                icon: Icons.edit_note,
                color: AppColors.stop,
                child: TextFormField(
                  controller: _description,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    hintText: l10n.stopWorkWhyHint,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? l10n.stopWorkWhyRequired
                      : null,
                ),
              ),
              gap,
              FormSection(
                title: l10n.stopWorkHowSerious,
                icon: Icons.priority_high,
                color: AppColors.riskAssessments,
                child: ChoiceList<StopWorkSeverity>(
                  items: [
                    for (final severity in StopWorkSeverity.values.reversed)
                      ChoiceItem(
                        value: severity,
                        title: severity.label(l10n),
                        color: severity.color,
                      ),
                  ],
                  selected: _severity,
                  onChanged: (value) => setState(() => _severity = value),
                ),
              ),
              gap,
              FormSection(
                title: l10n.hzSectionLocation,
                icon: Icons.place,
                color: AppColors.projects,
                child: TextFormField(
                  controller: _location,
                  maxLength: 200,
                  decoration: InputDecoration(
                    hintText: l10n.hzLocationHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              gap,
              FormSection(
                title: l10n.stopWorkWhoCalled,
                icon: Icons.person,
                color: AppColors.people,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.stopWorkAnyone, style: AppTextStyles.bodyMedium),
                    const SizedBox(height: AppSpacing.sm),
                    ChoiceList<StopWorkCaller>(
                      noneLabel: l10n.stopWorkCalledByMe,
                      items: [
                        for (final caller in StopWorkCaller.values)
                          ChoiceItem(value: caller, title: caller.label(l10n)),
                      ],
                      searchThreshold: 20,
                      selected: _caller,
                      onChanged: (value) => setState(() => _caller = value),
                    ),
                    if (_caller != null) ...[
                      gap,
                      TextFormField(
                        controller: _callerName,
                        maxLength: 120,
                        decoration: InputDecoration(
                          labelText: l10n.stopWorkCallerName,
                          border: const OutlineInputBorder(),
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? l10n.stopWorkCallerNameRequired
                            : null,
                      ),
                      TextFormField(
                        controller: _callerCompany,
                        maxLength: 120,
                        decoration: InputDecoration(
                          labelText: l10n.stopWorkCallerCompany,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        gap,
        if (_error != null) ...[
          Text(
            _error!,
            style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
          ),
          gap,
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.stop,
            minimumSize: const Size.fromHeight(56),
          ),
          onPressed: _busy ? null : () => _submit(organizationId),
          icon: const Icon(Icons.front_hand),
          label: Text(l10n.stopWorkRecord),
        ),
      ],
    );
  }
}
