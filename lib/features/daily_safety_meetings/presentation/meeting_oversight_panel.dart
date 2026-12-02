import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/meeting_review_service.dart';

/// R4/P5 (Area D) — expected Daily Safety Meetings from the schedule:
/// missing, overdue, returned, awaiting review. A Site Manager may return
/// a submitted meeting for correction (with a reason) or accept it; a
/// Safety Officer sees the same, read-only. Every rule is the server's.
class MeetingOversightPanel extends StatefulWidget {
  const MeetingOversightPanel({
    super.key,
    required this.organizationId,
    required this.canReview,
    this.service,
  });

  final String organizationId;

  /// Site Manager: may return or accept.
  final bool canReview;
  final MeetingReviewService? service;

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
      if (mounted) _toast(e.message);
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
    'accepted' => AppColors.success,
    _ => AppColors.primaryBright,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Expected meetings', style: AppTextStyles.titleLarge),
      const SizedBox(height: AppSpacing.xs),
      const Text(
        'From the issued weekly schedule: one meeting per site, Foreman '
        'and scheduled day.',
        style: AppTextStyles.bodyMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      ChoiceList<int>(
        label: 'Period',
        items: const [
          ChoiceItem(value: 1, title: 'Today'),
          ChoiceItem(value: 7, title: 'Last 7 days'),
          ChoiceItem(value: 28, title: 'Last 28 days'),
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
              e is AppException ? e.message : 'Could not load meetings.',
            );
          }
          final rows = snapshot.data;
          if (rows == null) return const LinearProgressIndicator();
          if (rows.isEmpty) {
            return const Text(
              'No scheduled work in this period.',
              style: AppTextStyles.bodyMedium,
            );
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
                        '${e.value} ${_short(e.key)}',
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
                  child: _row(r),
                ),
            ],
          );
        },
      ),
    ],
  );

  static String _short(String state) => switch (state) {
    'missing' => 'missing',
    'overdue' => 'overdue',
    'returned' => 'returned',
    'notStarted' => 'not started',
    'inProgress' => 'in progress',
    'submitted' => 'awaiting review',
    'accepted' => 'accepted',
    _ => state,
  };

  Widget _row(OversightRow r) => AccentCard(
    key: ValueKey('oversight-${r.meetingId}'),
    color: _color(r.state),
    icon: r.needsAttention ? Icons.warning_amber : Icons.groups,
    title: '${r.siteName} · ${r.date}',
    badges: [AccentBadge(label: r.stateLabel, color: _color(r.state))],
    details: [
      AccentDetail(icon: Icons.engineering, text: 'Foreman: ${r.foremanName}'),
      if (r.activityNames.isNotEmpty)
        AccentDetail(
          icon: Icons.construction,
          text: r.activityNames.join(', '),
        ),
      if (r.correctionReason != null)
        AccentDetail(icon: Icons.undo, text: 'Returned: ${r.correctionReason}'),
    ],
    actions: [
      if (widget.canReview && r.state == 'submitted') ...[
        TextButton(
          onPressed: _busy
              ? null
              : () async {
                  final reason = await promptForText(
                    context,
                    title: 'Return for correction',
                    label: 'What must the Foreman correct?',
                    action: 'Return',
                  );
                  if (reason == null) return;
                  await _act(
                    'Returned to the Foreman. The submission is kept.',
                    () => _service.returnForCorrection(
                      widget.organizationId,
                      r.meetingId,
                      reason,
                    ),
                  );
                },
          child: const Text('Return for correction'),
        ),
        ElevatedButton(
          onPressed: _busy
              ? null
              : () => _act(
                  'Accepted.',
                  () => _service.accept(widget.organizationId, r.meetingId),
                ),
          child: const Text('Accept'),
        ),
      ],
    ],
  );
}
