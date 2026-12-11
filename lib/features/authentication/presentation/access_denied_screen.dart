import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';

/// Shown when a Firebase-authenticated user's account is suspended, rejected,
/// or has no profile document at all.
///
/// Pending accounts do NOT land here — they get [PendingApprovalScreen],
/// because "waiting for review" is a normal, temporary state rather than a
/// denial, and conflating the two would tell a brand-new user their account
/// was refused.
///
/// The user is signed in as far as Firebase Auth is concerned, but is not
/// authorized for app access. Firestore rules deny their data access
/// independently of this screen — this is the explanation, not the
/// enforcement.
class AccessDeniedScreen extends StatelessWidget {
  const AccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final (icon, title, message) = _contentFor(context.l10n, session);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56),
                  const SizedBox(height: AppSpacing.md),
                  Text(title, style: AppTextStyles.headlineLarge),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    message,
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
            ),
          ),
        ),
      ),
    );
  }

  /// Distinguishes the reasons access is denied so the user knows whether to
  /// wait, contact an administrator, or retry — without exposing internal
  /// Firebase error details.
  (IconData, String, String) _contentFor(
    AppLocalizations l10n,
    SessionController session,
  ) {
    switch (session.status) {
      case AuthStatus.suspended:
        return (
          Icons.lock_outline,
          l10n.deniedSuspendedTitle,
          l10n.deniedSuspendedBody,
        );
      case AuthStatus.rejected:
        return (
          Icons.person_off_outlined,
          l10n.deniedRejectedTitle,
          l10n.deniedRejectedBody,
        );
      case AuthStatus.profileMissing:
        return (
          Icons.person_off_outlined,
          l10n.deniedProfileTitle,
          l10n.deniedProfileBody,
        );
      case AuthStatus.error:
        return (
          Icons.error_outline,
          l10n.deniedErrorTitle,
          session.lastError == null
              ? l10n.deniedErrorBody
              : localizedAccountError(l10n, session.lastError!),
        );
      case AuthStatus.loading:
      case AuthStatus.unauthenticated:
      case AuthStatus.authenticating:
      case AuthStatus.loadingProfile:
      case AuthStatus.pending:
      case AuthStatus.authenticated:
        return (Icons.lock_outline, l10n.deniedTitle, l10n.deniedBody);
    }
  }
}
