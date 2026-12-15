import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../l10n/safety_labels.dart';
import '../../../core/offline/saved_on_phone_note.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../routing/app_routes.dart';
import 'package:go_router/go_router.dart';
import '../data/pre_start_check_service.dart';
import '../domain/pre_start_answer.dart';
import '../domain/pre_start_check.dart';
import 'pre_start_check_screen.dart';
import 'pre_start_outcome_style.dart';

/// The worker dashboard's Pre-Start card. Before today's check: a bright
/// prompt with a "Start Check" button. After: today's GO / GO corrected /
/// STOP result, with the worker's own notes for anything they answered No.
class WorkerPreStartCard extends StatefulWidget {
  const WorkerPreStartCard({
    super.key,
    required this.organizationId,
    required this.service,
    this.outbox,
  });

  final String organizationId;
  final PreStartCheckService service;

  /// Where a check made with no signal waits; defaults to [Outbox.instance].
  final Outbox? outbox;

  @override
  State<WorkerPreStartCard> createState() => _WorkerPreStartCardState();
}

class _WorkerPreStartCardState extends State<WorkerPreStartCard> {
  late Future<MyPreStartCheck> _future = _load();

  Future<MyPreStartCheck> _load() =>
      widget.service.getMyPreStartCheck(organizationId: widget.organizationId);

  void _reload() => setState(() {
    _future = _load();
  });

  Outbox get _outbox => widget.outbox ?? Outbox.instance;

  /// Today's check, if it is saved on this phone waiting for signal.
  List<OutboxEntry> get _waiting => _outbox.pending(
    'submitPreStartCheck',
    (data) => data['organizationId'] == widget.organizationId,
  );

  int _waitingBefore = 0;

  @override
  void initState() {
    super.initState();
    _waitingBefore = _waiting.length;
    _outbox.addListener(_outboxChanged);
  }

  @override
  void dispose() {
    _outbox.removeListener(_outboxChanged);
    super.dispose();
  }

  /// Once a waiting check has gone, show the result the server decided.
  void _outboxChanged() {
    final now = _waiting.length;
    if (!mounted) return;
    if (now < _waitingBefore) {
      _reload();
    } else {
      setState(() {});
    }
    _waitingBefore = now;
  }

  Future<void> _start(MyPreStartCheck check) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => PreStartCheckScreen(
          organizationId: widget.organizationId,
          check: check,
          service: widget.service,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MyPreStartCheck>(
      future: _future,
      builder: (context, snapshot) {
        final waiting = _waiting;
        if (waiting.isNotEmpty) return _savedOnPhone(waiting.first);
        if (snapshot.hasError) {
          return Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.error_outline, color: AppColors.danger),
              title: Text(
                _loadError(context.l10n, snapshot.error),
                style: AppTextStyles.bodyMedium,
              ),
              trailing: TextButton(
                onPressed: _reload,
                child: Text(context.l10n.commonRetry),
              ),
            ),
          );
        }
        final check = snapshot.data;
        if (check == null) {
          return const Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final submission = check.submission;
        if (submission != null) return _done(submission);
        // UPGRADE PHASE 3b: say up front when a GO will be refused; the
        // check stays open so a STOP can always be reported.
        final induction = check.induction;
        if (induction != null && !induction.goAllowed) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PreStartInductionCard(induction: induction),
              const SizedBox(height: AppSpacing.sm),
              _todo(check),
            ],
          );
        }
        return _todo(check);
      },
    );
  }

  Widget _savedOnPhone(OutboxEntry entry) {
    // UPGRADE PHASE 3b: a GO saved without signal and then refused because
    // the worker's project induction is not complete — said plainly, in
    // the worker's language. Work must not start; a STOP is still open.
    if (entry.failed && isInductionGoRefusal(entry.error)) {
      final l10n = context.l10n;
      return AccentCard(
        key: const ValueKey('pre-start-go-rejected-induction'),
        color: AppColors.stop,
        icon: Icons.block,
        title: l10n.preStartGoRejectedTitle,
        body: l10n.preStartGoRejectedInduction,
        actions: [
          AccentButton(
            label: l10n.preStartOpenInduction,
            icon: Icons.school,
            color: AppColors.learning,
            onPressed: () => context.go(AppRoutes.projectInduction),
          ),
          AccentButton(
            label: l10n.preStartDoAgain,
            icon: Icons.refresh,
            color: AppColors.stop,
            outlined: true,
            onPressed: () async {
              await _outbox.remove(entry.id);
              _reload();
            },
          ),
        ],
      );
    }
    if (entry.failed) {
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.error_outline, color: AppColors.danger),
          title: Text(
            context.l10n.preStartNotSent,
            style: AppTextStyles.bodyLarge,
          ),
          subtitle: Text(
            _sendError(context.l10n, entry.error),
            style: AppTextStyles.bodyMedium,
          ),
          trailing: TextButton(
            onPressed: () async {
              await _outbox.remove(entry.id);
              _reload();
            },
            child: Text(context.l10n.preStartDoAgain),
          ),
        ),
      );
    }
    // A GO waiting to be sent is not yet approved: only the server decides.
    final answers = entry.data['answers'];
    final isStop =
        answers is List &&
        answers.any((a) => a is Map && a['answer'] == 'cannotFix');
    return SavedOnPhoneNote(
      key: ValueKey(isStop ? 'pre-start-stop-saved' : 'pre-start-go-waiting'),
      text: isStop
          ? context.l10n.preStartSavedOffline
          : context.l10n.preStartGoNotConfirmed,
    );
  }

  Widget _todo(MyPreStartCheck check) {
    const accent = AppColors.secondary;
    return Card(
      margin: EdgeInsets.zero,
      color: Color.alphaBlend(
        accent.withValues(alpha: 0.14),
        Theme.of(context).colorScheme.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: accent, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.checklist_rtl,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    context.l10n.preStartDoYourCheck,
                    style: AppTextStyles.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              check.siteName.isEmpty
                  ? context.l10n.preStartQuestions(check.questions.length)
                  : context.l10n.preStartQuestionsAtSite(
                      check.questions.length,
                      check.siteName,
                    ),
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.go,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _start(check),
              icon: const Icon(Icons.play_arrow),
              label: Text(context.l10n.preStartStartCheck),
            ),
          ],
        ),
      ),
    );
  }

  Widget _done(PreStartSubmission submission) {
    final issues = submission.issues;
    final foreground = AppColors.onColor(submission.outcome.color);
    return PreStartOutcomePanel(
      outcome: submission.outcome,
      footer: issues.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final issue in issues)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      // The question and note are shown as recorded.
                      '${issue.answer == PreStartAnswer.fixed ? context.l10n.preStartFixed : context.l10n.preStartNotFixed}: '
                      '${issue.prompt}'
                      '${issue.note == null ? '' : ' — ${issue.note}'}',
                      style: TextStyle(color: foreground),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// PHASE 3c: why today's check could not load. English is exactly the
/// error's own text, as before; another language gets the translated
/// message, never the untranslated service text.
String _loadError(AppLocalizations l10n, Object? error) {
  if (l10n.localeName.startsWith('en')) return error.toString();
  if (error is AppException) return localizedPreStartError(l10n, error);
  return localizedLoadError(l10n, error);
}

/// PHASE 3c: why a check saved on the phone could not be sent. English is
/// the stored reason unchanged; another language gets the known reason
/// translated, or a general "could not be sent" message.
String _sendError(AppLocalizations l10n, String? error) {
  if (error == null || error.isEmpty) return '';
  if (l10n.localeName.startsWith('en')) return error;
  return localizedPreStartMessage(l10n, error) ?? l10n.preStartErrorGeneric;
}
