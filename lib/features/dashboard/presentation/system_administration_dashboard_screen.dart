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
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        DashboardHeader(
          title: 'Dashboard',
          role: AppRole.admin,
          userName: userName,
          subtitle: 'JV ALMA CIS — system administration',
          icon: Icons.admin_panel_settings,
        ),
        const SizedBox(height: AppSpacing.lg),
        DashboardSection(
          title: 'System administration',
          color: AppColors.administration,
          icon: Icons.admin_panel_settings,
          child: Column(
            children: [
              _Destination(
                color: AppColors.people,
                icon: Icons.how_to_reg,
                title: 'Pending Approvals',
                body: 'Review new accounts and assign their role.',
                route: AppRoutes.pendingApprovals,
              ),
              _Destination(
                color: AppColors.administration,
                icon: Icons.manage_accounts,
                title: 'Users',
                body: 'Active and suspended accounts, roles and memberships.',
                route: AppRoutes.administration,
              ),
              _Destination(
                color: AppColors.projects,
                icon: Icons.apartment,
                title: 'Projects & Sites',
                body: 'Organization structure and who works at each site.',
                route: AppRoutes.projects,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const AccentCard(
          color: AppColors.primaryBright,
          icon: Icons.info_outline,
          title: 'Safety records are not part of this role',
          body:
              'Site Managers, Foremen, Workers and Safety Officers run and '
              'verify site safety. The Admin account manages the platform '
              'only.',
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
