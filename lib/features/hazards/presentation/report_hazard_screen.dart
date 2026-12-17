import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../../core/offline/saved_on_phone_note.dart';
import 'dart:typed_data';
import '../../../core/widgets/photo_capture.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../data/hazard_service.dart';
import '../domain/hazard_category.dart';
import '../domain/hazard_kind.dart';
import '../../incidents/presentation/report_incident_screen.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../../work_schedule/data/schedule_service.dart';
import '../../work_schedule/domain/schedule_models.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import 'hazard_style.dart';
import '../../../core/widgets/mobile_title.dart';

/// The worker-facing "Report a Hazard" flow — PROJECT_CONTEXT.md §24.
///
/// **Deliberately unrestricted by role.** Any active member of the
/// organization with site access can report a hazard: a worker, a foreman, a
/// contracted worker — see `functions/src/hazard_callable.ts`'s header note
/// on why creation has no role check, only a site one. The site is chosen
/// with [ReportSitePicker]: any site of the organization for a Site
/// Manager/Admin, any of their own assigned sites for a Foreman/Worker
/// (chosen automatically when there is only one). `createHazard`
/// re-verifies the site server-side regardless.
///
/// Kept to exactly the MVP fields (PROJECT_CONTEXT.md §24): category,
/// description, location, and an optional photo — plus one tap up front for
/// the [HazardKind] ("something could happen" vs "something nearly
/// happened"), which defaults to a hazard so the old flow is unchanged. No narrative report, no
/// severity picker, no assignment — those belong to the reviewer-side
/// acknowledge/link/close flow, not to the report itself.
///
/// Provides its own [Scaffold]/`AppBar`, unlike most screens in this
/// codebase's `lib/routing` tree (which return bare content into
/// `AppShell`'s own `ResponsiveScaffold`) — this screen is reached by
/// [Navigator.push] from [MyHazardsScreen], a separate route outside the
/// shell, so it needs to be self-sufficient.
class ReportHazardScreen extends StatefulWidget {
  const ReportHazardScreen({
    super.key,
    this.hazardService,
    this.scheduleService,
    this.imagePicker,
    this.siteRepository,
    this.initialKind = HazardKind.hazard,
    this.initialSiteId,
    this.onlySiteId,
  });

  /// The one site a worker on their Foreman's device reports at.
  final String? onlySiteId;

  /// What the form starts on — [HazardKind.nearMiss] when the incident
  /// form sends someone here ("nobody hurt, nothing damaged").
  final HazardKind initialKind;

  /// A site already chosen on the form that sent them here.
  final String? initialSiteId;

  /// Injected in tests.
  final SiteRepository? siteRepository;

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependency.
  final HazardService? hazardService;

  /// Injected in tests.
  final ScheduleService? scheduleService;

  /// Injected in tests to avoid touching the platform camera/gallery.
  final ImagePicker? imagePicker;

  @override
  State<ReportHazardScreen> createState() => _ReportHazardScreenState();
}

class _ReportHazardScreenState extends State<ReportHazardScreen> {
  late final HazardService _hazardService =
      widget.hazardService ?? HazardService();
  late final ScheduleService _scheduleService =
      widget.scheduleService ?? ScheduleService();
  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();

  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();

  late HazardKind _kind = widget.initialKind;
  HazardCategory? _category;
  late String? _siteId = widget.initialSiteId;
  XFile? _photo;
  Uint8List? _photoBytes;

  bool _isSubmitting = false;
  bool _isPickingPhoto = false;
  String? _errorMessage;
  bool _submitted = false;

  /// No signal: the report is saved on this phone and sent later.
  bool _savedOffline = false;
  PlanHazardSelection? _selectedPlanHazard;
  String? _catalogueKey;
  Future<ScheduleCatalogue>? _catalogueFuture;

  @override
  void dispose() {
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    setState(() {
      _isPickingPhoto = true;
      _errorMessage = null;
    });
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
      setState(() {
        _errorMessage = context.l10n.hzPhotoFailed;
      });
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  void _removePhoto() {
    setState(() {
      _photo = null;
      _photoBytes = null;
    });
  }

  Future<void> _submit({required String organizationId}) async {
    final category = _category;
    final siteId = _siteId;
    if (!(_formKey.currentState?.validate() ?? false) ||
        category == null ||
        siteId == null) {
      setState(() => _errorMessage = context.l10n.hzFillRequired);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await _hazardService.reportHazard(
        organizationId: organizationId,
        siteId: siteId,
        kind: _kind.id,
        category: category.id,
        description: _descriptionController.text.trim(),
        safetyPlanReference: _selectedPlanHazard,
        location: _locationController.text.trim().isEmpty
            ? null
            : _locationController.text.trim(),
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

  void _reportAnother() {
    _formKey.currentState?.reset();
    _descriptionController.clear();
    _locationController.clear();
    setState(() {
      _kind = HazardKind.hazard;
      _category = null;
      _selectedPlanHazard = null;
      _photo = null;
      _photoBytes = null;
      _submitted = false;
      _savedOffline = false;
      _errorMessage = null;
    });
  }

  Future<ScheduleCatalogue> _catalogueFor(
    String organizationId,
    String siteId,
  ) {
    final key = '$organizationId/$siteId';
    if (_catalogueKey != key) {
      _catalogueKey = key;
      _catalogueFuture = _scheduleService.catalogue(organizationId, siteId);
    }
    return _catalogueFuture!;
  }

  Widget _planHazardSection(String organizationId) {
    final l10n = context.l10n;
    final siteId = _siteId;
    if (siteId == null) {
      return Text(l10n.hzChooseSiteForPlan);
    }
    return FutureBuilder<ScheduleCatalogue>(
      future: _catalogueFor(organizationId, siteId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final message = snapshot.error is AppException
              ? localizedError(l10n, snapshot.error as AppException)
              : l10n.hzPlanLoadFailed;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.hzPlanErrorContinue(message)),
              TextButton.icon(
                onPressed: () => setState(() {
                  _catalogueKey = null;
                  _catalogueFuture = null;
                }),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.commonRetry),
              ),
            ],
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }
        final catalogue = snapshot.data!;
        final planId = catalogue.baselinePlanId;
        final versionId = catalogue.baselineVersionId;
        if (planId == null || versionId == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                key: ValueKey('refresh-plan-hazards-$siteId-no-baseline'),
                onPressed: () => setState(() {
                  _catalogueKey = null;
                  _catalogueFuture = null;
                  _selectedPlanHazard = null;
                }),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.hzRefreshPlan),
              ),
              Text(l10n.hzNoBaseline),
            ],
          );
        }
        final choices = [
          for (final activity in catalogue.activities)
            for (final hazard in activity.requirements.hazardItems)
              for (final aha in activity.requirements.ahaItems)
                if (hazard.ahaItemId == aha.id)
                  PlanHazardSelection(
                    planId: planId,
                    versionId: versionId,
                    versionNumber: catalogue.baselineVersionNumber,
                    activityItemId: activity.activityItemId,
                    activityName: activity.name,
                    ahaItemId: aha.id,
                    ahaTitle: aha.title,
                    ahaIsSiteWide: aha.isSiteWide,
                    hazardItemId: hazard.id,
                    hazardDescription: hazard.description,
                    riskRating: hazard.riskRating,
                  ),
        ];
        if (choices.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                key: ValueKey('refresh-plan-hazards-$siteId-$versionId'),
                onPressed: () => setState(() {
                  _catalogueKey = null;
                  _catalogueFuture = null;
                  _selectedPlanHazard = null;
                }),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.hzRefreshPlan),
              ),
              Text(l10n.hzNoVerifiedHazards),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              key: ValueKey('refresh-plan-hazards-$siteId-$versionId'),
              onPressed: () => setState(() {
                _catalogueKey = null;
                _catalogueFuture = null;
                _selectedPlanHazard = null;
              }),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.hzRefreshPlan),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('safety-plan-hazard-picker-$siteId-$versionId'),
              initialValue: _selectedPlanHazard?.selectionKey,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.hzRelatedPlanHazard,
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final choice in choices)
                  DropdownMenuItem(
                    value: choice.selectionKey,
                    child: Text(
                      '${choice.activityName} · '
                      '${choice.ahaTitle}'
                      '${choice.ahaIsSiteWide ? ' ${l10n.hzSiteWide}' : ''} · '
                      '${choice.hazardDescription}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() {
                _selectedPlanHazard = id == null
                    ? null
                    : choices.firstWhere((choice) => choice.selectionKey == id);
              }),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.hzPlanLinkHint),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sessionController = context.watch<SessionController>();
    final membership = sessionController.activeMembership;
    final organizationId = sessionController.activeOrganizationId;
    final siteIds = reportableSiteIds(
      isPlatformAdministrator:
          sessionController.profile?.isPlatformAdministrator ?? false,
      role: membership?.role,
      assignedSiteIds: widget.onlySiteId != null
          ? [widget.onlySiteId!]
          : membership?.siteIds ?? const [],
    );

    if (organizationId == null || (siteIds != null && siteIds.isEmpty)) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.hzReportTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(
              l10n.hzNoSite,
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (_submitted) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.hzReportTitle)),
        body: Column(
          children: [
            if (_savedOffline)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  0,
                ),
                child: SavedOnPhoneNote(text: l10n.hzSavedOffline),
              ),
            Expanded(
              child: _SuccessView(kind: _kind, onReportAnother: _reportAnother),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.hzReportTitle)),
      body: _ReportForm(
        siteSection: ReportSitePicker(
          organizationId: organizationId,
          siteIds: siteIds,
          selectedSiteId: _siteId,
          onChanged: (id) => setState(() {
            _siteId = id;
            _selectedPlanHazard = null;
            _catalogueKey = null;
            _catalogueFuture = null;
          }),
          siteRepository: widget.siteRepository,
        ),
        planHazardSection: _planHazardSection(organizationId),
        formKey: _formKey,
        descriptionController: _descriptionController,
        locationController: _locationController,
        kind: _kind,
        onKindSelected: (value) => setState(() => _kind = value),
        category: _category,
        onCategorySelected: (value) => setState(() => _category = value),
        photoBytes: _photoBytes,
        isPickingPhoto: _isPickingPhoto,
        onPickPhoto: _pickPhoto,
        onRemovePhoto: _removePhoto,
        errorMessage: _errorMessage,
        isSubmitting: _isSubmitting,
        onSubmit: () => _submit(organizationId: organizationId),
      ),
    );
  }
}

class _ReportForm extends StatelessWidget {
  const _ReportForm({
    required this.siteSection,
    required this.planHazardSection,
    required this.formKey,
    required this.descriptionController,
    required this.locationController,
    required this.kind,
    required this.onKindSelected,
    required this.category,
    required this.onCategorySelected,
    required this.photoBytes,
    required this.isPickingPhoto,
    required this.onPickPhoto,
    required this.onRemovePhoto,
    required this.errorMessage,
    required this.isSubmitting,
    required this.onSubmit,
  });

  /// The "Site" choice — see [ReportSitePicker].
  final Widget siteSection;
  final Widget planHazardSection;
  final GlobalKey<FormState> formKey;
  final TextEditingController descriptionController;
  final TextEditingController locationController;
  final HazardKind kind;
  final ValueChanged<HazardKind> onKindSelected;
  final HazardCategory? category;
  final ValueChanged<HazardCategory> onCategorySelected;
  final Uint8List? photoBytes;
  final bool isPickingPhoto;
  final VoidCallback onPickPhoto;
  final VoidCallback onRemovePhoto;
  final String? errorMessage;
  final bool isSubmitting;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.hzReportTitle,
          subtitle: kind == HazardKind.nearMiss
              ? l10n.hzSubtitleNearMiss
              : l10n.hzSubtitleHazard,
          icon: category?.icon ?? Icons.add_alert,
          color: category?.color ?? AppColors.hazards,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (errorMessage != null) ...[
          _ErrorBanner(message: errorMessage!),
          const SizedBox(height: AppSpacing.md),
        ],
        Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FormSection(
                title: l10n.commonSite,
                icon: Icons.location_city,
                color: AppColors.projects,
                child: siteSection,
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionPlan,
                icon: Icons.menu_book,
                color: AppColors.learning,
                child: planHazardSection,
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionWhatHappened,
                icon: kind.icon,
                color: kind.color,
                child: Row(
                  children: [
                    for (final option in HazardKind.values) ...[
                      if (option != HazardKind.values.first)
                        const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: _KindTile(
                          kind: option,
                          selected: kind == option,
                          onTap: () => onKindSelected(option),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const _IncidentLink(),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionCategory,
                icon: Icons.category,
                color: category?.color ?? AppColors.hazards,
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final option in HazardCategory.values)
                      _CategoryTile(
                        category: option,
                        selected: category == option,
                        onTap: () => onCategorySelected(option),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionDescription,
                icon: Icons.edit_note,
                color: AppColors.meetings,
                child: TextFormField(
                  controller: descriptionController,
                  minLines: 3,
                  maxLines: 5,
                  decoration: InputDecoration(
                    hintText: kind == HazardKind.nearMiss
                        ? l10n.hzHintNearMiss
                        : l10n.hzHintHazard,
                    border: const OutlineInputBorder(),
                  ),
                  autofillHints: const [],
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? l10n.hzDescriptionRequired
                      : null,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionLocation,
                icon: Icons.place,
                color: AppColors.projects,
                child: TextFormField(
                  controller: locationController,
                  decoration: InputDecoration(
                    hintText: l10n.hzLocationHint,
                    border: const OutlineInputBorder(),
                  ),
                  autofillHints: const [],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: l10n.hzSectionPhoto,
                icon: Icons.photo_camera,
                color: AppColors.analytics,
                child: _PhotoPicker(
                  photoBytes: photoBytes,
                  isPicking: isPickingPhoto,
                  onPick: onPickPhoto,
                  onRemove: onRemovePhoto,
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
              backgroundColor: category?.color ?? AppColors.hazards,
              foregroundColor: AppColors.onColor(
                category?.color ?? AppColors.hazards,
              ),
            ),
            onPressed: isSubmitting ? null : onSubmit,
            child: isSubmitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.hzSubmit),
          ),
        ),
      ],
    );
  }
}

/// The way out to [ReportIncidentScreen] for something that ACTUALLY
/// happened — someone hurt, something damaged — which is not a hazard or a
/// near-miss and needs its own fields.
class _IncidentLink extends StatelessWidget {
  const _IncidentLink();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.stop.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.stop),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context, rootNavigator: true).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ReportIncidentScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              const Text('🤕', style: TextStyle(fontSize: 28)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  context.l10n.hzIncidentLink,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.stop),
            ],
          ),
        ),
      ),
    );
  }
}

/// One of the two large "What happened?" choices on the report form — the
/// kind's picture and plain-language prompt in its own color, solid when
/// chosen.
class _KindTile extends StatelessWidget {
  const _KindTile({
    required this.kind,
    required this.selected,
    required this.onTap,
  });

  final HazardKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = kind.color;
    return Material(
      color: selected ? color : color.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.md,
            horizontal: AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(kind.emoji, style: const TextStyle(fontSize: 32)),
              const SizedBox(height: 4),
              Text(
                localizedHazardPrompt(context.l10n, kind),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.onColor(color) : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One large category choice on the report form: the hazard's picture and
/// name in its own color, solid when chosen.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final HazardCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = category.color;
    return SizedBox(
      width: 104,
      child: Material(
        color: selected ? color : color.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppSpacing.sm + 2,
              horizontal: AppSpacing.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(category.emoji, style: const TextStyle(fontSize: 28)),
                const SizedBox(height: 4),
                Text(
                  localizedHazardCategory(context.l10n, category),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.onColor(color) : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.photoBytes,
    required this.isPicking,
    required this.onPick,
    required this.onRemove,
  });

  final Uint8List? photoBytes;
  final bool isPicking;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final bytes = photoBytes;
    if (bytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppSpacing.sm),
            child: Image.memory(bytes, height: 160, fit: BoxFit.cover),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.close),
            label: Text(context.l10n.hzRemovePhoto),
          ),
        ],
      );
    }
    return SizedBox(
      height: AppSpacing.minTouchTarget,
      child: OutlinedButton.icon(
        onPressed: isPicking ? null : onPick,
        icon: isPicking
            ? const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.camera_alt_outlined),
        label: Text(context.l10n.hzAddPhoto),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Text(
        message,
        style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.kind, required this.onReportAnother});

  final HazardKind kind;
  final VoidCallback onReportAnother;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
              l10n.hzReportedTitle(localizedHazardKind(l10n, kind)),
              style: AppTextStyles.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.hzThanks,
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: AppSpacing.minTouchTarget,
              child: OutlinedButton(
                onPressed: onReportAnother,
                child: Text(l10n.hzReportAnother),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
