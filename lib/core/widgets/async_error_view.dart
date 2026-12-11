import '../../l10n/l10n.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../errors/app_exception.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// What went wrong, in words a field user can act on. Never "loading…"
/// forever: every screen that waits on a stream or a request shows this
/// when the wait ends in an error.
String describeLoadError(Object? error) {
  if (error is AppException) return error.message;
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' =>
        'You do not have access to this information. If you should, ask '
            'your Site Manager to check your role and site.',
      'unauthenticated' => 'Please sign in again.',
      'unavailable' || 'deadline-exceeded' =>
        'No connection to JVA Safety. Check your signal and try again.',
      'not-found' => 'This record no longer exists.',
      'failed-precondition' =>
        'This information cannot be loaded yet. Please try again shortly.',
      'resource-exhausted' => 'JVA Safety is busy. Please try again.',
      _ =>
        error.message?.isNotEmpty == true
            ? 'Could not load this: ${error.message}'
            : 'Could not load this. Please try again.',
    };
  }
  return 'Could not load this. Please try again.';
}

/// PHASE 3c: [describeLoadError] in the user's language. English is
/// exactly [describeLoadError]; in another language the known cases are
/// translated, and a server's own detail is not shown untranslated.
String localizedLoadError(AppLocalizations l10n, Object? error) {
  if (l10n.localeName.startsWith('en')) return describeLoadError(error);
  if (error is AppException) {
    return switch (error) {
      PermissionDeniedException() => l10n.errorPermissionDenied,
      NetworkException() => l10n.errorNetwork,
      AuthException() => l10n.errorSignIn,
      ServerUpdateRequiredException() => l10n.errorUpdateRequired,
      _ => error.message,
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => l10n.loadErrorPermission,
      'unauthenticated' => l10n.loadErrorSignIn,
      'unavailable' || 'deadline-exceeded' => l10n.loadErrorNoConnection,
      'not-found' => l10n.loadErrorNotFound,
      'failed-precondition' => l10n.loadErrorNotYet,
      'resource-exhausted' => l10n.loadErrorBusy,
      _ => l10n.loadErrorGeneric,
    };
  }
  return l10n.loadErrorGeneric;
}

/// The error state of a stream or request: the reason, and a Retry button
/// when the screen can reload.
class AsyncErrorView extends StatelessWidget {
  const AsyncErrorView({
    super.key,
    required this.error,
    this.onRetry,
    this.compact = false,
  });

  final Object? error;
  final VoidCallback? onRetry;

  /// A single row inside a list, instead of a centred panel.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final message = Text(
      localizedLoadError(context.l10n, error),
      key: const ValueKey('async-error-message'),
      style: AppTextStyles.bodyMedium,
      textAlign: compact ? TextAlign.start : TextAlign.center,
    );
    final retry = onRetry == null
        ? null
        : TextButton.icon(
            key: const ValueKey('async-error-retry'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(context.l10n.commonRetry),
          );
    if (compact) {
      return Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.stop),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: message),
          ?retry,
        ],
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppColors.stop, size: 40),
            const SizedBox(height: AppSpacing.sm),
            message,
            if (retry != null) ...[
              const SizedBox(height: AppSpacing.sm),
              retry,
            ],
          ],
        ),
      ),
    );
  }
}
