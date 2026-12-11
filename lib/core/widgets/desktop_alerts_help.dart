import '../../l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../constants/app_constants.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Whether the app is running in a browser on a computer (Windows, Mac,
/// Linux) — where notifications pop up like Outlook's only while the
/// browser is running, so people need the short how-to below.
bool get isDesktopBrowser =>
    kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// The steps, in order: what to do, and where. Browser and Windows menu
/// names stay as the browser and Windows show them.
List<(IconData, String, String)> desktopAlertSteps(AppLocalizations l10n) => [
  (
    Icons.install_desktop,
    l10n.dahInstallTitle(AppConstants.appName),
    l10n.dahInstallBody,
  ),
  (Icons.sync, l10n.dahBackgroundTitle, l10n.dahBackgroundBody),
  (
    Icons.notifications_active,
    l10n.dahWindowsTitle,
    l10n.dahWindowsBody(AppConstants.appName),
  ),
];

/// Opens the how-to for getting alerts on this computer.
Future<void> showDesktopAlertsHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.computer, color: AppColors.primaryBright),
      title: Text(context.l10n.notifyDesktopTitle),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.l10n.dahIntro, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.md),
              for (final (index, (icon, title, detail)) in desktopAlertSteps(
                context.l10n,
              ).indexed) ...[
                _Step(
                  number: index + 1,
                  icon: icon,
                  title: title,
                  detail: detail,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(context.l10n.dahFooter, style: AppTextStyles.label),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.dahDone),
        ),
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.icon,
    required this.title,
    required this.detail,
  });

  final int number;
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    const color = AppColors.primaryBright;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: color,
          child: Text(
            '$number',
            style: TextStyle(
              color: AppColors.onColor(color),
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text(title, style: AppTextStyles.titleLarge)),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(detail, style: AppTextStyles.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
