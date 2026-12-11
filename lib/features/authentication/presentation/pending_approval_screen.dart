import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/auth_scaffold.dart';

/// Shown to a signed-in user whose account is still `pending`.
///
/// This is a waiting room, not a dead end: [SessionController] keeps a live
/// snapshot listener on the profile document, so the moment an approver sets
/// the account to `active` the session status changes and the router moves
/// the user into the app without any refresh or re-login.
///
/// The screen offers no action that could advance the user's own account —
/// only signing out. Firestore rules deny a pending user all operational
/// data independently of this screen; this is the explanation, not the
/// enforcement.
class PendingApprovalScreen extends StatelessWidget {
  const PendingApprovalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final name = session.profile?.name;

    return AuthScaffold(
      subtitle: context.l10n.pendSubtitle,
      icon: Icons.hourglass_top,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.pendTitle,
            style: AppTextStyles.headlineLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            name == null || name.isEmpty
                ? context.l10n.pendBody
                : context.l10n.pendBodyNamed(name),
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.pendNext,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: OutlinedButton(
              onPressed: () => session.signOut(),
              child: Text(context.l10n.authSignOut),
            ),
          ),
        ],
      ),
    );
  }
}
