import 'dart:async';

import 'package:flutter/material.dart';

import 'safety_plan_dialogs.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/ai_generated_badge.dart';
import '../../../core/widgets/choice_list.dart';
import '../data/safety_plan_service.dart';
import '../domain/ai_extraction_models.dart';
import '../domain/safety_plan_models.dart';

/// P6 — the Admin's review of Gemini's PROPOSALS for a plan version.
///
/// Every proposal is a suggestion: the Admin checks it against the cited
/// page, then ADOPTS it (optionally correcting it first) or REJECTS it.
/// An adopted proposal becomes an ordinary unverified item — verified only
/// by the Safety Officer, exactly like a hand-transcribed one. The panel
/// holds no rules; every check is the server's.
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
  });

  /// Start an extraction as soon as the panel loads (after documents were
  /// uploaded) — unless one is running or the gate is closed.
  final bool autoStart;

  final String organizationId;
  final String planId;
  final String versionId;

  /// Whether the version is a draft (decisions and runs allowed).
  final bool editable;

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
      'Extraction finished. Review the proposals below.',
      () => widget.service.runAiExtraction(
        widget.organizationId,
        widget.planId,
        widget.versionId,
        region: state.runRegion,
      ),
    );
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
      _snack(e.message);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _state = _load();
        });
      }
    }
  }

  Future<void> _adoptAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adopt all proposals?'),
        content: const Text(
          'Every undecided proposal is adopted as proposed (deferred ones '
          'stay for you), and — when nothing is left to decide — the '
          'version is sent to the Safety Officer. Adopted items stay '
          'UNVERIFIED until the Safety Officer checks each against its '
          'cited page. Findings become open review issues.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-adopt-all'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Adopt all'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var message = 'Adopted.';
    await _act('Adopted.', () async {
      final r = await widget.service.adoptAllAiProposals(
        widget.organizationId,
        widget.planId,
        widget.versionId,
      );
      if (r.skipped > 0) {
        message =
            'Adopted ${r.adopted}; ${r.skipped} need your decision '
            '(${r.firstReason ?? 'see below'}).';
        return;
      }
      // Nothing left to decide: send it to the Safety Officer now.
      try {
        await widget.service.submitForReview(
          widget.organizationId,
          widget.planId,
          widget.versionId,
        );
        message =
            'Adopted ${r.adopted} and sent to the Safety Officer for '
            'verification.';
      } on AppException catch (e) {
        message =
            'Adopted ${r.adopted}. Not yet sent to the Safety Officer: '
            '${e.message}';
      }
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
            title: 'AI extraction (Gemini)',
            body: snapshot.error is AppException
                ? (snapshot.error as AppException).message
                : 'AI extraction is not available right now.',
          );
        }
        final state = snapshot.data;
        if (state == null) return const LinearProgressIndicator();
        final latest = state.runs.isEmpty ? null : state.runs.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(state),
            if (latest != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _runCard(latest),
            ],
            if (state.proposals.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _proposalReview(state),
            ],
          ],
        );
      },
    );
  }

  Widget _header(AiExtractionState state) {
    final gate = state.gate;
    return AccentCard(
      color: AppColors.learning,
      icon: Icons.auto_awesome,
      title: 'AI extraction (Gemini)',
      trailing: const AiGeneratedBadge(label: 'Proposals only'),
      badges: [
        if (state.undecided > 0)
          AccentBadge(
            label: '${state.undecided} to decide',
            color: AppColors.warning,
          ),
        if (!gate.enabled)
          const AccentBadge(label: 'switched off', color: AppColors.primary),
      ],
      body: gate.enabled
          ? 'Gemini proposes work packages, activities, AHAs, hazards, '
                'controls and PPE with page citations. Check each against '
                'the cited page, then adopt, reject or defer it. Adopted '
                'items are '
                'unverified until the Safety Officer verifies them.'
          : gate.message ?? 'AI extraction is switched off.',
      details: [
        if (state.undecided > 0)
          const AccentDetail(
            icon: Icons.rule,
            text:
                'Every proposal must be adopted or rejected (deferred ones '
                'too) before the version can be submitted for review.',
          ),
      ],
      actions: [
        if (widget.editable && state.undecided > 0)
          OutlinedButton.icon(
            key: const ValueKey('adopt-all'),
            onPressed: _busy || state.running ? null : _adoptAll,
            icon: const Icon(Icons.done_all),
            label: Text('Adopt all ${state.undecided}'),
          ),
        if (widget.editable)
          FilledButton.icon(
            key: const ValueKey('run-ai-extraction'),
            onPressed: _busy || state.running || !gate.enabled
                ? null
                : () => _start(state),
            icon: const Icon(Icons.auto_awesome),
            label: Text(
              state.running
                  ? 'Extraction running…'
                  : state.runs.isEmpty
                  ? 'Start extraction'
                  : 'Run extraction again',
            ),
          ),
      ],
    );
  }

  Widget _runCard(AiExtractionRun run) {
    return AccentCard(
      color: run.failed
          ? AppColors.stop
          : run.completed
          ? AppColors.success
          : AppColors.info,
      icon: Icons.history,
      title: run.failed
          ? 'Last extraction failed'
          : run.completed
          ? 'Last extraction: ${run.itemCount} item and '
                '${run.findingCount} finding proposals'
          : 'Extraction running',
      body: run.errorMessage,
      details: [
        if (run.model != null)
          AccentDetail(icon: Icons.memory, text: 'Model: ${run.model}'),
        if (run.documentTitles.isNotEmpty)
          AccentDetail(
            icon: Icons.description,
            text: 'Read: ${run.documentTitles.join(', ')}',
          ),
        for (final d in run.skipped)
          AccentDetail(
            icon: Icons.block,
            text: 'Not read: ${d.title} — ${d.note ?? d.reason}',
          ),
        if (run.droppedReasons.isNotEmpty)
          AccentDetail(
            icon: Icons.filter_alt_off,
            text:
                '${run.droppedReasons.length} answer(s) discarded as '
                'invalid (e.g. ${run.droppedReasons.first}).',
          ),
        if (run.flaggedCount > 0)
          AccentDetail(
            icon: Icons.flag,
            text: '${run.flaggedCount} proposal(s) flagged for checking.',
          ),
        for (final w in run.warnings)
          AccentDetail(
            icon: Icons.warning_amber,
            text: w == 'noAhaDocument'
                ? 'No AHA document was uploaded: hazards and controls may be '
                      'missing. Upload the AHA and run again.'
                : w == 'noSafetyPlanDocument'
                ? 'No Safety Plan document was uploaded.'
                : w,
          ),
        if (run.truncated)
          const AccentDetail(
            icon: Icons.content_cut,
            text:
                'Too many results: only the first ones were kept. '
                'Transcribe the rest manually.',
          ),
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
    final planColumn = _proposalColumn(
      state,
      key: 'safety-plan-proposals-column',
      title: 'Safety Plan',
      subtitle:
          'Project details, emergency information, work packages and '
          'site activities.',
      icon: Icons.assignment_outlined,
      types: planTypes,
    );
    final ahaColumn = _proposalColumn(
      state,
      key: 'aha-proposals-column',
      title: 'AHA',
      subtitle: 'Activity hazard analyses, hazards and their controls.',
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
                title: 'Source findings',
                proposals: findings,
                emptyLabel: 'No findings',
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            const AccentCard(
              color: AppColors.info,
              icon: Icons.info_outline,
              title: 'When extracted information becomes active',
              body:
                  'Adopting an item adds a source-cited, unverified draft '
                  'item; adopting a finding raises a review issue. The Safety '
                  'Officer must verify the items, and an Admin must publish '
                  'the reviewed version before activities and their AHA, '
                  'hazards and controls can guide schedules or video '
                  'briefings.',
            ),
          ],
        );
      },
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
    final undecided = proposals.where((p) => p.isUndecided).length;
    final total = proposals.length;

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
                      Text('$total proposals · $undecided to decide'),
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
            title: PlanItemType.fromId(type).label,
            proposals: _ordered(
              state.proposals.where((p) => p.isItem && p.type == type).toList(),
            ),
            emptyLabel:
                'No ${PlanItemType.fromId(type).label.toLowerCase()} '
                'proposals in this extraction.',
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
  }) {
    final undecided = proposals.where((p) => p.isUndecided).length;
    return Card(
      key: ValueKey(key),
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: PageStorageKey<String>(key),
        title: Text(title),
        subtitle: Text(
          proposals.isEmpty
              ? '0 proposals'
              : '${proposals.length} proposals · $undecided to decide',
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
                for (final p in proposals) ...[
                  const SizedBox(height: AppSpacing.xs),
                  _proposalCard(state, p),
                ],
              ],
      ),
    );
  }

  String _typeLabel(AiProposal p) => p.isItem
      ? PlanItemType.fromId(p.type).label
      : switch (p.issueType) {
          'gap' => 'Gap',
          'ambiguity' => 'Ambiguity',
          'conflict' => 'Conflict',
          _ => 'Finding',
        };

  Widget _proposalCard(AiExtractionState state, AiProposal p) {
    final flagged = p.flags.isNotEmpty;
    return AccentCard(
      color: p.status == 'adopted'
          ? AppColors.success
          : p.status == 'rejected'
          ? AppColors.textSecondary
          : p.isDeferred
          ? AppColors.warning
          : flagged
          ? AppColors.hazards
          : AppColors.learning,
      icon: p.isItem ? Icons.segment : Icons.report_problem_outlined,
      title: '${_typeLabel(p)}: ${p.title}',
      dimmed: p.status == 'rejected',
      trailing: const AiGeneratedBadge(label: 'Proposed by Gemini'),
      badges: [
        AccentBadge(
          label: switch (p.status) {
            'adopted' => 'adopted — unverified',
            'rejected' => 'rejected',
            'deferred' => 'deferred — still to decide',
            _ => 'to decide',
          },
          color: AppColors.primary,
        ),
        for (final f in p.flags)
          AccentBadge(label: f.label, color: AppColors.hazards),
      ],
      details: [
        for (final e in p.fields.entries)
          AccentDetail(icon: Icons.notes, text: '${e.key}: ${e.value}'),
        if (p.description != null && !p.isItem)
          AccentDetail(icon: Icons.notes, text: p.description!),
        AccentDetail(icon: Icons.bookmark_border, text: p.citation.label),
        if (p.sourceText != null)
          AccentDetail(icon: Icons.format_quote, text: p.sourceText!),
        for (final f in p.flags)
          AccentDetail(icon: Icons.flag_outlined, text: f.note),
        if (p.rejectReason != null)
          AccentDetail(icon: Icons.close, text: 'Rejected: ${p.rejectReason}'),
        if (p.isDeferred && p.deferReason != null)
          AccentDetail(
            icon: Icons.schedule,
            text: 'Deferred: ${p.deferReason}',
          ),
      ],
      actions: [
        if (widget.editable && p.isUndecided) ...[
          TextButton(
            onPressed: _busy ? null : () => _adopt(state, p, edit: false),
            child: const Text('Adopt'),
          ),
          if (p.isItem)
            TextButton(
              onPressed: _busy ? null : () => _adopt(state, p, edit: true),
              child: const Text('Correct & adopt'),
            ),
          TextButton(
            onPressed: _busy ? null : () => _reject(p),
            child: const Text('Reject'),
          ),
          if (!p.isDeferred)
            TextButton(
              onPressed: _busy ? null : () => _defer(p),
              child: const Text('Defer'),
            ),
        ],
      ],
    );
  }

  /// Whether the Admin must choose the parent (none adopted or found).
  bool _needsParent(AiExtractionState state, AiProposal p) {
    // The site has no parent; what hangs under the site attaches to the
    // version's site on the server.
    if (!p.isItem ||
        p.type == 'site' ||
        p.type == 'workPackage' ||
        p.type == 'emergencyInfo') {
      return false;
    }
    final parent = state.byId(p.parentProposalId);
    return parent == null || parent.status != 'adopted';
  }

  Future<void> _adopt(
    AiExtractionState state,
    AiProposal p, {
    required bool edit,
  }) async {
    final needsParent = _needsParent(state, p);
    if (!edit && !needsParent) {
      return _act(
        'Adopted. It now awaits the Safety Officer\'s verification.',
        () => widget.service.adoptAiProposal(
          organizationId: widget.organizationId,
          planId: widget.planId,
          versionId: widget.versionId,
          proposalId: p.proposalId,
        ),
      );
    }
    final parentType = PlanItemType.fromId(p.type).parentType;
    final parents = [
      for (final i in widget.items)
        if (i.isActive && i.type == parentType) i,
    ];
    final result = await showDialog<_AdoptChoice>(
      context: context,
      builder: (_) => _AdoptDialog(
        proposal: p,
        edit: edit,
        parents: needsParent ? parents : const [],
      ),
    );
    if (result == null) return;
    await _act(
      'Adopted. It now awaits the Safety Officer\'s verification.',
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
      title: 'Defer this proposal',
      label: 'What must be checked before deciding?',
      action: 'Defer',
    );
    if (reason == null) return;
    await _act(
      'Deferred. It still needs a decision before submission.',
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
    if (reason == null) return;
    await _act(
      'Rejected.',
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
    title: const Text('Reject this proposal'),
    content: TextField(
      controller: _reason,
      decoration: const InputDecoration(
        labelText: 'Reason (optional)',
        hintText: 'e.g. not in the source, duplicate',
      ),
      maxLines: 2,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Reject'),
      ),
    ],
  );
}

/// The Admin's corrections and parent choice.
class _AdoptChoice {
  const _AdoptChoice({this.fields, this.sourceText, this.parentItemId});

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
  });

  final AiProposal proposal;
  final bool edit;
  final List<PlanItem> parents;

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
  String? _parent;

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
    final parentLabel = type.parentType?.label.toLowerCase() ?? 'parent';
    return AlertDialog(
      title: Text(
        widget.edit ? 'Correct & adopt' : 'Adopt: choose the $parentLabel',
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Check against ${widget.proposal.citation.label}. Adopted '
                'items stay unverified until the Safety Officer verifies '
                'them.',
              ),
              if (widget.edit) ...[
                for (final e in _fields.entries) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: e.value,
                    decoration: InputDecoration(labelText: e.key),
                    maxLines: e.key == 'description' ? 3 : 1,
                  ),
                ],
                if (type == PlanItemType.control) ...[
                  const SizedBox(height: AppSpacing.sm),
                  ChoiceList<String>(
                    label: 'Control type (as classified in the source)',
                    items: [
                      for (final t in _controlTypes)
                        ChoiceItem(value: t, title: t),
                    ],
                    selected: _controlType,
                    onChanged: (v) => setState(() => _controlType = v),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _source,
                  decoration: const InputDecoration(
                    labelText: 'Source text (word for word from the page)',
                  ),
                  maxLines: 4,
                ),
              ],
              if (_needsParent) ...[
                const SizedBox(height: AppSpacing.md),
                ChoiceList<String>(
                  label: 'Which $parentLabel does it belong to?',
                  items: [
                    for (final p in widget.parents)
                      ChoiceItem(value: p.id, title: p.title),
                  ],
                  selected: _parent,
                  allowDeselect: false,
                  onChanged: (v) => setState(() => _parent = v),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _needsParent && _parent == null
              ? null
              : () => Navigator.pop(
                  context,
                  _AdoptChoice(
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
          child: const Text('Adopt'),
        ),
      ],
    );
  }
}
