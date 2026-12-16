import 'package:flutter/material.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../domain/pre_start_check.dart';

/// One picture tile under a Pre-Start question: a color emoji and a short
/// label, e.g. ⛑️ "Helmet". The label is the English caption; the strip
/// draws it in the user's language with [localizedPreStartVisual].
typedef PreStartVisual = ({String emoji, String label});

/// The pictures shown with each Pre-Start question, so a worker sees what
/// is being asked about, not only reads it. Built into the app — nothing to
/// upload or configure, and identical on every phone.
///
/// The five standard questions have fixed pictures. A requirement question
/// ("Roofing: the controls for … are in place") gets pictures matched from
/// the hazard words in its text, falling back to a general warning sign.
List<PreStartVisual> visualsFor(PreStartQuestion question) {
  final items = question.items;
  if (items != null && question.id != 'std-tools') {
    // Only what today's work needs, as the server listed it.
    final found = question.id == 'std-ppe'
        ? items.map(ppeVisualFor)
        : items.map(hazardVisualFor).nonNulls;
    if (found.isNotEmpty) return _distinct(found).take(6).toList();
    if (question.id == 'std-ppe') return const [];
  }
  if (items != null && question.id == 'std-tools') {
    return [
      for (final item in items)
        ?switch (item) {
          'hand tools' => (emoji: '🔧', label: 'Hand tools'),
          'power tools and cords' => (emoji: '🔌', label: 'Cords & plugs'),
          'machinery' => (emoji: '🚜', label: 'Machinery'),
          _ => null,
        },
    ];
  }
  final standard = _standard[question.id];
  if (standard != null) return standard;

  final text = question.prompt.toLowerCase();
  final matched = <PreStartVisual>[
    for (final entry in _hazardWords)
      if (entry.words.any(text.contains)) entry.visual,
  ];
  return matched.isEmpty
      ? const [(emoji: '⚠️', label: 'Controls in place')]
      : matched.take(4).toList();
}

Iterable<PreStartVisual> _distinct(Iterable<PreStartVisual> visuals) =>
    {for (final v in visuals) v.label: v}.values;

/// The picture of one PPE item a plan names ("Safety harness with double
/// lanyard"), or a vest with the item's own words when it is not known.
PreStartVisual ppeVisualFor(String item) {
  for (final entry in _ppeWords) {
    if (entry.words.hasMatch(item)) return entry.visual;
  }
  return (emoji: '🦺', label: item);
}

/// The picture of the hazard [text] names, or null when none is known.
PreStartVisual? hazardVisualFor(String text) {
  final lower = text.toLowerCase();
  for (final entry in _hazardWords) {
    if (entry.words.any(lower.contains)) return entry.visual;
  }
  return null;
}

final List<({RegExp words, PreStartVisual visual})> _ppeWords = [
  for (final (words, emoji, label) in const [
    (r'harness|lanyard|fall arrest', '🧗', 'Harness'),
    (r'helmet|hard ?hat', '⛑️', 'Helmet'),
    (r'vest|hi-?vis|high.?vis|reflective', '🦺', 'Hi-vis vest'),
    (r'\b(boots?|shoes?|footwear)\b', '🥾', 'Safety boots'),
    (r'glove|gauntlet', '🧤', 'Gloves'),
    (r'goggle|\beyes?\b|glasses|face ?shield|visor', '🥽', 'Eye protection'),
    (r'mask|respirat|ffp', '😷', 'Dust mask'),
    (
      r'\b(ears?|ear ?(muffs?|plugs?|defenders?))\b|hearing',
      '🎧',
      'Hearing protection',
    ),
    (r'overall|coverall|apron|long.?sleeve|clothing', '👕', 'Work clothes'),
  ])
    (
      words: RegExp(words, caseSensitive: false),
      visual: (emoji: emoji, label: label),
    ),
];

/// The single best hazard picture for any free text — an activity name
/// ("Roofing"), a meeting point ("Working at Height") — or a hard hat when
/// nothing matches. Shared with the Daily Safety Meeting screen.
String hazardEmojiFor(String text) {
  final lower = text.toLowerCase();
  for (final entry in _hazardWords) {
    if (entry.words.any(lower.contains)) return entry.visual.emoji;
  }
  if (lower.contains('paint')) return '🎨';
  if (lower.contains('ppe') || lower.contains('protective')) return '🦺';
  return '⛑️';
}

const Map<String, List<PreStartVisual>> _standard = {
  'std-ppe': [
    (emoji: '⛑️', label: 'Helmet'),
    (emoji: '🦺', label: 'Hi-vis vest'),
    (emoji: '🥾', label: 'Safety boots'),
    (emoji: '🧤', label: 'Gloves'),
    (emoji: '🥽', label: 'Eye protection'),
  ],
  'std-tools': [
    (emoji: '🔌', label: 'Cords & plugs'),
    (emoji: '🔧', label: 'Hand & power tools'),
    (emoji: '🚜', label: 'Machinery'),
  ],
  'std-area': [
    (emoji: '🚧', label: 'Barriers'),
    (emoji: '⚠️', label: 'Hazards'),
    (emoji: '🧹', label: 'Tidy area'),
  ],
  'std-emergency': [
    (emoji: '🚪', label: 'Exit route'),
    (emoji: '📍', label: 'Assembly point'),
    (emoji: '🧯', label: 'Extinguisher'),
    (emoji: '🩹', label: 'First aid'),
  ],
  'std-fit': [
    (emoji: '😴', label: 'Rested'),
    (emoji: '🤒', label: 'Not unwell'),
    (emoji: '🚫', label: 'No alcohol / drugs'),
  ],
};

const List<({List<String> words, PreStartVisual visual})> _hazardWords = [
  (
    words: ['falling object', 'struck by', 'falling material'],
    visual: (emoji: '🧱', label: 'Falling objects'),
  ),
  (
    words: ['height', 'fall', 'scaffold', 'roof', 'ladder', 'harness'],
    visual: (emoji: '🏗️', label: 'Working at height'),
  ),
  (
    words: ['electric', 'power', 'wiring', 'isolation'],
    visual: (emoji: '⚡', label: 'Electrical'),
  ),
  (
    words: ['fire', 'hot work', 'weld', 'burn', 'flame'],
    visual: (emoji: '🔥', label: 'Fire / hot work'),
  ),
  (
    words: ['excavat', 'trench', 'dig', 'earthwork'],
    visual: (emoji: '🚜', label: 'Excavation'),
  ),
  (words: ['confined'], visual: (emoji: '🕳️', label: 'Confined space')),
  (
    words: ['lift', 'crane', 'hoist', 'rigging'],
    visual: (emoji: '🏗️', label: 'Lifting'),
  ),
  (
    words: ['chemical', 'hazardous', 'substance', 'asbestos', 'dust'],
    visual: (emoji: '☣️', label: 'Hazardous substances'),
  ),
  (
    words: ['noise', 'hearing'],
    visual: (emoji: '🎧', label: 'Hearing protection'),
  ),
  (
    words: ['traffic', 'vehicle', 'plant', 'machinery'],
    visual: (emoji: '🚧', label: 'Vehicles & plant'),
  ),
  (
    words: ['fume', 'solvent', 'cement', 'silica'],
    visual: (emoji: '😷', label: 'Dust & fumes'),
  ),
  (
    words: ['sharp', 'blade', 'cuts', 'laceration'],
    visual: (emoji: '🔪', label: 'Sharp edges'),
  ),
  (
    words: ['slip', 'tripping', ' trip', 'housekeeping'],
    visual: (emoji: '🧹', label: 'Slips & trips'),
  ),
  (
    words: ['manual handling', 'heavy', 'back injur', 'strain'],
    visual: (emoji: '📦', label: 'Heavy loads'),
  ),
  (
    words: ['heat stress', 'sunburn', 'dehydrat', 'hot weather'],
    visual: (emoji: '☀️', label: 'Sun & heat'),
  ),
];

/// The row of picture tiles for one question.
class PreStartVisualStrip extends StatelessWidget {
  const PreStartVisualStrip({super.key, required this.visuals, this.color});

  final List<PreStartVisual> visuals;

  /// Tints the tiles; defaults to the theme's primary container.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final visual in visuals)
          Container(
            width: 84,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tint.withValues(alpha: 0.25)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(visual.emoji, style: const TextStyle(fontSize: 30)),
                const SizedBox(height: 4),
                Text(
                  localizedPreStartVisual(context.l10n, visual.label),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
