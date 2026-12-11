// R4 video and briefing read models. Every rule — who may prepare,
// decide, publish, watch or acknowledge, what counts as watched, and when
// a briefing is satisfied — is decided by `functions/src/video_callable.ts`
// and `briefing_satisfaction.ts`; these only parse what the server returns.

String? _s(Object? v) => v is String ? v : null;
List<String> _list(Object? v) =>
    (v as List?)?.whereType<String>().toList() ?? const [];
Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};
int? _int(Object? v) => v is num ? v.toInt() : null;

/// The video languages.
const videoLanguages = ['en', 'sw'];
const videoLanguageNames = {'en': 'English', 'sw': 'Kiswahili'};

/// The four VIDEO acknowledgement statements — the server's wording
/// (`ACK_STATEMENTS`, version R4-2026-11). Every one must be confirmed.
const ackStatements = {
  'received': 'I watched this video myself.',
  'understoodHazards': 'I understand the hazards of this work.',
  'understoodControls':
      'I understand the controls and PPE I must use for this work.',
  'hadChanceToAsk': 'I had the chance to ask questions.',
};

/// The IN-PERSON briefing statements — a separate record from any video
/// (`BRIEFING_ACK_STATEMENTS`); nothing here says a video was watched.
const briefingAckStatements = {
  'receivedInPerson':
      "I was briefed in person on this activity's hazards and controls "
      'myself.',
  'understoodHazards': 'I understand the hazards of this work.',
  'understoodControls':
      'I understand the controls and PPE I must use for this work.',
  'hadChanceToAsk': 'I had the chance to ask questions.',
};

/// Human words for a version status.
String videoStatusLabel(String? status) => switch (status) {
  'draft' => 'Draft',
  'inReview' => 'Awaiting in-person review',
  'approved' => 'Approved — not yet published',
  'rejected' => 'Rejected',
  'published' => 'Published',
  'superseded' => 'Superseded',
  'withdrawn' => 'Withdrawn',
  _ => 'No version',
};

/// One activity of the site's baseline, in the Admin's workspace.
class WorkspaceActivity {
  const WorkspaceActivity({
    required this.activityItemId,
    required this.name,
    required this.verified,
    required this.gapBlocked,
    required this.hasHazards,
    this.workPackageName,
    this.videoId,
  });

  final String activityItemId;
  final String name;
  final String? workPackageName;
  final bool verified;
  final bool gapBlocked;
  final bool hasHazards;
  final String? videoId;

  /// Why a video cannot be prepared for it, or null.
  String? get cannotPrepare => gapBlocked
      ? 'Blocked by an outstanding plan gap'
      : !verified
      ? 'Not verified'
      : !hasHazards
      ? 'No AHA hazards in the approved plan (a plan gap)'
      : null;

  static WorkspaceActivity fromMap(Map<Object?, Object?> m) =>
      WorkspaceActivity(
        activityItemId: m['activityItemId'] as String,
        name: _s(m['name']) ?? '',
        workPackageName: _s(m['workPackageName']),
        verified: m['verified'] == true,
        gapBlocked: m['gapBlocked'] == true,
        hasHazards: m['hasHazards'] == true,
        videoId: _s(m['videoId']),
      );
}

/// A video, summarised.
class VideoSummary {
  const VideoSummary({
    required this.videoId,
    required this.title,
    required this.activityNames,
    this.latestVersionNumber,
    this.latestStatus,
    this.publishedVersionNumber,
    this.publishedLanguages = const [],
    this.reviewRequiredBaselineVersion,
    this.archivedReason,
    this.siteId,
    this.siteName,
    this.projectId,
    this.projectName,
    this.workTypeKeys = const [],
    this.sharedWorkTypeKeys = const [],
  });

  final String videoId;
  final String title;

  /// The site whose adopted activities it briefs; null for a LIBRARY video
  /// not yet linked (it cannot be reviewed or reach workers until linked).
  final String? siteId;
  final String? siteName;
  final String? projectId;
  final String? projectName;
  bool get isLinked => siteId != null;
  final List<String> workTypeKeys;
  final List<String> sharedWorkTypeKeys;
  final List<String> activityNames;
  final int? latestVersionNumber;
  final String? latestStatus;
  final int? publishedVersionNumber;
  final List<String> publishedLanguages;

  /// Set when the Admin archived the video (out of the active library;
  /// every version and its evidence is kept).
  final String? archivedReason;
  bool get archived => archivedReason != null;

  /// Set when a newer baseline changed this video's safety content.
  final int? reviewRequiredBaselineVersion;
  bool get reviewRequired => reviewRequiredBaselineVersion != null;

  static VideoSummary fromMap(Map<Object?, Object?> m) {
    final published = m['published'] is Map ? _map(m['published']) : null;
    final review = m['reviewRequired'] is Map
        ? _map(m['reviewRequired'])
        : null;
    return VideoSummary(
      videoId: m['videoId'] as String,
      title: _s(m['title']) ?? '',
      siteId: _s(m['siteId']),
      siteName: _s(m['siteName']),
      projectId: _s(m['projectId']),
      projectName: _s(m['projectName']),
      activityNames: _list(m['activityNames']),
      workTypeKeys: _list(m['workTypeKeys']),
      sharedWorkTypeKeys: _list(m['sharedWorkTypeKeys']),
      latestVersionNumber: _int(m['latestVersionNumber']),
      latestStatus: _s(m['latestStatus']),
      publishedVersionNumber: _int(published?['versionNumber']),
      publishedLanguages: _list(published?['languages']),
      reviewRequiredBaselineVersion: review == null
          ? null
          : (_int(review['baselineVersionNumber']) ?? 0),
      archivedReason: m['archived'] is Map
          ? (_s(_map(m['archived'])['reason']) ?? '')
          : null,
    );
  }
}

/// Words for a preparation-queue state.
String preparationStateLabel(String state, List<String> missing) =>
    switch (state) {
      'noVideo' => 'No video yet',
      'draft' => 'Video in preparation (draft)',
      'inReview' => 'Awaiting in-person review',
      'approved' => 'Approved — not yet published',
      'rejected' => 'Rejected — needs a new version',
      'reviewRequired' => 'Safety Plan changed — video needs review',
      'withdrawn' => 'Withdrawn — needs a new version',
      'archived' => 'Video archived',
      'languageGap' =>
        'Missing ${missing.map((l) => videoLanguageNames[l] ?? l).join(', ')}',
      _ => state,
    };

/// An upcoming scheduled activity without suitable published learning
/// (`getVideoPreparationQueue`). Counts only — never names.
class PreparationItem {
  const PreparationItem({
    required this.siteId,
    required this.siteName,
    required this.activityItemId,
    required this.activityName,
    required this.firstScheduledDay,
    required this.daysUntil,
    required this.peopleCount,
    required this.state,
    this.videoId,
    this.missingLanguages = const [],
  });

  final String siteId;
  final String siteName;
  final String activityItemId;
  final String activityName;
  final String firstScheduledDay;
  final int daysUntil;
  final int peopleCount;
  final String state;
  final String? videoId;
  final List<String> missingLanguages;

  String get stateLabel => preparationStateLabel(state, missingLanguages);

  String get whenLabel => daysUntil <= 0
      ? 'Scheduled today'
      : daysUntil == 1
      ? 'Scheduled tomorrow'
      : 'Scheduled in $daysUntil days ($firstScheduledDay)';

  static PreparationItem fromMap(Map<Object?, Object?> m) => PreparationItem(
    siteId: _s(m['siteId']) ?? '',
    siteName: _s(m['siteName']) ?? '',
    activityItemId: _s(m['activityItemId']) ?? '',
    activityName: _s(m['activityName']) ?? '',
    firstScheduledDay: _s(m['firstScheduledDay']) ?? '',
    daysUntil: _int(m['daysUntil']) ?? 0,
    peopleCount: _int(m['peopleCount']) ?? 0,
    state: _s(m['state']) ?? 'noVideo',
    videoId: _s(m['videoId']),
    missingLanguages: _list(m['missingLanguages']),
  );
}

/// A site's baseline activities and videos (`getVideoWorkspace`).
class VideoWorkspace {
  const VideoWorkspace({
    required this.siteId,
    required this.siteName,
    required this.canManage,
    required this.activities,
    required this.videos,
    this.baselineVersionNumber,
  });

  final String siteId;
  final String siteName;
  final bool canManage;
  final int? baselineVersionNumber;
  final List<WorkspaceActivity> activities;
  final List<VideoSummary> videos;

  bool get hasBaseline => baselineVersionNumber != null;

  static VideoWorkspace fromMap(Map<Object?, Object?> m) => VideoWorkspace(
    siteId: m['siteId'] as String,
    siteName: _s(m['siteName']) ?? '',
    canManage: m['canManage'] == true,
    baselineVersionNumber: m['baseline'] is Map
        ? (_int(_map(m['baseline'])['versionNumber']) ?? 0)
        : null,
    activities: [
      for (final a in (m['activities'] as List?) ?? const [])
        if (a is Map) WorkspaceActivity.fromMap(a),
    ],
    videos: [
      for (final v in (m['videos'] as List?) ?? const [])
        if (v is Map) VideoSummary.fromMap(v),
    ],
  );
}

/// One file of a version.
class VideoFile {
  const VideoFile({
    required this.language,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.durationSeconds,
    this.sourceType = 'upload',
    this.url,
  });

  /// `upload` (a file stored by JVA Safety) or `youtube` (a link).
  final String sourceType;
  final String? url;

  bool get isLink => sourceType == 'youtube';

  final String language;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final int durationSeconds;
}

/// The formal decision recorded on a version.
class VideoDecisionView {
  const VideoDecisionView({
    required this.decision,
    required this.reviewerName,
    required this.capacity,
    required this.reviewedAt,
    required this.decidedBy,
    this.decidedAt,
    this.rejectionReason,
    this.note,
  });

  final String decision;
  final String reviewerName;
  final String capacity;
  final String reviewedAt;
  final String decidedBy;
  final String? decidedAt;
  final String? rejectionReason;
  final String? note;

  String get capacityLabel => capacity == 'ceoOrProjectManager'
      ? 'CEO / Project Manager'
      : 'Quality Analyst';
}

/// One version of a video.
class VideoVersionView {
  const VideoVersionView({
    required this.versionId,
    required this.versionNumber,
    required this.status,
    required this.files,
    required this.activities,
    this.briefBaselineVersionNumber,
    this.decision,
    this.withdrawalReason,
    this.description,
    this.learningObjectives = const [],
    this.workTypeKeys = const [],
    this.sharedWorkTypeKeys = const [],
    this.sharedWorkTypeApprovedBy,
    this.sharedWorkTypeApprovedAt,
  });

  final String versionId;
  final int versionNumber;
  final String status;

  /// What the video covers and what a worker should be able to do after
  /// it — required before the version can be sent for review.
  final String? description;
  final List<String> learningObjectives;
  final List<String> workTypeKeys;
  final List<String> sharedWorkTypeKeys;
  final String? sharedWorkTypeApprovedBy;
  final String? sharedWorkTypeApprovedAt;
  bool get hasDetails =>
      (description ?? '').isNotEmpty && learningObjectives.isNotEmpty;
  final int? briefBaselineVersionNumber;
  final Map<String, VideoFile> files;
  final List<Map<Object?, Object?>> activities;
  final VideoDecisionView? decision;
  final String? withdrawalReason;

  static VideoVersionView fromMap(Map<Object?, Object?> m) {
    final decision = m['decision'] is Map ? _map(m['decision']) : null;
    final review = _map(decision?['inPersonReview']);
    final briefActivities = [
      for (final a in (_map(m['brief'])['activities'] as List?) ?? const [])
        if (a is Map) a,
    ];
    final briefWorkTypes = {
      for (final activity in briefActivities)
        ..._list(activity['workTypeKeys']),
    }.toList()..sort();
    return VideoVersionView(
      versionId: m['versionId'] as String,
      versionNumber: _int(m['versionNumber']) ?? 0,
      status: _s(m['status']) ?? 'draft',
      briefBaselineVersionNumber: _int(m['briefBaselineVersionNumber']),
      description: _s(m['description']),
      learningObjectives: _list(m['learningObjectives']),
      workTypeKeys: _list(m['workTypeKeys']).isNotEmpty
          ? _list(m['workTypeKeys'])
          : briefWorkTypes,
      sharedWorkTypeKeys: _list(m['sharedWorkTypeKeys']),
      sharedWorkTypeApprovedBy: _s(m['sharedWorkTypeApprovedBy']),
      sharedWorkTypeApprovedAt: _s(m['sharedWorkTypeApprovedAt']),
      files: {
        for (final e in _map(m['languages']).entries)
          if (e.key is String && e.value is Map)
            e.key as String: VideoFile(
              language: e.key as String,
              fileName: _s(_map(e.value)['fileName']) ?? '',
              sizeBytes: _int(_map(e.value)['sizeBytes']) ?? 0,
              sha256: _s(_map(e.value)['sha256']) ?? '',
              durationSeconds: _int(_map(e.value)['durationSeconds']) ?? 0,
              sourceType: _s(_map(e.value)['sourceType']) ?? 'upload',
              url: _s(_map(e.value)['url']),
            ),
      },
      activities: briefActivities,
      decision: decision == null
          ? null
          : VideoDecisionView(
              decision: _s(decision['decision']) ?? '',
              reviewerName: _s(review['reviewerName']) ?? '',
              capacity: _s(review['capacity']) ?? '',
              reviewedAt: _s(review['reviewedAt']) ?? '',
              decidedBy: _s(decision['decidedBy']) ?? '',
              decidedAt: _s(decision['decidedAt']),
              rejectionReason: _s(decision['rejectionReason']),
              note: _s(decision['note']),
            ),
      withdrawalReason: _s(_map(m['withdrawal'])['reason']),
    );
  }
}

/// One video with every version and its history (`getVideoDetail`).
class VideoDetail {
  const VideoDetail({
    required this.video,
    required this.canManage,
    this.canApproveSharing = false,
    required this.versions,
    required this.history,
    required this.names,
  });

  final VideoSummary video;
  final bool canManage;
  final bool canApproveSharing;
  final List<VideoVersionView> versions;
  final List<Map<Object?, Object?>> history;
  final Map<String, String> names;

  String nameOf(String? uid) => uid == null ? '' : (names[uid] ?? uid);

  static VideoDetail fromMap(Map<Object?, Object?> m) => VideoDetail(
    video: VideoSummary.fromMap(_map(m['video'])),
    canManage: m['canManage'] == true,
    canApproveSharing: m['canApproveSharing'] == true,
    versions: [
      for (final v in (m['versions'] as List?) ?? const [])
        if (v is Map) VideoVersionView.fromMap(v),
    ],
    history: [
      for (final h in (m['history'] as List?) ?? const [])
        if (h is Map) h,
    ],
    names: {
      for (final e in _map(m['names']).entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    },
  );
}

/// The approved video that meets a briefing requirement.
class BriefingVideo {
  const BriefingVideo({
    required this.videoId,
    required this.versionId,
    required this.versionNumber,
    required this.title,
    required this.durations,
    required this.coverage,
    this.links = const {},
  });

  final String videoId;
  final String versionId;
  final int versionNumber;
  final String title;

  /// Language → YouTube URL, for a language that is a YouTube LINK rather
  /// than an uploaded file (it is watched on YouTube, not in the app).
  final Map<String, String> links;

  /// Language → playing time (s).
  final Map<String, int> durations;

  /// Language → share already played (0–1).
  final Map<String, double> coverage;

  List<String> get languages =>
      videoLanguages.where(durations.containsKey).toList();
}

/// An alternative briefing awaiting this person's own acknowledgement.
class PendingAlternativeBriefing {
  const PendingAlternativeBriefing({
    required this.briefingId,
    required this.deliveredBy,
    this.deliveredAt,
    this.content,
  });

  final String briefingId;
  final String deliveredBy;
  final String? deliveredAt;
  final Map<Object?, Object?>? content;
}

/// One R3 briefing requirement with how it can be met.
class BriefingItem {
  const BriefingItem({
    required this.requirementId,
    required this.workerUid,
    required this.siteId,
    required this.siteName,
    required this.activityItemId,
    required this.activityName,
    required this.reason,
    required this.status,
    required this.onCurrentBaseline,
    required this.videoWatched,
    required this.alternativeBriefingAllowed,
    required this.pendingBriefings,
    this.learningState = 'outstanding',
    this.satisfiedByKind,
    this.videoFollowUp,
    this.video,
  });

  final String requirementId;
  final String workerUid;
  final String siteId;
  final String siteName;
  final String activityItemId;
  final String activityName;
  final String reason;
  final String status;
  final bool onCurrentBaseline;
  final bool videoWatched;
  final bool alternativeBriefingAllowed;
  final List<PendingAlternativeBriefing> pendingBriefings;
  final String? satisfiedByKind;
  final String? videoFollowUp;
  final BriefingVideo? video;

  /// The server's classification (`learning_assignments.ts`):
  /// outstanding, completed, superseded (an older Safety Plan baseline) or
  /// reassigned (no longer on that work).
  final String learningState;

  bool get outstanding => learningState == 'outstanding';
  bool get completed => learningState == 'completed';

  String get reasonLabel => switch (reason) {
    'changedActivity' => 'The activity changed in the Safety Plan',
    'carriedForward' => 'Carried forward to the new Safety Plan version',
    _ => 'Scheduled for this activity',
  };

  /// The honest status line — never claims a video was watched when it
  /// was met by an alternative briefing.
  String get statusLabel => outstanding
      ? 'Briefing outstanding — work is blocked until it is done'
      : learningState == 'superseded'
      ? 'Replaced — the Safety Plan was updated (kept for the record)'
      : learningState == 'reassigned'
      ? 'No longer assigned to this work (kept for the record)'
      : satisfiedByKind == 'alternativeBriefing'
      ? (videoFollowUp == 'videoAvailable'
            ? 'Briefed in person — the video is still due (not blocking)'
            : 'Briefed in person — video not yet available')
      : satisfiedByKind == 'dailyTextBriefing'
      ? 'Daily text briefing read and acknowledged'
      : 'Done — video watched and acknowledged';

  static BriefingItem fromMap(Map<Object?, Object?> m) {
    final video = m['video'] is Map ? _map(m['video']) : null;
    return BriefingItem(
      requirementId: m['requirementId'] as String,
      workerUid: _s(m['workerUid']) ?? '',
      siteId: _s(m['siteId']) ?? '',
      siteName: _s(m['siteName']) ?? '',
      activityItemId: _s(m['activityItemId']) ?? '',
      activityName: _s(m['activityName']) ?? '',
      reason: _s(m['reason']) ?? 'initial',
      status: _s(m['status']) ?? 'required',
      learningState:
          _s(m['learningState']) ??
          (m['status'] == 'satisfied' ? 'completed' : 'outstanding'),
      onCurrentBaseline: m['onCurrentBaseline'] == true,
      videoWatched: m['videoWatched'] == true,
      alternativeBriefingAllowed: m['alternativeBriefingAllowed'] == true,
      satisfiedByKind: _s(_map(m['satisfiedBy'])['kind']),
      videoFollowUp: _s(m['videoFollowUp']),
      video: video == null
          ? null
          : BriefingVideo(
              videoId: video['videoId'] as String,
              versionId: video['versionId'] as String,
              versionNumber: _int(video['versionNumber']) ?? 0,
              title: _s(video['title']) ?? '',
              durations: {
                for (final e in _map(video['languages']).entries)
                  if (e.key is String)
                    e.key as String:
                        _int(_map(e.value)['durationSeconds']) ?? 0,
              },
              coverage: {
                for (final e in _map(video['coverage']).entries)
                  if (e.key is String && e.value is num)
                    e.key as String: (e.value as num).toDouble(),
              },
              links: {
                for (final e in _map(video['languages']).entries)
                  if (e.key is String &&
                      _s(_map(e.value)['sourceType']) == 'youtube' &&
                      _s(_map(e.value)['url']) != null)
                    e.key as String: _s(_map(e.value)['url'])!,
              },
            ),
      pendingBriefings: [
        for (final b
            in (m['alternativeBriefingsAwaitingAcknowledgement'] as List?) ??
                const [])
          if (b is Map)
            PendingAlternativeBriefing(
              briefingId: b['briefingId'] as String,
              deliveredBy: _s(b['deliveredBy']) ?? '',
              deliveredAt: _s(b['deliveredAt']),
              content: b['content'] is Map ? _map(b['content']) : null,
            ),
      ],
    );
  }
}

/// A learning question or concern.
class LearningConcern {
  const LearningConcern({
    required this.concernId,
    required this.kind,
    required this.text,
    required this.status,
    required this.raisedBy,
    required this.subjectLabel,
    this.response,
    this.respondedBy,
    this.createdAt,
    this.requestedLanguage,
  });

  final String concernId;
  final String kind;
  final String text;
  final String status;
  final String raisedBy;
  final String subjectLabel;
  final String? response;
  final String? respondedBy;
  final String? createdAt;

  /// For a `languageUnavailable` concern: the language asked for.
  final String? requestedLanguage;

  bool get open => status == 'open';

  static LearningConcern fromMap(Map<Object?, Object?> m) {
    final subject = _map(m['subject']);
    return LearningConcern(
      concernId: m['concernId'] as String,
      kind: _s(m['kind']) ?? 'concern',
      requestedLanguage: _s(m['requestedLanguage']),
      text: _s(m['text']) ?? '',
      status: _s(m['status']) ?? 'open',
      raisedBy: _s(m['raisedBy']) ?? '',
      subjectLabel:
          _s(subject['title']) ??
          _s(subject['activityName']) ??
          (subject['kind'] == 'video' ? 'A video' : 'A briefing'),
      response: _s(m['response']),
      respondedBy: _s(m['respondedBy']),
      createdAt: _s(m['createdAt']),
    );
  }
}

/// A Foreman's, Site Manager's or Safety Officer's view of a site.
class CrewBriefings {
  const CrewBriefings({
    required this.siteId,
    required this.canRecordAlternative,
    required this.canAssist,
    required this.briefings,
    required this.names,
  });

  final String siteId;
  final bool canRecordAlternative;
  final bool canAssist;
  final List<BriefingItem> briefings;
  final Map<String, String> names;

  String nameOf(String uid) => names[uid] ?? uid;

  static CrewBriefings fromMap(Map<Object?, Object?> m) => CrewBriefings(
    siteId: m['siteId'] as String,
    canRecordAlternative: m['canRecordAlternative'] == true,
    canAssist: m['canAssist'] == true,
    briefings: [
      for (final b in (m['briefings'] as List?) ?? const [])
        if (b is Map) BriefingItem.fromMap(b),
    ],
    names: {
      for (final e in _map(m['names']).entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    },
  );
}

/// R4 learning compliance counts (`getLearningCompliance`).
class ComplianceCounts {
  const ComplianceCounts({
    this.outstanding = 0,
    this.completedByVideo = 0,
    this.completedInPerson = 0,
    this.inPersonVideoStillDue = 0,
    this.reassigned = 0,
    this.superseded = 0,
  });

  final int outstanding;
  final int completedByVideo;
  final int completedInPerson;
  final int inPersonVideoStillDue;
  final int reassigned;
  final int superseded;

  static ComplianceCounts fromMap(Object? raw) {
    final m = _map(raw);
    return ComplianceCounts(
      outstanding: _int(m['outstanding']) ?? 0,
      completedByVideo: _int(m['completedByVideo']) ?? 0,
      completedInPerson: _int(m['completedInPerson']) ?? 0,
      inPersonVideoStillDue: _int(m['inPersonVideoStillDue']) ?? 0,
      reassigned: _int(m['reassigned']) ?? 0,
      superseded: _int(m['superseded']) ?? 0,
    );
  }
}

/// One activity (under its baseline) in the compliance view.
class ComplianceActivity {
  const ComplianceActivity({
    required this.siteId,
    required this.siteName,
    required this.activityItemId,
    required this.activityName,
    required this.onCurrentBaseline,
    required this.counts,
    this.videoId,
    this.videoTitle,
    this.missingLanguages = const [],
    this.unsuitableConcerns = 0,
    this.languageConcerns = 0,
    this.openP1Issues = 0,
    this.nextScheduleId,
    this.nextEntryId,
  });

  final String siteId;
  final String siteName;
  final String activityItemId;
  final String activityName;
  final bool onCurrentBaseline;
  final ComplianceCounts counts;
  final String? videoId;
  final String? videoTitle;
  final List<String> missingLanguages;
  final int unsuitableConcerns;
  final int languageConcerns;
  final int openP1Issues;
  final String? nextScheduleId;
  final String? nextEntryId;

  static ComplianceActivity fromMap(Map<Object?, Object?> m) {
    final video = m['video'] is Map ? _map(m['video']) : null;
    final concerns = _map(m['openConcerns']);
    final next = m['nextEntry'] is Map ? _map(m['nextEntry']) : null;
    return ComplianceActivity(
      siteId: _s(m['siteId']) ?? '',
      siteName: _s(m['siteName']) ?? '',
      activityItemId: _s(m['activityItemId']) ?? '',
      activityName: _s(m['activityName']) ?? '',
      onCurrentBaseline: m['onCurrentBaseline'] == true,
      counts: ComplianceCounts.fromMap(m['counts']),
      videoId: _s(video?['videoId']),
      videoTitle: _s(video?['title']),
      missingLanguages: _list(video?['missingLanguages']),
      unsuitableConcerns: _int(concerns['unsuitable']) ?? 0,
      languageConcerns: _int(concerns['language']) ?? 0,
      openP1Issues: _int(m['openP1Issues']) ?? 0,
      nextScheduleId: _s(next?['scheduleId']),
      nextEntryId: _s(next?['entryId']),
    );
  }
}

/// One person in the compliance view.
class ComplianceWorker {
  const ComplianceWorker({
    required this.uid,
    required this.name,
    required this.counts,
    required this.outstanding,
    required this.inPersonVideoDue,
  });

  final String uid;
  final String name;
  final ComplianceCounts counts;
  final List<String> outstanding;
  final List<String> inPersonVideoDue;

  static ComplianceWorker fromMap(Map<Object?, Object?> m) => ComplianceWorker(
    uid: _s(m['uid']) ?? '',
    name: _s(m['name']) ?? '',
    counts: ComplianceCounts.fromMap(m['counts']),
    outstanding: _list(m['outstanding']),
    inPersonVideoDue: _list(m['inPersonVideoDue']),
  );
}

/// The cross-site R4 learning compliance view.
class LearningCompliance {
  const LearningCompliance({
    required this.canRaiseFindings,
    required this.sites,
    required this.activities,
    required this.workers,
    required this.activitiesMissingALanguage,
    required this.openLanguageConcerns,
  });

  final bool canRaiseFindings;
  final List<({String siteId, String siteName, ComplianceCounts counts})> sites;
  final List<ComplianceActivity> activities;
  final List<ComplianceWorker> workers;
  final int activitiesMissingALanguage;
  final int openLanguageConcerns;

  static LearningCompliance fromMap(Map<Object?, Object?> m) {
    final gaps = _map(m['languageGaps']);
    return LearningCompliance(
      canRaiseFindings: m['canRaiseFindings'] == true,
      sites: [
        for (final s in (m['sites'] as List?) ?? const [])
          if (s is Map)
            (
              siteId: _s(s['siteId']) ?? '',
              siteName: _s(s['siteName']) ?? '',
              counts: ComplianceCounts.fromMap(s['counts']),
            ),
      ],
      activities: [
        for (final a in (m['activities'] as List?) ?? const [])
          if (a is Map) ComplianceActivity.fromMap(a),
      ],
      workers: [
        for (final w in (m['workers'] as List?) ?? const [])
          if (w is Map) ComplianceWorker.fromMap(w),
      ],
      activitiesMissingALanguage: _int(gaps['activitiesMissingALanguage']) ?? 0,
      openLanguageConcerns: _int(gaps['openLanguageConcerns']) ?? 0,
    );
  }
}

/// One language of a published video, as the library plays it.
class PublishedLanguage {
  const PublishedLanguage({
    required this.language,
    required this.durationSeconds,
    this.youTubeUrl,
  });

  final String language;
  final int durationSeconds;

  /// Set when this language is a YouTube link.
  final String? youTubeUrl;
}

/// A published (approved, current) video anyone allowed may watch.
class PublishedVideo {
  const PublishedVideo({
    required this.videoId,
    required this.title,
    required this.versionId,
    required this.activityNames,
    required this.languages,
    this.versionNumber,
    this.siteName,
    this.projectName,
  });

  final String videoId;
  final String title;
  final String versionId;
  final int? versionNumber;
  final String? siteName;
  final String? projectName;
  final List<String> activityNames;
  final List<PublishedLanguage> languages;

  static PublishedVideo fromMap(Map<Object?, Object?> m) => PublishedVideo(
    videoId: m['videoId'] as String,
    title: _s(m['title']) ?? '',
    versionId: m['versionId'] as String,
    versionNumber: _int(m['versionNumber']),
    siteName: _s(m['siteName']),
    projectName: _s(m['projectName']),
    activityNames: _list(m['activityNames']),
    languages: [
      for (final l in videoLanguages)
        if (_map(m['languages'])[l] is Map)
          PublishedLanguage(
            language: l,
            durationSeconds:
                _int(_map(_map(m['languages'])[l])['durationSeconds']) ?? 0,
            youTubeUrl:
                _s(_map(_map(m['languages'])[l])['sourceType']) == 'youtube'
                ? _s(_map(_map(m['languages'])[l])['url'])
                : null,
          ),
    ],
  );
}
