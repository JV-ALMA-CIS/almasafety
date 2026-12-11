import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/dashboard_header.dart';
import '../../../core/widgets/dashboard_section.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';

/// R1: the restricted, SYSTEM-ONLY Admin's dashboard.
///
/// The Admin administers the platform — accounts and approvals, people and
/// their site assignments, organization/project/site structure — and
/// performs no operational safety action and reads no safety record. So
/// unlike every other role's dashboard this one shows no safety data at
/// all (no hazards, incidents, corrective actions, meetings, analytics or
/// "What's Due"): only the system-administration destinations, which are
/// exactly `systemAdministratorRoutes` in app_router.dart.
class SystemAdministrationDashboardScreen extends StatelessWidget {
  const SystemAdministrationDashboardScreen({super.key, this.userName});

  final String? userName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        DashboardHeader(
          title: l10n.navDashboard,
          role: AppRole.admin,
          userName: userName,
          subtitle: l10n.dashAdminSubtitle,
          icon: Icons.admin_panel_settings,
        ),
        const SizedBox(height: AppSpacing.lg),
        DashboardSection(
          title: l10n.dashSystemAdministration,
          color: AppColors.administration,
          icon: Icons.admin_panel_settings,
          child: Column(
            children: [
              _Destination(
                color: AppColors.people,
                icon: Icons.how_to_reg,
                title: l10n.dashPendingApprovals,
                body: l10n.dashPendingApprovalsHint,
                route: AppRoutes.pendingApprovals,
              ),
              _Destination(
                color: AppColors.administration,
                icon: Icons.manage_accounts,
                title: l10n.dashUsers,
                body: l10n.dashUsersHint,
                route: AppRoutes.administration,
              ),
              _Destination(
                color: AppColors.projects,
                icon: Icons.apartment,
                title: l10n.dashProjectsAndSites,
                body: l10n.dashProjectsAndSitesHint,
                route: AppRoutes.projects,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AccentCard(
          color: AppColors.primaryBright,
          icon: Icons.info_outline,
          title: l10n.dashAdminNoSafetyTitle,
          body: l10n.dashAdminNoSafetyBody,
        ),
      ],
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
    required this.route,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String body;
  final String route;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        color: color,
        icon: icon,
        title: title,
        body: body,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go(route),
      ),
    );
  }
}
