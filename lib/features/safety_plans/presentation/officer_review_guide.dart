import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../domain/ai_extraction_models.dart';
import '../domain/safety_plan_models.dart';
import 'officer_item_screens.dart';

/// The Safety Officer's whole plan review: the advisory notes first, then
/// three numbered steps — put every item in its place, check them, send it to
/// the Site Manager. It opens the
/// review by itself when the first item is checked.
///
/// It holds no rules: every step calls the same callables as before and the
/// server still refuses what is not allowed.
class OfficerReviewGuide extends StatefulWidget {
  const OfficerReviewGuide({
    super.key,
    required this.target,
    required this.version,
    required this.items,
    required this.issues,
    required this.summary,
    required this.busy,
    required this.refresh,
    required this.onItemsAdded,
    required this.onStartReview,
    required this.onVerifyAll,
    required this.onSend,
    required this.onReturn,
    required this.onDetermineImpact,
  });

  final OfficerReviewTarget target;
  final PlanVersion version;
  final List<PlanItem> items;

  /// Findings people raised; the open ones need a decision too.
  final List<PlanIssue> issues;
  final Future<PlanVersionSummary>? summary;
  final bool busy;

  /// Changes when the plan changed elsewhere, so the proposals load again.
  final int refresh;
  final VoidCallback onItemsAdded;

  /// Opens the review of a draft; false when the server refused.
  final Future<bool> Function() onStartReview;
  final VoidCallback onVerifyAll;

  /// Completes the review, after saying how many items stay out.
  final void Function(int leftOut) onSend;
  final VoidCallback onReturn;
  final VoidCallback onDetermineImpact;

  @override
  State<OfficerReviewGuide> createState() => _OfficerReviewGuideState();
}

class _OfficerReviewGuideState extends State<OfficerReviewGuide> {
  late Future<AiExtractionState> _proposals = _load();
  bool _adding = false;

  Future<AiExtractionState> _load() => widget.target.service.aiExtraction(
    widget.target.organizationId,
    widget.target.planId,
    widget.target.versionId,
  );

  @override
  void didUpdateWidget(OfficerReviewGuide old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) _proposals = _load();
  }

  bool get _busy => widget.busy || _adding;

  Future<void> _addReady() async {
    final l10n = context.l10n;
    setState(() => _adding = true);
    String message;
    try {
      final r = await widget.target.service.adoptAllAiProposals(
        widget.target.organizationId,
        widget.target.planId,
        widget.target.versionId,
      );
      message = r.skipped == 0
          ? l10n.ogAdded(r.adopted)
          : l10n.ogAddedSkipped(
              r.adopted,
              r.skipped,
              r.firstReason ?? l10n.pvSeeItems,
            );
    } on AppException catch (e) {
      message = localizedError(l10n, e);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    setState(() {
      _adding = false;
      _proposals = _load();
    });
    widget.onItemsAdded();
  }

  Future<void> _place() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PlaceItemsScreen(target: widget.target),
      ),
    );
    if (changed != true || !mounted) return;
    setState(() {
      _proposals = _load();
    });
    widget.onItemsAdded();
  }

  Future<void> _decideNotes(List<PlanNote> notes) async {
    // A raised finding can be decided only once the review is open.
    if (widget.version.status == PlanVersionStatus.draft &&
        notes.any((n) => n.isIssue) &&
        !await widget.onStartReview()) {
      return;
    }
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DecideNotesScreen(target: widget.target, queue: notes),
      ),
    );
    if (changed != true || !mounted) return;
    setState(() {
      _proposals = _load();
    });
    widget.onItemsAdded();
  }

  Future<void> _check(List<PlanItem> queue) async {
    if (widget.version.status == PlanVersionStatus.draft &&
        !await widget.onStartReview()) {
      return;
    }
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CheckItemsScreen(
          target: widget.target,
          queue: queue,
          items: widget.items,
        ),
      ),
    );
    if (changed == true && mounted) widget.onItemsAdded();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AiExtractionState>(
    future: _proposals,
    builder: (context, proposals) => FutureBuilder<PlanVersionSummary>(
      future: widget.summary,
      builder: (context, summary) => _build(proposals, summary.data),
    ),
  );

  Widget _build(
    AsyncSnapshot<AiExtractionState> proposals,
    PlanVersionSummary? summary,
  ) {
    final l10n = context.l10n;
    final version = widget.version;
    final awaitingImpact = summary?.awaitingImpactDetermination ?? false;
    final impactButton = _button(
      key: const ValueKey('guide-impact'),
      label: l10n.pvDetermineImpact,
      icon: Icons.balance,
      onPressed: widget.onDetermineImpact,
    );

    if (version.status == PlanVersionStatus.reviewed) {
      return AccentCard(
        key: const ValueKey('guide-sent'),
        color: AppColors.success,
        icon: Icons.verified,
        title: l10n.ogSentTitle,
        body: awaitingImpact ? l10n.ogImpactFirst : l10n.ogSentBody,
        actions: [if (awaitingImpact) impactButton],
      );
    }

    final plan = proposals.data == null
        ? null
        : placementPlan(proposals.data!.proposals, widget.items);
    final active = widget.items.where((i) => i.isActive).toList();
    List<PlanItem> having(String status) => [
      for (final i in _inPlanOrder(active))
        if (i.verificationStatus == status) i,
    ];
    final toCheck = having('unverified');
    final wrong = having('disputed');
    final verified = active.length - toCheck.length - wrong.length;

    if (version.status == PlanVersionStatus.draft &&
        version.returnedReason != null) {
      return AccentCard(
        key: const ValueKey('guide-with-admin'),
        color: AppColors.warning,
        icon: Icons.hourglass_top,
        title: l10n.ogWithAdminTitle,
        body: l10n.ogWithAdminBody,
        actions: [
          if (active.isNotEmpty)
            OutlinedButton(
              onPressed: _busy ? null : () => widget.onStartReview(),
              child: Text(l10n.ogContinueNow),
            ),
        ],
      );
    }
    if (active.isEmpty && (plan?.undecided ?? 0) == 0 && !proposals.hasError) {
      if (plan == null) return const LinearProgressIndicator();
      return AccentCard(
        key: const ValueKey('guide-nothing-yet'),
        color: AppColors.warning,
        icon: Icons.hourglass_top,
        title: l10n.pvBeingPrepared,
        body: l10n.ogNothingYet,
      );
    }

    final placed = plan != null && plan.undecided == 0;
    final checked = active.isNotEmpty && toCheck.isEmpty && wrong.isEmpty;
    final notes = [
      for (final p in proposals.data?.proposals ?? const <AiProposal>[])
        if (!p.isItem && p.isUndecided) PlanNote.advisory(p),
      for (final i in widget.issues)
        if (i.isOpen) PlanNote.issue(i),
    ];
    // What the server counts, when the notes themselves could not be read.
    final notesLeft = proposals.data == null
        ? notes.length + (summary?.advisoryNotes ?? 0)
        : notes.length;
    // "Item … is unverified" lines are step 2 itself, already counted there.
    final other = [
      for (final b in summary?.reviewBlockers ?? const <String>[])
        if (!b.startsWith('Item ') && !b.startsWith('Open ')) b,
    ];
    return Column(
      key: const ValueKey('officer-guide'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.ogTitle, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (_busy) ...[
          Text(l10n.onWorking, style: AppTextStyles.bodyMedium),
          const SizedBox(height: AppSpacing.xs),
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (notes.isNotEmpty) ...[
          AccentCard(
            key: const ValueKey('guide-notes'),
            color: AppColors.warning,
            icon: Icons.report_problem_outlined,
            title: l10n.onTitle(notes.length),
            body: l10n.onBody,
            details: [
              for (final n in notes)
                AccentDetail(
                  icon: Icons.edit_note,
                  text: '${localizedNoteKind(l10n, n.kind)}: ${n.text}',
                ),
            ],
            actions: [
              FilledButton.icon(
                key: const ValueKey('guide-decide-notes'),
                onPressed: _busy ? null : () => _decideNotes(notes),
                icon: const Icon(Icons.edit_note),
                label: Text(l10n.onDecide),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _step(
          number: 1,
          title: l10n.ogStep1,
          done: placed,
          lines: [
            if (proposals.hasError) l10n.ogLoadFailed,
            if (plan != null) ...[
              if (placed) l10n.ogStep1Done,
              if (plan.ready.isNotEmpty) l10n.ogReadyLine(plan.ready.length),
              if (plan.choices > 0) l10n.ogPlaceLine(plan.choices),
              if (!placed && plan.ready.isEmpty && plan.choices == 0)
                l10n.ogLeftOutBody(plan.undecided),
            ],
          ],
          buttons: [
            if (proposals.hasError)
              _button(
                label: l10n.commonRetry,
                icon: Icons.refresh,
                main: false,
                onPressed: () => setState(() {
                  _proposals = _load();
                }),
              ),
            if (plan != null && plan.ready.isNotEmpty)
              _button(
                key: const ValueKey('guide-add-ready'),
                label: l10n.ogAddReady(plan.ready.length),
                icon: Icons.playlist_add_check,
                onPressed: _addReady,
              ),
            if (plan != null && plan.choices > 0)
              _button(
                key: const ValueKey('guide-place'),
                label: l10n.ogPlace(plan.choices),
                icon: Icons.account_tree_outlined,
                main: plan.ready.isEmpty,
                onPressed: _place,
              ),
          ],
        ),
        _step(
          number: 2,
          title: l10n.ogStep2,
          done: checked,
          lines: [
            if (active.isEmpty)
              l10n.ogStep2None
            else if (checked)
              l10n.ogStep2Done
            else
              l10n.ogStep2Counts(verified, active.length),
            if (wrong.isNotEmpty) l10n.ogWrong(wrong.length),
            if (toCheck.isNotEmpty && notesLeft > 0)
              l10n.onVerifyWait(notesLeft),
          ],
          buttons: [
            if (toCheck.isNotEmpty) ...[
              _button(
                key: const ValueKey('verify-all-items'),
                label: l10n.pvVerifyAllN(toCheck.length),
                icon: Icons.done_all,
                onPressed: notesLeft > 0 ? null : widget.onVerifyAll,
              ),
              _button(
                key: const ValueKey('guide-check'),
                label: l10n.ogCheckOne,
                icon: Icons.fact_check_outlined,
                main: false,
                onPressed: () => _check(toCheck),
              ),
            ],
            if (wrong.isNotEmpty) ...[
              _button(
                key: const ValueKey('guide-return'),
                label: l10n.pvReturnToAdmin,
                icon: Icons.undo,
                main: toCheck.isEmpty,
                onPressed: widget.onReturn,
              ),
              _button(
                key: const ValueKey('guide-look-again'),
                label: l10n.ogLookAgain,
                icon: Icons.replay,
                main: false,
                onPressed: () => _check(wrong),
              ),
            ],
          ],
        ),
        _step(
          number: 3,
          title: l10n.ogStep3,
          done: false,
          lines: [
            if (!checked) l10n.ogStep3Wait,
            if (checked && notesLeft > 0) l10n.onVerifyWait(notesLeft),
            if (awaitingImpact) l10n.ogImpactFirst,
            if (checked) ...other,
          ],
          buttons: [
            if (awaitingImpact && version.status == PlanVersionStatus.inReview)
              impactButton,
            _button(
              key: const ValueKey('guide-send'),
              label: l10n.ogSend,
              icon: Icons.send,
              onPressed:
                  checked &&
                      notesLeft == 0 &&
                      other.isEmpty &&
                      !awaitingImpact &&
                      version.status == PlanVersionStatus.inReview
                  ? () => widget.onSend(plan?.undecided ?? 0)
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _step({
    required int number,
    required String title,
    required bool done,
    required List<String> lines,
    required List<Widget> buttons,
  }) {
    final color = done ? AppColors.success : AppColors.primaryBright;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  child: done ? const Icon(Icons.check) : Text('$number'),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Text(title, style: AppTextStyles.titleLarge)),
              ],
            ),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(line, style: AppTextStyles.bodyLarge),
              ),
            for (final button in buttons)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: button,
              ),
          ],
        ),
      ),
    );
  }

  Widget _button({
    Key? key,
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool main = true,
  }) {
    final action = _busy ? null : onPressed;
    final text = Text(label, textAlign: TextAlign.center);
    return main
        ? FilledButton.icon(
            key: key,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: action,
            icon: Icon(icon),
            label: text,
          )
        : OutlinedButton.icon(
            key: key,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: action,
            icon: Icon(icon),
            label: text,
          );
  }
}

/// Each item straight after the one it sits under.
List<PlanItem> _inPlanOrder(List<PlanItem> items) {
  final ids = {for (final i in items) i.id};
  final children = <String?, List<PlanItem>>{};
  for (final i in items) {
    children
        .putIfAbsent(
          ids.contains(i.parentItemId) ? i.parentItemId : null,
          () => [],
        )
        .add(i);
  }
  final out = <PlanItem>[];
  void walk(String? parent) {
    final list = [...?children[parent]]
      ..sort((a, b) => a.type.index.compareTo(b.type.index));
    for (final i in list) {
      out.add(i);
      walk(i.id);
    }
  }

  walk(null);
  return out;
}
