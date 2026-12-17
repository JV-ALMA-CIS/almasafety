import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'safety_plan_dialogs.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/ai_generated_badge.dart';
import '../../../core/widgets/choice_list.dart';
import '../data/safety_plan_service.dart';
import '../domain/ai_extraction_models.dart';
import '../domain/safety_plan_models.dart';

/// P6 — the decider's review of Gemini's PROPOSALS for a plan version:
/// the Admin, or the Safety Officer (who sorts the exceptions so the
/// Admin who only uploaded the documents need not judge safety content).
///
/// Every proposal is a suggestion: the decider checks it against the
/// cited page, then ADOPTS it (optionally correcting it first) or
/// REJECTS it. An adopted proposal becomes an ordinary unverified item —
/// verified only by the Safety Officer, exactly like a hand-transcribed
/// one. The panel holds no rules; every check is the server's. Running
/// an extraction and the adopt-all submit handoff stay Admin actions
/// ([canRunExtraction] / [canSubmit]); a Safety Officer triages in draft
/// and starts verification from the version screen.
class AiExtractionPanel extends StatefulWidget {
  const AiExtractionPanel({
    super.key,
    required this.organizationId,
    required this.planId,
    required this.versionId,
    required this.editable,
    required this.items,
    required this.service,
    this.onChanged,
    this.autoStart = false,
    this.canRunExtraction = true,
    this.canSubmit = true,
    this.hasGanttDocument = false,
    this.documents = const [],
  });

  /// Start an extraction as soon as the panel loads (after documents were
  /// uploaded) — unless one is running or the gate is closed.
  final bool autoStart;
  final bool hasGanttDocument;
  final List<PlanDocumentRevision> documents;

  final String organizationId;
  final String planId;
  final String versionId;

  /// Whether the version is a draft (decisions and runs allowed).
  final bool editable;

  /// Whether THIS user may run an extraction (Admin only server-side;
  /// a Safety Officer triages the Admin's runs but cannot start one).
  final bool canRunExtraction;

  /// Whether adopt-all may hand the package straight to review
  /// (Admin submit). A Safety Officer instead starts verification
  /// from the version screen once triage is complete.
  final bool canSubmit;

  /// The version's current items (to choose a parent).
  final List<PlanItem> items;
  final SafetyPlanService service;

  /// Called after an adoption or rejection (the caller refreshes).
  final VoidCallback? onChanged;

  @override
  State<AiExtractionPanel> createState() => _AiExtractionPanelState();
}

class _AiExtractionPanelState extends State<AiExtractionPanel> {
  late Future<AiExtractionState> _state = _load();
  bool _busy = false;
  bool _autoStarted = false;
  Future<Map<Object?, Object?>>? _ganttState;
  bool _ganttBusy = false;
  Timer? _poll;
  Timer? _kick;

  @override
  void dispose() {
    _poll?.cancel();
    _kick?.cancel();
    super.dispose();
  }

  Future<AiExtractionState> _load() async {
    final state = await widget.service.aiExtraction(
      widget.organizationId,
      widget.planId,
      widget.versionId,
    );
    // While a run is going (started here or elsewhere), look again every
    // few seconds so its proposals appear when it finishes.
    _poll?.cancel();
    if (state.running && mounted) {
      _poll = Timer(const Duration(seconds: 5), () {
        if (mounted) {
          setState(() {
            _state = _load();
          });
        }
      });
    }
    if (widget.autoStart &&
        widget.canRunExtraction &&
        !_autoStarted &&
        state.gate.enabled &&
        widget.editable &&
        !state.running &&
        state.runRegion != null) {
      _autoStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(state);
      });
    }
    return state;
  }

  void _start(AiExtractionState state) {
    _act(
      context.l10n.axFinished,
      () => widget.service.runAiExtraction(
        widget.organizationId,
        widget.planId,
        widget.versionId,
        region: state.runRegion,
      ),
    ).whenComplete(_readGanttToo);
    // Show "running" straight away.
    _kick?.cancel();
    _kick = Timer(const Duration(seconds: 2), () {
      if (mounted && _busy) {
        setState(() {
          _state = _load();
        });
      }
    });
  }

  /// After an upload the Gantt is read as well, before the package can be
  /// handed over — unless its activities are already there.
  Future<void> _readGanttToo() async {
    if (!mounted || !widget.autoStart || !widget.hasGanttDocument) return;
    try {
      final gantt = await (_ganttState ??= _loadGantt());
      if (((gantt['activities'] as List?) ?? const []).isNotEmpty) return;
    } on AppException {
      return;
    }
    if (mounted && !_ganttBusy) await _runGantt();
  }

  Future<Map<Object?, Object?>> _loadGantt() => widget.service.ganttExtraction(
    organizationId: widget.organizationId,
    planId: widget.planId,
    versionId: widget.versionId,
  );

  Future<void> _runGantt() async {
    setState(() => _ganttBusy = true);
    try {
      await widget.service.runGanttExtraction(
        organizationId: widget.organizationId,
        planId: widget.planId,
        versionId: widget.versionId,
      );
      if (mounted) _ganttState = _loadGantt();
    } on AppException catch (e) {
      if (mounted) _snack(localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _ganttBusy = false);
    }
  }

  Future<void> _act(
    String done,
    Future<void> Function() action, {
    String Function()? message,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      _snack(message?.call() ?? done);
      widget.onChanged?.call();
    } on AppException catch (e) {
      if (mounted) _snack(localizedError(context.l10n, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _state = _load();
        });
      }
    }
  }

  Future<void> _adoptAll({String? type, String? sectionTitle}) async {
    final isSection = type != null;
    final l10n = context.l10n;
    var message = l10n.axAdopted;
    await _act(l10n.axAdopted, () async {
      final r = await widget.service.adoptAllAiProposals(
        widget.organizationId,
        widget.planId,
        widget.versionId,
        type: type,
        // The server hands the package over in the same call, so a slow
        // connection cannot lose that step.
        submit: widget.canSubmit && !isSection,
      );
      final skippedNote = r.skipped == 0
          ? ''
          : l10n.axSkippedNote(
              r.skipped,
              r.firstReason ?? l10n.axSkippedReview,
            );
      if (isSection) {
        message = r.skipped == 0
            ? l10n.axAdoptedSection(r.adopted, sectionTitle ?? '')
            : '${l10n.axAdoptedSection(r.adopted, sectionTitle ?? '')}'
                  '$skippedNote';
        return;
      }
      if (!widget.canSubmit) {
        // A Safety Officer triaged: there is nothing to hand over. They
        // verify from the version screen.
        message = r.skipped == 0
            ? l10n.axAdopted
            : '${l10n.axAdopted}$skippedNote';
        return;
      }
      final fresh = await widget.service.aiExtraction(
        widget.organizationId,
        widget.planId,
        widget.versionId,
      );
      final remaining = fresh.proposals
          .where((p) => p.isItem && p.isUndecided)
          .toList();
      if (r.submitted) {
        // What could not be placed and the advisory notes go with it: both
        // are the Safety Officer's to decide.
        message = l10n.axAdoptedSent(
          r.adopted,
          '${remaining.isEmpty ? '' : l10n.onLeftGo(remaining.length)}'
          '${fresh.openFindings == 0 ? '' : l10n.onNotesGo(fresh.openFindings)}',
        );
        return;
      }
      // Not handed over: there is no site yet. Say what needs a decision.
      final sites = remaining.where((p) => p.type == 'site').length;
      message =
          '${l10n.axAdoptedPartial(r.adopted, remaining.length, sites, remaining.length - sites)}$skippedNote';
    }, message: () => message);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AiExtractionState>(
      future: _state,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AccentCard(
            color: AppColors.learning,
            icon: Icons.auto_awesome,
            title: context.l10n.axTitle,
            body: snapshot.error is AppException
                ? localizedError(context.l10n, snapshot.error as AppException)
                : context.l10n.axUnavailable,
          );
        }
        final state = snapshot.data;
        if (state == null) return const LinearProgressIndicator();
        final latest = state.runs.isEmpty ? null : state.runs.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(state),
            if (_busy) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(context.l10n.onWorking),
              const SizedBox(height: AppSpacing.xs),
              const LinearProgressIndicator(),
            ],
            if (widget.editable) ...[
              const SizedBox(height: AppSpacing.sm),
              _documentSummary(state),
            ],
            if (latest != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _runCard(latest, state.genuinelyFlagged),
            ],
            if (state.proposals.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _proposalReview(state),
            ],
            if (widget.hasGanttDocument) ...[
              const SizedBox(height: AppSpacing.md),
              _ganttPanel(),
            ],
          ],
        );
      },
    );
  }

  Widget _ganttPanel() {
    _ganttState ??= _loadGantt();
    return FutureBuilder<Map<Object?, Object?>>(
      future: _ganttState,
      builder: (context, snapshot) {
        final result = snapshot.data ?? const <Object?, Object?>{};
        final activities = (result['activities'] as List?) ?? const [];
        final findings = (result['findings'] as List?) ?? const [];
        final l10n = context.l10n;
        return AccentCard(
          color: AppColors.projects,
          icon: Icons.timeline,
          title: l10n.axGanttTitle,
          trailing: AiGeneratedBadge(label: l10n.axReviewRequired),
          body: l10n.axGanttBody,
          details: [
            if (snapshot.hasError)
              AccentDetail(
                icon: Icons.error_outline,
                text: snapshot.error is AppException
                    ? localizedError(l10n, snapshot.error as AppException)
                    : l10n.axGanttLoadError,
              ),
            if (snapshot.connectionState == ConnectionState.waiting)
              AccentDetail(
                icon: Icons.hourglass_top,
                text: l10n.axGanttLoading,
              ),
            if (activities.isNotEmpty)
              AccentDetail(
                icon: Icons.list_alt,
                text: l10n.axGanttCounts(activities.length, findings.length),
              ),
            for (final raw in activities.take(25))
              if (raw is Map)
                AccentDetail(
                  icon: Icons.event_note,
                  text:
                      '${raw['activity'] ?? l10n.axUnnamedActivity} · '
                      '${raw['startDate'] ?? l10n.axDateUnclear} → '
                      '${raw['endDate'] ?? l10n.axDateUnclear} · '
                      '${l10n.axPageRef('${raw['page'] ?? '?'}')}',
                ),
            if (activities.length > 25)
              AccentDetail(
                icon: Icons.more_horiz,
                text: l10n.axMoreProposals(activities.length - 25),
              ),
          ],
          actions: [
            if (widget.editable && widget.canRunExtraction)
              FilledButton.icon(
                onPressed: _ganttBusy || _busy
                    ? null
                    : _runGantt,
                icon: _ganttBusy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: Text(
                  _ganttBusy ? l10n.axExtracting : l10n.axExtractGantt,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _documentSummary(AiExtractionState state) {
    final proposalsAwaitingDecision = state.proposals
        .where((p) => p.isUndecided)
        .length;
    final adopted = state.proposals.where((p) => p.status == 'adopted').length;
    final documentCount = widget.documents
        .map((document) => document.documentId)
        .toSet()
        .length;
    Widget metric(String label, int value, IconData icon) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.learning),
              const SizedBox(height: AppSpacing.xs),
              Text('$value', style: Theme.of(context).textTheme.titleLarge),
              Text(label),
            ],
          ),
        ),
      ),
    );
    final l10n = context.l10n;
    final roleCards = [
      ('safetyPlan', l10n.axSafetyPlanSource),
      ('aha', l10n.axAhaSource),
      ('gantt', l10n.axGanttSource),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.axSafetyDocuments, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.xs),
        Text(l10n.axSafetyDocumentsBody),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            metric(
              l10n.axDocumentsUploaded,
              documentCount,
              Icons.description_outlined,
            ),
            metric(
              l10n.axExtractedProposals,
              state.proposals.length,
              Icons.auto_awesome_outlined,
            ),
            metric(
              l10n.axAwaitingReview,
              proposalsAwaitingDecision,
              Icons.rule,
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (role, label) in roleCards)
              _documentRoleCard(role, label),
          ],
        ),
        if (adopted > 0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(l10n.axAdoptedIntoDraft(adopted)),
          ),
      ],
    );
  }

  Widget _documentRoleCard(String role, String label) {
    final documents = widget.documents.where((d) => d.role == role).toList()
      ..sort((a, b) => b.revisionNumber.compareTo(a.revisionNumber));
    final latest = documents.firstOrNull;
    return SizedBox(
      width: 245,
      child: Card(
        child: ListTile(
          leading: Icon(switch (role) {
            'safetyPlan' => Icons.menu_book,
            'aha' => Icons.health_and_safety_outlined,
            _ => Icons.timeline,
          }),
          title: Text(label),
          subtitle: Text(
            latest == null
                ? context.l10n.axNoDocument
                : '${context.l10n.axLatestRevision(latest.title, latest.revisionNumber)}'
                      '\n${context.l10n.axRevisionsRecorded(documents.length)}',
          ),
          isThreeLine: latest != null,
          trailing: Icon(
            latest == null ? Icons.error_outline : Icons.check_circle_outline,
            color: latest == null ? AppColors.warning : AppColors.success,
          ),
        ),
      ),
    );
  }

  Widget _header(AiExtractionState state) {
    final gate = state.gate;
    final pendingFindings = state.openFindings;
    // Bulk adoption covers items only; findings stay advisory notes.
    final eligibleToAdopt = state.proposals
        .where(
          (p) =>
              p.isItem &&
              p.status == 'proposed' &&
              _bulkParentIsResolvable(state, p),
        )
        .length;
    final l10n = context.l10n;
    return AccentCard(
      color: AppColors.learning,
      icon: Icons.auto_awesome,
      title: l10n.axTitle,
      trailing: AiGeneratedBadge(label: l10n.axProposalsOnly),
      badges: [
        if (state.undecided > 0)
          AccentBadge(
            label: l10n.axToDecide(state.undecided),
            color: AppColors.warning,
          ),
        if (!gate.enabled)
          AccentBadge(label: l10n.axSwitchedOff, color: AppColors.primary),
      ],
      body: gate.enabled ? l10n.axBody : gate.message ?? l10n.axSwitchedOffBody,
      details: [
        if (state.undecided > 0)
          AccentDetail(icon: Icons.rule, text: l10n.axOnlyAdopted),
        if (pendingFindings > 0)
          AccentDetail(
            icon: Icons.info_outline,
            text: l10n.axAdvisoryNotes(pendingFindings),
          ),
      ],
      actions: [
        if (widget.editable && eligibleToAdopt > 0)
          FilledButton.icon(
            key: const ValueKey('adopt-all'),
            onPressed: _busy || _ganttBusy || state.running ? null : _adoptAll,
            icon: const Icon(Icons.done_all),
            label: Text(l10n.axAdoptAllEligible(eligibleToAdopt)),
          )
        else if (widget.editable && state.undecided > 0)
          // Items remain but none is bulk-adoptable yet (for example
          // the site proposals disagree, or parents are unresolved).
          // Keep the action visible but disabled so its absence is
          // explained by the column counts, not mistaken for removal.
          FilledButton.icon(
            key: const ValueKey('adopt-all'),
            onPressed: null,
            icon: const Icon(Icons.done_all),
            label: Text(l10n.axAdoptAllEligible(eligibleToAdopt)),
          ),
        if (widget.editable)
          OutlinedButton.icon(
            key: const ValueKey('run-ai-extraction'),
            onPressed: _busy || state.running || !gate.enabled ||
                    !widget.canRunExtraction
                ? null
                : () => _start(state),
            icon: const Icon(Icons.auto_awesome),
            label: Text(
              state.running
                  ? l10n.axRunning
                  : state.runs.isEmpty
                  ? l10n.axStart
                  : l10n.axRunAgain,
            ),
          ),
      ],
    );
  }

  Widget _runCard(AiExtractionRun run, int genuinelyFlagged) {
    final l10n = context.l10n;
    return AccentCard(
      color: run.failed
          ? AppColors.stop
          : run.completed
          ? AppColors.success
          : AppColors.info,
      icon: Icons.history,
      title: run.failed
          ? l10n.axLastFailed
          : run.completed
          ? l10n.axLastRun(run.itemCount, run.findingCount)
          : l10n.axRunningTitle,
      body: run.errorMessage,
      details: [
        if (run.model != null)
          AccentDetail(icon: Icons.memory, text: l10n.axModel(run.model!)),
        if (run.documentTitles.isNotEmpty)
          AccentDetail(
            icon: Icons.description,
            text: l10n.axRead(run.documentTitles.join(', ')),
          ),
        for (final d in run.skipped)
          AccentDetail(
            icon: Icons.block,
            text: l10n.axNotRead(d.title, d.note ?? d.reason),
          ),
        if (run.droppedReasons.isNotEmpty)
          AccentDetail(
            icon: Icons.filter_alt_off,
            text: l10n.axDiscarded(
              run.droppedReasons.length,
              run.droppedReasons.first,
            ),
          ),
        // Only genuine flags count here: the stored run count also
        // includes the informational AI-classification confirmations,
        // which are not extraction errors.
        if (genuinelyFlagged > 0)
          AccentDetail(
            icon: Icons.flag,
            text: l10n.axFlagged(genuinelyFlagged),
          ),
        for (final w in run.warnings)
          AccentDetail(
            icon: Icons.warning_amber,
            text: w == 'noAhaDocument'
                ? l10n.axNoAha
                : w == 'noSafetyPlanDocument'
                ? l10n.axNoSafetyPlan
                : w,
          ),
        if (run.truncated)
          AccentDetail(icon: Icons.content_cut, text: l10n.axTruncated),
      ],
    );
  }

  static const _typeOrder = [
    'site',
    'emergencyInfo',
    'workPackage',
    'activity',
    'aha',
    'hazard',
    'control',
  ];

  /// Undecided first; then in the order a person adopts them.
  List<AiProposal> _ordered(List<AiProposal> all) {
    int rank(AiProposal p) =>
        p.isItem ? _typeOrder.indexOf(p.type ?? '') : _typeOrder.length;
    final list = [...all];
    list.sort((a, b) {
      if (a.isUndecided != b.isUndecided) return a.isUndecided ? -1 : 1;
      return rank(a).compareTo(rank(b));
    });
    return list;
  }

  Widget _proposalReview(AiExtractionState state) {
    const planTypes = ['site', 'emergencyInfo', 'workPackage', 'activity'];
    const ahaTypes = ['aha', 'hazard', 'control'];
    final l10n = context.l10n;
    final planColumn = _proposalColumn(
      state,
      key: 'safety-plan-proposals-column',
      title: l10n.axPlanColumnTitle,
      subtitle: l10n.axPlanColumnBody,
      icon: Icons.assignment_outlined,
      types: planTypes,
    );
    final ahaColumn = _proposalColumn(
      state,
      key: 'aha-proposals-column',
      title: l10n.axAhaColumnTitle,
      subtitle: l10n.axAhaColumnBody,
      icon: Icons.health_and_safety_outlined,
      types: ahaTypes,
    );
    final findings = _ordered(state.proposals.where((p) => !p.isItem).toList());

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: planColumn),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: ahaColumn),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  planColumn,
                  const SizedBox(height: AppSpacing.md),
                  ahaColumn,
                ],
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            columns,
            if (findings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _proposalGroup(
                state,
                key: 'finding-proposals',
                title: l10n.axNotes,
                proposals: findings,
                emptyLabel: l10n.axNoNotes,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            AccentCard(
              color: AppColors.info,
              icon: Icons.info_outline,
              title: l10n.axActiveTitle,
              body: l10n.axActiveBody,
            ),
          ],
        );
      },
    );
  }

  bool _bulkParentIsResolvable(AiExtractionState state, AiProposal proposal) {
    // Delegates to the domain rule that mirrors the server's bulk
    // adoption exactly: a proposed chain ending at a non-canonical
    // site, or at a parent the server left unresolved, is NOT
    // bulk-adoptable even though every link exists. The counts come
    // from the version's active items (the available parents).
    final activeCounts = <String, int>{};
    var activeSites = 0;
    for (final i in widget.items) {
      if (!i.isActive) continue;
      activeCounts[i.type.name] = (activeCounts[i.type.name] ?? 0) + 1;
      if (i.type == PlanItemType.site) activeSites++;
    }
    return bulkAdoptable(
      proposal,
      state.proposals,
      activeSiteItemCount: activeSites,
      activeItemCountByType: activeCounts,
    );
  }

  BulkBlockReason _bulkBlockReason(AiExtractionState state, AiProposal proposal) {
    final activeCounts = <String, int>{};
    var activeSites = 0;
    for (final i in widget.items) {
      if (!i.isActive) continue;
      activeCounts[i.type.name] = (activeCounts[i.type.name] ?? 0) + 1;
      if (i.type == PlanItemType.site) activeSites++;
    }
    return bulkBlockReason(
      proposal,
      state.proposals,
      activeSiteItemCount: activeSites,
      activeItemCountByType: activeCounts,
    );
  }

  Widget _proposalColumn(
    AiExtractionState state, {
    required String key,
    required String title,
    required String subtitle,
    required IconData icon,
    required List<String> types,
  }) {
    final proposals = state.proposals.where(
      (p) => p.isItem && types.contains(p.type),
    );
    final total = proposals.length;
    final rows = proposals.toList();
    final adopted = rows.where((p) => p.status == 'adopted').length;
    final eligible = rows
        .where(
          (p) => p.status == 'proposed' && _bulkParentIsResolvable(state, p),
        )
        .length;
    final proposedRows = rows.where((p) => p.status == 'proposed').toList();
    final siteBlocked = proposedRows
        .where((p) => _bulkBlockReason(state, p) == BulkBlockReason.siteChoice)
        .length;
    final parentReview = proposedRows
        .where(
          (p) => _bulkBlockReason(state, p) == BulkBlockReason.parentReview,
        )
        .length;
    final l10n = context.l10n;

    return Column(
      key: ValueKey(key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: AppColors.learning),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(subtitle),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          Text(l10n.axTotal(total)),
                          Text(l10n.axReady(eligible)),
                          Text(l10n.axAdoptedCount(adopted)),
                          if (parentReview > 0)
                            Text(l10n.axNeedParent(parentReview)),
                          if (siteBlocked > 0)
                            Text(l10n.axSiteBlocked(siteBlocked)),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      LinearProgressIndicator(
                        value: total == 0 ? 0 : adopted / total,
                        semanticsLabel: l10n.axProgress,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        for (final type in types) ...[
          const SizedBox(height: AppSpacing.xs),
          _proposalGroup(
            state,
            key: 'proposal-type-$type',
            title: localizedPlanItemType(l10n, PlanItemType.fromId(type)),
            proposals: _ordered(
              state.proposals.where((p) => p.isItem && p.type == type).toList(),
            ),
            emptyLabel: l10n.axNoTypeProposals(
              localizedPlanItemType(
                l10n,
                PlanItemType.fromId(type),
              ).toLowerCase(),
            ),
            itemType: type,
          ),
        ],
      ],
    );
  }

  Widget _proposalGroup(
    AiExtractionState state, {
    required String key,
    required String title,
    required List<AiProposal> proposals,
    required String emptyLabel,
    String? itemType,
  }) {
    final undecided = proposals.where((p) => p.isUndecided).length;
    final eligible = proposals
        .where(
          (p) => p.status == 'proposed' && _bulkParentIsResolvable(state, p),
        )
        .length;
    final l10n = context.l10n;
    return Card(
      key: ValueKey(key),
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: PageStorageKey<String>(key),
        title: Text(title),
        subtitle: Text(
          proposals.isEmpty
              ? l10n.axZeroProposals
              : itemType == null && proposals.every((p) => !p.isItem)
              ? l10n.axNotesCount(proposals.length)
              : l10n.axProposalsCount(proposals.length, undecided),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          0,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        children: proposals.isEmpty
            ? [ListTile(dense: true, title: Text(emptyLabel))]
            : [
                if (widget.editable && itemType != null && eligible > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: ValueKey('adopt-all-$itemType'),
                        onPressed: _busy || state.running
                            ? null
                            : () => _adoptAll(
                                type: itemType,
                                sectionTitle: title,
                              ),
                        icon: const Icon(Icons.done_all),
                        label: Text(l10n.axAdoptAllType(eligible, title)),
                      ),
                    ),
                  ),
                for (final p in proposals) ...[
                  const SizedBox(height: AppSpacing.xs),
                  _proposalCard(state, p),
                ],
              ],
      ),
    );
  }

  String _typeLabel(AppLocalizations l10n, AiProposal p) => p.isItem
      ? localizedPlanItemType(l10n, PlanItemType.fromId(p.type))
      : localizedNoteKind(l10n, p.category ?? p.issueType);

  Widget _proposalCard(AiExtractionState state, AiProposal p) {
    // Only genuine flags mark a card for attention; a proposal whose
    // only flags are AI-classification confirmations renders like any
    // other proposal (the confirmations still show as badges).
    final flagged = p.hasGenuineFlags;
    final siteAlreadyActive =
        widget.items.any((i) => i.isActive && i.type == PlanItemType.site) ||
        state.proposals.any((x) => x.type == 'site' && x.status == 'adopted');
    final ambiguousSite =
        p.type == 'site' &&
        p.isUndecided &&
        canonicalSiteProposalId(state.proposals) == null &&
        state.proposals
                .where((x) => x.type == 'site' && x.status == 'proposed')
                .length >
            1;
    final l10n = context.l10n;
    return AccentCard(
      color: p.status == 'adopted' || p.status == 'decided'
          ? AppColors.success
          : p.status == 'rejected'
          ? AppColors.textSecondary
          : p.isDeferred
          ? AppColors.warning
          : flagged
          ? AppColors.hazards
          : AppColors.learning,
      icon: p.isItem ? Icons.segment : Icons.report_problem_outlined,
      title: '${_typeLabel(l10n, p)}: ${p.title}',
      dimmed: p.status == 'rejected',
      trailing: AiGeneratedBadge(label: l10n.axProposedBy),
      badges: [
        AccentBadge(
          label: switch (p.status) {
            'adopted' when !p.isItem => l10n.axRaisedIssue,
            'rejected' when !p.isItem => l10n.axDismissed,
            'decided' => l10n.onDecidedBadge,
            _ when !p.isItem => l10n.axAdvisory,
            'adopted' => l10n.axAdoptedUnverified,
            'rejected' => l10n.axRejectedBadge,
            'deferred' => l10n.axDeferredBadge,
            _ => l10n.axToDecideBadge,
          },
          color: AppColors.primary,
        ),
        for (final f in p.flags)
          AccentBadge(
            label: localizedAiFlag(l10n, f),
            // AI-classification confirmations are informational badges,
            // never the hazards colour reserved for genuine flags.
            color: f.isInformational ? AppColors.learning : AppColors.hazards,
          ),
      ],
      details: [
        for (final e in p.fields.entries)
          AccentDetail(
            icon: Icons.notes,
            // English keeps the stored field name as shown before.
            text:
                '${l10n.localeName == 'en' ? e.key : localizedPlanFieldLabel(l10n, e.key)}: '
                '${e.value}',
          ),
        if (p.description != null && !p.isItem)
          AccentDetail(icon: Icons.notes, text: p.description!),
        AccentDetail(
          icon: Icons.bookmark_border,
          text: localizedAiCitation(l10n, p.citation),
        ),
        if (p.sourceText != null)
          AccentDetail(icon: Icons.format_quote, text: p.sourceText!),
        for (final f in p.flags)
          AccentDetail(icon: Icons.flag_outlined, text: f.note),
        if (ambiguousSite)
          AccentDetail(
            icon: Icons.warning_amber,
            text: l10n.axMultipleSitesChoose,
          ),
        if (p.type == 'site' && siteAlreadyActive && p.status != 'adopted')
          AccentDetail(
            icon: Icons.info_outline,
            text: l10n.axSiteAlreadyAdopted,
          ),
        if (p.decision != null) ...[
          AccentDetail(
            icon: Icons.edit_note,
            text: l10n.onDecided(p.decision!),
          ),
          if (p.decidedByName != null)
            AccentDetail(
              icon: Icons.person_outline,
              text: l10n.onDecidedBy(p.decidedByName!),
            ),
        ] else if (!p.isItem && p.isUndecided && widget.canSubmit)
          AccentDetail(icon: Icons.person_outline, text: l10n.onForOfficer),
        if (p.rejectReason != null)
          AccentDetail(
            icon: Icons.close,
            text: l10n.axRejectedReason(p.rejectReason!),
          ),
        if (p.isDeferred && p.deferReason != null)
          AccentDetail(
            icon: Icons.schedule,
            text: l10n.axDeferredReason(p.deferReason!),
          ),
      ],
      actions: [
        // A note is decided by the Safety Officer, in their guide.
        if (widget.editable && p.isUndecided && p.isItem) ...[
          // A duplicate site proposal is never independently adoptable
          // once the version's site exists — it is rejected instead.
          // The server enforces the same rule.
          if (p.type != 'site' || !siteAlreadyActive)
            TextButton(
              onPressed: _busy ? null : () => _adopt(state, p, edit: false),
              child: Text(l10n.axAdopt),
            ),
          if (p.type != 'site' || !siteAlreadyActive)
            TextButton(
              onPressed: _busy ? null : () => _adopt(state, p, edit: true),
              child: Text(l10n.axCorrectAdopt),
            ),
          TextButton(
            onPressed: _busy ? null : () => _reject(p),
            child: Text(l10n.axReject),
          ),
          if (!p.isDeferred)
            TextButton(
              onPressed: _busy ? null : () => _defer(p),
              child: Text(context.l10n.axDefer),
            ),
        ],
      ],
    );
  }

  List<PlanItem> _availableParents(AiProposal proposal) {
    if (!proposal.isItem || proposal.type == 'site') return const [];
    final parentTypes = PlanItemType.fromId(proposal.type).parentTypeIds;
    return widget.items
        .where((item) => item.isActive && parentTypes.contains(item.type.name))
        .toList();
  }

  Future<void> _adopt(
    AiExtractionState state,
    AiProposal p, {
    required bool edit,
  }) async {
    final linkedParent = state.byId(p.parentProposalId);
    final linkedParentAdopted = linkedParent?.status == 'adopted';
    final parents = _availableParents(p);
    final parentTypeIsUnambiguous =
        PlanItemType.fromId(p.type).parentTypeIds.length == 1;
    final needsParent =
        p.isItem &&
        p.type != 'site' &&
        p.type != 'workPackage' &&
        p.type != 'emergencyInfo' &&
        !linkedParentAdopted;
    if (!edit &&
        (!needsParent || (parentTypeIsUnambiguous && parents.length == 1))) {
      return _act(
        context.l10n.axAwaitsVerification,
        () => widget.service.adoptAiProposal(
          organizationId: widget.organizationId,
          planId: widget.planId,
          versionId: widget.versionId,
          proposalId: p.proposalId,
          parentItemId: needsParent && parents.length == 1
              ? parents.single.id
              : null,
        ),
      );
    }
    if (!edit && needsParent && parents.isEmpty) {
      _snack(context.l10n.axNoParent);
      return;
    }
    final result = await showAdoptDialog(
      context,
      proposal: p,
      edit: edit,
      parents: needsParent ? parents : const [],
      requiresParentSelection: needsParent,
      initiallySelectedParentId: needsParent && parents.length == 1
          ? parents.single.id
          : null,
    );
    if (result == null || !mounted) return;
    await _act(
      context.l10n.axAwaitsVerification,
      () => widget.service.adoptAiProposal(
        organizationId: widget.organizationId,
        planId: widget.planId,
        versionId: widget.versionId,
        proposalId: p.proposalId,
        fields: result.fields,
        sourceText: result.sourceText,
        parentItemId: result.parentItemId,
      ),
    );
  }

  Future<void> _defer(AiProposal p) async {
    final reason = await promptForText(
      context,
      title: context.l10n.axDeferTitle,
      label: context.l10n.axDeferLabel,
      action: context.l10n.axDefer,
    );
    if (reason == null || !mounted) return;
    await _act(
      context.l10n.axDeferred,
      () => widget.service.deferAiProposal(
        organizationId: widget.organizationId,
        planId: widget.planId,
        versionId: widget.versionId,
        proposalId: p.proposalId,
        reason: reason,
      ),
    );
  }

  Future<void> _reject(AiProposal p) async {
    // The dialog owns its text field, so nothing is disposed while it
    // animates closed. Null = cancelled; "" = no reason given.
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectDialog(),
    );
    if (reason == null || !mounted) return;
    await _act(
      context.l10n.axRejected,
      () => widget.service.rejectAiProposal(
        organizationId: widget.organizationId,
        planId: widget.planId,
        versionId: widget.versionId,
        proposalId: p.proposalId,
        reason: reason.isEmpty ? null : reason,
      ),
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.axRejectTitle),
    content: TextField(
      controller: _reason,
      decoration: InputDecoration(
        labelText: context.l10n.axReasonOptional,
        hintText: context.l10n.axRejectHint,
      ),
      maxLines: 2,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _reason.text.trim()),
        child: Text(context.l10n.axReject),
      ),
    ],
  );
}

/// Asks for the corrected wording and/or the parent; null when cancelled.
Future<AdoptChoice?> showAdoptDialog(
  BuildContext context, {
  required AiProposal proposal,
  required bool edit,
  required List<PlanItem> parents,
  bool requiresParentSelection = false,
  String? initiallySelectedParentId,
  String? note,
}) => showDialog<AdoptChoice>(
  context: context,
  builder: (_) => _AdoptDialog(
    proposal: proposal,
    edit: edit,
    parents: parents,
    requiresParentSelection: requiresParentSelection,
    initiallySelectedParentId: initiallySelectedParentId,
    note: note,
  ),
);

/// The decider's corrections and parent choice.
class AdoptChoice {
  const AdoptChoice({this.fields, this.sourceText, this.parentItemId});

  final Map<String, String>? fields;
  final String? sourceText;
  final String? parentItemId;
}

const _controlTypes = [
  'ppe',
  'procedure',
  'training',
  'inspection',
  'permit',
  'engineering',
  'other',
];

class _AdoptDialog extends StatefulWidget {
  const _AdoptDialog({
    required this.proposal,
    required this.edit,
    required this.parents,
    this.requiresParentSelection = false,
    this.initiallySelectedParentId,
    this.note,
  });

  final AiProposal proposal;
  final bool edit;
  final List<PlanItem> parents;
  final bool requiresParentSelection;
  final String? initiallySelectedParentId;

  /// A warning shown above the form.
  final String? note;

  @override
  State<_AdoptDialog> createState() => _AdoptDialogState();
}

class _AdoptDialogState extends State<_AdoptDialog> {
  late final type = PlanItemType.fromId(widget.proposal.type);
  late final Map<String, TextEditingController> _fields = {
    for (final name in type.fieldNames)
      if (name != 'controlType')
        name: TextEditingController(text: widget.proposal.fields[name] ?? ''),
  };
  late final _source = TextEditingController(
    text: widget.proposal.sourceText ?? '',
  );
  late String? _controlType = widget.proposal.fields['controlType'];
  late String? _parent = widget.initiallySelectedParentId;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _source.dispose();
    super.dispose();
  }

  bool get _needsParent => widget.parents.isNotEmpty;

  /// The corrected fields — or null when nothing was changed, so an
  /// unchanged proposal is not recorded as edited.
  Map<String, String>? _changedFields() {
    final out = {
      for (final e in _fields.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      'controlType': ?_controlType,
    };
    final original = widget.proposal.fields;
    final same =
        out.length == original.length &&
        out.entries.every((e) => original[e.key] == e.value);
    return same ? null : out;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final parentType = type.parentType;
    final parentLabel = type == PlanItemType.aha
        ? l10n.axAhaParent
        : parentType == null
        ? l10n.axParent
        : localizedPlanItemType(l10n, parentType).toLowerCase();
    return AlertDialog(
      title: Text(
        widget.edit ? l10n.axCorrectAdopt : l10n.axAdoptChoose(parentLabel),
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.axCheckAgainst(
                  localizedAiCitation(l10n, widget.proposal.citation),
                ),
              ),
              if (widget.note != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(widget.note!, style: AppTextStyles.label),
              ],
              if (widget.edit) ...[
                for (final e in _fields.entries) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: e.value,
                    decoration: InputDecoration(
                      // English keeps the stored field name as shown before.
                      labelText: l10n.localeName == 'en'
                          ? e.key
                          : localizedPlanFieldLabel(l10n, e.key),
                    ),
                    maxLines: e.key == 'description' ? 3 : 1,
                  ),
                ],
                if (type == PlanItemType.control) ...[
                  const SizedBox(height: AppSpacing.sm),
                  ChoiceList<String>(
                    label: l10n.axControlTypeLabel,
                    items: [
                      for (final t in _controlTypes)
                        ChoiceItem(
                          value: t,
                          title: localizedControlType(l10n, t),
                        ),
                    ],
                    selected: _controlType,
                    onChanged: (v) => setState(() => _controlType = v),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _source,
                  decoration: InputDecoration(labelText: l10n.axSourceText),
                  maxLines: 4,
                ),
              ],
              if (_needsParent) ...[
                const SizedBox(height: AppSpacing.md),
                ChoiceList<String>(
                  label: type == PlanItemType.aha
                      ? l10n.axWhereAha
                      : l10n.axWhichParent(parentLabel),
                  items: [
                    for (final p in widget.parents)
                      ChoiceItem(
                        value: p.id,
                        title:
                            type == PlanItemType.aha &&
                                p.type == PlanItemType.site
                            ? l10n.axSiteWide(p.title)
                            : p.title,
                      ),
                  ],
                  selected: _parent,
                  allowDeselect: false,
                  onChanged: (v) => setState(() => _parent = v),
                ),
              ] else if (widget.requiresParentSelection) ...[
                const SizedBox(height: AppSpacing.md),
                Text(l10n.axNoActiveParent),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _needsParent && _parent == null
              ? null
              : () => Navigator.pop(
                  context,
                  AdoptChoice(
                    fields: widget.edit ? _changedFields() : null,
                    sourceText:
                        widget.edit &&
                            _source.text.trim() !=
                                (widget.proposal.sourceText ?? '').trim()
                        ? _source.text.trim()
                        : null,
                    parentItemId: _parent,
                  ),
                ),
          child: Text(l10n.axAdopt),
        ),
      ],
    );
  }
}
