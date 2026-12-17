import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// A heading, a point, or an ordinary line of a [SafetyText].
enum SafetyLineKind { heading, point, plain }

typedef SafetyLine = ({SafetyLineKind kind, String text});

final _lineBreak = RegExp(r'\n+');
final _sentenceEnd = RegExp(r'(?<=[.!?])\s+(?=[A-Z])');
final _pointMark = RegExp(r'^\s*[•\-*]\s+');

/// [text] as separate lines. One long paragraph is split at its sentences;
/// the words themselves are never changed.
List<SafetyLine> safetyLines(String text) {
  var lines = [
    for (final line in text.split(_lineBreak))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.length == 1) {
    final sentences = lines.single.split(_sentenceEnd);
    if (sentences.length > 2) lines = [for (final s in sentences) '• $s'];
  }
  return [
    for (final line in lines)
      if (_pointMark.hasMatch(line))
        (kind: SafetyLineKind.point, text: line.replaceFirst(_pointMark, ''))
      else if (line.endsWith(':') && line.length <= 60)
        (kind: SafetyLineKind.heading, text: line.substring(0, line.length - 1))
      else
        (kind: SafetyLineKind.plain, text: line),
  ];
}

/// Safety wording that is easy to read on a phone: headings in bold, one
/// point per line, and space between them.
class SafetyText extends StatelessWidget {
  const SafetyText(this.text, {super.key, this.style, this.maxLines});

  final String text;
  final TextStyle? style;

  /// Only the first so many lines of [safetyLines].
  final int? maxLines;

  /// What a point is about: "Weather: ...".
  static final _topic = RegExp(r'^[A-Z][^:.;]{2,40}:(?=\s)');

  @override
  Widget build(BuildContext context) {
    final base = style ?? AppTextStyles.bodyMedium;
    final lines = safetyLines(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in lines.take(maxLines ?? lines.length).indexed)
          Padding(
            padding: EdgeInsets.only(
              top: i == 0
                  ? 0
                  : line.kind == SafetyLineKind.heading
                  ? AppSpacing.md
                  : AppSpacing.sm,
            ),
            child: switch (line.kind) {
              SafetyLineKind.heading => Semantics(
                header: true,
                child: Text(line.text, style: AppTextStyles.titleLarge),
              ),
              SafetyLineKind.plain => Text(line.text, style: base),
              SafetyLineKind.point => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: Text('•  ', style: base)),
                  Expanded(child: _point(line.text, base)),
                ],
              ),
            },
          ),
      ],
    );
  }

  Widget _point(String text, TextStyle base) {
    final topic = _topic.stringMatch(text);
    if (topic == null) return Text(text, style: base);
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(
            text: topic,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: text.substring(topic.length)),
        ],
      ),
    );
  }
}
