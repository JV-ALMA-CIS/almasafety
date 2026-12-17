import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/safety_text.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../pre_start_checks/presentation/pre_start_visuals.dart';
import '../data/daily_briefing_service.dart';

/// The most hazard cards before several hazards share a card.
const _maxHazardCards = 6;

/// A crew briefing as a few colourful cards to go through: the work, each
/// hazard with what to do about it, what to wear, the approved words, and
/// "I'm ready". Every safety line is quoted from the verified plan or is the
/// text the Safety Officer published; the pictures only illustrate it.
///
/// Pops `true` when the person confirms. Without [canConfirm] (a supervisor,
/// or already confirmed) it only shows.
class BriefingCardsScreen extends StatefulWidget {
  const BriefingCardsScreen({
    super.key,
    required this.briefing,
    required this.kiswahili,
    this.canConfirm = false,
    this.english,
    this.swahili,
  });

  final DailyBriefing briefing;
  final bool kiswahili;
  final bool canConfirm;

  /// The reviewer's unsaved wording, previewed in place of the stored text.
  final String? english;
  final String? swahili;

  @override
  State<BriefingCardsScreen> createState() => _BriefingCardsScreenState();
}

class _BriefingCardsScreenState extends State<BriefingCardsScreen> {
  final _pages = PageController();
  late bool _kiswahili = widget.kiswahili;
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  List<List<BriefingHazard>> get _hazardGroups {
    final all = widget.briefing.hazardCards;
    final size = (all.length / _maxHazardCards).ceil();
    return [
      for (var i = 0; i < all.length; i += size)
        all.sublist(i, (i + size).clamp(0, all.length)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final briefing = widget.briefing;
    final cards = [
      _cover(briefing),
      for (final group in _hazardGroups) _hazards(group),
      if (briefing.ppeCards.isNotEmpty) _ppe(briefing.ppeCards),
      _words(),
      _ready(),
    ];
    final last = _page == cards.length - 1;
    return Scaffold(
      appBar: AppBar(title: Text(briefing.activityName)),
      body: SafeArea(
        child: Column(
          children: [
            Semantics(
              label: l10n.brPageOf(_page + 1, cards.length),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < cards.length; i++)
                      Expanded(
                        child: Container(
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: i <= _page
                                ? AppColors.go
                                : Theme.of(context).colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (page) => setState(() => _page = page),
                children: [
                  for (final card in cards)
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: ListView(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          children: [card],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  if (_page > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                        ),
                        onPressed: () => _go(_page - 1),
                        child: Text(l10n.brBack),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const ValueKey('briefing-next'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        backgroundColor: last ? AppColors.go : null,
                        foregroundColor: last ? Colors.white : null,
                      ),
                      onPressed: !last
                          ? () => _go(_page + 1)
                          : () => Navigator.of(context).pop(widget.canConfirm),
                      child: Text(
                        !last
                            ? l10n.brNext
                            : widget.canConfirm
                            ? l10n.brAcknowledge
                            : l10n.commonDone,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A coloured banner with one big picture.
  Widget _banner(Color color, String emoji, String title, [String? body]) {
    final ink = AppColors.onColor(color);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.18)!],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Text(emoji, style: const TextStyle(fontSize: 88)),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium.copyWith(color: ink),
          ),
          if (body != null && body.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              body,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyLarge.copyWith(color: ink),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cover(DailyBriefing briefing) {
    final l10n = context.l10n;
    final date = DateTime.tryParse(briefing.day);
    final hazards = briefing.hazardCards
        .where((h) => h.hazard.isNotEmpty)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _banner(
          AppColors.forLabel(briefing.activityName),
          hazardEmojiFor(briefing.activityName),
          briefing.activityName,
          [
            if (date != null)
              MaterialLocalizations.of(context).formatMediumDate(date),
            if (hazards > 0) l10n.brCoverCounts(hazards),
          ].join(' · '),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          l10n.brCoverTitle,
          textAlign: TextAlign.center,
          style: AppTextStyles.titleLarge,
        ),
        const SizedBox(height: AppSpacing.sm),
        BriefingPictures(briefing: briefing, centered: true),
      ],
    );
  }

  Widget _hazards(List<BriefingHazard> group) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final card in group) ...[
          if (card.hazard.isNotEmpty) ...[
            Builder(
              builder: (context) {
                final picture = hazardVisualFor(card.hazard);
                return _banner(
                  AppColors.hazards,
                  picture?.emoji ?? '⚠️',
                  picture == null
                      ? l10n.brWatchOut
                      : localizedPreStartVisual(l10n, picture.label),
                  card.hazard,
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (card.controls.isNotEmpty) ...[
            Text(l10n.brDoThis, style: AppTextStyles.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            for (final control in card.controls)
              _line(AppColors.go, '✅', control),
            const SizedBox(height: AppSpacing.md),
          ],
        ],
      ],
    );
  }

  Widget _line(Color color, String emoji, String text) => Container(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(emoji, style: const TextStyle(fontSize: 24)),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Text(text, style: AppTextStyles.bodyLarge)),
      ],
    ),
  );

  Widget _ppe(List<String> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _banner(AppColors.meetings, '🦺', context.l10n.brWearThis),
      const SizedBox(height: AppSpacing.md),
      for (final item in items)
        _line(AppColors.meetings, ppeVisualFor(item).emoji, item),
    ],
  );

  Widget _words() {
    final l10n = context.l10n;
    final text = _kiswahili
        ? widget.swahili ?? widget.briefing.kiswahili
        : widget.english ?? widget.briefing.english;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.brInFull, style: AppTextStyles.headlineMedium),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(l10n.languageEnglish)),
            ButtonSegment(value: true, label: Text(l10n.languageKiswahili)),
          ],
          selected: {_kiswahili},
          onSelectionChanged: (value) =>
              setState(() => _kiswahili = value.first),
        ),
        const SizedBox(height: AppSpacing.md),
        SafetyText(text, style: AppTextStyles.bodyLarge.copyWith(height: 1.5)),
        if (_kiswahili) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            widget.briefing.kiswahiliSource == 'aiEditedBySafetyOfficer'
                ? l10n.brKiswahiliAiEdited
                : l10n.brKiswahiliAi,
            style: AppTextStyles.label,
          ),
        ],
      ],
    );
  }

  Widget _ready() {
    final l10n = context.l10n;
    return _banner(
      AppColors.go,
      '💪',
      widget.briefing.acknowledged ? l10n.brYouAcknowledged : l10n.brReadyTitle,
      l10n.brReadyBody,
    );
  }
}

/// The day's hazards and PPE as a short row of pictures.
class BriefingPictures extends StatelessWidget {
  const BriefingPictures({
    super.key,
    required this.briefing,
    this.centered = false,
  });

  final DailyBriefing briefing;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final pictures = {
      for (final h in briefing.hazardCards)
        ...switch (hazardVisualFor(
          h.hazard.isEmpty ? h.controls.join(' ') : h.hazard,
        )) {
          final v? => {v.label: v},
          null => const <String, PreStartVisual>{},
        },
      for (final item in briefing.ppeCards)
        ppeVisualFor(item).label: ppeVisualFor(item),
    };
    if (pictures.isEmpty) return const SizedBox.shrink();
    final strip = PreStartVisualStrip(
      visuals: pictures.values.take(8).toList(),
      color: AppColors.forLabel(briefing.activityName),
    );
    return centered ? Center(child: strip) : strip;
  }
}
