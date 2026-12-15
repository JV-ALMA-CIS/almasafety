import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/l10n.dart';
import '../domain/induction_models.dart';

/// UPGRADE PHASE 3b — induction labels in the user's language. Each status
/// has a colour AND an icon AND words, so it never relies on colour alone.
String inductionStatusLabel(AppLocalizations l10n, InductionStatus s) =>
    switch (s) {
      InductionStatus.notApplicable => l10n.indStatusNotApplicable,
      InductionStatus.notInducted => l10n.indStatusNotInducted,
      InductionStatus.awaitingSignOff => l10n.indStatusAwaitingSignOff,
      InductionStatus.grandfathered => l10n.indStatusGrandfathered,
      InductionStatus.inducted => l10n.indStatusInducted,
      InductionStatus.reAcknowledgementDue => l10n.indStatusReAck,
      InductionStatus.expired => l10n.indStatusExpired,
    };

Color inductionStatusColor(InductionStatus s) => switch (s) {
  InductionStatus.notApplicable => AppColors.textSecondary,
  InductionStatus.notInducted => AppColors.stop,
  InductionStatus.awaitingSignOff => AppColors.secondary,
  InductionStatus.grandfathered => AppColors.correctiveActions,
  InductionStatus.inducted => AppColors.go,
  InductionStatus.reAcknowledgementDue => AppColors.hazards,
  InductionStatus.expired => AppColors.stop,
};

IconData inductionStatusIcon(InductionStatus s) => switch (s) {
  InductionStatus.notApplicable => Icons.hourglass_empty,
  InductionStatus.notInducted => Icons.block,
  InductionStatus.awaitingSignOff => Icons.pending_actions,
  InductionStatus.grandfathered => Icons.how_to_reg,
  InductionStatus.inducted => Icons.verified,
  InductionStatus.reAcknowledgementDue => Icons.update,
  InductionStatus.expired => Icons.event_busy,
};

String inductionVersionStatusLabel(
  AppLocalizations l10n,
  InductionVersionStatus s,
) => switch (s) {
  InductionVersionStatus.draft => l10n.indVersionDraft,
  InductionVersionStatus.adopted => l10n.indVersionAdopted,
  InductionVersionStatus.verified => l10n.indVersionVerified,
  InductionVersionStatus.published => l10n.indVersionPublished,
  InductionVersionStatus.superseded => l10n.indVersionSuperseded,
};

Color inductionVersionStatusColor(InductionVersionStatus s) => switch (s) {
  InductionVersionStatus.draft => AppColors.secondary,
  InductionVersionStatus.adopted => AppColors.meetings,
  InductionVersionStatus.verified => AppColors.learning,
  InductionVersionStatus.published => AppColors.go,
  InductionVersionStatus.superseded => AppColors.textSecondary,
};

String languageCheckAreaLabel(AppLocalizations l10n, String area) =>
    switch (area) {
      'spelling' => l10n.indAreaSpelling,
      'grammar' => l10n.indAreaGrammar,
      'clarity' => l10n.indAreaClarity,
      'naturalPhrasing' => l10n.indAreaNaturalPhrasing,
      'consistency' => l10n.indAreaConsistency,
      'englishAlignment' => l10n.indAreaEnglishAlignment,
      _ => area,
    };

String inductionStatementLabel(AppLocalizations l10n, String key) =>
    switch (key) {
      'receivedMyself' => l10n.indStatementReceivedMyself,
      'understood' => l10n.indStatementUnderstood,
      'hadChanceToAsk' => l10n.indStatementHadChanceToAsk,
      _ => key,
    };

/// An induction error in the user's language. English shows the server's
/// own message; Kiswahili never shows raw English: a known message is
/// translated, anything else becomes a plain generic sentence.
String localizedInductionError(AppLocalizations l10n, Object error) {
  final message = error is AppException ? error.message : '';
  if (l10n.localeName.startsWith('en')) {
    return message.isEmpty ? l10n.indErrGeneric : message;
  }
  if (message.startsWith("You can't verify work you carried out")) {
    return l10n.indErrNotIndependent;
  }
  if (message.startsWith('Record the AI language-quality check')) {
    return l10n.indErrNeedsCheck;
  }
  if (message.startsWith('The check is for different text')) {
    return l10n.indErrCheckStale;
  }
  if (message.startsWith('This project already has an induction version')) {
    return l10n.indErrInProgress;
  }
  if (message.startsWith('Someone named is already inducted')) {
    return l10n.indErrAlreadyInducted;
  }
  if (message.startsWith("Publish this project's induction first")) {
    return l10n.indErrNotPublished;
  }
  if (message.startsWith('This induction session has closed')) {
    return l10n.indErrSessionClosed;
  }
  if (message.startsWith("This project's induction has been updated")) {
    return l10n.indErrSessionOutdated;
  }
  if (message.startsWith('On a shared device')) return l10n.indErrSharedSignIn;
  if (message.startsWith('The worker must sign in') ||
      message.startsWith("The worker's sign-in could not be confirmed")) {
    return l10n.indErrWorkerSignIn;
  }
  if (message.startsWith('That is the same Kiswahili')) {
    return l10n.indErrSameKiswahili;
  }
  if (message.startsWith('Everyone inducted must be')) {
    return l10n.indErrNotOnProject;
  }
  if (message.startsWith("You can't induct yourself")) return l10n.indErrSelf;
  if (message.contains('is not awaiting sign-off')) {
    return l10n.indErrNotAwaiting;
  }
  if (message.contains(' is missing') || message.contains('same sections')) {
    return l10n.indErrIncomplete;
  }
  if (message.startsWith('That is a different account')) {
    return l10n.indWrongAccount;
  }
  return switch (error) {
    PermissionDeniedException() => l10n.errorPermissionDenied,
    NetworkException() => l10n.errorNetwork,
    AuthException() => l10n.errorSignIn,
    _ => l10n.indErrGeneric,
  };
}

/// A small status pill: coloured, with an icon and words.
class InductionStatusPill extends StatelessWidget {
  const InductionStatusPill({super.key, required this.status});

  final InductionStatus status;

  @override
  Widget build(BuildContext context) {
    final color = inductionStatusColor(status);
    final onColor = AppColors.onColor(color);
    final label = inductionStatusLabel(context.l10n, status);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(inductionStatusIcon(status), size: 16, color: onColor),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: onColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
