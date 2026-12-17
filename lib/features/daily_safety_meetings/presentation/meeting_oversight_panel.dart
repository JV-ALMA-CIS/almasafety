import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/meeting_review_service.dart';
import 'meeting_files.dart';

/// R4/P5 (Area D) — expected Daily Safety Meetings from the schedule:
/// missing, overdue, returned, awaiting Safety Officer publication, and
/// awaiting Site Manager acceptance. A Safety Officer publishes a
/// submitted meeting (after reviewing and, if needed, correcting it);
/// the Safety Officer may also add documents, photos and audio;
/// a Site Manager may return a published meeting for correction (with
/// a reason) or accept it. Every rule is the server's.
class MeetingOversightPanel extends StatefulWidget {
  const MeetingOversightPanel({
    super.key,
    required this.organizationId,
    required this.canReview,
    this.canPublish = false,
    this.service,
    this.filesDialog,
  });

  final String organizationId;

  /// Site Manager: may return or accept a published meeting.
  final bool canReview;

  /// Safety Officer: may publish a submitted meeting.
  final bool canPublish;
  final MeetingReviewService? service;

  /// Injected in tests: the files of one meeting.
  final Widget Function(OversightRow row)? filesDialog;

  @override
  State<MeetingOversightPanel> createState() => _MeetingOversightPanelState();
}

class _MeetingOversightPanelState extends State<MeetingOversightPanel> {
  late final MeetingReviewService _service =
      widget.service ?? MeetingReviewService();
  int _days = 7;
  late Future<List<OversightRow>> _rows = _load();
  bool _busy = false;

  Future<List<OversightRow>> _load() =>
      _service.oversight(widget.organizationId, days: _days);

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _act(String done, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _toast(done);
    } on AppException catch (e) {
      if (mounted) _toast(localizedError(context.l10n, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _rows = _load();
        });
      }
    }
  }

  Color _color(String state) => switch (state) {
    'missing' || 'overdue' => AppColors.stop,
    'returned' || 'notStarted' => AppColors.warning,
    'submitted' => AppColors.meetings,
    'published' => AppColors.success,
    'accepted' => AppColors.success,
    _ => AppColors.primaryBright,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(context.l10n.ovTitle, style: AppTextStyles.titleLarge),
      const SizedBox(height: AppSpacing.xs),
      Text(context.l10n.ovBody, style: AppTextStyles.bodyMedium),
      const SizedBox(height: AppSpacing.sm),
      ChoiceList<int>(
        label: context.l10n.ovPeriod,
        items: [
          ChoiceItem(value: 1, title: context.l10n.ovToday),
          ChoiceItem(value: 7, title: context.l10n.ovLast7),
          ChoiceItem(value: 28, title: context.l10n.ovLast28),
        ],
        selected: _days,
        onChanged: (v) => setState(() {
          _days = v ?? 7;
          _rows = _load();
        }),
      ),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder<List<OversightRow>>(
        future: _rows,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Text(
              e is AppException
                  ? localizedError(context.l10n, e)
                  : context.l10n.ovLoadFailed,
            );
          }
          final rows = snapshot.data;
          if (rows == null) return const LinearProgressIndicator();
          if (rows.isEmpty) {
            return Text(context.l10n.ovNone, style: AppTextStyles.bodyMedium);
          }
          final counts = <String, int>{};
          for (final r in rows) {
            counts[r.state] = (counts[r.state] ?? 0) + 1;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final e in counts.entries)
                    Chip(
                      label: Text(
                        '${e.value} ${_short(context.l10n, e.key)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      backgroundColor: _color(e.key),
                      side: BorderSide.none,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _row(context.l10n, r),
                ),
            ],
          );
        },
      ),
    ],
  );

  static String _short(AppLocalizations l10n, String state) => switch (state) {
    'missing' => l10n.ovShortMissing,
    'overdue' => l10n.ovShortOverdue,
    'returned' => l10n.ovShortReturned,
    'notStarted' => l10n.ovShortNotStarted,
    'inProgress' => l10n.ovShortInProgress,
    'submitted' => l10n.ovShortSubmitted,
    'published' => l10n.ovShortPublished,
    'accepted' => l10n.ovShortAccepted,
    _ => state,
  };

  Widget _row(AppLocalizations l10n, OversightRow r) => AccentCard(
    key: ValueKey('oversight-${r.meetingId}'),
    color: _color(r.state),
    icon: r.needsAttention ? Icons.warning_amber : Icons.groups,
    title: '${r.siteName} · ${r.date}',
    badges: [
      AccentBadge(
        label: localizedOversightState(l10n, r),
        color: _color(r.state),
      ),
    ],
    details: [
      AccentDetail(
        icon: Icons.engineering,
        text: l10n.ovForeman(r.foremanName),
      ),
      if (r.activityNames.isNotEmpty)
        AccentDetail(
          icon: Icons.construction,
          text: r.activityNames.join(', '),
        ),
      if (r.correctionReason != null)
        AccentDetail(
          icon: Icons.undo,
          text: l10n.ovReturnedReason(r.correctionReason!),
        ),
      if (r.summary != null || r.state == 'submitted')
        AccentDetail(icon: Icons.notes, text: r.summary ?? l10n.ovNoSummary),
    ],
    actions: [
      if (const {'submitted', 'published', 'accepted'}.contains(r.state))
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      widget.filesDialog?.call(r) ??
                      MeetingFilesDialog(
                        organizationId: widget.organizationId,
                        meetingId: r.meetingId,
                        title: l10n.ovFiles,
                        canAdd: widget.canPublish,
                        canRemove: widget.canPublish && r.state == 'submitted',
                      ),
                ),
          icon: const Icon(Icons.attach_file),
          label: Text(l10n.ovFiles),
        ),
      if (widget.canPublish && r.state == 'submitted') ...[
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  final summary = await promptForText(
                    context,
                    title: l10n.ovEditSummary,
                    label: l10n.ovSummaryLabel,
                    initial: r.summary ?? '',
                    maxLength: 2000,
                  );
                  if (summary == null || summary == r.summary) return;
                  await _act(
                    l10n.ovSummarySaved,
                    () => _service.setSummary(
                      widget.organizationId,
                      r.meetingId,
                      summary,
                    ),
                  );
                },
          icon: const Icon(Icons.edit),
          label: Text(l10n.ovEditSummary),
        ),
        ElevatedButton(
          onPressed: _busy
              ? null
              : () => _act(
                  l10n.ovPublishedDone,
                  () => _service.publish(widget.organizationId, r.meetingId),
                ),
          child: Text(l10n.ovPublish),
        ),
      ],
      if (widget.canReview && r.state == 'published') ...[
        TextButton(
          onPressed: _busy
              ? null
              : () async {
                  final reason = await promptForText(
                    context,
                    title: l10n.ovReturnTitle,
                    label: l10n.ovReturnLabel,
                    action: l10n.ovReturn,
                  );
                  if (reason == null) return;
                  await _act(
                    l10n.ovReturnedDone,
                    () => _service.returnForCorrection(
                      widget.organizationId,
                      r.meetingId,
                      reason,
                    ),
                  );
                },
          child: Text(l10n.ovReturnTitle),
        ),
        ElevatedButton(
          onPressed: _busy
              ? null
              : () => _act(
                  l10n.ovAcceptedDone,
                  () => _service.accept(widget.organizationId, r.meetingId),
                ),
          child: Text(l10n.ovAccept),
        ),
      ],
    ],
  );
}
