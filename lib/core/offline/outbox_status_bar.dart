import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../../l10n/l10n.dart';
import '../../l10n/safety_labels.dart';
import 'outbox.dart';

/// A slim coloured strip above every page, shown only when it matters:
/// no signal, entries saved on this phone waiting to send, or an entry the
/// server refused. Tapping it lists what is waiting. Nothing blocks — people
/// keep working underneath it.
class OutboxStatusBar extends StatelessWidget {
  OutboxStatusBar({super.key, required this.child, Outbox? outbox})
    : outbox = outbox ?? Outbox.instance;

  final Widget child;
  final Outbox outbox;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListenableBuilder(
          listenable: outbox,
          builder: (context, _) => _strip(context),
        ),
        Expanded(child: child),
      ],
    );
  }

  Widget _strip(BuildContext context) {
    final waiting = outbox.waiting.length;
    final failed = outbox.failed.length;
    final online = outbox.isOnline;
    if (waiting == 0 && failed == 0 && online) return const SizedBox.shrink();
    final l10n = context.l10n;

    final Color color;
    final IconData icon;
    final String text;
    if (failed > 0) {
      color = AppColors.danger;
      icon = Icons.error_outline;
      text = l10n.outboxFailed(failed);
    } else if (waiting > 0) {
      color = AppColors.secondary;
      icon = Icons.cloud_upload_outlined;
      text = online
          ? l10n.outboxWaitingSending(waiting)
          : l10n.outboxWaitingOffline(waiting);
    } else {
      color = AppColors.secondary;
      icon = Icons.cloud_off;
      text = l10n.outboxNoSignal;
    }

    final onColor = failed > 0 ? Colors.white : AppColors.textPrimary;
    return Material(
      color: color,
      child: InkWell(
        onTap: waiting + failed > 0 ? () => showOutboxSheet(context) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: [
              Icon(icon, color: onColor, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: onColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (waiting > 0 && online)
                outbox.isSending
                    ? Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: onColor,
                          ),
                        ),
                      )
                    : TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: onColor,
                          minimumSize: const Size(0, 40),
                        ),
                        onPressed: outbox.flush,
                        child: Text(l10n.setSendNow),
                      ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lists everything saved on this phone, with Try again / Remove for an
  /// entry the server refused.
  Future<void> showOutboxSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: outbox,
        builder: (context, _) {
          final entries = outbox.entries;
          final l10n = context.l10n;
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              children: [
                Text(
                  l10n.settingsSavedOnPhone,
                  style: AppTextStyles.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  entries.isEmpty ? l10n.outboxAllSent : l10n.outboxSheetBody,
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final entry in entries) _EntryTile(entry, outbox),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile(this.entry, this.outbox);

  final OutboxEntry entry;
  final Outbox outbox;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = entry.failed ? AppColors.danger : AppColors.secondary;
    // The stored label and reason are records: only how they are shown
    // changes with the language.
    final label = localizedOutboxLabel(l10n, entry.label);
    final t = entry.createdAt;
    final time =
        '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  entry.failed ? Icons.error_outline : Icons.schedule,
                  color: color,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    entry.photo != null ? l10n.outboxWithPhoto(label) : label,
                    style: AppTextStyles.bodyLarge.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(time, style: AppTextStyles.label),
              ],
            ),
            if (entry.failed) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                localizedOutboxError(l10n, entry.error!),
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              // Wraps on a narrow phone with large text.
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => outbox.retry(entry.id),
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.actionRetry),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: () => _confirmRemove(context),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l10n.outboxRemove),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final l10n = context.l10n;
    final label = localizedOutboxLabel(l10n, entry.label);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.outboxRemoveConfirm(label)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.outboxKeep),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.outboxRemove),
          ),
        ],
      ),
    );
    if (confirmed == true) await outbox.remove(entry.id);
  }
}
