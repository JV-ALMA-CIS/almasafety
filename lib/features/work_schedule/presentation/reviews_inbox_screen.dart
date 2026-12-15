import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../data/safety_review_service.dart';
import 'safety_review_screen.dart';

/// UPGRADE PHASE 1 — the Safety Officer's Reviews inbox.
///
/// Today it holds the weekly safety reviews of scheduled activities (moved
/// here from the schedule screen, G4). Safety Plan reviews keep their own
/// first-place entry on her dashboard and menu. Reviewing never schedules,
/// publishes or adopts anything: those stay with the Site Manager and the
/// Admin, and every review action is checked by `safety_review_callable.ts`.
class ReviewsInboxScreen extends StatelessWidget {
  const ReviewsInboxScreen({super.key, this.service});

  /// Injected in tests.
  final SafetyReviewService? service;

  @override
  Widget build(BuildContext context) {
    final org = context.watch<SessionController>().activeOrganizationId;
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.inboxTitle,
          subtitle: l10n.inboxSubtitle,
          icon: Icons.inbox,
          color: AppColors.riskAssessments,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(l10n.wsWeeklyReview, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (org == null)
          Text(l10n.dashSoNoOrganization, style: AppTextStyles.bodyMedium)
        else
          SafetyReviewQueue(organizationId: org, service: service),
      ],
    );
  }
}
