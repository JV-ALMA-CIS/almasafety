import 'dart:typed_data';

import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';

import 'inspection_pdf.dart';
import '../../../core/reports/report_context.dart';
import '../../../core/reports/print_report_button.dart';
import '../../../core/reports/pdf_report.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../../core/widgets/project_site_picker.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/organization_record_status.dart';
import '../../organizations/domain/site.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../data/inspection_repository.dart';
import '../data/inspection_service.dart';
import '../domain/inspection.dart';
import 'deficiency_log_screen.dart';
import 'inspection_run_screen.dart';
import 'inspection_style.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../core/widgets/async_error_view.dart';

/// The "Inspections" page — the Safety Plan's daily site inspections and
/// weekly HSE walk-downs (Section 7).
///
/// For Foremen (their own sites) and Site Managers/Admins (every site):
/// start an inspection, resume your own in-progress ones, and see recent
/// results. Site Managers/Admins also sign off submitted inspections (the
/// Safety Manager's review — never their own), manage the checklists, and
/// open the Deficiency Log.
class InspectionsScreen extends StatefulWidget {
  const InspectionsScreen({
    super.key,
    this.repository,
    this.service,
    this.siteRepository,
    this.projectRepository,
  });

  /// Injected in tests.
  final InspectionRepository? repository;
  final InspectionService? service;
  final SiteRepository? siteRepository;

  /// Project-first start picker source; injected in tests.
  final ProjectRepository? projectRepository;

  @override
  State<InspectionsScreen> createState() => _InspectionsScreenState();
}

class _InspectionsScreenState extends State<InspectionsScreen> {
  InspectionRepository? _repository;
  late final InspectionService _service = widget.service ?? InspectionService();
  String? _errorMessage;
  int _attempt = 0;

  InspectionRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    return _repository =
        widget.repository ??
        InspectionRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
  }

  Future<void> _start(String organizationId) async {
    final repository = _repositoryFor(organizationId);
    final id = await Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        builder: (_) => _StartInspectionScreen(
          organizationId: organizationId,
          service: _service,
          siteRepository: widget.siteRepository,
          projectRepository: widget.projectRepository,
        ),
      ),
    );
    if (id == null || !mounted) return;
    await _openRun(organizationId, id, repository);
  }

  Future<void> _openRun(
    String organizationId,
    String inspectionId,
    InspectionRepository repository,
  ) async {
    final submitted = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute(
            builder: (_) => InspectionRunScreen(
              organizationId: organizationId,
              inspectionId: inspectionId,
              repository: repository,
              service: _service,
            ),
          ),
        );
    if (submitted == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.inspSubmittedSnack)));
    }
  }

  void _openDetail(
    String organizationId,
    Inspection inspection,
    bool canSignOff,
  ) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => InspectionDetailScreen(
          organizationId: organizationId,
          inspectionId: inspection.id,
          repository: _repositoryFor(organizationId),
          service: _service,
          canSignOff: canSignOff,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final organizationId = session.activeOrganizationId;
    final uid = session.profile?.uid;
    final role = session.activeMembership?.role;
    final isPlatformAdmin = session.profile?.isPlatformAdministrator ?? false;
    final isManager =
        isPlatformAdmin || role == AppRole.admin || role == AppRole.siteManager;
    final isForeman = role == AppRole.foreman;
    // A Safety Officer sees every inspection AND writes their own
    // free-form inspections (title, sections and subsections typed by
    // the inspector — there is no predefined checklist any more).
    final isOfficer = role == AppRole.safetyOfficer;
    final readOnly = session.isSafetyOversightReadOnly && !isOfficer;
    final canStart = isManager || isForeman || isOfficer;
    final seesAll = isManager || isOfficer || readOnly;
    // Independent sign-off: a Site Manager or the Safety Officer, never the
    // inspector. With one Site Manager, the Safety Officer signs off theirs.
    final signsOff = isManager || isOfficer;
    final mySiteIds = session.activeMembership?.siteIds ?? const <String>[];
    final l10n = context.l10n;

    if (organizationId == null || uid == null || !canStart) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.inspUnavailable,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final repository = _repositoryFor(organizationId);
    return LiveStreamBuilder<List<Inspection>>(
      streamKey: (organizationId, _attempt, seesAll, mySiteIds.join(',')),
      // PHASE 3: a Foreman's read is limited to their own sites.
      stream: () =>
          repository.watchInspections(siteIds: seesAll ? null : mySiteIds),
      builder: (context, snapshot) {
        final all = [
          for (final inspection in snapshot.data ?? const <Inspection>[])
            if (seesAll || mySiteIds.contains(inspection.siteId)) inspection,
        ];
        final mine = all
            .where(
              (i) =>
                  i.inspectorUid == uid &&
                  i.status == InspectionStatus.inProgress,
            )
            .toList();
        final toSignOff = all
            .where((i) => i.status == InspectionStatus.submitted)
            .toList();
        final recent = all
            .where((i) => i.status != InspectionStatus.inProgress)
            .take(20)
            .toList();
        final loading =
            snapshot.connectionState == ConnectionState.waiting &&
            snapshot.data == null;

        return Scaffold(
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              96,
            ),
            children: [
              FeatureHeader(
                title: l10n.navInspections,
                subtitle: l10n.inspSubtitle,
                icon: Icons.fact_check,
                color: AppColors.inspections,
                chips: [
                  FeatureChip(
                    icon: Icons.edit_note,
                    label: l10n.inspInProgressCount(mine.length),
                  ),
                  FeatureChip(
                    icon: Icons.hourglass_top,
                    label: l10n.inspAwaitingCount(toSignOff.length),
                  ),
                ],
              ),
              if (seesAll) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.of(context, rootNavigator: true).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DeficiencyLogScreen(
                                organizationId: organizationId,
                              ),
                            ),
                          ),
                      icon: const Icon(Icons.list_alt),
                      label: Text(l10n.inspDeficiencyLog),
                    ),
                  ],
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.md),
                AuthErrorBanner(message: _errorMessage!),
              ],
              if (canStart) ...[
                const SizedBox(height: AppSpacing.md),
                Text(l10n.inspPlanNote, style: AppTextStyles.bodyMedium),
              ],
              if (snapshot.hasError) ...[
                const SizedBox(height: AppSpacing.md),
                AsyncErrorView(
                  error: snapshot.error,
                  onRetry: () => setState(() => _attempt++),
                ),
              ],
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (mine.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                FeatureSectionTitle(
                  title: l10n.inspYourInProgress,
                  icon: Icons.edit_note,
                  color: AppColors.warning,
                  count: mine.length,
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final inspection in mine) ...[
                  InspectionCard(
                    inspection: inspection,
                    action: l10n.inspContinue,
                    onTap: () =>
                        _openRun(organizationId, inspection.id, repository),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
              if (toSignOff.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                FeatureSectionTitle(
                  title: l10n.inspectionStatusSubmitted,
                  icon: Icons.hourglass_top,
                  color: AppColors.analytics,
                  count: toSignOff.length,
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final inspection in toSignOff) ...[
                  InspectionCard(
                    inspection: inspection,
                    action: signsOff && inspection.inspectorUid != uid
                        ? l10n.inspReviewSignOff
                        : null,
                    onTap: () => _openDetail(
                      organizationId,
                      inspection,
                      signsOff && inspection.inspectorUid != uid,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
              const SizedBox(height: AppSpacing.md),
              FeatureSectionTitle(
                title: l10n.inspRecent,
                icon: Icons.history,
                color: AppColors.inspections,
                count: recent.length,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (!loading && recent.isEmpty)
                Text(l10n.inspNoneYet, style: AppTextStyles.bodyMedium),
              for (final inspection in recent) ...[
                InspectionCard(
                  inspection: inspection,
                  onTap: () => _openDetail(
                    organizationId,
                    inspection,
                    signsOff && inspection.inspectorUid != uid,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
          ),
          floatingActionButton: canStart
              ? FloatingActionButton.extended(
                  heroTag: 'start-inspection',
                  backgroundColor: AppColors.inspections,
                  foregroundColor: Colors.white,
                  onPressed: () => _start(organizationId),
                  icon: const Icon(Icons.playlist_add_check),
                  label: Text(l10n.inspStartInspection),
                )
              : null,
        );
      },
    );
  }
}

/// One inspection in a list: checklist, site, who and when, status and
/// score.
class InspectionCard extends StatelessWidget {
  const InspectionCard({
    super.key,
    required this.inspection,
    this.onTap,
    this.action,
  });

  final Inspection inspection;
  final VoidCallback? onTap;

  /// A button label, e.g. "Continue" or "Review & sign off".
  final String? action;

  @override
  Widget build(BuildContext context) {
    final inProgress = inspection.status == InspectionStatus.inProgress;
    final l10n = context.l10n;
    return AccentCard(
      color: inspection.kind.color,
      icon: inspection.kind.icon,
      title: inspection.templateName,
      onTap: onTap,
      badges: [
        AccentBadge(
          label: localizedInspectionStatus(l10n, inspection.status),
          color: inspection.status.color,
        ),
        if (!inProgress && inspection.notOkCount > 0)
          AccentBadge(
            label: l10n.inspDeficiencyCount(inspection.notOkCount),
            color: AppColors.stop,
          ),
      ],
      details: [
        AccentDetail(
          icon: Icons.location_city,
          text: inspection.siteName ?? l10n.commonSite,
        ),
        AccentDetail(
          icon: Icons.person_outline,
          text:
              '${inspection.inspectorName ?? l10n.inspInspector} · '
              '${formatInspectionDate(inspection.submittedAt ?? inspection.startedAt)}',
        ),
        AccentDetail(
          icon: Icons.checklist,
          text: inProgress
              ? l10n.inspAnswered(
                  inspection.answeredCount,
                  inspection.items.length,
                )
              : l10n.inspScore(
                  inspection.okCount,
                  inspection.notOkCount,
                  inspection.naCount,
                ),
        ),
        if (inspection.signedOffByName != null)
          AccentDetail(
            icon: Icons.verified,
            text: l10n.inspSignedOffBy(inspection.signedOffByName!),
          ),
      ],
      actions: [
        if (action != null)
          AccentButton(
            label: action!,
            icon: inProgress ? Icons.play_arrow : Icons.verified,
            color: AppColors.inspections,
            onPressed: onTap,
          ),
      ],
    );
  }
}

/// Picks the site, then opens the free-form builder where the inspector
/// types the inspection's title, sections and subsections.
class _StartInspectionScreen extends StatefulWidget {
  const _StartInspectionScreen({
    required this.organizationId,
    required this.service,
    this.siteRepository,
    this.projectRepository,
  });

  final String organizationId;
  final InspectionService service;
  final SiteRepository? siteRepository;

  /// Project-first picker source; injected in tests.
  final ProjectRepository? projectRepository;

  @override
  State<_StartInspectionScreen> createState() => _StartInspectionScreenState();
}

class _StartInspectionScreenState extends State<_StartInspectionScreen> {
  String? _siteId;
  late final Stream<List<Site>> _sites = _watch();

  Stream<List<Site>> _watch() {
    try {
      final repository =
          widget.siteRepository ??
          SiteRepository(
            firestoreService: FirestoreService(),
            organizationId: widget.organizationId,
          );
      final session = context.read<SessionController>();
      // A Safety Officer inspects any site (null = all); everyone
      // else only their assigned sites — see reportableSiteIds.
      final siteIds =
          session.activeMembership?.role == AppRole.safetyOfficer
              ? null
              : reportableSiteIds(
                  isPlatformAdministrator:
                      session.profile?.isPlatformAdministrator ?? false,
                  role: session.activeMembership?.role,
                  assignedSiteIds:
                      session.activeMembership?.siteIds ?? const [],
                );
      return siteIds == null
          ? repository.watchAll()
          : repository.watchByIds(siteIds);
    } on Object catch (e) {
      return Stream.error(e);
    }
  }

  Future<void> _start() async {
    final siteId = _siteId;
    if (siteId == null) return;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _CreateInspectionScreen(
          organizationId: widget.organizationId,
          siteId: siteId,
          service: widget.service,
        ),
      ),
    );
    if (id != null && mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.inspStartPageTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: l10n.inspStartHeader,
            subtitle: l10n.inspStartSubtitle,
            icon: Icons.playlist_add_check,
            color: AppColors.inspections,
          ),
          const SizedBox(height: AppSpacing.md),
          // Project first: pick the project once; a single-site
          // project needs no site choice at all.
          StreamBuilder<List<Site>>(
            stream: _sites,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  l10n.siteLoadFailed,
                  style: AppTextStyles.bodyMedium,
                );
              }
              final sites =
                  [
                    for (final site in snapshot.data ?? const <Site>[])
                      if (site.status ==
                              OrganizationRecordStatus.active ||
                          site.id == _siteId)
                        site,
                  ]..sort(
                    (a, b) =>
                        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  );
              if (snapshot.connectionState == ConnectionState.waiting &&
                  sites.isEmpty) {
                return const LinearProgressIndicator();
              }
              if (sites.isEmpty) {
                return Text(
                  l10n.siteNoneToReport,
                  style: AppTextStyles.bodyMedium,
                );
              }
              return ProjectSitePicker(
                organizationId: widget.organizationId,
                uid: session.profile?.uid ?? '',
                sites: sites,
                selectedSiteId: _siteId,
                projectRepository:
                    widget.projectRepository ??
                    (Firebase.apps.isEmpty
                        ? null
                        : ProjectRepository(
                            firestoreService: FirestoreService(),
                            organizationId: widget.organizationId,
                          )),
                onSiteChanged: (id) => setState(() => _siteId = id),
              );
            },
          ),
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            height: AppSpacing.minTouchTarget,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.inspections,
                foregroundColor: Colors.white,
              ),
              onPressed: _siteId == null ? null : _start,
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.inspStart),
            ),
          ),
        ],
      ),
    );
  }
}

/// One typed section of a free-form inspection: a title plus the
/// subsections typed under it.
class _SectionDraft {
  final titleCtrl = TextEditingController();
  final pointCtrl = TextEditingController();
  final points = <String>[];

  void dispose() {
    titleCtrl.dispose();
    pointCtrl.dispose();
  }
}

/// One picked-but-not-yet-uploaded attachment file.
typedef _PendingInspectionFile =
    ({String name, Uint8List bytes, String contentType});

/// The free-form builder: the inspector types the inspection title and
/// its sections/subsections (no predefined checklist — a topic like
/// scaffolding has several subsections to write out), optionally
/// attaches scans/photos, then creates the inspection and lands in the
/// run screen to answer each subsection OK / Not OK / N/A.
class _CreateInspectionScreen extends StatefulWidget {
  const _CreateInspectionScreen({
    required this.organizationId,
    required this.siteId,
    required this.service,
  });

  final String organizationId;
  final String siteId;
  final InspectionService service;

  @override
  State<_CreateInspectionScreen> createState() =>
      _CreateInspectionScreenState();
}

class _CreateInspectionScreenState extends State<_CreateInspectionScreen> {
  final _titleCtrl = TextEditingController();
  final _sections = <_SectionDraft>[_SectionDraft()];
  final _pendingFiles = <_PendingInspectionFile>[];
  bool _isCreating = false;
  String? _errorMessage;

  static const _maxAttachmentBytes = 10 * 1024 * 1024;

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final draft in _sections) {
      draft.dispose();
    }
    super.dispose();
  }

  void _addPoint(_SectionDraft draft) {
    final text = draft.pointCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      draft.points.add(text);
      draft.pointCtrl.clear();
    });
  }

  Future<void> _pickFiles() async {
    final l10n = context.l10n;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
      allowMultiple: true,
    );
    if (result == null || !mounted) return;
    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null) continue;
      if (bytes.length > _maxAttachmentBytes) {
        setState(() => _errorMessage = l10n.smAttachmentTooLarge);
        continue;
      }
      final ext = (file.extension ?? '').toLowerCase();
      final contentType = switch (ext) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        _ => 'image/jpeg',
      };
      setState(
        () => _pendingFiles.add((
          name: file.name,
          bytes: bytes,
          contentType: contentType,
        )),
      );
    }
  }

  Future<void> _create() async {
    final l10n = context.l10n;
    final title = _titleCtrl.text.trim();
    final sections = <({String title, List<String> points})>[];
    for (final draft in _sections) {
      final sectionTitle = draft.titleCtrl.text.trim();
      if (sectionTitle.isEmpty || draft.points.isEmpty) {
        setState(
          () => _errorMessage =
              '${l10n.inspSection}: $sectionTitle — ${l10n.fdSubsections}',
        );
        return;
      }
      sections.add((title: sectionTitle, points: [...draft.points]));
    }
    if (title.isEmpty || sections.isEmpty) {
      setState(() => _errorMessage = l10n.inspFreeformTitle);
      return;
    }
    setState(() {
      _isCreating = true;
      _errorMessage = null;
    });
    try {
      final inspectionId = widget.service.allocateInspectionId(
        widget.organizationId,
      );
      final attachments = <InspectionAttachment>[];
      if (inspectionId.isNotEmpty) {
        for (final file in _pendingFiles) {
          attachments.add(
            await widget.service.uploadInspectionAttachment(
              organizationId: widget.organizationId,
              inspectionId: inspectionId,
              fileName: file.name,
              bytes: file.bytes,
              contentType: file.contentType,
            ),
          );
        }
      }
      final id = await widget.service.createFreeformInspection(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        title: title,
        sections: sections,
        inspectionId: inspectionId.isEmpty ? null : inspectionId,
        attachments: attachments,
      );
      if (mounted) Navigator.of(context).pop(id);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = localizedError(context.l10n, e));
      }
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.inspStartHeader)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: l10n.inspFreeformTitle,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < _sections.length; i++) ...[
            _sectionEditor(i, _sections[i]),
            const SizedBox(height: AppSpacing.md),
          ],
          OutlinedButton.icon(
            onPressed: () => setState(() => _sections.add(_SectionDraft())),
            icon: const Icon(Icons.add),
            label: Text(l10n.inspAddSection),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.smAttachmentsTitle, style: AppTextStyles.bodyLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.inspAttachmentsHelp, style: AppTextStyles.bodyMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final file in _pendingFiles)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.attach_file),
              title: Text(file.name),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _pendingFiles.remove(file)),
              ),
            ),
          OutlinedButton.icon(
            onPressed: _pickFiles,
            icon: const Icon(Icons.attach_file),
            label: Text(l10n.smAddAttachment),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: AppSpacing.md),
            AuthErrorBanner(message: _errorMessage!),
          ],
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            height: AppSpacing.minTouchTarget,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.inspections,
                foregroundColor: Colors.white,
              ),
              onPressed: _isCreating ? null : _create,
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.inspCreateFreeform),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionEditor(int index, _SectionDraft draft) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: draft.titleCtrl,
                decoration: InputDecoration(
                  labelText: '${l10n.inspSection} ${index + 1}',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (_sections.length > 1)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _sections.removeAt(index);
                  draft.dispose();
                }),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final point in draft.points)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.subdirectory_arrow_right, size: 18),
            title: Text(point),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => draft.points.remove(point)),
            ),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: draft.pointCtrl,
              decoration: InputDecoration(
                labelText: l10n.fdSubsectionHint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _addPoint(draft),
            ),
            TextButton(
              onPressed: () => _addPoint(draft),
              child: Text(l10n.fdAddSubsection),
            ),
          ],
        ),
      ],
    );
  }
}

/// One inspection's result: score, every Not OK with its note and photo,
/// and the full checklist — plus sign-off for the Safety Manager.
class InspectionDetailScreen extends StatefulWidget {
  const InspectionDetailScreen({
    super.key,
    required this.organizationId,
    required this.inspectionId,
    required this.repository,
    required this.canSignOff,
    this.service,
    this.printReport,
  });

  /// Injected in tests; defaults to the device's print window.
  final ReportPrinter? printReport;

  final String organizationId;
  final String inspectionId;
  final InspectionRepository repository;

  /// A Site Manager/Admin who is not the inspector.
  final bool canSignOff;
  final InspectionService? service;

  @override
  State<InspectionDetailScreen> createState() => _InspectionDetailScreenState();
}

class _InspectionDetailScreenState extends State<InspectionDetailScreen> {
  late final InspectionService _service = widget.service ?? InspectionService();
  bool _isSaving = false;
  String? _errorMessage;

  Future<void> _openAttachment(
    BuildContext context,
    InspectionAttachment attachment,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failedText = context.l10n.smOpenAttachmentFailed;
    try {
      final url = await FirebaseStorage.instance
          .ref(attachment.path)
          .getDownloadURL();
      if (!await launchUrlString(url)) {
        messenger.showSnackBar(SnackBar(content: Text(failedText)));
      }
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(failedText)));
    }
  }

  Future<void> _signOff() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const _SignOffDialog(),
    );
    if (note == null) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      await _service.signOff(
        organizationId: widget.organizationId,
        inspectionId: widget.inspectionId,
        note: note.isEmpty ? null : note,
      );
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = localizedError(context.l10n, e));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.inspDetailsTitle)),
      body: LiveStreamBuilder<Inspection?>(
        streamKey: widget.inspectionId,
        stream: () => widget.repository.watchInspection(widget.inspectionId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AsyncErrorView(error: snapshot.error);
          }
          final inspection = snapshot.data;
          if (inspection == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final failed = inspection.items
              .where((i) => i.result == InspectionResult.notOk)
              .toList();
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              FeatureHeader(
                eyebrow: localizedInspectionKind(l10n, inspection.kind),
                title: inspection.templateName,
                subtitle:
                    '${inspection.siteName ?? l10n.commonSite} · '
                    '${inspection.inspectorName ?? l10n.inspInspector} · '
                    '${formatInspectionDate(inspection.submittedAt ?? inspection.startedAt)}',
                icon: inspection.kind.icon,
                color: AppColors.inspections,
                chips: [
                  FeatureChip(
                    icon: inspection.status.icon,
                    label: localizedInspectionStatus(l10n, inspection.status),
                  ),
                  FeatureChip(
                    icon: Icons.check_circle,
                    label: l10n.inspOkCount(inspection.okCount),
                  ),
                  FeatureChip(
                    icon: Icons.cancel,
                    label: l10n.inspNotOkCount(inspection.notOkCount),
                  ),
                  FeatureChip(
                    icon: Icons.remove_circle_outline,
                    label: l10n.inspNaCount(inspection.naCount),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              PrintReportButton(
                onPrint: () async {
                  final organizationName = await organizationNameFor(
                    widget.organizationId,
                  );
                  await (widget.printReport ?? PdfReport.printDocument)(
                    name:
                        '${inspection.templateName} - '
                        '${inspection.siteName ?? 'site'} - '
                        '${PdfReport.date(inspection.submittedAt ?? inspection.startedAt)}',
                    build: (format) => buildInspectionPdf(
                      inspection: inspection,
                      organizationName: organizationName,
                      format: format,
                    ),
                  );
                },
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.md),
                AuthErrorBanner(message: _errorMessage!),
              ],
              if (inspection.signedOffByName != null) ...[
                const SizedBox(height: AppSpacing.md),
                AccentCard(
                  color: AppColors.success,
                  icon: Icons.verified,
                  title: l10n.inspSignedOffBy(inspection.signedOffByName!),
                  body: inspection.signOffNote,
                  details: [
                    AccentDetail(
                      icon: Icons.event,
                      text: formatInspectionDate(inspection.signedOffAt),
                    ),
                  ],
                ),
              ],
              if (widget.canSignOff &&
                  inspection.status == InspectionStatus.submitted) ...[
                const SizedBox(height: AppSpacing.md),
                SizedBox(
                  height: AppSpacing.minTouchTarget,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isSaving ? null : _signOff,
                    icon: const Icon(Icons.verified),
                    label: Text(l10n.inspSignOff),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              FeatureSectionTitle(
                title: l10n.inspDeficiencies,
                icon: Icons.report,
                color: AppColors.stop,
                count: failed.length,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (failed.isEmpty)
                Text(l10n.inspNoDeficiencies, style: AppTextStyles.bodyMedium),
              for (final item in failed) ...[
                AccentCard(
                  color: AppColors.stop,
                  icon: Icons.cancel,
                  title: item.text,
                  body: item.note,
                  details: [
                    AccentDetail(icon: Icons.label_outline, text: item.section),
                    if (item.hazardId != null)
                      AccentDetail(
                        icon: Icons.build_circle_outlined,
                        text: l10n.inspTrackedInHazards,
                      ),
                  ],
                  actions: [
                    if (item.photoUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          item.photoUrl!,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    if (item.hazardId != null)
                      AccentButton(
                        label: l10n.inspOpenHazards,
                        icon: Icons.warning_amber,
                        color: AppColors.hazards,
                        outlined: true,
                        onPressed: () {
                          Navigator.of(context).pop();
                          GoRouter.of(context).go(AppRoutes.hazards);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (inspection.attachments.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                FeatureSectionTitle(
                  title: l10n.smAttachmentsTitle,
                  icon: Icons.attach_file,
                  color: AppColors.inspections,
                  count: inspection.attachments.length,
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final attachment in inspection.attachments)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      attachment.isImage
                          ? Icons.image_outlined
                          : Icons.picture_as_pdf_outlined,
                    ),
                    title: Text(attachment.fileName),
                    onTap: () => _openAttachment(context, attachment),
                  ),
              ],
              const SizedBox(height: AppSpacing.md),
              FeatureSectionTitle(
                title: l10n.inspFullChecklist,
                icon: Icons.checklist,
                color: AppColors.inspections,
                count: inspection.items.length,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final item in inspection.items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Text(
                    item.result?.emoji ?? '·',
                    style: const TextStyle(fontSize: 20),
                  ),
                  title: Text(item.text),
                  subtitle: Text(item.section),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SignOffDialog extends StatefulWidget {
  const _SignOffDialog();

  @override
  State<_SignOffDialog> createState() => _SignOffDialogState();
}

class _SignOffDialogState extends State<_SignOffDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.inspSignOffTitle),
      content: TextField(
        controller: _controller,
        minLines: 1,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: l10n.inspCommentOptional,
          hintText: l10n.inspCommentHint,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.inspSignOff),
        ),
      ],
    );
  }
}

String formatInspectionDate(DateTime? date) {
  if (date == null) return '—';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}
