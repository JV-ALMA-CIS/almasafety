import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/safety_visual_cards.dart';
import '../data/daily_briefing_service.dart';
import 'construction_safety_visual.dart';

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

  /// The briefing language a crew member chose; until they choose, the
  /// app's own language (English unless the app is in Kiswahili).
  String? _chosenLanguage;

  String get _selectedLanguage =>
      _chosenLanguage ??
      (context.l10n.localeName.startsWith('sw') ? 'Kiswahili' : 'English');
  final Map<String, String> _englishEdits = {};
  final Map<String, String> _kiswahiliEdits = {};

  Future<void> _refresh() async {
    setState(
      () => _briefings = _service.list(widget.organizationId, widget.siteId),
    );
    await _briefings;
  }

  Future<void> _review(DailyBriefing briefing, String decision) async {
    final note = TextEditingController();
    if (decision == 'return') {
      final submitted = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.l10n.brReturnTitle),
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
      if (submitted == null || submitted.isEmpty) return;
    }
    setState(() => _busy = true);
    try {
      await _service.review(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        briefingId: briefing.id,
        decision: decision,
        note: note.text.trim(),
        english: _englishEdits[briefing.id] ?? briefing.english,
        kiswahili: _kiswahiliEdits[briefing.id] ?? briefing.kiswahili,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              decision == 'publish'
                  ? context.l10n.brPublished
                  : context.l10n.brReturned,
            ),
          ),
        );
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
          final ordered = [...items];
          if (widget.initialBriefingId case final id?) {
            ordered.sort(
              (a, b) => (a.id == id ? 0 : 1).compareTo(b.id == id ? 0 : 1),
            );
          }
          return Column(
            children: [
              if (widget.role == 'worker' || widget.role == 'foreman')
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'English',
                        label: Text(context.l10n.languageEnglish),
                      ),
                      ButtonSegment(
                        value: 'Kiswahili',
                        label: Text(context.l10n.languageKiswahili),
                      ),
                    ],
                    selected: {_selectedLanguage},
                    onSelectionChanged: (value) =>
                        setState(() => _chosenLanguage = value.first),
                  ),
                ),
              for (final item in ordered) _briefingCard(item),
            ],
          );
        },
      ),
    ],
  );

  Widget _briefingCard(DailyBriefing item) {
    final focused = item.id == widget.initialBriefingId;
    final canReview =
        widget.role == 'safetyOfficer' &&
        (item.status == 'proposed' || item.status == 'returned');
    final canAcknowledge =
        (widget.role == 'worker' || widget.role == 'foreman') &&
        item.status == 'published' &&
        !item.acknowledged;
    final l10n = context.l10n;
    final controlMappings = item.visualMappings
        .where((m) => m.visualId != 'ppe')
        .toList();
    final ppeMappings = item.visualMappings
        .where((m) => m.visualId == 'ppe')
        .toList();
    return Card(
      key: ValueKey('daily-briefing-${item.id}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      color: focused ? Theme.of(context).colorScheme.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The status chip sits under the title so a long status
            // (e.g. in Kiswahili) never pushes the row off a narrow phone.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AccentIconBadge(
                  color: AppColors.meetings,
                  icon: Icons.calendar_today_outlined,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.brTodayActivity,
                        style: AppTextStyles.label.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        '${item.day} · ${item.activityName}',
                        style: AppTextStyles.titleLarge,
                      ),
                      Chip(
                        label: Text(
                          localizedBriefingStatus(context.l10n, item.status),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (controlMappings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              SafetySectionHeading(
                icon: Icons.shield_outlined,
                color: AppColors.correctiveActions,
                text: l10n.brControlsTitle,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final mapping in controlMappings)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: SafetyControlCard(
                    visual: ConstructionSafetyVisual(
                      visualId: mapping.visualId,
                      dimension: 72,
                    ),
                    label: localizedBriefingVisual(l10n, mapping.visualId),
                    text: mapping.control,
                  ),
                ),
            ],
            if (ppeMappings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              PpeDisplay(
                heading: localizedBriefingVisual(l10n, 'ppe'),
                items: [for (final m in ppeMappings) m.control],
                visual: const ConstructionSafetyVisual(
                  visualId: 'ppe',
                  dimension: 72,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.md),
            SafetySectionHeading(
              icon: Icons.menu_book,
              color: AppColors.meetings,
              text: l10n.brBriefingTextTitle,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (canReview || _selectedLanguage == 'English')
              _language(
                'English',
                item.english,
                item.id,
                _englishEdits,
                canEdit: canReview,
              ),
            if (canReview || _selectedLanguage == 'Kiswahili')
              _language(
                'Kiswahili',
                item.kiswahili,
                item.id,
                _kiswahiliEdits,
                canEdit: canReview,
              ),
            if ((widget.role == 'safetyOfficer' ||
                    widget.role == 'siteManager' ||
                    widget.role == 'foreman') &&
                item.recipientStatus.isNotEmpty) ...[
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
            if (item.reviewNote?.isNotEmpty == true)
              Text(context.l10n.brReviewNoteLine(item.reviewNote!)),
            if (canReview)
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _review(item, 'return'),
                    icon: const Icon(Icons.edit_note),
                    label: Text(context.l10n.brReturnForRevision),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _review(item, 'publish'),
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(
                      item.status == 'returned'
                          ? context.l10n.brPublishRevision
                          : context.l10n.brPublish,
                    ),
                  ),
                ],
              ),
            if (canAcknowledge) ...[
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: _busy ? null : () => _acknowledge(item),
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(l10n.brAcknowledge),
                ),
              ),
            ],
            if (item.acknowledged)
              Row(
                children: [
                  const Icon(Icons.check_circle, color: AppColors.go),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(l10n.brYouAcknowledged)),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _language(
    String label,
    String content,
    String id,
    Map<String, String> edits, {
    required bool canEdit,
  }) => Padding(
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
        if (canEdit)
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
          )
        else
          Text(content),
      ],
    ),
  );
}
