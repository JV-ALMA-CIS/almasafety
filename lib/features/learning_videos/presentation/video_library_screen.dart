import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../authentication/domain/app_role.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/organization.dart';
import '../../organizations/domain/site.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';
import 'video_dialogs.dart';
import 'learning_content_issues_panel.dart';
import '../../work_schedule/data/safety_review_service.dart';

/// The organization whose videos are shown: a member's active one, or —
/// for the Admin, who has no membership — the one they pick.
String? _videoOrganization(SessionController s, String? picked) =>
    s.activeOrganizationId ?? picked;

/// R4 — the safety video library, by site.
///
///  - Admin (content governance): prepares a video for baseline
///    activities, uploads English/Kiswahili files, sends it for in-person
///    review, records the formal decision, publishes and withdraws.
///  - Safety Officer: the same view, read-only.
/// Every rule is the server's (`video_callable.ts`).
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({
    super.key,
    this.service,
    this.siteRepositoryFor,
    this.organizationRepository,
    this.contentIssueService,
  });

  final VideoService? service;

  /// P1 learning-content issues client (injected in tests).
  final SafetyReviewService? contentIssueService;
  final SiteRepository Function(String organizationId)? siteRepositoryFor;
  final OrganizationRepository? organizationRepository;

  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  String? _pickedOrg;
  String? _siteId;
  Future<VideoWorkspace>? _workspace;
  bool _showArchived = false;
  String? _queueOrg;
  Future<List<PreparationItem>>? _queue;

  Future<List<PreparationItem>> _queueFor(String org) {
    if (_queueOrg != org || _queue == null) {
      _queueOrg = org;
      _queue = _service.preparationQueue(org);
    }
    return _queue!;
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final isAdmin = session.profile?.isPlatformAdministrator == true;
    final isOfficer = session.activeMembership?.role == AppRole.safetyOfficer;
    if (!isAdmin && !isOfficer) {
      return const Center(
        child: Text(
          'The video library is managed by the Admin and overseen by the '
          'Safety Officer.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    final org = _videoOrganization(session, _pickedOrg);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: 'Safety Videos',
          subtitle: isAdmin
              ? 'Prepare, review, approve and publish from the Safety Plan'
              : 'Video versions and decisions, read-only',
          icon: Icons.video_library,
          color: AppColors.videos,
        ),
        const SizedBox(height: AppSpacing.sm),
        const Text(
          'Video sources: an uploaded file (MP4/WebM, e.g. a licensed stock '
          'video) or a YouTube link. AI-generated video is not available '
          'until a generation service is approved.',
          key: ValueKey('video-sources-note'),
          style: AppTextStyles.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        if (session.activeOrganizationId == null)
          StreamBuilder<List<Organization>>(
            stream:
                (widget.organizationRepository ??
                        OrganizationRepository(
                          firestoreService: FirestoreService(),
                        ))
                    .watchAll(),
            builder: (context, snapshot) => snapshot.hasError
                ? AsyncErrorView(
                    error: snapshot.error,
                    compact: true,
                    onRetry: () => setState(() {}),
                  )
                : ChoiceList<String>(
                    label: 'Organization',
                    items: [
                      for (final o in snapshot.data ?? const <Organization>[])
                        ChoiceItem(value: o.id, title: o.name),
                    ],
                    selected: _pickedOrg,
                    onChanged: (v) => setState(() {
                      _pickedOrg = v;
                      _siteId = null;
                      _workspace = null;
                    }),
                  ),
          ),
        if (org != null) ...[
          // R4: upcoming scheduled work without suitable published
          // learning — preparation, never a block on the work.
          if (isAdmin) _preparationQueue(org),
          StreamBuilder<List<Site>>(
            stream:
                (widget.siteRepositoryFor?.call(org) ??
                        SiteRepository(
                          firestoreService: FirestoreService(),
                          organizationId: org,
                        ))
                    .watchAll(),
            builder: (context, snapshot) => snapshot.hasError
                ? AsyncErrorView(
                    error: snapshot.error,
                    compact: true,
                    onRetry: () => setState(() {}),
                  )
                : ChoiceList<String>(
                    label: 'Site',
                    items: [
                      for (final s in snapshot.data ?? const <Site>[])
                        ChoiceItem(value: s.id, title: s.name),
                    ],
                    selected: _siteId,
                    onChanged: (v) => setState(() {
                      _siteId = v;
                      _workspace = v == null
                          ? null
                          : _service.workspace(org, v);
                    }),
                  ),
          ),
          if (_workspace != null)
            FutureBuilder<VideoWorkspace>(
              future: _workspace,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AsyncErrorView(
                    error: snapshot.error,
                    compact: true,
                    onRetry: () => setState(() {
                      _workspace = _service.workspace(org, _siteId!);
                    }),
                  );
                }
                final w = snapshot.data;
                if (w == null) return const LinearProgressIndicator();
                return _workspaceView(org, w);
              },
            ),
          // P1: content issues raised in the weekly safety review —
          // content only; the Admin responds, a Safety Officer closes.
          const SizedBox(height: AppSpacing.lg),
          LearningContentIssuesPanel(
            key: ValueKey('issues-$org'),
            organizationId: org,
            service: widget.contentIssueService,
          ),
        ],
      ],
    );
  }

  Widget _preparationQueue(String org) => FutureBuilder<List<PreparationItem>>(
    future: _queueFor(org),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AsyncErrorView(
          error: snapshot.error,
          compact: true,
          onRetry: () => setState(() => _queue = null),
        );
      }
      final items = snapshot.data;
      if (items == null) return const LinearProgressIndicator();
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: AccentCard(
          key: const ValueKey('preparation-queue'),
          color: items.isEmpty ? AppColors.success : AppColors.warning,
          icon: Icons.event_note,
          title: items.isEmpty
              ? 'Upcoming work has its learning ready'
              : 'Learning to prepare for upcoming work (${items.length})',
          body: items.isEmpty
              ? 'Every activity scheduled this week and next has a '
                    'published video in English and Kiswahili.'
              : 'Scheduled this week or next without a suitable published '
                    'video. The work is not blocked: a Foreman or Safety '
                    'Officer can brief in person meanwhile.',
          details: [
            for (final i in items)
              AccentDetail(
                icon: i.state == 'languageGap'
                    ? Icons.translate
                    : Icons.video_call,
                text:
                    '${i.activityName} · ${i.siteName} — ${i.stateLabel}. '
                    '${i.whenLabel}; ${i.peopleCount} '
                    '${i.peopleCount == 1 ? 'person' : 'people'}.',
              ),
          ],
        ),
      );
    },
  );

  Widget _workspaceView(String org, VideoWorkspace w) {
    if (!w.hasBaseline) {
      return const Text(
        'This site has no published Safety Plan baseline yet.',
        style: AppTextStyles.bodyMedium,
      );
    }
    final candidates = w.activities
        .where((a) => a.videoId == null && a.cannotPrepare == null)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Baseline v${w.baselineVersionNumber}',
          style: AppTextStyles.bodyMedium,
        ),
        ChoiceList<bool>(
          label: 'Show',
          items: [
            ChoiceItem(
              value: false,
              title: 'Active videos',
              subtitle:
                  '${w.videos.where((v) => !v.archived).length} in the library',
            ),
            ChoiceItem(
              value: true,
              title: 'Archived videos',
              subtitle:
                  '${w.videos.where((v) => v.archived).length} kept with '
                  'their history',
            ),
          ],
          selected: _showArchived,
          onChanged: (v) => setState(() => _showArchived = v ?? false),
        ),
        if (w.canManage && candidates.isNotEmpty && !_showArchived)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: ElevatedButton.icon(
              onPressed: () => _create(org, w, candidates),
              icon: const Icon(Icons.add),
              label: const Text('Prepare a video'),
            ),
          ),
        for (final v in w.videos.where((v) => v.archived == _showArchived))
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AccentCard(
              color: v.archived
                  ? AppColors.textSecondary
                  : v.reviewRequired
                  ? AppColors.stop
                  : v.publishedVersionNumber != null
                  ? AppColors.success
                  : AppColors.warning,
              icon: Icons.ondemand_video,
              title: v.title,
              onTap: () => Navigator.of(context)
                  .push(
                    MaterialPageRoute<void>(
                      builder: (_) => VideoDetailScreen(
                        organizationId: org,
                        videoId: v.videoId,
                        service: _service,
                      ),
                    ),
                  )
                  .then((_) {
                    if (mounted) {
                      setState(() {
                        _workspace = _service.workspace(org, w.siteId);
                        _queue = null;
                      });
                    }
                  }),
              badges: [
                AccentBadge(
                  label: v.publishedVersionNumber == null
                      ? 'Not published'
                      : 'Published v${v.publishedVersionNumber} '
                            '(${v.publishedLanguages.map((l) => videoLanguageNames[l]).join(', ')})',
                  color: v.publishedVersionNumber == null
                      ? AppColors.warning
                      : AppColors.success,
                ),
                if (v.latestStatus != 'published')
                  AccentBadge(
                    label:
                        'v${v.latestVersionNumber}: '
                        '${videoStatusLabel(v.latestStatus)}',
                    color: AppColors.videos,
                  ),
                if (v.reviewRequired)
                  AccentBadge(
                    label:
                        'Plan changed (v${v.reviewRequiredBaselineVersion}) — '
                        'needs a new version',
                    color: AppColors.stop,
                  ),
                if (v.archived)
                  const AccentBadge(
                    label: 'Archived',
                    color: AppColors.textSecondary,
                  ),
              ],
              details: [
                AccentDetail(
                  icon: Icons.engineering,
                  text: v.activityNames.join(', '),
                ),
                if (v.archived)
                  AccentDetail(
                    icon: Icons.archive,
                    text: 'Archived: ${v.archivedReason}',
                  ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        const Text('Activities', style: AppTextStyles.titleLarge),
        for (final a in w.activities)
          ListTile(
            leading: Icon(
              a.videoId != null
                  ? Icons.ondemand_video
                  : a.cannotPrepare != null
                  ? Icons.block
                  : Icons.hourglass_empty,
            ),
            title: Text(a.name),
            subtitle: Text(
              a.videoId != null
                  ? 'Has a video'
                  : a.cannotPrepare ?? 'No video yet',
            ),
          ),
      ],
    );
  }

  Future<void> _create(
    String org,
    VideoWorkspace w,
    List<WorkspaceActivity> candidates,
  ) async {
    final form = await showCreateVideoForm(context, candidates);
    if (form == null) return;
    try {
      await _service.createVideo(org, w.siteId, form.title, form.activityIds);
      if (!mounted) return;
      _toast(
        'Prepared. Add the description and objectives, and upload the '
        'English and/or Kiswahili file next.',
      );
      setState(() {
        _workspace = _service.workspace(org, w.siteId);
        _queue = null;
      });
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    }
  }
}

/// One video: its versions, brief, files, decision and history, with the
/// Admin's actions for the latest version.
class VideoDetailScreen extends StatefulWidget {
  const VideoDetailScreen({
    super.key,
    required this.organizationId,
    required this.videoId,
    this.service,
  });

  final String organizationId;
  final String videoId;
  final VideoService? service;

  @override
  State<VideoDetailScreen> createState() => _VideoDetailScreenState();
}

class _VideoDetailScreenState extends State<VideoDetailScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  late Future<VideoDetail> _detail = _service.detail(
    widget.organizationId,
    widget.videoId,
  );
  double? _progress;
  bool _busy = false;

  String get _org => widget.organizationId;

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(String done, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _toast(done);
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _detail = _service.detail(_org, widget.videoId);
        });
      }
    }
  }

  Future<void> _upload(VideoVersionView v, String language) async {
    final picked = await pickVideoFile(context, language);
    if (picked == null) return;
    await _run('${videoLanguageNames[language]} video uploaded.', () {
      setState(() => _progress = 0);
      return _service.uploadFile(
        organizationId: _org,
        videoId: widget.videoId,
        versionId: v.versionId,
        language: language,
        fileName: picked.fileName,
        contentType: picked.contentType,
        bytes: picked.bytes,
        durationSeconds: picked.durationSeconds,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
    });
  }

  Future<void> _link(VideoVersionView v, String language) async {
    final picked = await pickYouTubeLink(context, language);
    if (picked == null) return;
    await _run(
      '${videoLanguageNames[language]} YouTube link added.',
      () => _service.attachLink(
        organizationId: _org,
        videoId: widget.videoId,
        versionId: v.versionId,
        language: language,
        url: picked.url,
        durationSeconds: picked.durationSeconds,
        usagePermitted: true,
      ),
    );
  }

  Future<void> _details(VideoVersionView v) async {
    final form = await showVersionDetailsForm(context, v);
    if (form == null) return;
    await _run(
      'Details saved.',
      () => _service.setVersionDetails(
        organizationId: _org,
        videoId: widget.videoId,
        versionId: v.versionId,
        description: form.description,
        learningObjectives: form.objectives,
      ),
    );
  }

  Future<void> _archive(VideoSummary video) async {
    final restore = video.archived;
    final reason = await promptForText(
      context,
      title: restore ? 'Restore to the library' : 'Archive this video',
      label: 'Reason',
      action: restore ? 'Restore' : 'Archive',
    );
    if (reason == null) return;
    await _run(
      restore
          ? 'Restored to the active library.'
          : 'Archived. Its versions and history are kept.',
      () => restore
          ? _service.restore(_org, widget.videoId, reason)
          : _service.archive(_org, widget.videoId, reason),
    );
  }

  Future<void> _decide(VideoVersionView v) async {
    final form = await showDecisionForm(context, v);
    if (form == null) return;
    await _run(
      form.approve ? 'Approval recorded.' : 'Rejection recorded.',
      () => _service.recordDecision(
        organizationId: _org,
        videoId: widget.videoId,
        versionId: v.versionId,
        versionNumber: v.versionNumber,
        approve: form.approve,
        reviewerName: form.reviewerName,
        capacity: form.capacity,
        reviewedAt: form.reviewedAt,
        rejectionReason: form.rejectionReason,
        note: form.note,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Safety video')),
    body: FutureBuilder<VideoDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Center(
            child: Text(
              e is AppException ? e.message : 'Could not load the video.',
            ),
          );
        }
        final d = snapshot.data;
        if (d == null) return const LinearProgressIndicator();
        final latest = d.versions.isEmpty ? null : d.versions.first;
        final finished =
            latest == null ||
            const [
              'published',
              'superseded',
              'rejected',
              'withdrawn',
            ].contains(latest.status);
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: d.video.title,
              subtitle: d.video.activityNames.join(', '),
              icon: Icons.ondemand_video,
              color: AppColors.videos,
            ),
            if (d.video.reviewRequired)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: AccentCard(
                  color: AppColors.stop,
                  icon: Icons.sync_problem,
                  title: 'The Safety Plan changed this content',
                  body:
                      'A newer baseline changed the hazards or controls this '
                      'video teaches. Prepare a new version; people on the '
                      'changed activity need a new briefing.',
                ),
              ),
            if (d.video.archived)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AccentCard(
                  color: AppColors.textSecondary,
                  icon: Icons.archive,
                  title: 'Archived',
                  body:
                      '${d.video.archivedReason}. Out of the active library; '
                      'every version, decision and history entry is kept.',
                ),
              ),
            if (_progress != null) LinearProgressIndicator(value: _progress),
            if (d.canManage &&
                (d.video.archived ||
                    (finished && d.video.publishedVersionNumber == null)))
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _archive(d.video),
                  icon: Icon(
                    d.video.archived ? Icons.unarchive : Icons.archive,
                  ),
                  label: Text(
                    d.video.archived ? 'Restore to the library' : 'Archive',
                  ),
                ),
              ),
            if (d.canManage && finished && !d.video.archived)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          'New version prepared from the current plan.',
                          () => _service.createVersion(_org, widget.videoId),
                        ),
                  icon: const Icon(Icons.add),
                  label: const Text('New version'),
                ),
              ),
            for (final v in d.versions) _versionCard(d, v, v == latest),
            const SizedBox(height: AppSpacing.md),
            const Text('History', style: AppTextStyles.titleLarge),
            for (final h in d.history)
              ListTile(
                dense: true,
                title: Text('${h['kind']}'),
                subtitle: Text(
                  '${h['at'] ?? ''} · ${d.nameOf(h['actorUid'] as String?)}',
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _versionCard(VideoDetail d, VideoVersionView v, bool latest) {
    final manage = d.canManage && !_busy;
    final decision = v.decision;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AccentCard(
        color: switch (v.status) {
          'published' => AppColors.success,
          'rejected' || 'withdrawn' => AppColors.stop,
          'superseded' => AppColors.primaryBright,
          _ => AppColors.warning,
        },
        icon: Icons.layers,
        title: 'Version ${v.versionNumber}',
        dimmed: !latest && v.status != 'published',
        badges: [
          AccentBadge(
            label: videoStatusLabel(v.status),
            color: AppColors.videos,
          ),
          if (v.briefBaselineVersionNumber != null)
            AccentBadge(
              label: 'Briefed from plan v${v.briefBaselineVersionNumber}',
              color: AppColors.riskAssessments,
            ),
        ],
        details: [
          AccentDetail(
            icon: Icons.description,
            text: v.description == null || v.description!.isEmpty
                ? 'No description yet'
                : v.description!,
          ),
          for (final o in v.learningObjectives)
            AccentDetail(icon: Icons.flag, text: 'Objective: $o'),
          for (final lang in videoLanguages)
            AccentDetail(
              icon: Icons.translate,
              text: v.files[lang] == null
                  ? '${videoLanguageNames[lang]}: no video'
                  : v.files[lang]!.isLink
                  ? '${videoLanguageNames[lang]}: YouTube link '
                        '${v.files[lang]!.url} '
                        '(${v.files[lang]!.durationSeconds} s)'
                  : '${videoLanguageNames[lang]}: uploaded file '
                        '${v.files[lang]!.fileName} '
                        '(${v.files[lang]!.durationSeconds} s)',
            ),
          for (final a in v.activities) ...[
            AccentDetail(
              icon: Icons.engineering,
              text: 'Activity: ${a['name']}',
            ),
            for (final aha in (a['ahas'] as List?) ?? const [])
              if (aha is Map)
                for (final h in (aha['hazards'] as List?) ?? const [])
                  if (h is Map)
                    AccentDetail(
                      icon: Icons.warning_amber,
                      text:
                          'Hazard: ${h['description']} — controls: '
                          '${((h['controls'] as List?) ?? const []).map((c) => (c as Map)['description']).join('; ')}',
                    ),
            AccentDetail(
              icon: Icons.menu_book,
              text:
                  '${((a['citations'] as List?) ?? const []).length} source '
                  'citations from the approved plan',
            ),
          ],
          if (decision != null)
            AccentDetail(
              icon: decision.decision == 'approved'
                  ? Icons.verified
                  : Icons.cancel,
              text:
                  '${decision.decision == 'approved' ? 'Approved' : 'Rejected'} '
                  'by ${d.nameOf(decision.decidedBy)} after in-person review '
                  'by ${decision.reviewerName} (${decision.capacityLabel}) on '
                  '${decision.reviewedAt}'
                  '${decision.rejectionReason == null ? '' : ' — ${decision.rejectionReason}'}',
            ),
          if (v.withdrawalReason != null)
            AccentDetail(
              icon: Icons.block,
              text: 'Withdrawn: ${v.withdrawalReason}',
            ),
        ],
        actions: [
          if (manage && v.status == 'draft') ...[
            TextButton(
              onPressed: () => _details(v),
              child: Text(
                v.hasDetails
                    ? 'Edit description and objectives'
                    : 'Add description and objectives',
              ),
            ),
            for (final lang in videoLanguages) ...[
              TextButton(
                onPressed: () => _upload(v, lang),
                child: Text(
                  '${v.files[lang] == null ? 'Upload' : 'Replace with'} '
                  '${videoLanguageNames[lang]} file',
                ),
              ),
              TextButton(
                key: ValueKey('add-link-$lang'),
                onPressed: () => _link(v, lang),
                child: Text(
                  '${v.files[lang] == null ? 'Add' : 'Replace with'} '
                  '${videoLanguageNames[lang]} YouTube link',
                ),
              ),
            ],
            if (v.files.isNotEmpty && v.hasDetails)
              ElevatedButton(
                onPressed: () => _run(
                  'Sent for in-person review.',
                  () => _service.submitForReview(
                    _org,
                    widget.videoId,
                    v.versionId,
                  ),
                ),
                child: const Text('Send for in-person review'),
              ),
          ],
          if (manage && v.status == 'inReview')
            ElevatedButton(
              onPressed: () => _decide(v),
              child: const Text('Record decision'),
            ),
          if (manage && v.status == 'approved')
            ElevatedButton(
              onPressed: () => _run(
                'Published.',
                () => _service.publish(_org, widget.videoId, v.versionId),
              ),
              child: const Text('Publish'),
            ),
          if (manage && (v.status == 'published' || v.status == 'superseded'))
            TextButton(
              onPressed: () async {
                final reason = await promptForText(
                  context,
                  title: 'Withdraw version ${v.versionNumber}',
                  label: 'Reason (e.g. a factual safety error)',
                  action: 'Withdraw',
                );
                if (reason == null) return;
                await _run(
                  'Withdrawn. Briefings it met are outstanding again.',
                  () => _service.withdraw(
                    _org,
                    widget.videoId,
                    v.versionId,
                    reason,
                  ),
                );
              },
              child: const Text('Withdraw'),
            ),
        ],
      ),
    );
  }
}
