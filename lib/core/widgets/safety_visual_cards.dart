import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// A small section heading with a recognisable icon, used to separate the
/// visual sections of a briefing or alert into scannable cards.
class SafetySectionHeading extends StatelessWidget {
  const SafetySectionHeading({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 22,
          color: AppColors.readable(color, Theme.of(context).brightness),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.titleLarge.copyWith(
              color: AppColors.readable(color, Theme.of(context).brightness),
            ),
          ),
        ),
      ],
    );
  }
}

/// A bordered card transmitting one stored text with a hazard visual or
/// warning icon. The text is shown exactly as stored; nothing is added.
class HazardCard extends StatelessWidget {
  const HazardCard({super.key, required this.text, this.visual, this.icon});

  final String text;
  final Widget? visual;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.hazards;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.55), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (visual != null)
              visual!
            else
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon ?? Icons.warning_amber,
                  size: 30,
                  color: color,
                ),
              ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                text,
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One required safety control with its picture (where the brief has one)
/// and the stored control text, shown exactly as stored.
class SafetyControlCard extends StatelessWidget {
  const SafetyControlCard({
    super.key,
    required this.text,
    this.visual,
    this.icon,
    this.label,
  });

  final String text;
  final Widget? visual;
  final IconData? icon;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.correctiveActions;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (visual != null)
              visual!
            else
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon ?? Icons.shield_outlined,
                  size: 30,
                  color: color,
                ),
              ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null && label!.isNotEmpty) ...[
                    Text(
                      label!,
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.readable(
                          color,
                          Theme.of(context).brightness,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Text(text, style: AppTextStyles.bodyLarge),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The required personal protective equipment of a briefing: the PPE
/// picture (where the brief has one) and each stored PPE/control text
/// with a tick. Only items the brief itself states are ever shown.
class PpeDisplay extends StatelessWidget {
  const PpeDisplay({
    super.key,
    required this.heading,
    required this.items,
    this.visual,
  });

  final String heading;
  final List<String> items;
  final Widget? visual;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.people;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (visual != null)
                  visual!
                else
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.construction, size: 30, color: color),
                  ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    heading,
                    style: AppTextStyles.titleLarge.copyWith(
                      color: AppColors.readable(
                        color,
                        Theme.of(context).brightness,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            for (final item in items) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle, size: 20, color: AppColors.go),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(item, style: AppTextStyles.bodyLarge)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The coloured severity/type header band of an alert card or detail:
/// a recognisable icon, the type/severity title and an optional subtitle
/// such as the required response. Critical alerts use the Stop colour.
class AlertSeverityHeader extends StatelessWidget {
  const AlertSeverityHeader({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.critical = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final bool critical;

  @override
  Widget build(BuildContext context) {
    final fill = critical ? AppColors.stop : color;
    final foreground = AppColors.onColor(fill);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: foreground.withValues(alpha: 0.22),
              shape: BoxShape.circle,
            ),
            child: Icon(
              critical ? Icons.front_hand : icon,
              size: 24,
              color: foreground,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.titleLarge.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: AppTextStyles.bodyLarge.copyWith(color: foreground),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A full-width STOP/danger banner for critical alerts: a raised-hand
/// symbol and the alert's own severity/response wording, impossible to
/// miss and displayed before any descriptive text.
class StopWarningBanner extends StatelessWidget {
  const StopWarningBanner({super.key, required this.text, this.subtext});

  final String text;
  final String? subtext;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.stop,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.danger, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.front_hand, size: 34, color: Colors.white),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: AppTextStyles.titleLarge.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (subtext != null && subtext!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtext!,
                    style: AppTextStyles.bodyLarge.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One person's acknowledgement state in an [AcknowledgementSection].
class AckEntry {
  const AckEntry({
    required this.name,
    required this.acknowledged,
    required this.statusLabel,
  });

  final String name;
  final bool acknowledged;
  final String statusLabel;
}

/// Who has individually acknowledged, each with a tick or a waiting icon,
/// plus an optional action (such as the viewer's own acknowledgement
/// button) below. Acknowledged only ever means that person acknowledged;
/// it never implies a hazard is controlled or training is complete.
///
/// A long crew (40 people, several projects) would bury the screen
/// in names, so over six entries the list collapses behind the
/// heading and the people still PENDING are listed first when it is
/// opened — the count in the heading always shows progress.
class AcknowledgementSection extends StatelessWidget {
  const AcknowledgementSection({
    super.key,
    required this.heading,
    this.entries = const [],
    this.action,
  });

  final String heading;
  final List<AckEntry> entries;
  final Widget? action;

  Widget _row(BuildContext context, AckEntry entry) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs),
    child: Row(
      children: [
        Icon(
          entry.acknowledged ? Icons.check_circle : Icons.hourglass_top,
          size: 20,
          color: entry.acknowledged
              ? AppColors.go
              : AppColors.textSecondary,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(entry.name, style: AppTextStyles.bodyLarge)),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            entry.statusLabel,
            textAlign: TextAlign.end,
            style: AppTextStyles.label.copyWith(
              color: entry.acknowledged
                  ? AppColors.readable(
                      AppColors.go,
                      Theme.of(context).brightness,
                    )
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // People still to acknowledge first: they are who a supervisor
    // is looking for.
    final ordered = [
      for (final e in entries)
        if (!e.acknowledged) e,
      for (final e in entries)
        if (e.acknowledged) e,
    ];
    if (entries.length <= 6) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            heading,
            style: AppTextStyles.bodyLarge.copyWith(
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          for (final entry in ordered) _row(context, entry),
          ?action,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            heading,
            style: AppTextStyles.bodyLarge.copyWith(
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          children: [for (final entry in ordered) _row(context, entry)],
        ),
        ?action,
      ],
    );
  }
}
