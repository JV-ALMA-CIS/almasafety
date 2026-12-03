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

String _videoLocation({String? projectName, String? siteName}) {
  final labels = [
    projectName,
    siteName,
  ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();
  return labels.isEmpty ? 'Project/site not linked' : labels.join(' · ');
}

String _videoLibraryDescription(VideoSummary video) {
  final location = _videoLocation(
    projectName: video.projectName,
    siteName: video.siteName,
  );
  final relationship = video.isLinked
      ? 'Linked to ${video.activityNames.join(', ')}. Open it to play it or '
            'follow its review.'
      : 'Not linked yet: open it to play it and link it to the adopted '
            'activities it briefs.';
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

String _videoFolderTitle(List<VideoSummary> videos) {
  final video = videos.first;
  final name = video.projectName?.trim();
  if (name != null && name.isNotEmpty) return name;
  final id = video.projectId?.trim();
  if (id != null && id.isNotEmpty) return 'Project $id';
  return 'Unassigned videos';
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
          const FeatureHeader(
            title: 'Safety Videos',
            subtitle: 'The approved safety videos you can watch',
            icon: Icons.video_library,
            color: AppColors.videos,
          ),
          const SizedBox(height: AppSpacing.md),
          if (org == null)
            const Text('No organization selected.')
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
          const Text('Published safety videos', style: AppTextStyles.label),
          const SizedBox(height: AppSpacing.xs),
          if (videos.isEmpty)
            const Text(
              'No video has been approved and published yet.',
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
                    '${_videoLocation(projectName: v.projectName, siteName: v.siteName)} · '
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
                        'Play ${videoLanguageNames[l.language] ?? l.language}',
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
        title: const Text('Uploading the video'),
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
                    ? 'Preparing…'
                    : '${(value * 100).round()} % uploaded',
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
      error = e.message;
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      progress.dispose();
    }
    if (!mounted) return;
    _toast(
      error ??
          (file != null
              ? 'Video uploaded. Add its description, then link it to '
                    'activities.'
              : 'YouTube link added. Add its description, then link it to '
                    'activities.'),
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
            label: const Text('Upload a safety video'),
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
        (a, b) => _videoFolderTitle(
          a.value,
        ).toLowerCase().compareTo(_videoFolderTitle(b.value).toLowerCase()),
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
            ? 'Unassigned videos'
            : selectedExtraFolder == null
            ? null
            : _videoFolderTitle(selectedExtraFolder.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Project folders (${videos.length} videos)',
          style: AppTextStyles.label,
        ),
        const SizedBox(height: AppSpacing.xs),
        const Padding(
          padding: EdgeInsets.only(bottom: AppSpacing.sm),
          child: Text(
            'Folders follow your Projects. Videos stay stored once under '
            'their source project; approved cross-project videos can match '
            'eligible activities elsewhere without duplicate uploads.',
            style: AppTextStyles.bodyMedium,
          ),
        ),
        if (folderKeys.isEmpty)
          const Text(
            'No project folders yet. Create a project to organize its safety '
            'videos here.',
            style: AppTextStyles.bodyMedium,
          )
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
                      '${projectVideos[project.id]!.length} '
                      '${projectVideos[project.id]!.length == 1 ? 'video' : 'videos'}',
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
                  title: _videoFolderTitle(folder.value),
                  subtitle:
                      '${folder.value.length} '
                      '${folder.value.length == 1 ? 'video' : 'videos'}',
                  color: AppColors.videos,
                  selected: selectedFolderKey == folder.key,
                  onTap: () =>
                      _selectLibraryFolder(org, folder.key, selectedFolderKey),
                ),
              if (unassignedVideos.isNotEmpty)
                ProjectFolderCard(
                  key: const ValueKey('video-project-folder-unassigned'),
                  title: 'Unassigned videos',
                  subtitle:
                      '${unassignedVideos.length} '
                      '${unassignedVideos.length == 1 ? 'video' : 'videos'}',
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
            const Text(
              'Choose a project folder to view its videos.',
              style: AppTextStyles.bodyMedium,
            )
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
                            selectedTitle ?? 'Project videos',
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
                          label: const Text('Folders'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (selectedVideos.isEmpty)
                      const Text(
                        'No safety videos in this project yet. Upload one '
                        'video here; approved cross-project use can share it '
                        'with matching activities elsewhere.',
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
                      const Text(
                        'Site workspaces',
                        style: AppTextStyles.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      const Text(
                        'Choose a site folder to review its published '
                        'activities and prepare learning.',
                        style: AppTextStyles.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (projectSites.isEmpty)
                        const Text(
                          'No sites are linked to this project yet.',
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
                                    ? 'Open site workspace'
                                    : '${site.code} · Open workspace',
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
              Row(
                children: [
                  const Icon(Icons.folder_open_rounded),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(site.name, style: AppTextStyles.titleLarge),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _siteId = null;
                      _workspace = null;
                    }),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Sites'),
                  ),
                ],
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
        label: video.archived
            ? 'archived'
            : video.publishedVersionNumber != null
            ? 'published'
            : video.latestStatus ?? 'draft',
        color: video.publishedVersionNumber != null && !video.archived
            ? AppColors.success
            : AppColors.warning,
      ),
      if (video.sharedWorkTypeKeys.isNotEmpty)
        AccentBadge(
          label: 'Cross-project: ${video.sharedWorkTypeKeys.join(', ')}',
          color: AppColors.primaryBright,
        ),
    ],
    body: _videoLibraryDescription(video),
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

  Future<void> _linkActivities() async {
    final chosen = await showDialog<(String, List<String>)>(
      context: context,
      builder: (_) =>
          _LinkActivitiesDialog(organizationId: _org, service: _service),
    );
    if (chosen == null) return;
    await _run(
      'Linked. Send it for review when it is ready.',
      () =>
          _service.linkToActivities(_org, widget.videoId, chosen.$1, chosen.$2),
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

  Future<void> _approveSharedWorkTypes(VideoVersionView v) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Approve shared work-type coverage?'),
        content: Text(
          'This Safety Officer approval lets this current video version '
          'satisfy matching briefing requirements at other project sites. '
          'It applies only to these categories derived from the approved '
          'Safety Plan brief:\n\n${v.workTypeKeys.join(', ')}\n\n'
          'A replacement version will need a new approval.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Approve sharing'),
          ),
        ],
      ),
    );
    if (approved != true) return;
    await _run(
      'Shared work-type coverage approved.',
      () => _service.approveSharedWorkTypes(_org, widget.videoId, v.versionId),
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
              subtitle: d.video.isLinked
                  ? '${_videoLocation(projectName: d.video.projectName, siteName: d.video.siteName)} · '
                        '${d.video.activityNames.join(', ')}'
                  : 'Library video — not yet linked to activities',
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
                  title: 'Link to adopted activities',
                  body:
                      'Upload the file or add the YouTube link below, add the '
                      'description, then link it to the activities of a '
                      'published Safety Plan it briefs. It is sent for review '
                      'only after linking.',
                  actions: [
                    if (d.canManage)
                      ElevatedButton.icon(
                        key: const ValueKey('link-activities'),
                        onPressed: _busy ? null : _linkActivities,
                        icon: const Icon(Icons.link),
                        label: const Text('Link to activities'),
                      ),
                  ],
                ),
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
          if (v.sharedWorkTypeKeys.isNotEmpty)
            AccentDetail(
              icon: Icons.share,
              text:
                  'Safety Officer approved cross-project coverage: '
                  '${v.sharedWorkTypeKeys.join(', ')}',
            ),
          if (v.withdrawalReason != null)
            AccentDetail(
              icon: Icons.block,
              text: 'Withdrawn: ${v.withdrawalReason}',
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
                label: Text('Play ${videoLanguageNames[lang]}'),
              ),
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
            if (v.files.isNotEmpty && v.hasDetails && d.video.isLinked)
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
          if (d.canApproveSharing &&
              v.status == 'published' &&
              d.video.publishedVersionNumber == v.versionNumber &&
              v.sharedWorkTypeKeys.isEmpty &&
              v.workTypeKeys.isNotEmpty)
            ElevatedButton.icon(
              onPressed: _busy ? null : () => _approveSharedWorkTypes(v),
              icon: const Icon(Icons.share),
              label: const Text('Approve cross-project reuse'),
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
    title: const Text('Upload a safety video'),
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
              decoration: const InputDecoration(labelText: 'Video title'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: 'Language',
              allowDeselect: false,
              items: [
                for (final l in videoLanguages)
                  ChoiceItem(value: l, title: videoLanguageNames[l] ?? l),
              ],
              selected: _language,
              onChanged: (v) => setState(() => _language = v ?? _language),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: 'Source',
              allowDeselect: false,
              items: const [
                ChoiceItem(
                  value: 'file',
                  title: 'A video file from this device',
                  subtitle: 'MP4 or WebM, e.g. a licensed stock video',
                  icon: Icons.upload_file,
                ),
                ChoiceItem(
                  value: 'youtube',
                  title: 'A YouTube link',
                  subtitle: 'Shorts or video — stored as a link',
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
        child: const Text('Cancel'),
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
              ? 'Next: the YouTube link'
              : 'Next: choose the file',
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
    title: const Text('Link to adopted activities'),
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
                  return const Text(
                    'No site has a published Safety Plan yet. Link the video '
                    'once the plan is published.',
                    style: AppTextStyles.bodyMedium,
                  );
                }
                return ChoiceList<String>(
                  label: 'Site',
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
                    return const Text(
                      'No adopted activity here can take a new video (each '
                      'needs verified AHA hazards and no video yet).',
                      style: AppTextStyles.bodyMedium,
                    );
                  }
                  return MultiChoiceList<String>(
                    label: 'Activities this video briefs',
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
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: _siteId == null || _chosen.isEmpty
            ? null
            : () => Navigator.of(context).pop((_siteId!, _chosen.toList())),
        child: const Text('Link'),
      ),
    ],
  );
}
