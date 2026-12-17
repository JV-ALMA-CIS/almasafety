import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../../core/offline/saved_on_phone_note.dart';
import 'dart:typed_data';
import '../../organizations/presentation/site_emergency_contacts.dart';
import '../../../core/widgets/photo_capture.dart';
import '../../hazards/presentation/report_hazard_screen.dart';
import '../../hazards/domain/hazard_kind.dart';
import '../../../core/widgets/choice_list.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import '../data/incident_service.dart';
import '../domain/incident_enums.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import 'incident_style.dart';
import '../../../core/widgets/mobile_title.dart';

/// The worker-facing "Report an Incident" flow — something that ACTUALLY
/// happened. A Site Manager/Admin may report at any site of the
/// organization; a Foreman/Worker at any of their own assigned sites —
/// chosen with [ReportSitePicker] (automatic when there is only one).
/// `createIncident` re-verifies the site server-side.
///
/// Asks only what is needed at the moment of reporting: what kind of thing
/// happened, when, what happened, who was hurt (injury only), what was done
/// straight away, where, and an optional photo. Severity, root cause and
/// corrective actions belong to the reviewer's investigation.
class ReportIncidentScreen extends StatefulWidget {
  const ReportIncidentScreen({
    super.key,
    this.incidentService,
    this.imagePicker,
    this.now,
    this.organizationId,
    this.siteRepository,
    this.onlySiteId,
    this.nearMissForm,
  });

  /// The one site a worker on their Foreman's device reports at.
  final String? onlySiteId;

  /// The near-miss form to offer instead of the usual one.
  final WidgetBuilder? nearMissForm;

  /// The organization to report in — passed by a System Administrator's
  /// [IncidentsScreen], who has no organization of their own. Everyone else
  /// reports in their active organization.
  final String? organizationId;

  /// Injected in tests.
  final SiteRepository? siteRepository;

  /// Injected in tests.
  final IncidentService? incidentService;
  final ImagePicker? imagePicker;

  /// Injected in tests so "when it happened" is deterministic.
  final DateTime Function()? now;

  @override
  State<ReportIncidentScreen> createState() => _ReportIncidentScreenState();
}

class _ReportIncidentScreenState extends State<ReportIncidentScreen> {
  late final IncidentService _service =
      widget.incidentService ?? IncidentService();
  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();
  late DateTime _occurredAt = _now();

  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _injuredPersonController = TextEditingController();
  final _immediateActionController = TextEditingController();
  final _locationController = TextEditingController();

  IncidentType? _type;
  String? _siteId;
  XFile? _photo;
  Uint8List? _photoBytes;
  bool _isSubmitting = false;
  bool _submitted = false;

  /// No signal: the report is saved on this phone and sent later.
  bool _savedOffline = false;
  String? _errorMessage;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void dispose() {
    _descriptionController.dispose();
    _injuredPersonController.dispose();
    _immediateActionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _pickOccurredAt() async {
    final now = _now();
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (time == null) return;
    var picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (picked.isAfter(now)) picked = now;
    setState(() => _occurredAt = picked);
  }

  Future<void> _pickPhoto() async {
    try {
      final photo = await takePhoto(context, picker: _imagePicker);
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photo = photo;
        _photoBytes = bytes;
      });
    } on Object catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = context.l10n.hzPhotoFailed);
    }
  }

  String? _trimmedOrNull(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  Future<void> _submit({required String organizationId}) async {
    final type = _type;
    if (!(_formKey.currentState?.validate() ?? false) ||
        type == null ||
        _siteId == null) {
      setState(() => _errorMessage = context.l10n.hzFillRequired);
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await _service.reportIncident(
        organizationId: organizationId,
        siteId: _siteId!,
        type: type.id,
        description: _descriptionController.text.trim(),
        occurredAt: _occurredAt,
        location: _trimmedOrNull(_locationController),
        injuredPersonName: type == IncidentType.injury
            ? _trimmedOrNull(_injuredPersonController)
            : null,
        immediateAction: _trimmedOrNull(_immediateActionController),
        photoFileName: _photo?.name,
        photoBytes: _photoBytes,
      );
      if (!mounted) return;
      setState(() => _submitted = true);
    } on SavedOfflineException {
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _savedOffline = true;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final organizationId =
        widget.organizationId ?? session.activeOrganizationId;
    final siteIds = reportableSiteIds(
      isPlatformAdministrator:
          session.profile?.isPlatformAdministrator ?? false,
      role: session.activeMembership?.role,
      assignedSiteIds: widget.onlySiteId != null
          ? [widget.onlySiteId!]
          : session.activeMembership?.siteIds ?? const [],
    );

    Widget body;
    if (organizationId == null || (siteIds != null && siteIds.isEmpty)) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.incNoSite,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else if (_submitted) {
      body = Column(
        children: [
          if (_savedOffline)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                0,
              ),
              child: SavedOnPhoneNote(text: l10n.incSavedOffline),
            ),
          Expanded(
            child: _SuccessView(onDone: () => Navigator.of(context).maybePop()),
          ),
        ],
      );
    } else {
      body = _buildForm(organizationId: organizationId, siteIds: siteIds);
    }
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.incReportTitle)),
      body: body,
    );
  }

  Widget _buildForm({
    required String organizationId,
    required List<String>? siteIds,
  }) {
    final l10n = context.l10n;
    final type = _type;
    final color = type?.color ?? AppColors.stop;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.incReportTitle,
          subtitle: l10n.incSubtitle,
          icon: type?.icon ?? Icons.personal_injury,
          color: color,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.danger.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppSpacing.sm),
            ),
            child: Text(
              _errorMessage!,
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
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
                  onChanged: (id) => setState(() => _siteId = id),
                  siteRepository: widget.siteRepository,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_siteId != null) ...[
                SiteEmergencyContacts(
                  organizationId: organizationId,
                  siteId: _siteId!,
                  siteRepository: widget.siteRepository,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              FormSection(
                title: l10n.hzSectionWhatHappened,
                icon: Icons.category,
                color: color,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _NearMissLink(siteId: _siteId, form: widget.nearMissForm),
                    const SizedBox(height: AppSpacing.sm),
                    ChoiceList<IncidentType>(
                      items: [
                        for (final option in IncidentType.values)
                          ChoiceItem(
                            value: option,
                            title: localizedIncidentType(l10n, option),
                            subtitle: localizedIncidentTypeHint(l10n, option),
                            badge: option.emoji,
                            color: option.color,
                          ),
                      ],
                      selected: type,
                      onChanged: (value) => setState(() => _type = value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.incSectionWhen,
                icon: Icons.schedule,
                color: AppColors.meetings,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_formatDateTime(_occurredAt)),
                  trailing: Text(l10n.incChange),
                  onTap: _pickOccurredAt,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionDescription,
                icon: Icons.edit_note,
                color: AppColors.meetings,
                child: TextFormField(
                  controller: _descriptionController,
                  minLines: 3,
                  maxLines: 5,
                  decoration: InputDecoration(
                    hintText: l10n.incDescriptionHint,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? l10n.hzDescriptionRequired
                      : null,
                ),
              ),
              if (type == IncidentType.injury) ...[
                const SizedBox(height: AppSpacing.md),
                FormSection(
                  title: l10n.incWhoHurt,
                  icon: Icons.person,
                  color: AppColors.stop,
                  child: TextFormField(
                    controller: _injuredPersonController,
                    decoration: InputDecoration(
                      hintText: l10n.incNameHint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.incDoneStraightAway,
                icon: Icons.medical_services,
                color: AppColors.success,
                child: TextFormField(
                  controller: _immediateActionController,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: l10n.incDoneStraightAwayHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionLocation,
                icon: Icons.place,
                color: AppColors.projects,
                child: TextFormField(
                  controller: _locationController,
                  decoration: InputDecoration(
                    hintText: l10n.hzLocationHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionPhoto,
                icon: Icons.photo_camera,
                color: AppColors.analytics,
                child: _photoBytes != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppSpacing.sm),
                            child: Image.memory(
                              _photoBytes!,
                              height: 160,
                              fit: BoxFit.cover,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() {
                              _photo = null;
                              _photoBytes = null;
                            }),
                            icon: const Icon(Icons.close),
                            label: Text(l10n.hzRemovePhoto),
                          ),
                        ],
                      )
                    : SizedBox(
                        height: AppSpacing.minTouchTarget,
                        child: OutlinedButton.icon(
                          onPressed: _pickPhoto,
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: Text(l10n.hzAddPhoto),
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        SizedBox(
          height: AppSpacing.minTouchTarget,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: AppColors.onColor(color),
            ),
            onPressed: _isSubmitting
                ? null
                : () => _submit(organizationId: organizationId),
            child: _isSubmitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.incSubmit),
          ),
        ),
      ],
    );
  }
}

/// The way to the right form for a near-miss — "a tool fell and narrowly
/// missed someone" is not an incident (nobody hurt, nothing damaged) but a
/// hazard report of kind near-miss. Opens it with near-miss chosen and the
/// same site.
class _NearMissLink extends StatelessWidget {
  const _NearMissLink({required this.siteId, this.form});

  final String? siteId;
  final WidgetBuilder? form;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.learning.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.learning),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder:
                form ??
                (_) => ReportHazardScreen(
                  initialKind: HazardKind.nearMiss,
                  initialSiteId: siteId,
                ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              const Text('😮', style: TextStyle(fontSize: 28)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.incNearMissTitle,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(context.l10n.incNearMissBody),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.learning),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 44,
              backgroundColor: AppColors.success,
              child: Icon(Icons.check, color: Colors.white, size: 56),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              context.l10n.incReportedTitle,
              style: AppTextStyles.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.l10n.incThanks,
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: AppSpacing.minTouchTarget,
              child: OutlinedButton(
                onPressed: onDone,
                child: Text(context.l10n.commonDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDateTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}
