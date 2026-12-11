import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/organization_scope_selector.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/project_folder_card.dart';
import '../../authentication/domain/app_role.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';
import 'video_dialogs.dart';
import 'video_preview_screen.dart';
import 'learning_content_issues_panel.dart';
import '../../work_schedule/data/safety_review_service.dart';

/// The organization whose videos are shown: a member's active one, or —
/// for the Admin, who has no membership — the one they pick.
String? _videoOrganization(SessionController s, String? picked) =>
    s.activeOrganizationId ?? picked;

String _videoLocation(
  AppLocalizations l10n, {
  String? projectName,
  String? siteName,
}) {
  final labels = [
    projectName,
    siteName,
  ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();
  return labels.isEmpty ? l10n.vidNotLinkedLocation : labels.join(' · ');
}

String _videoLibraryDescription(AppLocalizations l10n, VideoSummary video) {
  final location = _videoLocation(
    l10n,
    projectName: video.projectName,
    siteName: video.siteName,
  );
  final relationship = video.isLinked
      ? l10n.vidLinkedTo(video.activityNames.join(', '))
      : l10n.vidNotLinkedYet;
  return '$location. $relationship';
}

String _videoFolderKey(VideoSummary video) {
  final projectId = video.projectId?.trim();
  if (projectId != null && projectId.isNotEmpty) return 'project:$projectId';
  final projectName = video.projectName?.trim();
  if (projectName != null && projectName.isNotEmpty) {
    return 'name:${projectName.toLowerCase()}';
  }
  return 'unassigned';
}

String _videoFolderTitle(AppLocalizations l10n, List<VideoSummary> videos) {
  final video = videos.first;
  final name = video.projectName?.trim();
  if (name != null && name.isNotEmpty) return name;
  final id = video.projectId?.trim();
  if (id != null && id.isNotEmpty) return l10n.vidProjectId(id);
  return l10n.vidUnassigned;
}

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
    this.projectRepositoryFor,
    this.organizationRepository,
    this.contentIssueService,
  });

  final VideoService? service;

  /// P1 learning-content issues client (injected in tests).
  final SafetyReviewService? contentIssueService;
  final SiteRepository Function(String organizationId)? siteRepositoryFor;
  final ProjectRepository Function(String organizationId)? projectRepositoryFor;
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
  final Map<String, ProjectRepository> _projectRepositories = {};
  final Map<String, SiteRepository> _siteRepositories = {};
  String? _selectedLibraryFolderKey;
  String? _selectedLibraryFolderOrg;

  ProjectRepository _projectsFor(String organizationId) =>
      _projectRepositories.putIfAbsent(
        organizationId,
        () =>
            widget.projectRepositoryFor?.call(organizationId) ??
            ProjectRepository(
              firestoreService: FirestoreService(),
              organizationId: organizationId,
            ),
      );

  SiteRepository _sitesFor(String organizationId) =>
      _siteRepositories.putIfAbsent(
        organizationId,
        () =>
            widget.siteRepositoryFor?.call(organizationId) ??
            SiteRepository(
              firestoreService: FirestoreService(),
              organizationId: organizationId,
            ),
      );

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
      // Site Managers, Foremen and Workers: watch the published videos.
      final org = session.activeOrganizationId;
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: context.l10n.navSafetyVideos,
            subtitle: context.l10n.vidWatchSubtitle,
            icon: Icons.video_library,
            color: AppColors.videos,
          ),
          const SizedBox(height: AppSpacing.md),
          if (org == null)
            Text(context.l10n.vidNoOrg)
          else
            _publishedSection(org),
        ],
      );
    }
    final org = _videoOrganization(session, _pickedOrg);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: context.l10n.navSafetyVideos,
          subtitle: isAdmin
              ? context.l10n.vidAdminSubtitle
              : context.l10n.vidOfficerSubtitle,
          icon: Icons.video_library,
          color: AppColors.videos,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          context.l10n.vidSourcesNote,
          key: ValueKey('video-sources-note'),
          style: AppTextStyles.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        // The Admin has no membership: the platform's one organization
        // (JV ALMA CIS) is chosen automatically; a picker appears only if
        // a second organization ever exists.
        if (session.activeOrganizationId == null)
          OrganizationScopeSelector(
            selectedOrganizationId: _pickedOrg,
            repository: widget.organizationRepository,
            onChanged: (v) => setState(() {
              _pickedOrg = v;
              _siteId = null;
              _workspace = null;
            }),
          ),
        if (org != null) ...[
          _publishedSection(org),
          const SizedBox(height: AppSpacing.md),
          _librarySection(org, isAdmin),
          const SizedBox(height: AppSpacing.md),
          // R4: upcoming scheduled work without suitable published
          // learning — preparation, never a block on the work.
          if (isAdmin) _preparationQueue(org),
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

  Future<List<PublishedVideo>>? _published;
  String? _publishedOrg;

  Future<List<PublishedVideo>> _publishedFor(String org) {
    if (_publishedOrg != org || _published == null) {
      _publishedOrg = org;
      _published = _service.publishedVideos(org);
    }
    return _published!;
  }

  /// The approved videos, each playable in the platform.
  Widget _publishedSection(String org) => FutureBuilder<List<PublishedVideo>>(
    future: _publishedFor(org),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AsyncErrorView(
          error: snapshot.error,
          compact: true,
          onRetry: () => setState(() => _published = null),
        );
      }
      final videos = snapshot.data;
      if (videos == null) return const LinearProgressIndicator();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.l10n.vidPublishedHeading, style: AppTextStyles.label),
          const SizedBox(height: AppSpacing.xs),
          if (videos.isEmpty)
            Text(
              context.l10n.vidNonePublished,
              key: ValueKey('no-published-videos'),
              style: AppTextStyles.bodyMedium,
            ),
          for (final v in videos)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AccentCard(
                key: ValueKey('published-${v.videoId}'),
                color: AppColors.videos,
                icon: Icons.play_circle,
                title: v.title,
                body:
                    '${_videoLocation(context.l10n, projectName: v.projectName, siteName: v.siteName)} · '
                    '${v.activityNames.join(', ')}',
                actions: [
                  for (final l in v.languages)
                    ElevatedButton.icon(
                      key: ValueKey('play-${v.videoId}-${l.language}'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => VideoPreviewScreen(
                            organizationId: org,
                            videoId: v.videoId,
                            versionId: v.versionId,
                            title: v.title,
                            language: l.language,
                            youTubeUrl: l.youTubeUrl,
                            service: _service,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(
                        context.l10n.vidPlay(
                          localizedVideoLanguage(context.l10n, l.language),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );

  Future<List<VideoSummary>>? _library;
  String? _libraryOrg;

  Future<List<VideoSummary>> _libraryFor(String org) {
    if (_libraryOrg != org || _library == null) {
      _libraryOrg = org;
      _library = _service.library(org);
    }
    return _library!;
  }

  /// One flow: title, language and source; then the device's file picker
  /// (or the YouTube link); the upload with its progress; then the video.
  Future<void> _uploadNew(String org) async {
    final l10n = context.l10n;
    final choice = await askNewLibraryVideo(context);
    if (choice == null || !mounted) return;
    // Pick the content BEFORE creating anything: cancelling leaves nothing.
    PickedVideo? file;
    PickedLink? link;
    if (choice.youTube) {
      link = await pickYouTubeLink(context, choice.language);
      if (link == null) return;
    } else {
      file = await pickVideoFile(context, choice.language);
      if (file == null) return;
    }
    if (!mounted) return;
    final progress = ValueNotifier<double?>(null);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text(l10n.vidUploading),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (_, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(
                key: const ValueKey('library-upload-progress'),
                value: value,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                value == null
                    ? l10n.vidPreparing
                    : l10n.vidUploadedPercent((value * 100).round()),
                style: AppTextStyles.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
    String? videoId;
    String? error;
    try {
      final created = await _service.createLibraryVideo(org, choice.title);
      videoId = created.videoId;
      if (file != null) {
        await _service.uploadFile(
          organizationId: org,
          videoId: created.videoId,
          versionId: created.versionId,
          language: choice.language,
          fileName: file.fileName,
          contentType: file.contentType,
          bytes: file.bytes,
          durationSeconds: file.durationSeconds,
          onProgress: (f) => progress.value = f,
        );
      } else if (link != null) {
        await _service.attachLink(
          organizationId: org,
          videoId: created.videoId,
          versionId: created.versionId,
          language: choice.language,
          url: link.url,
          durationSeconds: link.durationSeconds,
          usagePermitted: true,
        );
      }
    } on AppException catch (e) {
      error = localizedError(l10n, e);
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      progress.dispose();
    }
    if (!mounted) return;
    _toast(
      error ?? (file != null ? l10n.vidUploadedToast : l10n.vidLinkAddedToast),
    );
    if (videoId != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoDetailScreen(
            organizationId: org,
            videoId: videoId!,
            service: _service,
          ),
        ),
      );
    }
    if (mounted) setState(() => _library = null);
  }

  /// The LIBRARY: upload a video (file or YouTube link) now, link it to
  /// adopted activities when the Safety Plan is published.
  Widget _librarySection(String org, bool isAdmin) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (isAdmin)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const ValueKey('upload-library-video'),
            onPressed: () => _uploadNew(org),
            icon: const Icon(Icons.video_call),
            label: Text(context.l10n.vidUploadNew),
          ),
        ),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder<List<VideoSummary>>(
        future: _libraryFor(org),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AsyncErrorView(
              error: snapshot.error,
              compact: true,
              onRetry: () => setState(() => _library = null),
            );
          }
          final videos = snapshot.data;
          if (videos == null) return const LinearProgressIndicator();
          return StreamBuilder<List<Project>>(
            stream: _projectsFor(org).watchAll(),
            builder: (context, projectsSnapshot) {
              if (projectsSnapshot.hasError) {
                return AsyncErrorView(
                  error: projectsSnapshot.error,
                  compact: true,
                );
              }
              final projects = projectsSnapshot.data;
              if (projects == null) return const LinearProgressIndicator();
              return StreamBuilder<List<Site>>(
                stream: _sitesFor(org).watchAll(),
                builder: (context, sitesSnapshot) {
                  if (sitesSnapshot.hasError) {
                    return AsyncErrorView(
                      error: sitesSnapshot.error,
                      compact: true,
                      onRetry: () => setState(() {}),
                    );
                  }
                  final sites = sitesSnapshot.data;
                  if (sites == null) {
                    return const LinearProgressIndicator();
                  }
                  return _projectVideoFolders(org, videos, projects, sites);
                },
              );
            },
          );
        },
      ),
    ],
  );

  Widget _projectVideoFolders(
    String org,
    List<VideoSummary> videos,
    List<Project> projects,
    List<Site> sites,
  ) {
    final sortedProjects = [...projects]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final projectVideos = {
      for (final project in sortedProjects) project.id: <VideoSummary>[],
    };
    final projectsById = {
      for (final project in sortedProjects) project.id: project,
    };
    final projectsByName = {
      for (final project in sortedProjects)
        project.name.trim().toLowerCase(): project,
    };
    final extraVideos = <String, List<VideoSummary>>{};
    final unassignedVideos = <VideoSummary>[];
    for (final video in videos) {
      final projectId = video.projectId?.trim();
      final projectById = projectId == null ? null : projectsById[projectId];
      final projectByLabel = video.projectName == null
          ? null
          : projectsByName[video.projectName!.trim().toLowerCase()];
      final project = projectId == null || projectId.isEmpty
          ? projectByLabel
          : projectById;
      if (project != null) {
        projectVideos[project.id]!.add(video);
      } else {
        final key = _videoFolderKey(video);
        if (key == 'unassigned') {
          unassignedVideos.add(video);
        } else {
          extraVideos.putIfAbsent(key, () => []).add(video);
        }
      }
    }
    final extraFolders = extraVideos.entries.toList()
      ..sort(
        (a, b) => _videoFolderTitle(context.l10n, a.value)
            .toLowerCase()
            .compareTo(_videoFolderTitle(context.l10n, b.value).toLowerCase()),
      );
    final folderKeys = [
      ...sortedProjects.map((project) => 'project:${project.id}'),
      ...extraFolders.map((folder) => folder.key),
      if (unassignedVideos.isNotEmpty) 'unassigned',
    ];
    final savedSelection = _selectedLibraryFolderOrg == org
        ? _selectedLibraryFolderKey
        : null;
    final selectedFolderKey = folderKeys.contains(savedSelection)
        ? savedSelection
        : folderKeys.length == 1
        ? folderKeys.single
        : null;
    final selectedProjectId = selectedFolderKey?.startsWith('project:') == true
        ? selectedFolderKey!.substring('project:'.length)
        : null;
    final selectedProject = selectedProjectId == null
        ? null
        : sortedProjects
              .where((project) => project.id == selectedProjectId)
              .firstOrNull;
    final selectedExtraFolder = extraFolders
        .where((folder) => folder.key == selectedFolderKey)
        .firstOrNull;
    final selectedVideos = selectedProject != null
        ? projectVideos[selectedProject.id]!
        : selectedFolderKey == 'unassigned'
        ? unassignedVideos
        : selectedExtraFolder?.value ?? const <VideoSummary>[];
    final projectSites = selectedProject == null
        ? const <Site>[]
        : (sites.where((site) => site.projectId == selectedProject.id).toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            ));
    final selectedSite = projectSites
        .where((site) => site.id == _siteId)
        .firstOrNull;
    final selectedTitle =
        selectedProject?.name ??
        (selectedFolderKey == 'unassigned'
            ? context.l10n.vidUnassigned
            : selectedExtraFolder == null
            ? null
            : _videoFolderTitle(context.l10n, selectedExtraFolder.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.l10n.vidFoldersHeading(videos.length),
          style: AppTextStyles.label,
        ),
        const SizedBox(height: AppSpacing.xs),
        Padding(
          padding: EdgeInsets.only(bottom: AppSpacing.sm),
          child: Text(
            context.l10n.vidFoldersNote,
            style: AppTextStyles.bodyMedium,
          ),
        ),
        if (folderKeys.isEmpty)
          Text(context.l10n.vidNoFolders, style: AppTextStyles.bodyMedium)
        else ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final project in sortedProjects)
                ProjectFolderCard(
                  key: ValueKey('video-project-folder-project:${project.id}'),
                  title: project.name,
                  subtitle:
                      '${project.code.isEmpty ? '' : '${project.code} · '}'
                      '${context.l10n.vidVideoCount(projectVideos[project.id]!.length)}',
                  color: AppColors.videos,
                  selected: selectedFolderKey == 'project:${project.id}',
                  onTap: () => _selectLibraryFolder(
                    org,
                    'project:${project.id}',
                    selectedFolderKey,
                  ),
                ),
              for (final folder in extraFolders)
                ProjectFolderCard(
                  key: ValueKey('video-project-folder-${folder.key}'),
                  title: _videoFolderTitle(context.l10n, folder.value),
                  subtitle: context.l10n.vidVideoCount(folder.value.length),
                  color: AppColors.videos,
                  selected: selectedFolderKey == folder.key,
                  onTap: () =>
                      _selectLibraryFolder(org, folder.key, selectedFolderKey),
                ),
              if (unassignedVideos.isNotEmpty)
                ProjectFolderCard(
                  key: const ValueKey('video-project-folder-unassigned'),
                  title: context.l10n.vidUnassigned,
                  subtitle: context.l10n.vidVideoCount(unassignedVideos.length),
                  color: AppColors.warning,
                  selected: selectedFolderKey == 'unassigned',
                  onTap: () => _selectLibraryFolder(
                    org,
                    'unassigned',
                    selectedFolderKey,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (selectedFolderKey == null)
            Text(context.l10n.vidChooseFolder, style: AppTextStyles.bodyMedium)
          else
            Card(
              key: ValueKey('video-project-folder-content-$selectedFolderKey'),
              color: AppColors.videos.withValues(alpha: 0.05),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.folder_open_rounded,
                          color: AppColors.videos,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            selectedTitle ?? context.l10n.vidProjectVideos,
                            style: AppTextStyles.titleLarge,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _selectLibraryFolder(
                            org,
                            null,
                            selectedFolderKey,
                          ),
                          icon: const Icon(Icons.arrow_back),
                          label: Text(context.l10n.vidFolders),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (selectedVideos.isEmpty)
                      Text(
                        context.l10n.vidNoProjectVideos,
                        style: AppTextStyles.bodyMedium,
                      )
                    else
                      for (final video in selectedVideos)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _libraryVideoCard(org, video),
                        ),
                    if (selectedProject != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        context.l10n.vidSiteWorkspaces,
                        style: AppTextStyles.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        context.l10n.vidChooseSite,
                        style: AppTextStyles.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (projectSites.isEmpty)
                        Text(
                          context.l10n.vidNoSites,
                          style: AppTextStyles.bodyMedium,
                        )
                      else
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final site in projectSites)
                              ProjectFolderCard(
                                key: ValueKey('video-site-folder-${site.id}'),
                                title: site.name,
                                subtitle: site.code.isEmpty
                                    ? context.l10n.vidOpenWorkspace
                                    : context.l10n.vidCodeOpenWorkspace(
                                        site.code,
                                      ),
                                color: AppColors.learning,
                                selected: _siteId == site.id,
                                onTap: () => _selectLibrarySite(org, site.id),
                              ),
                          ],
                        ),
                      if (selectedSite != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _siteWorkspace(org, selectedSite),
                      ],
                    ],
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  void _selectLibraryFolder(String org, String? folderKey, String? currentKey) {
    setState(() {
      final nextFolderKey = folderKey == currentKey ? null : folderKey;
      if (_selectedLibraryFolderOrg != org ||
          _selectedLibraryFolderKey != nextFolderKey) {
        _siteId = null;
        _workspace = null;
        _showArchived = false;
      }
      _selectedLibraryFolderOrg = org;
      _selectedLibraryFolderKey = nextFolderKey;
    });
  }

  void _selectLibrarySite(String org, String siteId) {
    setState(() {
      _siteId = siteId;
      _workspace = _service.workspace(org, siteId);
      _showArchived = false;
    });
  }

  Widget _siteWorkspace(String org, Site site) => FutureBuilder<VideoWorkspace>(
    key: ValueKey('video-site-workspace-${site.id}'),
    future: _workspace,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AsyncErrorView(
          error: snapshot.error,
          compact: true,
          onRetry: () => setState(() {
            _workspace = _service.workspace(org, site.id);
          }),
        );
      }
      final workspace = snapshot.data;
      if (workspace == null) return const LinearProgressIndicator();
      return Card(
        color: AppColors.learning.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // On a narrow card (a phone, larger text) the back button
              // goes under the site name so the name keeps its width.
              LayoutBuilder(
                builder: (context, constraints) {
                  final back = TextButton.icon(
                    onPressed: () => setState(() {
                      _siteId = null;
                      _workspace = null;
                    }),
                    icon: const Icon(Icons.arrow_back),
                    label: Text(context.l10n.prjSites),
                  );
                  final narrow = constraints.maxWidth < 360;
                  final title = Row(
                    children: [
                      const Icon(Icons.folder_open_rounded),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(site.name, style: AppTextStyles.titleLarge),
                      ),
                      IconButton(
                        key: const ValueKey('refresh-video-activities'),
                        tooltip: context.l10n.vidRefreshActivities,
                        onPressed: () => setState(() {
                          _workspace = _service.workspace(org, site.id);
                        }),
                        icon: const Icon(Icons.refresh),
                      ),
                      if (!narrow) back,
                    ],
                  );
                  if (!narrow) return title;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, back],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _workspaceView(org, workspace),
            ],
          ),
        ),
      );
    },
  );

  Widget _libraryVideoCard(String org, VideoSummary video) => AccentCard(
    key: ValueKey('library-${video.videoId}'),
    color: AppColors.videos,
    icon: Icons.video_library,
    title: video.title,
    badges: [
      AccentBadge(
        label: _libraryBadge(context.l10n, video),
        color: video.publishedVersionNumber != null && !video.archived
            ? AppColors.success
            : AppColors.warning,
      ),
      if (video.sharedWorkTypeKeys.isNotEmpty)
        AccentBadge(
          label: context.l10n.vidCrossProject(
            video.sharedWorkTypeKeys.join(', '),
          ),
          color: AppColors.primaryBright,
        ),
    ],
    body: _videoLibraryDescription(context.l10n, video),
    trailing: const Icon(Icons.chevron_right),
    onTap: () async {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoDetailScreen(
            organizationId: org,
            videoId: video.videoId,
            service: _service,
          ),
        ),
      );
      if (mounted) setState(() => _library = null);
    },
  );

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
              ? context.l10n.vidQueueReady
              : context.l10n.vidQueueTitle(items.length),
          body: items.isEmpty
              ? context.l10n.vidQueueReadyBody
              : context.l10n.vidQueueBody,
          details: [
            for (final i in items)
              AccentDetail(
                icon: i.state == 'languageGap'
                    ? Icons.translate
                    : Icons.video_call,
                text:
                    '${i.activityName} · ${i.siteName} — '
                    '${localizedPreparationState(context.l10n, i)}. '
                    '${localizedPreparationWhen(context.l10n, i)}; '
                    '${context.l10n.vidPeople(i.peopleCount)}.',
              ),
          ],
        ),
      );
    },
  );

  Widget _workspaceView(String org, VideoWorkspace w) {
    if (!w.hasBaseline) {
      return Text(context.l10n.vidNoBaseline, style: AppTextStyles.bodyMedium);
    }
    final candidates = w.activities
        .where((a) => a.videoId == null && a.cannotPrepare == null)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.l10n.vidBaseline('${w.baselineVersionNumber}'),
          style: AppTextStyles.bodyMedium,
        ),
        ChoiceList<bool>(
          label: context.l10n.vidShow,
          items: [
            ChoiceItem(
              value: false,
              title: context.l10n.vidActiveVideos,
              subtitle: context.l10n.vidInLibrary(
                w.videos.where((v) => !v.archived).length,
              ),
            ),
            ChoiceItem(
              value: true,
              title: context.l10n.vidArchivedVideos,
              subtitle: context.l10n.vidKeptWithHistory(
                w.videos.where((v) => v.archived).length,
              ),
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
              label: Text(context.l10n.vidPrepare),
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
                      ? context.l10n.vidNotPublished
                      : context.l10n.vidPublishedVersion(
                          '${v.publishedVersionNumber}',
                          v.publishedLanguages
                              .map(
                                (l) => localizedVideoLanguage(context.l10n, l),
                              )
                              .join(', '),
                        ),
                  color: v.publishedVersionNumber == null
                      ? AppColors.warning
                      : AppColors.success,
                ),
                if (v.latestStatus != 'published')
                  AccentBadge(
                    label:
                        'v${v.latestVersionNumber}: '
                        '${localizedVideoStatus(context.l10n, v.latestStatus)}',
                    color: AppColors.videos,
                  ),
                if (v.reviewRequired)
                  AccentBadge(
                    label: context.l10n.vidPlanChanged(
                      '${v.reviewRequiredBaselineVersion}',
                    ),
                    color: AppColors.stop,
                  ),
                if (v.archived)
                  AccentBadge(
                    label: context.l10n.vidArchived,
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
                    text: context.l10n.vidArchivedReason('${v.archivedReason}'),
                  ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        Text(context.l10n.vidActivities, style: AppTextStyles.titleLarge),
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
                  ? context.l10n.vidHasVideo
                  : localizedCannotPrepare(context.l10n, a) ??
                        context.l10n.prepNoVideo,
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
      _toast(context.l10n.vidPreparedToast);
      setState(() {
        _workspace = _service.workspace(org, w.siteId);
        _queue = null;
      });
    } on AppException catch (e) {
      if (mounted) _toast(localizedError(context.l10n, e));
    }
  }

  /// The library card's status badge. English keeps the stored id as
  /// before ('archived', 'published' or the latest status).
  String _libraryBadge(AppLocalizations l10n, VideoSummary video) {
    final raw = video.archived
        ? 'archived'
        : video.publishedVersionNumber != null
        ? 'published'
        : video.latestStatus ?? 'draft';
    if (l10n.localeName.startsWith('en')) return raw;
    return raw == 'archived'
        ? l10n.vidArchived
        : localizedVideoStatus(l10n, raw);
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
      if (mounted) _toast(localizedError(context.l10n, e));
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
    final l10n = context.l10n;
    final picked = await pickVideoFile(context, language);
    if (picked == null) return;
    await _run(
      l10n.vidLangUploaded(localizedVideoLanguage(l10n, language)),
      () {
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
      },
    );
  }

  Future<void> _link(VideoVersionView v, String language) async {
    final l10n = context.l10n;
    final picked = await pickYouTubeLink(context, language);
    if (picked == null) return;
    await _run(
      l10n.vidLangLinkAdded(localizedVideoLanguage(l10n, language)),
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

  Future<void> _linkActivities() async {
    final l10n = context.l10n;
    final chosen = await showDialog<(String, List<String>)>(
      context: context,
      builder: (_) =>
          _LinkActivitiesDialog(organizationId: _org, service: _service),
    );
    if (chosen == null) return;
    await _run(
      l10n.vidLinkedToast,
      () =>
          _service.linkToActivities(_org, widget.videoId, chosen.$1, chosen.$2),
    );
  }

  Future<void> _details(VideoVersionView v) async {
    final l10n = context.l10n;
    final form = await showVersionDetailsForm(context, v);
    if (form == null) return;
    await _run(
      l10n.vidDetailsSaved,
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
    final l10n = context.l10n;
    final restore = video.archived;
    final reason = await promptForText(
      context,
      title: restore ? l10n.vidRestoreTitle : l10n.vidArchiveTitle,
      label: l10n.vidReason,
      action: restore ? l10n.vidRestore : l10n.vidArchive,
    );
    if (reason == null) return;
    await _run(
      restore ? l10n.vidRestored : l10n.vidArchivedToast,
      () => restore
          ? _service.restore(_org, widget.videoId, reason)
          : _service.archive(_org, widget.videoId, reason),
    );
  }

  Future<void> _decide(VideoVersionView v) async {
    final l10n = context.l10n;
    final form = await showDecisionForm(context, v);
    if (form == null) return;
    await _run(
      form.approve ? l10n.vidApprovalRecorded : l10n.vidRejectionRecorded,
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

  Future<void> _approveSharedWorkTypes(VideoVersionView v) async {
    final l10n = context.l10n;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.vidShareTitle),
        content: Text(l10n.vidShareBody(v.workTypeKeys.join(', '))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.vidApproveSharing),
          ),
        ],
      ),
    );
    if (approved != true) return;
    await _run(
      l10n.vidShareApproved,
      () => _service.approveSharedWorkTypes(_org, widget.videoId, v.versionId),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.vidSafetyVideo)),
    body: FutureBuilder<VideoDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Center(
            child: Text(
              e is AppException
                  ? localizedError(context.l10n, e)
                  : context.l10n.vidLoadFailed,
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
              subtitle: d.video.isLinked
                  ? '${_videoLocation(context.l10n, projectName: d.video.projectName, siteName: d.video.siteName)} · '
                        '${d.video.activityNames.join(', ')}'
                  : context.l10n.vidLibraryNotLinked,
              icon: Icons.ondemand_video,
              color: AppColors.videos,
            ),
            if (!d.video.isLinked)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AccentCard(
                  key: const ValueKey('link-activities-card'),
                  color: AppColors.warning,
                  icon: Icons.link,
                  title: context.l10n.vidLinkAdopted,
                  body: context.l10n.vidLinkCardBody,
                  actions: [
                    if (d.canManage)
                      ElevatedButton.icon(
                        key: const ValueKey('link-activities'),
                        onPressed: _busy ? null : _linkActivities,
                        icon: const Icon(Icons.link),
                        label: Text(context.l10n.vidLinkToActivities),
                      ),
                  ],
                ),
              ),
            if (d.video.reviewRequired)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AccentCard(
                  color: AppColors.stop,
                  icon: Icons.sync_problem,
                  title: context.l10n.vidPlanChangedTitle,
                  body: context.l10n.vidPlanChangedBody,
                ),
              ),
            if (d.video.archived)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AccentCard(
                  color: AppColors.textSecondary,
                  icon: Icons.archive,
                  title: context.l10n.vidArchived,
                  body: context.l10n.vidArchivedBody(
                    '${d.video.archivedReason}',
                  ),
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
                    d.video.archived
                        ? context.l10n.vidRestoreTitle
                        : context.l10n.vidArchive,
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
                          context.l10n.vidNewVersionToast,
                          () => _service.createVersion(_org, widget.videoId),
                        ),
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.vidNewVersion),
                ),
              ),
            for (final v in d.versions) _versionCard(d, v, v == latest),
            const SizedBox(height: AppSpacing.md),
            Text(context.l10n.vidHistory, style: AppTextStyles.titleLarge),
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
        title: context.l10n.vidVersion('${v.versionNumber}'),
        dimmed: !latest && v.status != 'published',
        badges: [
          AccentBadge(
            label: localizedVideoStatus(context.l10n, v.status),
            color: AppColors.videos,
          ),
          if (v.briefBaselineVersionNumber != null)
            AccentBadge(
              label: context.l10n.vidBriefedFrom(
                '${v.briefBaselineVersionNumber}',
              ),
              color: AppColors.riskAssessments,
            ),
        ],
        details: [
          AccentDetail(
            icon: Icons.description,
            text: v.description == null || v.description!.isEmpty
                ? context.l10n.vidNoDescription
                : v.description!,
          ),
          for (final o in v.learningObjectives)
            AccentDetail(icon: Icons.flag, text: context.l10n.vidObjective(o)),
          for (final lang in videoLanguages)
            AccentDetail(
              icon: Icons.translate,
              text: v.files[lang] == null
                  ? context.l10n.vidLangNoVideo(
                      localizedVideoLanguage(context.l10n, lang),
                    )
                  : v.files[lang]!.isLink
                  ? context.l10n.vidLangLink(
                      localizedVideoLanguage(context.l10n, lang),
                      '${v.files[lang]!.url}',
                      v.files[lang]!.durationSeconds,
                    )
                  : context.l10n.vidLangFile(
                      localizedVideoLanguage(context.l10n, lang),
                      v.files[lang]!.fileName,
                      v.files[lang]!.durationSeconds,
                    ),
            ),
          for (final a in v.activities) ...[
            AccentDetail(
              icon: Icons.engineering,
              text: context.l10n.vidActivity('${a['name']}'),
            ),
            for (final aha in (a['ahas'] as List?) ?? const [])
              if (aha is Map)
                for (final h in (aha['hazards'] as List?) ?? const [])
                  if (h is Map)
                    AccentDetail(
                      icon: Icons.warning_amber,
                      text: context.l10n.vidHazard(
                        '${h['description']}',
                        ((h['controls'] as List?) ?? const [])
                            .map((c) => (c as Map)['description'])
                            .join('; '),
                      ),
                    ),
            AccentDetail(
              icon: Icons.menu_book,
              text: context.l10n.vidCitations(
                ((a['citations'] as List?) ?? const []).length,
              ),
            ),
          ],
          if (decision != null)
            AccentDetail(
              icon: decision.decision == 'approved'
                  ? Icons.verified
                  : Icons.cancel,
              text:
                  '${context.l10n.vidDecisionLine(decision.decision == 'approved' ? context.l10n.vidApprovedWord : context.l10n.videoStatusRejected, d.nameOf(decision.decidedBy), decision.reviewerName, localizedReviewerCapacity(context.l10n, decision.capacity), decision.reviewedAt)}'
                  '${decision.rejectionReason == null ? '' : ' — ${decision.rejectionReason}'}',
            ),
          if (v.sharedWorkTypeKeys.isNotEmpty)
            AccentDetail(
              icon: Icons.share,
              text: context.l10n.vidSharedCoverage(
                v.sharedWorkTypeKeys.join(', '),
              ),
            ),
          if (v.withdrawalReason != null)
            AccentDetail(
              icon: Icons.block,
              text: context.l10n.vidWithdrawnReason('${v.withdrawalReason}'),
            ),
        ],
        actions: [
          // Watch it in the platform, at any stage (Admin / Safety Officer).
          for (final lang in videoLanguages)
            if (v.files[lang] != null)
              OutlinedButton.icon(
                key: ValueKey('play-version-${v.versionId}-$lang'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => VideoPreviewScreen(
                      organizationId: _org,
                      videoId: widget.videoId,
                      versionId: v.versionId,
                      title: d.video.title,
                      language: lang,
                      youTubeUrl: v.files[lang]!.isLink
                          ? v.files[lang]!.url
                          : null,
                      service: _service,
                    ),
                  ),
                ),
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  context.l10n.vidPlay(
                    localizedVideoLanguage(context.l10n, lang),
                  ),
                ),
              ),
          if (manage && v.status == 'draft') ...[
            TextButton(
              onPressed: () => _details(v),
              child: Text(
                v.hasDetails
                    ? context.l10n.vidEditDetails
                    : context.l10n.vidAddDetails,
              ),
            ),
            for (final lang in videoLanguages) ...[
              TextButton(
                onPressed: () => _upload(v, lang),
                child: Text(
                  v.files[lang] == null
                      ? context.l10n.vidUploadLangFile(
                          localizedVideoLanguage(context.l10n, lang),
                        )
                      : context.l10n.vidReplaceLangFile(
                          localizedVideoLanguage(context.l10n, lang),
                        ),
                ),
              ),
              TextButton(
                key: ValueKey('add-link-$lang'),
                onPressed: () => _link(v, lang),
                child: Text(
                  v.files[lang] == null
                      ? context.l10n.vidAddLangLink(
                          localizedVideoLanguage(context.l10n, lang),
                        )
                      : context.l10n.vidReplaceLangLink(
                          localizedVideoLanguage(context.l10n, lang),
                        ),
                ),
              ),
            ],
            if (v.files.isNotEmpty && v.hasDetails && d.video.isLinked)
              ElevatedButton(
                onPressed: () => _run(
                  context.l10n.vidSentForReview,
                  () => _service.submitForReview(
                    _org,
                    widget.videoId,
                    v.versionId,
                  ),
                ),
                child: Text(context.l10n.vidSendForReview),
              ),
          ],
          if (manage && v.status == 'inReview')
            ElevatedButton(
              onPressed: () => _decide(v),
              child: Text(context.l10n.vidRecordDecision),
            ),
          if (manage && v.status == 'approved')
            ElevatedButton(
              onPressed: () => _run(
                context.l10n.vidPublishedToast,
                () => _service.publish(_org, widget.videoId, v.versionId),
              ),
              child: Text(context.l10n.vidPublish),
            ),
          if (d.canApproveSharing &&
              v.status == 'published' &&
              d.video.publishedVersionNumber == v.versionNumber &&
              v.sharedWorkTypeKeys.isEmpty &&
              v.workTypeKeys.isNotEmpty)
            ElevatedButton.icon(
              onPressed: _busy ? null : () => _approveSharedWorkTypes(v),
              icon: const Icon(Icons.share),
              label: Text(context.l10n.vidApproveReuse),
            ),
          if (manage && (v.status == 'published' || v.status == 'superseded'))
            TextButton(
              onPressed: () async {
                final l10n = context.l10n;
                final reason = await promptForText(
                  context,
                  title: l10n.vidWithdrawTitle('${v.versionNumber}'),
                  label: l10n.vidWithdrawReason,
                  action: l10n.vidWithdraw,
                );
                if (reason == null) return;
                await _run(
                  l10n.vidWithdrawnToast,
                  () => _service.withdraw(
                    _org,
                    widget.videoId,
                    v.versionId,
                    reason,
                  ),
                );
              },
              child: Text(context.l10n.vidWithdraw),
            ),
        ],
      ),
    );
  }
}

/// Asks for a new library video's title, language and source (file from
/// the device, or a YouTube link).
Future<({String title, String language, bool youTube})?> askNewLibraryVideo(
  BuildContext context,
) async {
  final v = await showDialog<_NewVideo>(
    context: context,
    builder: (_) => const _NewLibraryVideoDialog(),
  );
  return v == null
      ? null
      : (title: v.title, language: v.language, youTube: v.youTube);
}

/// What a new library video is: its title, language and source.
class _NewVideo {
  const _NewVideo(this.title, this.language, this.youTube);
  final String title;
  final String language;
  final bool youTube;
}

/// Asks for a new library video's title, language and source.
class _NewLibraryVideoDialog extends StatefulWidget {
  const _NewLibraryVideoDialog();

  @override
  State<_NewLibraryVideoDialog> createState() => _NewLibraryVideoDialogState();
}

class _NewLibraryVideoDialogState extends State<_NewLibraryVideoDialog> {
  final _title = TextEditingController();
  String _language = 'en';
  String _source = 'file';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.vidUploadNew),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('library-video-title'),
              controller: _title,
              decoration: InputDecoration(
                labelText: context.l10n.vidTitleLabel,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: context.l10n.vidLanguage,
              allowDeselect: false,
              items: [
                for (final l in videoLanguages)
                  ChoiceItem(
                    value: l,
                    title: localizedVideoLanguage(context.l10n, l),
                  ),
              ],
              selected: _language,
              onChanged: (v) => setState(() => _language = v ?? _language),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: context.l10n.vidSource,
              allowDeselect: false,
              items: [
                ChoiceItem(
                  value: 'file',
                  title: context.l10n.vidSourceFile,
                  subtitle: context.l10n.vidSourceFileHint,
                  icon: Icons.upload_file,
                ),
                ChoiceItem(
                  value: 'youtube',
                  title: context.l10n.vidSourceLink,
                  subtitle: context.l10n.vidSourceLinkHint,
                  icon: Icons.link,
                ),
              ],
              selected: _source,
              onChanged: (v) => setState(() => _source = v ?? _source),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        key: const ValueKey('create-library-video'),
        onPressed: _title.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(
                _NewVideo(_title.text.trim(), _language, _source == 'youtube'),
              ),
        child: Text(
          _source == 'youtube'
              ? context.l10n.vidNextLink
              : context.l10n.vidNextFile,
        ),
      ),
    ],
  );
}

/// Picks a site with a published Safety Plan, then the adopted activities
/// a library video briefs (only those a video can be prepared for).
class _LinkActivitiesDialog extends StatefulWidget {
  const _LinkActivitiesDialog({
    required this.organizationId,
    required this.service,
  });

  final String organizationId;
  final VideoService service;

  @override
  State<_LinkActivitiesDialog> createState() => _LinkActivitiesDialogState();
}

class _LinkActivitiesDialogState extends State<_LinkActivitiesDialog> {
  String? _siteId;
  Future<VideoWorkspace>? _workspace;
  final Set<String> _chosen = {};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.vidLinkAdopted),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StreamBuilder<List<Site>>(
              stream: SiteRepository(
                firestoreService: FirestoreService(),
                organizationId: widget.organizationId,
              ).watchAll(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AsyncErrorView(error: snapshot.error, compact: true);
                }
                final sites = snapshot.data ?? const <Site>[];
                if (snapshot.hasData && sites.isEmpty) {
                  return Text(
                    context.l10n.vidNoPublishedSite,
                    style: AppTextStyles.bodyMedium,
                  );
                }
                return ChoiceList<String>(
                  label: context.l10n.commonSite,
                  items: [
                    for (final s in sites)
                      ChoiceItem(value: s.id, title: s.name),
                  ],
                  selected: _siteId,
                  onChanged: (v) => setState(() {
                    _siteId = v;
                    _chosen.clear();
                    _workspace = v == null
                        ? null
                        : widget.service.workspace(widget.organizationId, v);
                  }),
                );
              },
            ),
            if (_workspace != null)
              FutureBuilder<VideoWorkspace>(
                future: _workspace,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AsyncErrorView(error: snapshot.error, compact: true);
                  }
                  final w = snapshot.data;
                  if (w == null) return const LinearProgressIndicator();
                  final eligible = w.activities
                      .where(
                        (a) => a.cannotPrepare == null && a.videoId == null,
                      )
                      .toList();
                  if (eligible.isEmpty) {
                    final withoutVideo = w.activities
                        .where((a) => a.videoId == null)
                        .toList();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          w.activities.isEmpty
                              ? context.l10n.vidNoAdopted
                              : withoutVideo.isEmpty
                              ? context.l10n.vidAllHaveVideo
                              : context.l10n.vidEligibility,
                          style: AppTextStyles.bodyMedium,
                        ),
                        for (final activity in withoutVideo)
                          if (activity.cannotPrepare != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: Text(
                                '${activity.name}: '
                                '${localizedCannotPrepare(context.l10n, activity)}',
                              ),
                            ),
                      ],
                    );
                  }
                  return MultiChoiceList<String>(
                    label: context.l10n.vidActivitiesBriefs,
                    items: [
                      for (final a in eligible)
                        ChoiceItem(
                          value: a.activityItemId,
                          title: a.name,
                          subtitle: a.workPackageName,
                        ),
                    ],
                    selected: _chosen,
                    onChanged: (v) => setState(() {
                      _chosen
                        ..clear()
                        ..addAll(v);
                    }),
                  );
                },
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        onPressed: _siteId == null || _chosen.isEmpty
            ? null
            : () => Navigator.of(context).pop((_siteId!, _chosen.toList())),
        child: Text(context.l10n.vidLink),
      ),
    ],
  );
}
