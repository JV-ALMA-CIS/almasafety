import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/safety_visual_cards.dart';
import '../../pre_start_checks/presentation/pre_start_visuals.dart'
    show hazardEmojiFor;
import '../data/daily_briefing_service.dart';
import 'briefing_cards_screen.dart';

class DailyBriefingsPanel extends StatefulWidget {
  const DailyBriefingsPanel({
    required this.organizationId,
    required this.siteId,
    required this.role,
    this.initialBriefingId,
    this.activityItemIds,
    this.onAcknowledged,
    this.service,
    super.key,
  });

  final String organizationId;
  final String siteId;
  final String role;
  final String? initialBriefingId;
  final Set<String>? activityItemIds;
  final VoidCallback? onAcknowledged;
  final DailyBriefingService? service;

  @override
  State<DailyBriefingsPanel> createState() => _DailyBriefingsPanelState();
}

class _DailyBriefingsPanelState extends State<DailyBriefingsPanel> {
  late final DailyBriefingService _service =
      widget.service ?? DailyBriefingService();
  late Future<List<DailyBriefing>> _briefings = _service.list(
    widget.organizationId,
    widget.siteId,
  );
  bool _busy = false;

  bool get _isCrew => widget.role == 'worker' || widget.role == 'foreman';

  final Map<String, String> _englishEdits = {};
  final Map<String, String> _kiswahiliEdits = {};

  Future<void> _refresh() async {
    setState(
      () => _briefings = _service.list(widget.organizationId, widget.siteId),
    );
    await _briefings;
  }

  /// Asks what needs to change; null when cancelled or left empty.
  Future<String?> _askReturnNote(String title) async {
    final note = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: dialogContext.l10n.brReviewNote,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, note.text.trim()),
            child: Text(dialogContext.l10n.brReturn),
          ),
        ],
      ),
    );
    return submitted == null || submitted.isEmpty ? null : submitted;
  }

  /// Shows what the AI language check found; true to publish as written.
  Future<bool> _acceptLanguageIssues(List<String> issues) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.l10n.brLanguageIssuesTitle),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final issue in issues) ...[
                Text('• $issue'),
                const SizedBox(height: AppSpacing.xs),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(dialogContext.l10n.brLanguageIssuesBody),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogContext.l10n.brGoBackAndEdit),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogContext.l10n.brApproveAnyway),
            ),
          ],
        ),
      ) ??
      false;

  /// The Safety Officer's decision: `publish` or `return`.
  Future<void> _review(DailyBriefing briefing, String decision) async {
    final l10n = context.l10n;
    String? note;
    if (decision == 'return') {
      note = await _askReturnNote(l10n.brReturnTitle);
      if (note == null) return;
    }
    Future<({List<String> issues, int days})> send({
      bool confirmLanguageIssues = false,
    }) => _service.review(
      organizationId: widget.organizationId,
      siteId: widget.siteId,
      briefingId: briefing.id,
      decision: decision,
      note: note,
      english: _englishEdits[briefing.id] ?? briefing.english,
      kiswahili: _kiswahiliEdits[briefing.id] ?? briefing.kiswahili,
      confirmLanguageIssues: confirmLanguageIssues,
    );
    await _decide(() async {
      var result = await send();
      if (result.issues.isNotEmpty) {
        if (!mounted || !await _acceptLanguageIssues(result.issues)) {
          return null;
        }
        result = await send(confirmLanguageIssues: true);
      }
      return decision == 'return'
          ? l10n.brReturned
          : l10n.brPublishedDays(result.days < 1 ? 1 : result.days);
    });
  }

  /// Runs [action], then shows the message it returns and reloads; null
  /// means nothing was decided.
  Future<void> _decide(Future<String?> Function() action) async {
    setState(() => _busy = true);
    try {
      final message = await action();
      if (message == null) return;
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        final message = error is AppException
            ? localizedBriefingError(context.l10n, error)
            : context.l10n.brUpdateFailed;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acknowledge(DailyBriefing briefing) async {
    setState(() => _busy = true);
    try {
      await _service.acknowledge(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        briefingId: briefing.id,
      );
      await _refresh();
      widget.onAcknowledged?.call();
    } catch (error) {
      if (mounted) {
        final message = error is AppException
            ? localizedBriefingError(context.l10n, error)
            : context.l10n.brAckFailed;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: AppSpacing.md),
      Text(
        widget.role == 'safetyOfficer'
            ? context.l10n.brForReview
            : context.l10n.brPanelTitle,
        style: AppTextStyles.titleLarge,
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        widget.role == 'safetyOfficer'
            ? context.l10n.brPanelReviewBody
            : context.l10n.brPanelCrewBody,
        style: AppTextStyles.bodyMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder<List<DailyBriefing>>(
        future: _briefings,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Text(
              error is AppException
                  ? localizedBriefingError(context.l10n, error)
                  : context.l10n.brLoadFailed,
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final items = snapshot.data!
              .where(
                (item) =>
                    widget.activityItemIds == null ||
                    widget.activityItemIds!.contains(item.activityItemId),
              )
              .toList();
          if (items.isEmpty) {
            return Text(
              widget.role == 'worker' || widget.role == 'foreman'
                  ? context.l10n.brNoneCrew
                  : context.l10n.brNoneSupervisor,
            );
          }
          // The one opened from a notification, then those waiting for this
          // person's decision, then the rest.
          int rank(DailyBriefing item) => item.id == widget.initialBriefingId
              ? 0
              : _canReview(item)
              ? 1
              : 2;
          final ordered = [
            for (var wanted = 0; wanted < 3; wanted++)
              ...items.where((item) => rank(item) == wanted),
          ];
          // The past never hides today's work.
          final now = DateTime.now().toIso8601String().substring(0, 10);
          bool isEarlier(DailyBriefing item) =>
              item.day.compareTo(now) < 0 &&
              item.id != widget.initialBriefingId;
          final earlier = ordered.where(isEarlier).toList();
          final current = [
            for (final item in ordered)
              if (!isEarlier(item)) item,
          ];
          if (_isCrew) current.sort((a, b) => a.day.compareTo(b.day));
          return Column(
            children: [
              for (final item in current) _briefingCard(item),
              if (earlier.isNotEmpty)
                ExpansionTile(
                  key: const PageStorageKey('earlier-briefings'),
                  title: Text(context.l10n.brEarlier(earlier.length)),
                  children: [for (final item in earlier) _briefingCard(item)],
                ),
            ],
          );
        },
      ),
    ],
  );

  bool _canReview(DailyBriefing item) =>
      widget.role == 'safetyOfficer' &&
      (item.status == 'proposed' || item.status == 'returned');

  /// Where the Kiswahili came from, and for reviewers what its check found.
  /// Never described as human-verified; the English is authoritative.
  List<Widget> _kiswahiliNotes(DailyBriefing item) {
    final l10n = context.l10n;
    final isReviewer =
        widget.role == 'safetyOfficer' || widget.role == 'siteManager';
    final check = switch (item.languageCheck) {
      'noIssues' => l10n.brCheckNoIssues,
      'issues' => l10n.brCheckIssues(item.languageIssues.length),
      'unavailable' => l10n.brCheckUnavailable,
      _ => null,
    };
    return [
      Text(
        item.kiswahiliSource == 'aiEditedBySafetyOfficer'
            ? l10n.brKiswahiliAiEdited
            : l10n.brKiswahiliAi,
        style: AppTextStyles.label,
      ),
      if (isReviewer && check != null) ...[
        Text(check, style: AppTextStyles.label),
        for (final issue in item.languageIssues) Text('• $issue'),
      ],
      const SizedBox(height: AppSpacing.sm),
    ];
  }

  Future<void> _openCards(DailyBriefing item, {required bool confirm}) async {
    final ready = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BriefingCardsScreen(
          briefing: item,
          kiswahili: context.l10n.localeName.startsWith('sw'),
          canConfirm: confirm,
          english: _englishEdits[item.id],
          swahili: _kiswahiliEdits[item.id],
        ),
      ),
    );
    if (ready == true && mounted) await _acknowledge(item);
  }

  Widget _briefingCard(DailyBriefing item) {
    final canReview = _canReview(item);
    final canConfirm =
        _isCrew && item.status == 'published' && !item.acknowledged;
    final l10n = context.l10n;
    final color = AppColors.forLabel(item.activityName);
    final ink = AppColors.onColor(color);
    final date = DateTime.tryParse(item.day);
    return Card(
      key: ValueKey('daily-briefing-${item.id}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: item.id == widget.initialBriefingId
            ? BorderSide(color: color, width: 3)
            : BorderSide.none,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: color,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Text(
                    hazardEmojiFor(item.activityName),
                    style: const TextStyle(fontSize: 40),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.activityName,
                        style: AppTextStyles.titleLarge.copyWith(color: ink),
                      ),
                      Text(
                        [
                          date == null
                              ? item.day
                              : MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(date),
                          if (!_isCrew)
                            localizedBriefingStatus(l10n, item.status),
                        ].join(' · '),
                        style: AppTextStyles.bodyMedium.copyWith(color: ink),
                      ),
                    ],
                  ),
                ),
                if (item.acknowledged)
                  Icon(Icons.check_circle, color: ink, size: 32),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BriefingPictures(briefing: item),
                const SizedBox(height: AppSpacing.md),
                if (canConfirm)
                  FilledButton.icon(
                    key: ValueKey('start-briefing-${item.id}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor: AppColors.go,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _openCards(item, confirm: true),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(l10n.brStart),
                  )
                else
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () => _openCards(item, confirm: false),
                    icon: const Icon(Icons.style_outlined),
                    label: Text(_isCrew ? l10n.brReadAgain : l10n.brPreview),
                  ),
                if (item.acknowledged)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(l10n.brYouAcknowledged),
                  ),
                if (canReview) ..._reviewSection(item),
                if (item.reviewNote?.isNotEmpty == true)
                  Text(l10n.brReviewNoteLine(item.reviewNote!)),
                if (item.recipientStatus.isNotEmpty &&
                    item.status == 'published') ...[
                  const SizedBox(height: AppSpacing.md),
                  AcknowledgementSection(
                    heading: l10n.brAcks(
                      item.acknowledgedCount,
                      item.recipientCount,
                    ),
                    entries: [
                      for (final recipient in item.recipientStatus)
                        AckEntry(
                          name: recipient.name,
                          acknowledged: recipient.acknowledged,
                          statusLabel: recipient.acknowledged
                              ? l10n.brPersonAcknowledged
                              : l10n.brPersonPending,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The Safety Officer's part: the words, then publish or return.
  List<Widget> _reviewSection(DailyBriefing item) {
    final l10n = context.l10n;
    return [
      const SizedBox(height: AppSpacing.md),
      SafetySectionHeading(
        icon: Icons.edit_note,
        color: AppColors.meetings,
        text: l10n.brWords,
      ),
      const SizedBox(height: AppSpacing.sm),
      _language('English', item.english, item.id, _englishEdits),
      _language('Kiswahili', item.kiswahili, item.id, _kiswahiliEdits),
      ..._kiswahiliNotes(item),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          backgroundColor: AppColors.go,
          foregroundColor: Colors.white,
        ),
        onPressed: _busy ? null : () => _review(item, 'publish'),
        icon: const Icon(Icons.send),
        label: Text(
          item.status == 'returned' ? l10n.brApproveRevision : l10n.brApprove,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(l10n.brPublishHint, style: AppTextStyles.bodyMedium),
      const SizedBox(height: AppSpacing.sm),
      OutlinedButton.icon(
        onPressed: _busy ? null : () => _review(item, 'return'),
        icon: const Icon(Icons.undo),
        label: Text(l10n.brReturnForRevision),
      ),
    ];
  }

  Widget _language(
    String label,
    String content,
    String id,
    Map<String, String> edits,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label == 'English'
              ? context.l10n.languageEnglish
              : context.l10n.languageKiswahili,
          style: AppTextStyles.label,
        ),
        TextFormField(
          key: ValueKey('$id-$label'),
          initialValue: edits[id] ?? content,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(
            labelText: label == 'English'
                ? context.l10n.brEnglishWording
                : context.l10n.brKiswahiliWording,
            alignLabelWithHint: true,
          ),
          onChanged: (value) => edits[id] = value.trim(),
        ),
      ],
    ),
  );
}
