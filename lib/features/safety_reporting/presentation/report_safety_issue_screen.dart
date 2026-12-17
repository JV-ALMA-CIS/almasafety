import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/session_controller.dart';
import '../../authentication/domain/app_role.dart';
import '../../crew_device/presentation/crew_today_screen.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/feature_header.dart';
import '../../hazards/domain/hazard_kind.dart';
import '../../hazards/presentation/report_hazard_screen.dart';
import '../../incidents/presentation/report_incident_screen.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../stop_work/presentation/raise_emergency_screen.dart';
import '../../stop_work/presentation/record_stop_work_screen.dart';

/// The single way in for anyone reporting something on site: **⚠️ Report
/// a Safety Issue**. Instead of making a worker know the difference between
/// a "hazard" and an "incident" at the worst moment, it asks one plain
/// question and opens the right form:
///
/// - EMERGENCY → alerts everyone on the site at once,
/// - ✋ Work must STOP now → Stop Work record (anyone on site),
/// - ⚠️ Something COULD happen → hazard report,
/// - 😮 Something NEARLY happened → hazard report of kind near-miss,
/// - 🤕 Something ACTUALLY happened → incident report.
///
/// Each report still lands in its own history (Hazards or Incidents).
/// Shown full-screen when opened from a button, or [embedded] as the
/// "Report a Safety Issue" menu page inside the app shell.
class ReportSafetyIssueScreen extends StatelessWidget {
  const ReportSafetyIssueScreen({
    super.key,
    this.embedded = false,
    this.organizationId,
  });

  /// True when shown as a menu page inside the app shell (which has its
  /// own top bar), false when opened full-screen from a button.
  final bool embedded;

  /// For a System Administrator reporting an incident in a chosen
  /// organization — see [ReportIncidentScreen.organizationId].
  final String? organizationId;

  void _open(BuildContext context, Widget form) {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = MaterialPageRoute<void>(builder: (_) => form);
    // Opened from a button: replace the chooser, so "back" from the form
    // returns to where the person started. As a menu page: open on top.
    if (embedded) {
      navigator.push(route);
    } else {
      navigator.pushReplacement(route);
    }
  }

  /// A Foreman never reports for a worker: the worker does it here, with
  /// their own PIN.
  Widget? _crewButton(BuildContext context) {
    final membership = context.watch<SessionController?>()?.activeMembership;
    if (membership?.role != AppRole.foreman || membership!.siteIds.isEmpty) {
      return null;
    }
    return CrewDeviceButton(
      organizationId: membership.organizationId,
      siteIds: membership.siteIds,
      title: context.l10n.crewReportTitle,
      subtitle: context.l10n.crewReportBody,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final content = ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.navReportSafetyIssue,
          subtitle: l10n.issueSubtitle,
          icon: Icons.campaign,
          color: AppColors.stop,
        ),
        const SizedBox(height: AppSpacing.md),
        // First: it cannot wait. An administrator has no part in site work.
        if (organizationId == null) ...[
          const EmergencyButton(),
          const SizedBox(height: AppSpacing.sm),
          _IssueChoice(
            emoji: '✋',
            title: l10n.issueStopTitle,
            examples: l10n.issueStopExamples,
            color: AppColors.danger,
            onTap: () => _open(context, const RecordStopWorkScreen()),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _IssueChoice(
          emoji: '⚠️',
          title: l10n.issueCouldTitle,
          examples: l10n.issueCouldExamples,
          color: AppColors.hazards,
          onTap: () => _open(context, const ReportHazardScreen()),
        ),
        const SizedBox(height: AppSpacing.sm),
        _IssueChoice(
          emoji: '😮',
          title: l10n.issueNearlyTitle,
          examples: l10n.issueNearlyExamples,
          color: AppColors.learning,
          onTap: () => _open(
            context,
            const ReportHazardScreen(initialKind: HazardKind.nearMiss),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _IssueChoice(
          emoji: '🤕',
          title: l10n.issueActuallyTitle,
          examples: l10n.issueActuallyExamples,
          color: AppColors.stop,
          onTap: () => _open(
            context,
            ReportIncidentScreen(organizationId: organizationId),
          ),
        ),
        if (_crewButton(context) case final button?) ...[
          const SizedBox(height: AppSpacing.sm),
          button,
        ],
        const SizedBox(height: AppSpacing.md),
        Text(
          l10n.issueNotSure,
          style: AppTextStyles.bodyMedium.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
    if (embedded) return content;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.navReportSafetyIssue)),
      body: content,
    );
  }
}

/// One of the three big choices: picture, plain-language title, examples.
class _IssueChoice extends StatelessWidget {
  const _IssueChoice({
    required this.emoji,
    required this.title,
    required this.examples,
    required this.color,
    required this.onTap,
  });

  final String emoji;
  final String title;
  final String examples;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Material(
      color: color.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(emoji, style: const TextStyle(fontSize: 30)),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.titleLarge.copyWith(
                        color: AppColors.readable(color, brightness),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(examples, style: AppTextStyles.bodyMedium),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big **⚠️ Report a Safety Issue** button used on dashboards — opens
/// [ReportSafetyIssueScreen]. Worded as an action ("report a safety issue")
/// so it is never mistaken for the Reports (generated documents) page.
class ReportSafetyIssueButton extends StatelessWidget {
  const ReportSafetyIssueButton({super.key});

  @override
  Widget build(BuildContext context) {
    // Orange, so the red EMERGENCY button above it stands out.
    const color = AppColors.hazards;
    final onColor = AppColors.onColor(color);
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => const ReportSafetyIssueScreen(),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.md - 2,
          ),
          child: Row(
            children: [
              const Text('⚠️', style: TextStyle(fontSize: 30)),
              const SizedBox(width: AppSpacing.sm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.navReportSafetyIssue,
                      style: TextStyle(
                        color: onColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      context.l10n.issueButtonSubtitle,
                      style: TextStyle(color: onColor),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: onColor),
            ],
          ),
        ),
      ),
    );
  }
}
