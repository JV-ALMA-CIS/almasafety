/// UPGRADE PHASE 3b — the app's view of PROJECT INDUCTION, read from the
/// Phase 3a callables in `functions/src/induction_callable.ts`
/// (docs/ALMASAFETY_UPGRADE_PLAN.md, P3-1 to P3-13, B1–B3, C1, C2, D-1 to
/// D-3, D-10). Everything is decided on the server; these classes only
/// read what it returns.
library;

/// A person's EFFECTIVE induction status on one project.
enum InductionStatus {
  notApplicable,
  notInducted,
  awaitingSignOff,
  grandfathered,
  inducted,
  reAcknowledgementDue,
  expired;

  static InductionStatus parse(Object? raw) => InductionStatus.values
      .firstWhere((s) => s.name == raw, orElse: () => notInducted);

  /// Whether a Pre-Start GO is accepted. Awaiting sign-off never blocks
  /// (B1).
  bool get cleared =>
      this != notInducted && this != reAcknowledgementDue && this != expired;
}

/// A content version's place in Admin adopts → Safety Officer verifies →
/// Site Manager publishes.
enum InductionVersionStatus {
  draft,
  adopted,
  verified,
  published,
  superseded;

  static InductionVersionStatus parse(Object? raw) => InductionVersionStatus
      .values
      .firstWhere((s) => s.name == raw, orElse: () => draft);
}

class InductionSection {
  const InductionSection({required this.heading, required this.body});

  final String heading;
  final String body;

  Map<String, Object?> toMap() => {'heading': heading, 'body': body};

  static InductionSection fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    return InductionSection(
      heading: _text(map['heading']),
      body: _text(map['body']),
    );
  }
}

class InductionLanguageContent {
  const InductionLanguageContent({required this.title, required this.sections});

  static const empty = InductionLanguageContent(title: '', sections: []);

  final String title;
  final List<InductionSection> sections;

  Map<String, Object?> toMap() => {
    'title': title,
    'sections': [for (final s in sections) s.toMap()],
  };

  static InductionLanguageContent fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    final sections = map['sections'];
    return InductionLanguageContent(
      title: _text(map['title']),
      sections: [
        if (sections is List)
          for (final s in sections) InductionSection.fromMap(s),
      ],
    );
  }
}

/// Both languages of one version (B3: both are required to publish).
class InductionContent {
  const InductionContent({required this.en, required this.sw});

  final InductionLanguageContent en;
  final InductionLanguageContent sw;

  InductionLanguageContent of(String languageCode) =>
      languageCode == 'sw' ? sw : en;

  Map<String, Object?> toMap() => {'en': en.toMap(), 'sw': sw.toMap()};

  static InductionContent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return InductionContent(
      en: InductionLanguageContent.fromMap(raw['en']),
      sw: InductionLanguageContent.fromMap(raw['sw']),
    );
  }
}

/// The six areas an AI language-quality check must cover (B3, C2).
const languageCheckAreas = [
  'spelling',
  'grammar',
  'clarity',
  'naturalPhrasing',
  'consistency',
  'englishAlignment',
];

class LanguageCheckFinding {
  const LanguageCheckFinding({
    required this.area,
    required this.concern,
    this.suggestion,
    this.uncertain = false,
  });

  final String area;
  final String concern;
  final String? suggestion;
  final bool uncertain;

  Map<String, Object?> toMap() => {
    'area': area,
    'concern': concern,
    'suggestion': suggestion,
    'uncertain': uncertain,
  };

  static LanguageCheckFinding fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    final suggestion = map['suggestion'];
    return LanguageCheckFinding(
      area: _text(map['area']),
      concern: _text(map['concern']),
      suggestion: suggestion is String && suggestion.isNotEmpty
          ? suggestion
          : null,
      uncertain: map['uncertain'] == true,
    );
  }
}

/// The recorded AI language-quality check of one exact content version.
/// It approves nothing.
class LanguageCheck {
  const LanguageCheck({
    required this.issuesFlagged,
    required this.findings,
    required this.checkedOn,
  });

  final bool issuesFlagged;
  final List<LanguageCheckFinding> findings;
  final String checkedOn;

  static LanguageCheck? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final findings = raw['findings'];
    return LanguageCheck(
      issuesFlagged: raw['result'] == 'issuesFlagged',
      findings: [
        if (findings is List)
          for (final f in findings) LanguageCheckFinding.fromMap(f),
      ],
      checkedOn: _text(raw['checkedOn']),
    );
  }
}

class InductionVersion {
  const InductionVersion({
    required this.versionId,
    required this.versionNumber,
    required this.status,
    required this.content,
    required this.complete,
    required this.contentHash,
    required this.languageChecked,
    this.languageCheck,
    this.kiswahiliEditedBy = const [],
    this.returnReason,
    this.adoptedBy,
    this.verifiedBy,
    this.publishedBy,
  });

  final String versionId;
  final int versionNumber;
  final InductionVersionStatus status;
  final InductionContent content;
  final bool complete;
  final String contentHash;

  /// The AI check covers exactly the current text.
  final bool languageChecked;
  final LanguageCheck? languageCheck;

  /// Safety Officers who edited the Kiswahili (C2): none of them may
  /// verify this version.
  final List<String> kiswahiliEditedBy;
  final String? returnReason;
  final String? adoptedBy;
  final String? verifiedBy;
  final String? publishedBy;

  /// Whether [uid] did work on this version that bars them from
  /// verifying it (C2). The server enforces the same rule.
  bool barredFromVerifying(String uid) =>
      kiswahiliEditedBy.contains(uid) || adoptedBy == uid;

  static InductionVersion fromMap(Map<Object?, Object?> map) {
    final edited = map['kiswahiliEditedBy'];
    return InductionVersion(
      versionId: _text(map['versionId']),
      versionNumber: (map['versionNumber'] as num?)?.toInt() ?? 0,
      status: InductionVersionStatus.parse(map['status']),
      content:
          InductionContent.fromMap(map['content']) ??
          const InductionContent(
            en: InductionLanguageContent.empty,
            sw: InductionLanguageContent.empty,
          ),
      complete: map['complete'] == true,
      contentHash: _text(map['contentHash']),
      languageChecked: map['languageChecked'] == true,
      languageCheck: LanguageCheck.fromMap(map['languageCheck']),
      kiswahiliEditedBy: [if (edited is List) ...edited.whereType<String>()],
      returnReason: _optional(map['returnReason']),
      adoptedBy: _optional(map['adoptedBy']),
      verifiedBy: _optional(map['verifiedBy']),
      publishedBy: _optional(map['publishedBy']),
    );
  }
}

class InductionProgramme {
  const InductionProgramme({
    required this.projectId,
    required this.currentVersionNumber,
    required this.applies,
    required this.versions,
  });

  final String projectId;
  final int? currentVersionNumber;

  /// Induction applies from the first publication (B1).
  final bool applies;

  /// Newest first.
  final List<InductionVersion> versions;

  /// The version still moving through the chain, if any.
  InductionVersion? get inProgress => versions
      .where(
        (v) =>
            v.status == InductionVersionStatus.draft ||
            v.status == InductionVersionStatus.adopted ||
            v.status == InductionVersionStatus.verified,
      )
      .firstOrNull;

  InductionVersion? get current => versions
      .where((v) => v.status == InductionVersionStatus.published)
      .firstOrNull;

  static InductionProgramme fromMap(Map<Object?, Object?> map) {
    final versions = map['versions'];
    return InductionProgramme(
      projectId: _text(map['projectId']),
      currentVersionNumber: (map['currentVersionNumber'] as num?)?.toInt(),
      applies: map['enforcementStartedAt'] != null,
      versions: [
        if (versions is List)
          for (final v in versions.whereType<Map<Object?, Object?>>())
            InductionVersion.fromMap(v),
      ],
    );
  }
}

/// One person in a project's induction register.
class RegisterPerson {
  const RegisterPerson({
    required this.uid,
    required this.name,
    required this.role,
    required this.status,
    this.phone,
    this.siteIds = const [],
    this.primaryForemanUid,
    this.versionNumber,
  });

  final String uid;
  final String name;

  /// 'foreman' or 'worker'.
  final String role;
  final InductionStatus status;

  /// Given to the Site Manager only.
  final String? phone;
  final List<String> siteIds;
  final String? primaryForemanUid;
  final int? versionNumber;

  bool get isForeman => role == 'foreman';

  static RegisterPerson fromMap(Map<Object?, Object?> map) {
    final sites = map['siteIds'];
    return RegisterPerson(
      uid: _text(map['uid']),
      name: _text(map['name']),
      role: _text(map['role']),
      status: InductionStatus.parse(map['status']),
      phone: _optional(map['phone']),
      siteIds: [if (sites is List) ...sites.whereType<String>()],
      primaryForemanUid: _optional(map['primaryForemanUid']),
      versionNumber: (map['versionNumber'] as num?)?.toInt(),
    );
  }
}

class InductionRegister {
  const InductionRegister({
    required this.applies,
    required this.currentVersionNumber,
    required this.people,
    this.openSessions = const [],
    this.pastSessions = const [],
  });

  final bool applies;
  final int? currentVersionNumber;
  final List<RegisterPerson> people;

  /// The project's currently OPEN sessions, from the server on every
  /// register load (never screen-local state).
  final List<InductionSessionSummary> openSessions;

  /// Recently CLOSED sessions with their evidence (the project's
  /// record of what was inducted, discussed and signed).
  final List<InductionSessionSummary> pastSessions;

  int count(InductionStatus status) =>
      people.where((p) => p.status == status).length;

  static InductionRegister fromMap(Map<Object?, Object?> map) {
    final people = map['people'];
    final sessions = map['openSessions'];
    return InductionRegister(
      applies: map['applies'] == true,
      currentVersionNumber: (map['currentVersionNumber'] as num?)?.toInt(),
      people: [
        if (people is List)
          for (final p in people.whereType<Map<Object?, Object?>>())
            RegisterPerson.fromMap(p),
      ],
      openSessions: [
        if (sessions is List)
          for (final s in sessions.whereType<Map<Object?, Object?>>())
            InductionSessionSummary.fromMap(s),
      ],
      pastSessions: [
        if (map['pastSessions'] is List)
          for (final s in (map['pastSessions'] as List).whereType<
            Map<Object?, Object?>
          >())
            InductionSessionSummary.fromMap(s),
      ],
    );
  }
}

/// One evidence file attached to an induction session: the project's
/// Safety Plan, the record of what was discussed, signed
/// acknowledgement forms, consent forms, or anything else.
class InductionEvidence {
  const InductionEvidence({
    required this.path,
    required this.fileName,
    this.kind = 'other',
    this.contentType = '',
    this.sizeBytes = 0,
  });

  final String path;
  final String fileName;

  /// `safetyPlan`, `discussionRecord`, `acknowledgementForm`,
  /// `consentForm` or `other`.
  final String kind;
  final String contentType;
  final int sizeBytes;

  static InductionEvidence fromMap(Map<Object?, Object?> map) =>
      InductionEvidence(
        path: _text(map['path']),
        fileName: _text(map['fileName']),
        kind: _text(map['kind']).isEmpty ? 'other' : _text(map['kind']),
        contentType: _text(map['contentType']),
        sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      );
}

/// One invitee of an open induction session, as the server lists them.
class InductionSessionInvitee {
  const InductionSessionInvitee({
    required this.uid,
    required this.name,
    this.acknowledged = false,
  });

  final String uid;
  final String name;
  final bool acknowledged;

  static InductionSessionInvitee fromMap(Map<Object?, Object?> map) =>
      InductionSessionInvitee(
        uid: _text(map['uid']),
        name: _text(map['name']),
        acknowledged: map['acknowledged'] == true,
      );
}

/// An OPEN induction session, as listed by the server: in the register
/// for Site Managers and Safety Officers, and for a Foreman only when
/// they are its recorded assisting Foreman.
class InductionSessionSummary {
  const InductionSessionSummary({
    required this.sessionId,
    required this.projectId,
    this.versionNumber,
    this.conductedBy,
    this.assistingForemanUid,
    this.invitees = const [],
    this.acknowledgedUids = const [],
    this.evidence = const [],
    this.createdAtMillis,
  });

  final String sessionId;
  final String projectId;
  final int? versionNumber;
  final String? conductedBy;
  final String? assistingForemanUid;
  final List<InductionSessionInvitee> invitees;
  final List<String> acknowledgedUids;

  /// Evidence files attached to the session (Safety Plan, discussion
  /// record, signed forms) — the project's disputable record.
  final List<InductionEvidence> evidence;
  final int? createdAtMillis;

  static InductionSessionSummary fromMap(Map<Object?, Object?> map) {
    final invitees = map['invitees'];
    final acked = map['acknowledgedUids'];
    return InductionSessionSummary(
      sessionId: _text(map['sessionId']),
      projectId: _text(map['projectId']),
      versionNumber: (map['versionNumber'] as num?)?.toInt(),
      conductedBy: _optional(map['conductedBy']),
      assistingForemanUid: _optional(map['assistingForemanUid']),
      invitees: [
        if (invitees is List)
          for (final i in invitees.whereType<Map<Object?, Object?>>())
            InductionSessionInvitee.fromMap(i),
      ],
      acknowledgedUids: [if (acked is List) ...acked.whereType<String>()],
      evidence: [
        if (map['evidence'] is List)
          for (final e in (map['evidence'] as List).whereType<
            Map<Object?, Object?>
          >())
            InductionEvidence.fromMap(e),
      ],
      createdAtMillis: (map['createdAt'] as num?)?.toInt(),
    );
  }
}

/// A Foreman's or Worker's own induction on one project.
class MyProjectInduction {
  const MyProjectInduction({
    required this.projectId,
    required this.status,
    required this.currentVersionNumber,
    required this.content,
    required this.openSessions,
  });

  final String projectId;
  final InductionStatus status;
  final int? currentVersionNumber;
  final InductionContent? content;

  /// Open sessions this person is invited to and has not acknowledged.
  final List<String> openSessions;

  static MyProjectInduction fromMap(Map<Object?, Object?> map) {
    final sessions = map['openSessions'];
    return MyProjectInduction(
      projectId: _text(map['projectId']),
      status: InductionStatus.parse(map['status']),
      currentVersionNumber: (map['currentVersionNumber'] as num?)?.toInt(),
      content: InductionContent.fromMap(map['content']),
      openSessions: [if (sessions is List) ...sessions.whereType<String>()],
    );
  }
}

/// The acknowledgement statement keys every acknowledgement confirms.
const inductionStatementKeys = [
  'receivedMyself',
  'understood',
  'hadChanceToAsk',
];

/// How the person's own acknowledgement is made on their own account.
enum InductionAckMethod { ownDevice, sharedDevice }

String _text(Object? raw) => raw is String ? raw : '';
String? _optional(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;
