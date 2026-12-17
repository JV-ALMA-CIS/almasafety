import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../data/safety_plan_repository.dart';
import '../data/safety_plan_service.dart';
import '../domain/ai_extraction_models.dart';
import '../domain/safety_plan_models.dart';
import 'ai_extraction_panel.dart';
import 'safety_plan_dialogs.dart';

/// The plan version the Safety Officer is working through.
typedef OfficerReviewTarget = ({
  String organizationId,
  String planId,
  String versionId,
  SafetyPlanService service,
  SafetyPlanRepository repository,

  /// Opens a source document, to check an item against its page.
  void Function(String documentRevisionId) openDocument,
});

/// The page frame both one-at-a-time screens share.
class _OneAtATime extends StatelessWidget {
  const _OneAtATime({
    required this.title,
    required this.left,
    required this.children,
  });

  final String title;

  /// How many are left; null when finished.
  final int? left;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              if (left != null) ...[
                Text(context.l10n.ogLeft(left!), style: AppTextStyles.label),
                const SizedBox(height: AppSpacing.sm),
              ],
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _bigButton({
  required Key key,
  required String label,
  required IconData icon,
  required VoidCallback? onPressed,
}) => Padding(
  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
  child: FilledButton.icon(
    key: key,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      backgroundColor: AppColors.go,
      foregroundColor: Colors.white,
    ),
    onPressed: onPressed,
    icon: Icon(icon),
    label: Text(label, textAlign: TextAlign.center),
  ),
);

Widget _otherButton({
  Key? key,
  required String label,
  required IconData icon,
  required VoidCallback? onPressed,
}) => Padding(
  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
  child: OutlinedButton.icon(
    key: key,
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
    onPressed: onPressed,
    icon: Icon(icon),
    label: Text(label, textAlign: TextAlign.center),
  ),
);

Widget _finished(BuildContext context, bool changed) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    AccentCard(
      color: AppColors.success,
      icon: Icons.check_circle,
      title: context.l10n.ogFinished,
      body: context.l10n.ogFinishedBody,
    ),
    const SizedBox(height: AppSpacing.md),
    _bigButton(
      key: const ValueKey('one-at-a-time-done'),
      label: context.l10n.commonDone,
      icon: Icons.check,
      onPressed: () => Navigator.of(context).pop(changed),
    ),
  ],
);

List<AccentDetail> _fieldDetails(
  AppLocalizations l10n,
  Map<String, String> fields,
  String title,
) => [
  for (final e in fields.entries)
    if (e.value != title)
      AccentDetail(
        icon: Icons.notes,
        text: '${localizedPlanFieldLabel(l10n, e.key)}: ${e.value}',
      ),
];

/// "Where does this belong?" — one extracted item at a time. The officer
/// taps the plan item it goes under; nothing is placed for them.
///
/// Pops `true` when anything was decided.
class PlaceItemsScreen extends StatefulWidget {
  const PlaceItemsScreen({super.key, required this.target});

  final OfficerReviewTarget target;

  @override
  State<PlaceItemsScreen> createState() => _PlaceItemsScreenState();
}

class _PlaceItemsScreenState extends State<PlaceItemsScreen> {
  OfficerReviewTarget get _t => widget.target;
  late Future<AiExtractionState> _state = _load();

  /// Live, so an item just placed is offered as a place for the next.
  late final Stream<List<PlanItem>> _items = _t.repository.watchItems(
    _t.planId,
    _t.versionId,
  );
  final _skipped = <String>{};
  String? _choice;
  bool _sitesSkipped = false;
  bool _busy = false;
  bool _changed = false;

  Future<AiExtractionState> _load() =>
      _t.service.aiExtraction(_t.organizationId, _t.planId, _t.versionId);

  Future<void> _do(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      _changed = true;
      // The next item shows only once the plan's new state is known.
      final fresh = await _load();
      if (mounted) {
        setState(() {
          _choice = null;
          _state = Future.value(fresh);
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _adopt(
    String proposalId, {
    String? parent,
    AdoptChoice? wording,
  }) => _t.service.adoptAiProposal(
    organizationId: _t.organizationId,
    planId: _t.planId,
    versionId: _t.versionId,
    proposalId: proposalId,
    fields: wording?.fields,
    sourceText: wording?.sourceText,
    parentItemId: wording?.parentItemId ?? parent,
  );

  Future<void> _reject(AiProposal p) => _t.service.rejectAiProposal(
    organizationId: _t.organizationId,
    planId: _t.planId,
    versionId: _t.versionId,
    proposalId: p.proposalId,
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) Navigator.of(context).pop(_changed);
    },
    child: StreamBuilder<List<PlanItem>>(
      stream: _items,
      builder: (context, items) => FutureBuilder<AiExtractionState>(
        future: _state,
        builder: (context, state) => _page(items, state),
      ),
    ),
  );

  Widget _page(
    AsyncSnapshot<List<PlanItem>> itemsSnapshot,
    AsyncSnapshot<AiExtractionState> stateSnapshot,
  ) {
    final l10n = context.l10n;
    if (itemsSnapshot.hasError || stateSnapshot.hasError) {
      return _OneAtATime(
        title: l10n.ogPlaceTitle,
        left: null,
        children: [
          Text(l10n.ogLoadFailed),
          const SizedBox(height: AppSpacing.md),
          _otherButton(
            label: l10n.commonRetry,
            icon: Icons.refresh,
            onPressed: () => setState(() {
              _state = _load();
            }),
          ),
        ],
      );
    }
    final state = stateSnapshot.data;
    if (state == null || !itemsSnapshot.hasData) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final items = itemsSnapshot.data!.where((i) => i.isActive).toList();
    final plan = placementPlan(state.proposals, items);
    final askSite = plan.sites.isNotEmpty && !_sitesSkipped;
    final queue = [
      for (final p in plan.toPlace)
        if (!_skipped.contains(p.proposalId)) p,
    ];
    final left = queue.length + (askSite ? 1 : 0);
    return _OneAtATime(
      title: askSite ? l10n.ogWhichSite : l10n.ogPlaceTitle,
      left: left == 0 ? null : left,
      children: askSite
          ? _siteChoice(plan.sites)
          : queue.isEmpty
          ? [_finished(context, _changed)]
          : _place(state, items, queue.first),
    );
  }

  List<Widget> _siteChoice(List<AiProposal> sites) {
    final l10n = context.l10n;
    return [
      Text(l10n.ogWhichSiteBody, style: AppTextStyles.bodyLarge),
      const SizedBox(height: AppSpacing.md),
      ChoiceList<String>(
        items: [
          for (final s in sites)
            ChoiceItem(
              value: s.proposalId,
              title: s.title,
              subtitle: [
                ?s.fields['location'],
                localizedAiCitation(l10n, s.citation),
              ].join(' · '),
            ),
        ],
        selected: _choice,
        onChanged: (v) => setState(() => _choice = v),
      ),
      const SizedBox(height: AppSpacing.md),
      _bigButton(
        key: const ValueKey('place-save'),
        label: l10n.ogSaveNext,
        icon: Icons.check,
        onPressed: _busy || _choice == null
            ? null
            : () {
                final chosen = _choice!;
                _do(() async {
                  await _adopt(chosen);
                  for (final s in sites) {
                    if (s.proposalId != chosen) await _reject(s);
                  }
                });
              },
      ),
      _otherButton(
        label: l10n.ogSkip,
        icon: Icons.skip_next,
        onPressed: _busy
            ? null
            : () => setState(() {
                _sitesSkipped = true;
                _choice = null;
              }),
      ),
    ];
  }

  List<Widget> _place(
    AiExtractionState state,
    List<PlanItem> items,
    AiProposal p,
  ) {
    final l10n = context.l10n;
    final type = PlanItemType.fromId(p.type);
    // Work packages and emergency details go under the plan's one site, and
    // an item whose own parent is in the plan goes under that.
    final needsPlace =
        type.parentTypeId != 'site' &&
        state.byId(p.parentProposalId)?.status != 'adopted';
    final parents = needsPlace ? _candidates(p, type, items) : <PlanItem>[];
    final under = undecidedUnder(p, state.proposals);
    final byId = {for (final i in items) i.id: i};
    final stuck = needsPlace && parents.isEmpty;
    return [
      AccentCard(
        key: ValueKey('placing-${p.proposalId}'),
        color: AppColors.learning,
        icon: Icons.segment,
        title: '${localizedPlanItemType(l10n, type)}: ${p.title}',
        details: [
          ..._fieldDetails(l10n, p.fields, p.title),
          if (p.sourceText != null)
            AccentDetail(icon: Icons.format_quote, text: p.sourceText!),
          AccentDetail(
            icon: Icons.bookmark_border,
            text: localizedAiCitation(l10n, p.citation),
          ),
          if (p.isDeferred && p.deferReason != null)
            AccentDetail(
              icon: Icons.schedule,
              text: l10n.ogSetAside(p.deferReason!),
            ),
        ],
        actions: [
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => _t.openDocument(p.citation.documentRevisionId),
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l10n.ogOpenDoc),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      if (stuck)
        Text(l10n.ogNoPlaceYet, style: AppTextStyles.bodyLarge)
      else if (needsPlace)
        ChoiceList<String>(
          label: l10n.ogNearest,
          items: [
            for (final parent in parents)
              ChoiceItem(
                value: parent.id,
                title:
                    type == PlanItemType.aha && parent.type == PlanItemType.site
                    ? l10n.axSiteWide(parent.title)
                    : parent.title,
                subtitle: [
                  localizedPlanItemType(l10n, parent.type),
                  ?byId[parent.parentItemId]?.title,
                  if (parent.citations.isNotEmpty)
                    l10n.pvPage(parent.citations.first.page),
                ].join(' · '),
              ),
          ],
          selected: _choice,
          onChanged: (v) => setState(() => _choice = v),
        ),
      const SizedBox(height: AppSpacing.md),
      if (!stuck)
        _bigButton(
          key: const ValueKey('place-save'),
          label: needsPlace ? l10n.ogSaveNext : l10n.ogAddIt,
          icon: Icons.check,
          onPressed: _busy || (needsPlace && _choice == null)
              ? null
              : () {
                  final parent = _choice;
                  _do(() => _adopt(p.proposalId, parent: parent));
                },
        ),
      _otherButton(
        label: l10n.ogSkip,
        icon: Icons.skip_next,
        onPressed: _busy
            ? null
            : () => setState(() {
                _skipped.add(p.proposalId);
                _choice = null;
              }),
      ),
      if (!stuck)
        _otherButton(
          label: l10n.ogChangeWords,
          icon: Icons.edit,
          onPressed: _busy
              ? null
              : () async {
                  final result = await showAdoptDialog(
                    context,
                    proposal: p,
                    edit: true,
                    parents: parents,
                    requiresParentSelection: needsPlace,
                    initiallySelectedParentId: _choice,
                    note: l10n.ogChangeWordsNote,
                  );
                  if (result == null || !mounted) return;
                  await _do(() => _adopt(p.proposalId, wording: result));
                },
        ),
      _otherButton(
        key: const ValueKey('place-leave-out'),
        label: under.isEmpty
            ? l10n.ogLeaveOut
            : l10n.ogLeaveOutWith(under.length),
        icon: Icons.close,
        onPressed: _busy
            ? null
            : () => _do(() async {
                // Lowest first, so nothing is left without its parent.
                for (final x in under.reversed) {
                  await _reject(x);
                }
                await _reject(p);
              }),
      ),
    ];
  }

  /// The plan items [p] may go under, the closest page first.
  List<PlanItem> _candidates(
    AiProposal p,
    PlanItemType type,
    List<PlanItem> items,
  ) {
    int distance(PlanItem item) {
      var best = 1 << 20;
      for (final c in item.citations) {
        if (c.documentRevisionId != p.citation.documentRevisionId) continue;
        final d = (c.page - p.citation.page).abs();
        if (d < best) best = d;
      }
      return best;
    }

    return items.where((i) => type.parentTypeIds.contains(i.type.name)).toList()
      ..sort((a, b) => distance(a).compareTo(distance(b)));
  }
}

/// Checks [queue] one item at a time: correct, or something is wrong.
///
/// Pops `true` when anything was decided.
class CheckItemsScreen extends StatefulWidget {
  const CheckItemsScreen({
    super.key,
    required this.target,
    required this.queue,
    required this.items,
  });

  final OfficerReviewTarget target;
  final List<PlanItem> queue;

  /// The whole plan, to show what each item sits under.
  final List<PlanItem> items;

  @override
  State<CheckItemsScreen> createState() => _CheckItemsScreenState();
}

class _CheckItemsScreenState extends State<CheckItemsScreen> {
  late final _byId = {for (final i in widget.items) i.id: i};
  int _index = 0;
  bool _busy = false;
  bool _changed = false;

  Future<void> _decide(PlanItem item, {String? wrong}) async {
    final t = widget.target;
    setState(() => _busy = true);
    try {
      await t.service.reviewItem(
        organizationId: t.organizationId,
        planId: t.planId,
        versionId: t.versionId,
        itemId: item.id,
        verified: wrong == null,
        note: wrong,
      );
      _changed = true;
      _index++;
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _path(PlanItem item) {
    final names = <String>[];
    final seen = {item.id};
    var parent = _byId[item.parentItemId];
    while (parent != null && seen.add(parent.id)) {
      names.insert(0, parent.title);
      parent = _byId[parent.parentItemId];
    }
    return names.join(' › ');
  }

  @override
  Widget build(BuildContext context) {
    final done = _index >= widget.queue.length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: _OneAtATime(
        title: context.l10n.ogCheckTitle,
        left: done ? null : widget.queue.length - _index,
        children: done
            ? [_finished(context, _changed)]
            : _check(widget.queue[_index]),
      ),
    );
  }

  List<Widget> _check(PlanItem item) {
    final l10n = context.l10n;
    final path = _path(item);
    return [
      AccentCard(
        key: ValueKey('checking-${item.id}'),
        color: AppColors.primaryBright,
        icon: Icons.segment,
        title: '${localizedPlanItemType(l10n, item.type)}: ${item.title}',
        body: path.isEmpty ? null : l10n.ogUnder(path),
        details: [
          ..._fieldDetails(l10n, item.fields, item.title),
          AccentDetail(icon: Icons.format_quote, text: item.sourceText),
          for (final c in item.citations)
            AccentDetail(
              icon: Icons.bookmark_border,
              text:
                  '${l10n.pvPage(c.page)}'
                  '${c.section == null ? '' : ' · ${c.section}'}',
            ),
          if (item.disputeNote != null)
            AccentDetail(
              icon: Icons.feedback_outlined,
              text: l10n.pvDisputed(item.disputeNote!),
            ),
        ],
        actions: [
          if (item.citations.isNotEmpty)
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => widget.target.openDocument(
                      item.citations.first.documentRevisionId,
                    ),
              icon: const Icon(Icons.picture_as_pdf),
              label: Text(l10n.ogOpenDoc),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      _bigButton(
        key: const ValueKey('check-correct'),
        label: l10n.ogCorrect,
        icon: Icons.check,
        onPressed: _busy ? null : () => _decide(item),
      ),
      _otherButton(
        key: const ValueKey('check-wrong'),
        label: l10n.ogSomethingWrong,
        icon: Icons.close,
        onPressed: _busy
            ? null
            : () async {
                final note = await promptForText(
                  context,
                  title: l10n.ogSomethingWrong,
                  label: l10n.pvWhatWrong,
                );
                if (note != null && mounted) await _decide(item, wrong: note);
              },
      ),
      _otherButton(
        label: l10n.ogSkip,
        icon: Icons.skip_next,
        onPressed: _busy ? null : () => setState(() => _index++),
      ),
    ];
  }
}

/// One note waiting for the Safety Officer's decision: an AI advisory note
/// nobody has decided, or a finding a person raised.
class PlanNote {
  PlanNote.advisory(AiProposal p)
    : id = p.proposalId,
      text = p.description ?? p.title,
      kind = p.category ?? p.issueType,
      quote = p.sourceText,
      citation = p.citation,
      isIssue = false,
      canStopWork = false;

  PlanNote.issue(PlanIssue i)
    : id = i.id,
      text = i.description,
      kind = i.type,
      quote = null,
      citation = null,
      isIssue = true,
      // Only a gap that names the work it affects can keep it stopped.
      canStopWork = i.type == 'gap' && i.itemIds.isNotEmpty;

  final String id;
  final String text;
  final String? kind;
  final String? quote;
  final AiCitation? citation;
  final bool isIssue;
  final bool canStopWork;
}

/// Writes a decision on [queue], one note at a time: the note, where it
/// comes from, and a blank box. Nothing to classify and no source to pick.
///
/// Pops `true` when anything was decided.
class DecideNotesScreen extends StatefulWidget {
  const DecideNotesScreen({
    super.key,
    required this.target,
    required this.queue,
  });

  final OfficerReviewTarget target;
  final List<PlanNote> queue;

  @override
  State<DecideNotesScreen> createState() => _DecideNotesScreenState();
}

class _DecideNotesScreenState extends State<DecideNotesScreen> {
  final _text = TextEditingController();
  int _index = 0;
  bool _stopWork = false;
  bool _busy = false;
  bool _changed = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _next() {
    _text.clear();
    _stopWork = false;
    _index++;
  }

  Future<void> _save(PlanNote note) async {
    final t = widget.target;
    final decision = _text.text.trim();
    setState(() => _busy = true);
    try {
      if (note.isIssue) {
        await t.service.resolveIssue(
          organizationId: t.organizationId,
          planId: t.planId,
          versionId: t.versionId,
          issueId: note.id,
          resolution: _stopWork ? 'deferredToAmendment' : 'decided',
          note: decision,
        );
      } else {
        await t.service.decideNote(
          organizationId: t.organizationId,
          planId: t.planId,
          versionId: t.versionId,
          proposalId: note.id,
          decision: decision,
        );
      }
      _changed = true;
      _next();
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _index >= widget.queue.length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: _OneAtATime(
        title: context.l10n.onPageTitle,
        left: done ? null : widget.queue.length - _index,
        children: done
            ? [_finished(context, _changed)]
            : _decide(widget.queue[_index]),
      ),
    );
  }

  List<Widget> _decide(PlanNote note) {
    final l10n = context.l10n;
    final citation = note.citation;
    return [
      AccentCard(
        key: ValueKey('deciding-${note.id}'),
        color: AppColors.warning,
        icon: Icons.report_problem_outlined,
        title: localizedNoteKind(l10n, note.kind),
        body: note.text,
        details: [
          if (note.quote != null)
            AccentDetail(icon: Icons.format_quote, text: note.quote!),
          if (citation != null)
            AccentDetail(
              icon: Icons.bookmark_border,
              text: localizedAiCitation(l10n, citation),
            ),
        ],
        actions: [
          if (citation != null && citation.documentRevisionId.isNotEmpty)
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () =>
                        widget.target.openDocument(citation.documentRevisionId),
              icon: const Icon(Icons.picture_as_pdf),
              label: Text(l10n.ogOpenDoc),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      TextField(
        key: const ValueKey('decision-text'),
        controller: _text,
        enabled: !_busy,
        minLines: 5,
        maxLines: 10,
        maxLength: 2000,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: l10n.onWriteLabel,
          alignLabelWithHint: true,
          helperText: l10n.onWriteHint,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      if (note.canStopWork)
        ChoiceList<bool>(
          items: [
            ChoiceItem(
              value: true,
              title: l10n.onStopWork,
              icon: Icons.front_hand,
              color: AppColors.stop,
            ),
          ],
          selected: _stopWork ? true : null,
          enabled: !_busy,
          onChanged: (v) => setState(() => _stopWork = v ?? false),
        ),
      const SizedBox(height: AppSpacing.sm),
      _bigButton(
        key: const ValueKey('decision-save'),
        label: l10n.onSave,
        icon: Icons.check,
        onPressed: _busy || _text.text.trim().isEmpty
            ? null
            : () => _save(note),
      ),
      _otherButton(
        label: l10n.onLater,
        icon: Icons.skip_next,
        onPressed: _busy ? null : () => setState(_next),
      ),
    ];
  }
}
