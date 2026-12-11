/// P6 — Gemini extraction of a Safety Plan version into PROPOSALS, as
/// served by `getSafetyPlanAiExtraction` (`ai_extraction_callable.ts`).
///
/// A proposal is a suggestion only. It becomes plan content when the Admin
/// adopts it — then it is an ordinary UNVERIFIED item for the Safety
/// Officer — or it is rejected. Nothing here is verified or approved.
library;

String? _s(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
int _i(Object? v) => v is num ? v.toInt() : 0;
List<Map<Object?, Object?>> _maps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e,
];

/// Whether extraction may run, and why not.
class AiExtractionGate {
  const AiExtractionGate({required this.enabled, this.reason, this.message});

  final bool enabled;

  /// `gatesNotCleared`, `notConfigured` or `localEnvironment`.
  final String? reason;
  final String? message;

  static AiExtractionGate fromMap(Object? raw) {
    final m = raw is Map ? raw : const {};
    return AiExtractionGate(
      enabled: m['enabled'] == true,
      reason: _s(m['reason']),
      message: _s(m['message']),
    );
  }
}

/// A source document the run did not send, and why.
class AiSkippedDocument {
  const AiSkippedDocument({
    required this.title,
    required this.reason,
    this.note,
  });

  final String title;
  final String reason;
  final String? note;
}

/// One extraction run.
class AiExtractionRun {
  const AiExtractionRun({
    required this.runId,
    required this.status,
    required this.documentTitles,
    required this.skipped,
    required this.droppedReasons,
    this.model,
    this.startedAt,
    this.itemCount = 0,
    this.findingCount = 0,
    this.flaggedCount = 0,
    this.truncated = false,
    this.errorMessage,
    this.warnings = const [],
  });

  /// `noAhaDocument` / `noSafetyPlanDocument`: what was missing.
  final List<String> warnings;

  final String runId;

  /// `running`, `completed` or `failed`.
  final String status;
  final String? model;
  final DateTime? startedAt;
  final List<String> documentTitles;
  final List<AiSkippedDocument> skipped;
  final List<String> droppedReasons;
  final int itemCount;
  final int findingCount;
  final int flaggedCount;
  final bool truncated;
  final String? errorMessage;

  bool get completed => status == 'completed';
  bool get failed => status == 'failed';

  static AiExtractionRun fromMap(Map<Object?, Object?> m) {
    final counts = m['counts'] is Map ? m['counts'] as Map : const {};
    final started = m['startedAtMs'];
    return AiExtractionRun(
      runId: _s(m['runId']) ?? '',
      status: _s(m['status']) ?? 'failed',
      model: _s(m['model']),
      startedAt: started is num
          ? DateTime.fromMillisecondsSinceEpoch(started.toInt())
          : null,
      documentTitles: [
        for (final d in _maps(m['documents'])) _s(d['title']) ?? 'Document',
      ],
      skipped: [
        for (final d in _maps(m['skippedDocuments']))
          AiSkippedDocument(
            title: _s(d['title']) ?? 'Document',
            reason: _s(d['reason']) ?? 'skipped',
            note: _s(d['note']),
          ),
      ],
      droppedReasons: [
        for (final d in _maps(m['dropped'])) _s(d['reason']) ?? 'invalid',
      ],
      itemCount: _i(counts['items']),
      findingCount: _i(counts['findings']),
      flaggedCount: _i(counts['flagged']),
      truncated: m['truncated'] == true,
      errorMessage: _s(m['errorMessage']),
      warnings: [
        for (final w in (m['warnings'] as List?) ?? const [])
          if (w is String) w,
      ],
    );
  }
}

/// A flag on a proposal — from Gemini (`model`) or from the server's checks
/// (`validator`).
class AiProposalFlag {
  const AiProposalFlag({
    required this.type,
    required this.note,
    required this.origin,
  });

  final String type;
  final String note;
  final String origin;

  /// Human words for the flag type.
  String get label => switch (type) {
    'notVerbatim' => 'Not word-for-word',
    'aiClassification' => 'AI classification',
    'parentUnresolved' => 'Parent not identified',
    'ambiguity' => 'Ambiguous',
    'missing' => 'Missing information',
    'conflict' => 'Conflicting source',
    _ => type,
  };
}

/// Where a proposal comes from in the source.
class AiCitation {
  const AiCitation({
    required this.documentRevisionId,
    required this.documentTitle,
    required this.page,
    this.section,
  });

  final String documentRevisionId;
  final String documentTitle;
  final int page;
  final String? section;

  String get label =>
      '$documentTitle · page $page${section == null ? '' : ' · $section'}';

  static AiCitation fromMap(Object? raw) {
    final m = raw is Map ? raw : const {};
    return AiCitation(
      documentRevisionId: _s(m['documentRevisionId']) ?? '',
      documentTitle: _s(m['documentTitle']) ?? 'Document',
      page: _i(m['page']),
      section: _s(m['section']),
    );
  }
}

/// One proposal: an item (`kind == item`) or a finding (`kind == finding`).
class AiProposal {
  const AiProposal({
    required this.proposalId,
    required this.runId,
    required this.kind,
    required this.status,
    required this.citation,
    required this.flags,
    this.type,
    this.issueType,
    this.category,
    this.fields = const {},
    this.description,
    this.sourceText,
    this.parentProposalId,
    this.adoptedItemId,
    this.rejectReason,
    this.deferReason,
  });

  final String proposalId;
  final String runId;
  final String kind;

  /// `proposed`, `deferred`, `adopted` or `rejected`.
  final String status;
  final AiCitation citation;
  final List<AiProposalFlag> flags;

  /// Item type (`workPackage` … `control`) for an item proposal.
  final String? type;

  /// `gap`, `ambiguity` or `conflict`: the review-issue type a finding
  /// becomes if a person raises it.
  final String? issueType;

  /// What a finding is about: `extractionUncertainty`,
  /// `sourceInconsistency` or `sourceStatedIncomplete` (null on findings
  /// extracted before 2026-12-08). Findings are advisory and never block.
  final String? category;
  final Map<String, String> fields;
  final String? description;
  final String? sourceText;
  final String? parentProposalId;
  final String? adoptedItemId;
  final String? rejectReason;

  /// Why the Admin deferred it (still undecided).
  final String? deferReason;

  bool get isItem => kind == 'item';

  /// Proposed or deferred: still to be adopted or rejected.
  bool get isUndecided => status == 'proposed' || status == 'deferred';
  bool get isDeferred => status == 'deferred';
  bool get parentUnresolved => flags.any((f) => f.type == 'parentUnresolved');

  String get title =>
      fields['name'] ??
      fields['title'] ??
      fields['description'] ??
      description ??
      '(untitled)';

  static AiProposal fromMap(Map<Object?, Object?> m) {
    final rawFields = m['fields'] is Map ? m['fields'] as Map : const {};
    return AiProposal(
      proposalId: _s(m['proposalId']) ?? '',
      runId: _s(m['runId']) ?? '',
      kind: _s(m['kind']) ?? 'item',
      status: _s(m['status']) ?? 'proposed',
      citation: AiCitation.fromMap(m['citation']),
      flags: [
        for (final f in _maps(m['flags']))
          AiProposalFlag(
            type: _s(f['type']) ?? 'flag',
            note: _s(f['note']) ?? '',
            origin: _s(f['origin']) ?? 'model',
          ),
      ],
      type: _s(m['type']),
      issueType: _s(m['issueType']),
      category: _s(m['category']),
      fields: {
        for (final e in rawFields.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
      description: _s(m['description']),
      sourceText: _s(m['sourceText']),
      parentProposalId: _s(m['parentProposalId']),
      adoptedItemId: _s(m['adoptedItemId']),
      rejectReason: _s(m['rejectReason']),
      deferReason: _s(m['deferReason']),
    );
  }
}

/// Everything the review panel shows.
class AiExtractionState {
  const AiExtractionState({
    required this.gate,
    required this.runs,
    required this.proposals,
    this.runRegion,
  });

  final AiExtractionGate gate;

  /// The Cloud Functions region the extraction callable is pinned to
  /// (P15); null when not configured — extraction then cannot be called.
  final String? runRegion;
  final List<AiExtractionRun> runs;
  final List<AiProposal> proposals;

  /// Undecided ITEM proposals: the only ones that block submission.
  int get undecided => proposals.where((p) => p.isItem && p.isUndecided).length;

  /// Advisory AI findings no one has raised or dismissed yet.
  int get openFindings =>
      proposals.where((p) => !p.isItem && p.isUndecided).length;

  bool get running => runs.any((r) => r.status == 'running');

  AiProposal? byId(String? id) {
    for (final p in proposals) {
      if (p.proposalId == id) return p;
    }
    return null;
  }

  static AiExtractionState fromMap(Map<Object?, Object?> m) =>
      AiExtractionState(
        gate: AiExtractionGate.fromMap(m['gate']),
        runRegion: _s(m['runRegion']),
        runs: [for (final r in _maps(m['runs'])) AiExtractionRun.fromMap(r)],
        proposals: [
          for (final p in _maps(m['proposals'])) AiProposal.fromMap(p),
        ],
      );
}
