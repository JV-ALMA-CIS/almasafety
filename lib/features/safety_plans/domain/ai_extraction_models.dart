/// P6 — Gemini extraction of a Safety Plan version into PROPOSALS, as
/// served by `getSafetyPlanAiExtraction` (`ai_extraction_callable.ts`).
///
/// A proposal is a suggestion only. It becomes plan content when the Admin
/// adopts it — then it is an ordinary UNVERIFIED item for the Safety
/// Officer — or it is rejected. Nothing here is verified or approved.
library;

import 'safety_plan_models.dart';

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

  /// Informational only: the model's own classification (e.g. a control's
  /// `controlType`), shown so the Admin can confirm it. It is NOT an
  /// extraction error, carries no severity, and never holds a proposal
  /// back — every other flag type needs the Admin's judgement.
  bool get isInformational => type == 'aiClassification';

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
    this.decision,
    this.decidedByName,
    this.order = 0,
  });

  final String proposalId;
  final String runId;
  final String kind;

  /// `proposed`, `deferred`, `adopted`, `rejected`, or `decided` (a finding
  /// the Safety Officer wrote a decision on).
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
  /// extracted before 2026-12-08). Findings never hold the Admin back; the
  /// Safety Officer decides each before verifying everything.
  final String? category;
  final Map<String, String> fields;
  final String? description;
  final String? sourceText;
  final String? parentProposalId;
  final String? adoptedItemId;
  final String? rejectReason;

  /// Why the Admin deferred it (still undecided).
  final String? deferReason;

  /// The Safety Officer's decision on a finding, and who wrote it.
  final String? decision;
  final String? decidedByName;

  /// The proposal's position in its run (parents first); used only to
  /// pick the earliest of several *unflagged* site proposals, exactly as
  /// the server adopts in this order.
  final int order;

  bool get isItem => kind == 'item';

  /// Proposed or deferred: still to be adopted or rejected.
  bool get isUndecided => status == 'proposed' || status == 'deferred';
  bool get isDeferred => status == 'deferred';
  bool get parentUnresolved => flags.any((f) => f.type == 'parentUnresolved');

  /// Any flag needing the Admin's judgement — everything except the
  /// informational AI-classification confirmations.
  bool get hasGenuineFlags => flags.any((f) => !f.isInformational);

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
      decision: _s(m['decision']),
      decidedByName: _s(m['decidedByName']),
      order: _i(m['order']),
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

  /// Proposals with at least one genuine flag. The informational
  /// AI-classification confirmations (one on nearly every control) are
  /// deliberately excluded — they are not extraction errors.
  int get genuinelyFlagged => proposals.where((p) => p.hasGenuineFlags).length;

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

/// The one site proposal bulk adoption may adopt as THE site, or null
/// when a person must choose first. Mirrors the server's bulk guard in
/// `adoptAllSafetyPlanAiProposals` exactly:
///
/// - an already-adopted site proposal is canonical;
/// - a single proposed site is canonical;
/// - several proposed sites are canonical only when NONE carries a
///   genuine flag — then the earliest proposed wins, as the server
///   adopts sites in proposal order;
/// - conflicting or ambiguous sites are NEVER settled by proposal
///   order alone: bulk adoption stands aside and the Admin adopts the
///   correct site proposal individually (correcting its fields from
///   the Safety Plan, the primary identity source, if needed).
String? canonicalSiteProposalId(List<AiProposal> proposals) {
  AiProposal? adopted;
  for (final p in proposals) {
    if (p.type == 'site' &&
        p.status == 'adopted' &&
        (adopted == null || p.order < adopted.order)) {
      adopted = p;
    }
  }
  if (adopted != null) return adopted.proposalId;
  final proposed = [
    for (final p in proposals)
      if (p.type == 'site' && p.status == 'proposed') p,
  ];
  if (proposed.isEmpty) return null;
  if (proposed.length == 1) return proposed.single.proposalId;
  if (proposed.any((p) => p.hasGenuineFlags)) return null;
  proposed.sort((a, b) => a.order.compareTo(b.order));
  return proposed.first.proposalId;
}

/// Whether "Adopt All" can adopt [proposal] as proposed, mirroring the
/// server's adoption rules (`adoptProposal` in
/// `ai_extraction_callable.ts`) exactly — parents first, exactly one
/// canonical site, work packages / emergency info reparented to the
/// one active site, a single unambiguous active parent for a
/// parentless item, and NEVER for a proposal flagged
/// `parentUnresolved` (its parent is a person's choice, via the parent
/// chooser). Findings are never bulk-adopted. Nothing is attached to
/// an arbitrary parent merely to make it adoptable.
bool bulkAdoptable(
  AiProposal proposal,
  List<AiProposal> proposals, {
  required int activeSiteItemCount,
  required Map<String, int> activeItemCountByType,
}) {
  if (!proposal.isItem || proposal.status != 'proposed') return false;
  final byId = {for (final p in proposals) p.proposalId: p};
  final canonicalId = canonicalSiteProposalId(proposals);
  final canonical = canonicalId == null ? null : byId[canonicalId];
  // The site that will be active when this proposal's turn comes in a
  // bulk run: the one active site item, or the canonical proposed site
  // the run adopts first.
  final siteWillBeActive =
      activeSiteItemCount == 1 ||
      (canonical != null && canonical.status == 'proposed');
  bool underSiteFallback(AiProposal p) =>
      (p.type == 'workPackage' || p.type == 'emergencyInfo') &&
      siteWillBeActive;

  if (proposal.type == 'site') return proposal.proposalId == canonicalId;

  final seen = <String>{};
  var current = proposal;
  while (true) {
    if (!seen.add(current.proposalId)) return false;
    final parent = byId[current.parentProposalId];
    if (parent == null) {
      // Parentless, or its linked parent no longer exists. A dangling
      // link gets only the under-site fallback, as on the server.
      if (current.parentProposalId != null || current.parentUnresolved) {
        return underSiteFallback(current);
      }
      if (underSiteFallback(current)) return true;
      final parentTypes = PlanItemType.fromId(current.type).parentTypeIds;
      return parentTypes.length == 1 &&
          (activeItemCountByType[parentTypes.single] ?? 0) == 1;
    }
    if (parent.status == 'adopted') return true;
    if (parent.type == 'site') {
      // Hanging directly off a site proposal: only the canonical site
      // resolves the chain — except work packages / emergency info,
      // which the server reparents to the one active site.
      if (parent.proposalId == canonicalId) return true;
      return underSiteFallback(current);
    }
    if (parent.status != 'proposed') return underSiteFallback(current);
    current = parent;
  }
}

enum BulkBlockReason { none, siteChoice, parentReview }

BulkBlockReason bulkBlockReason(
  AiProposal proposal,
  List<AiProposal> proposals, {
  required int activeSiteItemCount,
  required Map<String, int> activeItemCountByType,
}) {
  if (!proposal.isItem || proposal.status != 'proposed') {
    return BulkBlockReason.none;
  }
  final byId = {for (final p in proposals) p.proposalId: p};
  final canonicalId = canonicalSiteProposalId(proposals);
  final canonical = canonicalId == null ? null : byId[canonicalId];
  final siteWillBeActive =
      activeSiteItemCount == 1 ||
      (canonical != null && canonical.status == 'proposed');
  bool underSiteFallback(AiProposal p) =>
      (p.type == 'workPackage' || p.type == 'emergencyInfo') &&
      siteWillBeActive;
  bool siteFallbackType(AiProposal p) =>
      p.type == 'workPackage' || p.type == 'emergencyInfo';

  if (proposal.type == 'site') {
    return proposal.proposalId == canonicalId
        ? BulkBlockReason.none
        : BulkBlockReason.siteChoice;
  }

  final seen = <String>{};
  var current = proposal;
  while (true) {
    if (!seen.add(current.proposalId)) return BulkBlockReason.parentReview;
    final parent = byId[current.parentProposalId];
    if (parent == null) {
      if (underSiteFallback(current)) return BulkBlockReason.none;
      if (current.parentProposalId != null || current.parentUnresolved) {
        return siteFallbackType(current)
            ? BulkBlockReason.siteChoice
            : BulkBlockReason.parentReview;
      }
      final parentTypes = PlanItemType.fromId(current.type).parentTypeIds;
      if (parentTypes.length == 1 &&
          (activeItemCountByType[parentTypes.single] ?? 0) == 1) {
        return BulkBlockReason.none;
      }
      return parentTypes.length == 1 && parentTypes.single == 'site'
          ? BulkBlockReason.siteChoice
          : BulkBlockReason.parentReview;
    }
    if (parent.status == 'adopted') return BulkBlockReason.none;
    if (parent.type == 'site') {
      if (parent.proposalId == canonicalId) return BulkBlockReason.none;
      if (underSiteFallback(current)) return BulkBlockReason.none;
      return BulkBlockReason.siteChoice;
    }
    if (parent.status != 'proposed') {
      return underSiteFallback(current)
          ? BulkBlockReason.none
          : BulkBlockReason.parentReview;
    }
    current = parent;
  }
}

/// What is left to put into the plan, for the Safety Officer's guide.
class PlacementPlan {
  const PlacementPlan({
    required this.ready,
    required this.sites,
    required this.toPlace,
    required this.undecided,
  });

  /// Proposals "add the ready items" can adopt now.
  final List<AiProposal> ready;

  /// Disagreeing site proposals: a person picks the right one.
  final List<AiProposal> sites;

  /// Proposals a person must place, parents first. Items linked under one
  /// of these are not listed: they follow when it is placed.
  final List<AiProposal> toPlace;

  /// Every undecided item that stays out of the plan if nothing is done.
  final int undecided;

  /// How many choices the person still has to make.
  int get choices => toPlace.length + (sites.isEmpty ? 0 : 1);
}

PlacementPlan placementPlan(List<AiProposal> proposals, List<PlanItem> items) {
  final counts = <String, int>{};
  for (final i in items.where((i) => i.isActive)) {
    counts[i.type.name] = (counts[i.type.name] ?? 0) + 1;
  }
  final activeSites = counts['site'] ?? 0;
  final open = [
    for (final p in proposals)
      // Once the plan has its site, the other site proposals are duplicates.
      if (p.isItem && p.isUndecided && (p.type != 'site' || activeSites == 0))
        p,
  ];
  final openIds = {for (final p in open) p.proposalId};
  bool isReady(AiProposal p) => bulkAdoptable(
    p,
    proposals,
    activeSiteItemCount: activeSites,
    activeItemCountByType: counts,
  );
  final ready = open.where(isReady).toList();
  final sites = [
    for (final p in open)
      if (p.type == 'site' && !isReady(p)) p,
  ];
  // With a site already chosen by the bulk rule, the others are duplicates.
  final siteSettled = ready.any((p) => p.type == 'site');
  final toPlace = [
    for (final p in open)
      if (p.type != 'site' &&
          !isReady(p) &&
          !openIds.contains(p.parentProposalId) &&
          // These go under the site on their own once there is one.
          (p.isDeferred ||
              activeSites > 0 ||
              PlanItemType.fromId(p.type).parentTypeId != 'site'))
        p,
  ];
  toPlace.sort((a, b) {
    final type = PlanItemType.fromId(
      a.type,
    ).index.compareTo(PlanItemType.fromId(b.type).index);
    return type != 0 ? type : a.order.compareTo(b.order);
  });
  return PlacementPlan(
    ready: ready,
    sites: siteSettled ? const [] : sites,
    toPlace: toPlace,
    undecided: siteSettled ? open.length - sites.length : open.length,
  );
}

/// The undecided proposals linked under [proposal], at any depth.
List<AiProposal> undecidedUnder(
  AiProposal proposal,
  List<AiProposal> proposals,
) {
  final out = <AiProposal>[];
  final seen = {proposal.proposalId};
  var level = {proposal.proposalId};
  while (level.isNotEmpty) {
    final next = [
      for (final p in proposals)
        if (p.isItem &&
            p.isUndecided &&
            level.contains(p.parentProposalId) &&
            seen.add(p.proposalId))
          p,
    ];
    out.addAll(next);
    level = {for (final p in next) p.proposalId};
  }
  return out;
}
