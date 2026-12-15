import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';

/// The small built-in construction-safety illustration set used by daily
/// briefings. Each drawing is a visual cue, not an independent instruction;
/// the Safety Officer reviews its mapping to the cited control before use.
class ConstructionSafetyVisual extends StatelessWidget {
  const ConstructionSafetyVisual({
    required this.visualId,
    this.dimension = 56,
    super.key,
  });

  final String visualId;

  /// The square size to draw at; briefings use a larger size so the
  /// picture reads on its own card.
  final double dimension;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      image: true,
      label: context.l10n.visualIllustration(
        localizedBriefingVisual(context.l10n, visualId),
      ),
      child: SizedBox.square(
        dimension: dimension,
        child: CustomPaint(
          painter: _ConstructionSafetyPainter(visualId, color),
        ),
      ),
    );
  }
}

class _ConstructionSafetyPainter extends CustomPainter {
  const _ConstructionSafetyPainter(this.id, this.color);

  final String id;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;
    switch (id) {
      case 'ppe':
        canvas.drawCircle(Offset(w * .5, h * .52), w * .2, stroke);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(w * .5, h * .48), radius: w * .25),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        canvas.drawLine(
          Offset(w * .2, h * .48),
          Offset(w * .8, h * .48),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .5, h * .27),
          Offset(w * .5, h * .45),
          stroke,
        );
        canvas.drawArc(
          Rect.fromLTWH(w * .23, h * .7, w * .54, h * .25),
          math.pi,
          math.pi,
          false,
          stroke,
        );
      case 'fall_protection':
        canvas.drawLine(
          Offset(w * .72, h * .08),
          Offset(w * .72, h * .31),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .72, h * .08),
          Offset(w * .92, h * .08),
          stroke,
        );
        canvas.drawCircle(Offset(w * .42, h * .28), w * .09, stroke);
        canvas.drawLine(
          Offset(w * .42, h * .37),
          Offset(w * .42, h * .68),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .27, h * .47),
          Offset(w * .57, h * .47),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .42, h * .68),
          Offset(w * .28, h * .9),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .42, h * .68),
          Offset(w * .57, h * .9),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .42, h * .38),
          Offset(w * .72, h * .3),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .36, h * .43),
          Offset(w * .49, h * .52),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .49, h * .43),
          Offset(w * .36, h * .52),
          stroke,
        );
      case 'edge_protection':
        canvas.drawLine(
          Offset(w * .1, h * .84),
          Offset(w * .9, h * .84),
          stroke,
        );
        for (final x in [.2, .5, .8]) {
          canvas.drawLine(
            Offset(w * x, h * .25),
            Offset(w * x, h * .84),
            stroke,
          );
        }
        canvas.drawLine(
          Offset(w * .2, h * .32),
          Offset(w * .8, h * .32),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .2, h * .56),
          Offset(w * .8, h * .56),
          stroke,
        );
      case 'tool_safety':
        canvas.drawLine(
          Offset(w * .3, h * .77),
          Offset(w * .69, h * .37),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * .53, h * .17, w * .32, h * .2),
            const Radius.circular(4),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .62, h * .28),
          Offset(w * .85, h * .28),
          stroke,
        );
        canvas.drawCircle(Offset(w * .27, h * .78), w * .08, stroke);
      case 'manual_handling':
        canvas.drawRect(Rect.fromLTWH(w * .53, h * .55, w * .33, h * .3), fill);
        canvas.drawRect(
          Rect.fromLTWH(w * .53, h * .55, w * .33, h * .3),
          stroke,
        );
        canvas.drawCircle(Offset(w * .3, h * .27), w * .08, stroke);
        canvas.drawLine(
          Offset(w * .3, h * .35),
          Offset(w * .37, h * .62),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .37, h * .62),
          Offset(w * .28, h * .86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .37, h * .62),
          Offset(w * .48, h * .86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * .34, h * .49),
          Offset(w * .53, h * .58),
          stroke,
        );
      default:
        canvas.drawLine(
          Offset(w * .1, h * .77),
          Offset(w * .9, h * .77),
          stroke,
        );
        for (final x in [.24, .76]) {
          final cone = Path()
            ..moveTo(w * x, h * .35)
            ..lineTo(w * (x - .13), h * .77)
            ..lineTo(w * (x + .13), h * .77)
            ..close();
          canvas.drawPath(cone, fill);
          canvas.drawPath(cone, stroke);
          canvas.drawLine(
            Offset(w * (x - .08), h * .6),
            Offset(w * (x + .08), h * .6),
            stroke,
          );
        }
        canvas.drawLine(
          Offset(w * .24, h * .47),
          Offset(w * .76, h * .47),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_ConstructionSafetyPainter oldDelegate) =>
      id != oldDelegate.id || color != oldDelegate.color;
}
