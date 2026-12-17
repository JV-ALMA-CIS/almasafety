import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../routing/app_routes.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../core/widgets/live_stream_builder.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/services/notification_tap_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../data/notification_repository.dart';
import '../data/notification_service.dart';
import '../domain/app_notification.dart';
import '../domain/notification_type.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/safety_text.dart';
import '../../../core/widgets/safety_visual_cards.dart';
import '../../../core/widgets/status_badge.dart';

/// The signed-in user's own notification list.
///
/// **User-specific, not organization-wide.** Every notification shown here
/// belongs to the caller alone — `firestore.rules` independently confirms
/// `recipientUid == request.auth.uid` for every document this screen reads,
/// so there is no client-side filtering step that actually matters for
/// isolation; [NotificationRepository.watchForRecipient] narrows the query
/// for efficiency, not for security.
///
/// Mobile-friendly by construction: a single scrolling list, large tap
/// targets on each row (mark-as-read is the whole row, not a small icon),
/// and one "Mark all read" action rather than a per-row menu.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.repository, this.service});

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the signed-in user's
  /// organization.
  final NotificationRepository? repository;
  final NotificationService? service;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationService _service =
      widget.service ?? NotificationService();

  NotificationRepository? _repository;
  AppException? _error;
  bool _isSaving = false;

  /// Marked read here but not yet confirmed by the server — shown as read
  /// straight away so tapping a notification never waits on the network.
  final Set<String> _readLocally = {};

  NotificationRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        NotificationRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _repository = created;
    return created;
  }

  /// Marks [notification] read (if it isn't) and opens the page it is
  /// about, when there is one.
  /// Opens the page [notification] is about at once, and marks it read in
  /// the background — the server call never holds up the tap.
  /// Also records the open (and the click, when it leads to a page) —
  /// telemetry kept apart from read state (P2a).
  void _open(String organizationId, AppNotification notification) {
    _markRead(organizationId, notification);
    final route = routeForNotification(notification);
    unawaited(
      _service.recordInteraction(
        organizationId: organizationId,
        notificationId: notification.id,
        clicked: route != null,
      ),
    );
    if (route != null) context.go(route);
  }

  /// Shows [notification] as read immediately and tells the server in the
  /// background; if that fails it shows as unread again, with the error.
  Future<void> _markRead(
    String organizationId,
    AppNotification notification,
  ) async {
    if (notification.isRead || _readLocally.contains(notification.id)) return;
    setState(() {
      _readLocally.add(notification.id);
      _error = null;
    });
    try {
      await _service.markNotificationRead(
        organizationId: organizationId,
        notificationId: notification.id,
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _readLocally.remove(notification.id);
        _error = e;
      });
    }
  }

  /// Shows every one of [unread] as read at once and tells the server in
  /// the background; if that fails they show as unread again, with the
  /// error.
  Future<void> _markAllRead(
    String organizationId,
    List<AppNotification> unread,
  ) async {
    final ids = unread.map((n) => n.id).toSet();
    setState(() {
      _isSaving = true;
      _error = null;
      _readLocally.addAll(ids);
    });
    try {
      await _service.markAllNotificationsRead(organizationId: organizationId);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _readLocally.removeAll(ids);
        _error = e;
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// UPGRADE PHASE 2: acknowledged here but not yet confirmed by the
  /// server — shown as acknowledged straight away.
  final Set<String> _acknowledgedLocally = {};

  /// UPGRADE PHASE 2: asks the person to confirm, with what acknowledging
  /// does NOT mean, then records it. Acknowledging only records that they
  /// have seen the alert; it never controls a hazard, completes a corrective
  /// action, clears work or completes a briefing — the server changes
  /// nothing else.
  Future<void> _acknowledge(
    String organizationId,
    AppNotification notification,
  ) async {
    final alert = notification.alert;
    if (alert == null) return;
    final confirmed = await showAcknowledgeAlertSheet(context, alert);
    if (confirmed != true || !mounted) return;
    setState(() {
      _acknowledgedLocally.add(notification.id);
      _readLocally.add(notification.id);
      _error = null;
    });
    try {
      await _service.acknowledgeAlert(
        organizationId: organizationId,
        notificationId: notification.id,
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _acknowledgedLocally.remove(notification.id);
        if (!notification.isRead) _readLocally.remove(notification.id);
        _error = e;
      });
    }
  }

  /// Which notifications are listed.
  _InboxFilter _filter = _InboxFilter.all;

  /// Safety Officer: compose and send a safety alert to one site's
  /// Foremen and crew (the server checks the role and recipients).
  Future<void> _sendAlert(String organizationId) async {
    final l10n = context.l10n;
    final draft =
        await showDialog<({String siteId, String title, String message})>(
          context: context,
          builder: (_) =>
              _SendSafetyAlertDialog(organizationId: organizationId),
        );
    if (draft == null || !mounted) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final sent = await _service.sendSafetyAlert(
        organizationId: organizationId,
        siteId: draft.siteId,
        title: draft.title,
        message: draft.message,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.alertSentTo(sent))));
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Bumped by Retry: a new key opens a new subscription.
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    final organizationId = sessionController.activeOrganizationId;
    final uid = profile?.uid;
    final l10n = context.l10n;

    if (organizationId == null || uid == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.notifNoOrg,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LiveStreamBuilder<List<AppNotification>>(
      streamKey: (_repositoryFor(organizationId), uid, _attempt),
      stream: () => _repositoryFor(organizationId).watchForRecipient(uid),
      builder: (context, snapshot) {
        final notifications = snapshot.data ?? const <AppNotification>[];
        final isLoading = snapshot.connectionState == ConnectionState.waiting;
        bool isRead(AppNotification n) =>
            n.isRead || _readLocally.contains(n.id);
        final unread = notifications.where((n) => !isRead(n)).toList();
        final unreadCount = unread.length;
        bool isAcknowledged(AppNotification n) =>
            (n.alert?.isAcknowledged ?? false) ||
            _acknowledgedLocally.contains(n.id);
        final hasAlerts = notifications.any((n) => n.alert != null);
        final toAcknowledge = notifications
            .where((n) => n.alert != null && !isAcknowledged(n))
            .toList();
        List<AppNotification> inGroup(NotificationGroup group) =>
            notifications.where((n) => n.group == group).toList();
        final shown = switch (_filter) {
          _InboxFilter.all => notifications,
          _InboxFilter.unread => unread,
          _InboxFilter.toAcknowledge => toAcknowledge,
          _InboxFilter.safetyAlerts => inGroup(NotificationGroup.safetyAlerts),
          _InboxFilter.crewBriefings => inGroup(
            NotificationGroup.crewBriefings,
          ),
          _InboxFilter.other => inGroup(NotificationGroup.other),
        };
        final role = sessionController.activeMembership?.role;
        final canSeeAcknowledgements =
            role == AppRole.siteManager || role == AppRole.safetyOfficer;
        final now = DateTime.now();
        final days = groupNotificationsByDay(shown, now);

        return Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              FeatureHeader(
                title: l10n.navNotifications,
                subtitle: unreadCount > 0
                    ? l10n.notifUnread(unreadCount)
                    : l10n.notifAllCaughtUp,
                icon: unreadCount > 0
                    ? Icons.notifications_active
                    : Icons.notifications_none,
                color: AppColors.primaryBright,
                footer: unreadCount == 0
                    ? null
                    : ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.primaryBright,
                          minimumSize: const Size(0, AppSpacing.minTouchTarget),
                        ),
                        onPressed: _isSaving
                            ? null
                            : () => _markAllRead(organizationId, unread),
                        icon: const Icon(Icons.done_all),
                        label: Text(l10n.notifMarkAllRead),
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (role == AppRole.safetyOfficer)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _isSaving
                          ? null
                          : () => _sendAlert(organizationId),
                      icon: const Icon(Icons.campaign_outlined),
                      label: Text(l10n.alertSendTitle),
                    ),
                  ),
                ),
              if (_error != null) ...[
                AuthErrorBanner(
                  message: localizedNotificationError(l10n, _error!),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (snapshot.hasError)
                AsyncErrorView(
                  error: snapshot.error,
                  onRetry: () => setState(() => _attempt++),
                )
              else if (isLoading && notifications.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (!snapshot.hasError && !isLoading && notifications.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.notifications_none_outlined,
                        size: 48,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        l10n.notifNone,
                        style: AppTextStyles.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              if (notifications.isNotEmpty) ...[
                ColorChoiceChips<_InboxFilter>(
                  choices: [
                    ColorChoice(
                      value: _InboxFilter.all,
                      label: l10n.notifFilterAll(notifications.length),
                      color: AppColors.primaryBright,
                      icon: Icons.inbox,
                    ),
                    for (final (value, group, label, color, icon) in [
                      (
                        _InboxFilter.safetyAlerts,
                        NotificationGroup.safetyAlerts,
                        l10n.notifGroupAlerts,
                        AppColors.stop,
                        Icons.campaign,
                      ),
                      (
                        _InboxFilter.crewBriefings,
                        NotificationGroup.crewBriefings,
                        l10n.notifGroupBriefings,
                        AppColors.learning,
                        Icons.menu_book,
                      ),
                      (
                        _InboxFilter.other,
                        NotificationGroup.other,
                        l10n.notifGroupOther,
                        AppColors.correctiveActions,
                        Icons.more_horiz,
                      ),
                    ])
                      if (inGroup(group).isNotEmpty)
                        ColorChoice(
                          value: value,
                          label: label(inGroup(group).length),
                          color: color,
                          icon: icon,
                        ),
                    ColorChoice(
                      value: _InboxFilter.unread,
                      label: l10n.notifFilterUnread(unreadCount),
                      color: AppColors.safetyAlerts,
                      icon: Icons.mark_email_unread,
                    ),
                    if (hasAlerts)
                      ColorChoice(
                        value: _InboxFilter.toAcknowledge,
                        label: l10n.alertFilterToAck(toAcknowledge.length),
                        color: AppColors.stop,
                        icon: Icons.visibility,
                      ),
                  ],
                  selected: _filter,
                  onSelected: (value) => setState(() => _filter = value),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (_filter != _InboxFilter.all &&
                  notifications.isNotEmpty &&
                  shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Text(
                    _filter == _InboxFilter.unread
                        ? l10n.notifNoUnread
                        : l10n.alertNoneToAck,
                    style: AppTextStyles.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final day in days) ...[
                _DayHeader(
                  // Grouped by the English day label; shown in the
                  // user's language.
                  label: localizedNotificationDayLabel(
                    l10n,
                    day.notifications.first.createdAt,
                    now,
                  ),
                  unread: day.notifications.where((n) => !isRead(n)).length,
                ),
                for (final notification in day.notifications) ...[
                  _NotificationCard(
                    notification: notification,
                    isRead: isRead(notification),
                    isSaving: _isSaving,
                    onTap: () => _open(organizationId, notification),
                    isAcknowledged: isAcknowledged(notification),
                    onAcknowledge: () =>
                        _acknowledge(organizationId, notification),
                    onWhoHasSeen:
                        canSeeAcknowledgements &&
                            canViewAlertAcknowledgements(notification)
                        ? () => showAlertAcknowledgementsSheet(
                            context,
                            service: _service,
                            organizationId: organizationId,
                            notification: notification,
                          )
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

enum _InboxFilter {
  all,
  safetyAlerts,
  crewBriefings,
  other,
  unread,
  toAcknowledge,
}

class _NotificationCard extends StatefulWidget {
  const _NotificationCard({
    required this.notification,
    required this.isRead,
    required this.isSaving,
    required this.onTap,
    this.isAcknowledged = false,
    this.onAcknowledge,
    this.onWhoHasSeen,
  });

  final AppNotification notification;
  final bool isRead;
  final bool isSaving;
  final VoidCallback onTap;
  final bool isAcknowledged;
  final VoidCallback? onAcknowledge;
  final VoidCallback? onWhoHasSeen;

  @override
  State<_NotificationCard> createState() => _NotificationCardState();
}

class _NotificationCardState extends State<_NotificationCard> {
  /// A longer message starts with this many lines; "Read all" shows the rest.
  static const _shortLines = 5;

  bool _expanded = false;

  AppNotification get notification => widget.notification;
  bool get isRead => widget.isRead;
  bool get isSaving => widget.isSaving;
  VoidCallback get onTap => widget.onTap;
  bool get isAcknowledged => widget.isAcknowledged;
  VoidCallback? get onAcknowledge => widget.onAcknowledge;
  VoidCallback? get onWhoHasSeen => widget.onWhoHasSeen;

  IconData get _typeIcon => switch (notification.type) {
    AppNotificationType.safetyAlert => Icons.campaign,
    AppNotificationType.correctiveAction => Icons.build_circle,
    AppNotificationType.safetyMeeting => Icons.groups,
    AppNotificationType.safetyLearning => Icons.school,
    AppNotificationType.hazard => Icons.warning_amber,
    AppNotificationType.incident => Icons.personal_injury,
    AppNotificationType.inspection => Icons.fact_check,
    AppNotificationType.riskAssessment => Icons.assignment_late,
    AppNotificationType.system => Icons.info,
    AppNotificationType.stopWork => Icons.front_hand,
  };

  /// Each notification type in its feature's own color.
  Color get _typeColor => switch (notification.type) {
    AppNotificationType.safetyAlert => AppColors.safetyAlerts,
    AppNotificationType.correctiveAction => AppColors.correctiveActions,
    AppNotificationType.safetyMeeting => AppColors.meetings,
    AppNotificationType.safetyLearning => AppColors.learning,
    AppNotificationType.hazard => AppColors.hazards,
    AppNotificationType.incident => AppColors.stop,
    AppNotificationType.inspection => AppColors.inspections,
    AppNotificationType.riskAssessment => AppColors.riskAssessments,
    AppNotificationType.system => AppColors.primaryBright,
    AppNotificationType.stopWork => AppColors.stop,
  };

  @override
  Widget build(BuildContext context) {
    final isUnread = !isRead;
    final l10n = context.l10n;
    final color = _typeColor;
    final alert = notification.alert;
    final surface = Theme.of(context).colorScheme.surface;
    final isImmediate = alert?.category == AlertCategory.immediate;
    final isStopWork = notification.type == AppNotificationType.stopWork;
    final criticalLike = isImmediate || isStopWork;
    final hidden =
        !_expanded &&
        safetyLines(notification.message).length > _shortLines + 2;
    // What the title or the message already says is not listed again.
    final items = [
      for (final item in alert?.items ?? const <String>[])
        if (!notification.title.contains(item) &&
            !notification.message.contains(item))
          item,
    ];

    return Card(
      margin: EdgeInsets.zero,
      color: isUnread
          ? Color.alphaBlend(color.withValues(alpha: 0.09), surface)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: criticalLike
              ? AppColors.stop
              : color.withValues(alpha: isUnread ? 0.7 : 0.25),
          width: criticalLike ? 2 : (isUnread ? 1.5 : 1),
        ),
      ),
      child: InkWell(
        onTap:
            isSaving ||
                (!isUnread && routeForNotification(notification) == null)
            ? null
            : onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: isUnread
                      ? color
                      : color.withValues(alpha: 0.15),
                  child: Icon(
                    _typeIcon,
                    size: 20,
                    color: isUnread ? AppColors.onColor(color) : color,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (criticalLike) ...[
                        StopWarningBanner(
                          text: isImmediate
                              ? (alert!.escalated
                                    ? l10n.alertEscalated
                                    : alertCategoryLabel(l10n, alert.category))
                              : localizedNotificationType(
                                  l10n,
                                  notification.type,
                                ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              notification.title,
                              style: isUnread
                                  ? AppTextStyles.titleLarge
                                  : AppTextStyles.bodyLarge,
                            ),
                          ),
                          if (isUnread)
                            StatusBadge(label: l10n.notifNew, color: color),
                        ],
                      ),
                      if (alert != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            // The STOP banner above already carries this
                            // label for urgent alerts; repeating it as a
                            // badge would only dilute it.
                            if (!criticalLike)
                              StatusBadge(
                                label: alert.escalated
                                    ? l10n.alertEscalated
                                    : alertCategoryLabel(l10n, alert.category),
                                color: alertCategoryColor(alert.category),
                              ),
                            if (isAcknowledged)
                              StatusBadge(
                                label: l10n.alertAcknowledged,
                                color: AppColors.go,
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      SafetyText(
                        notification.message,
                        maxLines: hidden ? _shortLines : null,
                      ),
                      if (hidden)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: ValueKey('read-all-${notification.id}'),
                            onPressed: () => setState(() => _expanded = true),
                            icon: const Icon(Icons.expand_more),
                            label: Text(l10n.notifReadAll),
                          ),
                        ),
                      if (items.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        for (final item in items.take(4))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  _typeIcon,
                                  size: 16,
                                  color: AppColors.readable(
                                    color,
                                    Theme.of(context).brightness,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: Text(
                                    item,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (items.length > 4)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: AppSpacing.xs,
                              left: 24,
                            ),
                            child: Text(
                              l10n.alertMoreItems(items.length - 4),
                              style: AppTextStyles.label,
                            ),
                          ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          Icon(Icons.schedule, size: 14, color: color),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '${localizedNotificationType(l10n, notification.type)} · '
                              '${localizedNotificationTime(l10n, notification.createdAt)}',
                              style: AppTextStyles.label,
                            ),
                          ),
                        ],
                      ),
                      if (alert != null &&
                          ((!isAcknowledged &&
                                  !hidden &&
                                  onAcknowledge != null) ||
                              onWhoHasSeen != null)) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            // Only once all of it has been opened: they
                            // confirm that they have seen it.
                            if (!isAcknowledged &&
                                !hidden &&
                                onAcknowledge != null)
                              SizedBox(
                                width: isImmediate ? double.infinity : null,
                                child: FilledButton.icon(
                                  key: ValueKey(
                                    'acknowledge-${notification.id}',
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: color,
                                    foregroundColor: AppColors.onColor(color),
                                    minimumSize: const Size(
                                      0,
                                      AppSpacing.minTouchTarget,
                                    ),
                                  ),
                                  onPressed: isSaving ? null : onAcknowledge,
                                  icon: const Icon(Icons.visibility),
                                  label: Text(l10n.alertAcknowledge),
                                ),
                              ),
                            if (onWhoHasSeen != null)
                              OutlinedButton.icon(
                                key: ValueKey('who-seen-${notification.id}'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(
                                    0,
                                    AppSpacing.minTouchTarget,
                                  ),
                                ),
                                onPressed: onWhoHasSeen,
                                icon: const Icon(Icons.groups),
                                label: Text(l10n.alertWhoSeen),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A day's heading in the list — "Today", with how many are still unread.
class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label, required this.unread});

  final String label;
  final int unread;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
      child: Row(
        children: [
          // Flexible: a long day name (Kiswahili weekdays are full words)
          // wraps on a narrow phone with large text instead of overflowing.
          Flexible(
            flex: 4,
            child: Text(
              label,
              style: AppTextStyles.titleLarge.copyWith(
                color: AppColors.readable(
                  AppColors.primaryBright,
                  Theme.of(context).brightness,
                ),
              ),
            ),
          ),
          if (unread > 0) ...[
            const SizedBox(width: AppSpacing.sm),
            StatusBadge(
              label: context.l10n.notifDayNew(unread),
              color: AppColors.safetyAlerts,
            ),
          ],
          const SizedBox(width: AppSpacing.sm),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }
}

/// One day's notifications, newest first, under its [label].
class NotificationDay {
  const NotificationDay(this.label, this.notifications);

  final String label;
  final List<AppNotification> notifications;
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// How the day of [date] reads from [now], the way a messaging app labels
/// its chats: "Today", "Yesterday", the weekday within the last week, then
/// "Mon 3 Nov" (with the year when it is not this year). A notification
/// the server has not stamped yet ([date] null) is today's.
String notificationDayLabel(DateTime? date, DateTime now) {
  if (date == null) return 'Today';
  final local = date.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(now.year, now.month, now.day);
  final daysAgo = (today.difference(day).inHours / 24).round();
  if (daysAgo <= 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  if (daysAgo < 7) return _weekdays[local.weekday - 1];
  final short =
      '${_weekdays[local.weekday - 1].substring(0, 3)} '
      '${local.day} ${_months[local.month - 1]}';
  return local.year == now.year ? short : '$short ${local.year}';
}

/// "14:05" for [date], local time; "now" when not stamped yet.
String notificationTime(DateTime? date) {
  if (date == null) return 'now';
  final local = date.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// PHASE 3c: [notificationDayLabel] in the user's language. English is
/// exactly [notificationDayLabel]; another language uses its own words for
/// "Today" and "Yesterday" and intl's weekday and month names.
String localizedNotificationDayLabel(
  AppLocalizations l10n,
  DateTime? date,
  DateTime now,
) {
  final english = notificationDayLabel(date, now);
  if (l10n.localeName.startsWith('en')) return english;
  if (english == 'Today') return l10n.notifToday;
  if (english == 'Yesterday') return l10n.notifYesterday;
  final local = date!.toLocal();
  final withinWeek = _weekdays.contains(english);
  try {
    final pattern = withinWeek
        ? 'EEEE'
        : local.year == now.year
        ? 'EEE d MMM'
        : 'EEE d MMM y';
    return DateFormat(pattern, l10n.localeName).format(local);
  } on Object {
    return english;
  }
}

/// PHASE 3c: [notificationTime] in the user's language — the time stays
/// 24-hour; only "now" is translated.
String localizedNotificationTime(AppLocalizations l10n, DateTime? date) =>
    date == null ? l10n.notifNow : notificationTime(date);

/// [notifications] (newest first) split into days, keeping their order.
List<NotificationDay> groupNotificationsByDay(
  List<AppNotification> notifications,
  DateTime now,
) {
  final days = <NotificationDay>[];
  for (final notification in notifications) {
    final label = notificationDayLabel(notification.createdAt, now);
    if (days.isEmpty || days.last.label != label) {
      days.add(NotificationDay(label, [notification]));
    } else {
      days.last.notifications.add(notification);
    }
  }
  return days;
}

/// The page a notification is about, from what it relates to; null when
/// it relates to nothing that has a page.
/// One briefing's page, or the Briefings list when [requirementId] is not a
/// plain id (the same form a push may carry).
String briefingRoute(String? requirementId) =>
    requirementId != null &&
        RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(requirementId)
    ? '${AppRoutes.briefings}?requirement=$requirementId'
    : AppRoutes.briefings;

String? routeForNotification(AppNotification notification) {
  final direct = notification.route;
  if (direct != null &&
      NotificationTapHandler.safetyPlanVersionRoute.hasMatch(direct)) {
    return direct;
  }
  return switch (notification.relatedEntityType) {
    'correctiveAction' => AppRoutes.correctiveActions,
    'hazard' => AppRoutes.hazards,
    'incident' => AppRoutes.incidents,
    'stopWork' => AppRoutes.stopWork,
    'inspection' => AppRoutes.inspections,
    'riskAssessment' => AppRoutes.riskAssessments,
    'dailySafetyMeeting' => AppRoutes.dailySafetyMeetings,
    'safetyAlert' => AppRoutes.safetyAlerts,
    'briefing' => AppRoutes.briefings,
    'briefingRequirement' => briefingRoute(notification.relatedEntityId),
    'dailyBriefing' =>
      notification.relatedEntityId == null
          ? AppRoutes.briefings
          : '${AppRoutes.briefings}?dailyBriefing=${notification.relatedEntityId}',
    'safetyPlan' => AppRoutes.safetyPlans,
    'workSchedule' => AppRoutes.workSchedule,
    _ => null,
  };
}

/// UPGRADE PHASE 2: an alert category in the user's language.
String alertCategoryLabel(AppLocalizations l10n, AlertCategory c) =>
    switch (c) {
      AlertCategory.activityBriefing => l10n.alertCatA,
      AlertCategory.immediate => l10n.alertCatB,
      AlertCategory.activityReminder => l10n.alertCatC,
      AlertCategory.training => l10n.alertCatD,
    };

/// UPGRADE PHASE 2: each alert category in its own colour; urgent alerts
/// in the Stop colour.
Color alertCategoryColor(AlertCategory c) => switch (c) {
  AlertCategory.activityBriefing => AppColors.meetings,
  AlertCategory.immediate => AppColors.stop,
  AlertCategory.activityReminder => AppColors.riskAssessments,
  AlertCategory.training => AppColors.learning,
};

/// UPGRADE PHASE 2: the records whose urgent alerts a Site Manager or
/// Safety Officer may look up — the same list the server accepts
/// (`ACK_VIEW_SOURCES` in `alert_engine.ts`).
const alertAcknowledgementSources = {
  'hazard',
  'incident',
  'stopWork',
  'safetyAlert',
  'inspection',
  'preStartCheck',
  'dailySafetyMeeting',
};

/// UPGRADE PHASE 2: whether [n] is an urgent alert about one record whose
/// acknowledgements can be looked up. The server checks the role.
bool canViewAlertAcknowledgements(AppNotification n) =>
    n.alert?.category == AlertCategory.immediate &&
    !(n.alert?.escalated ?? false) &&
    n.relatedEntityId != null &&
    alertAcknowledgementSources.contains(n.relatedEntityType);

/// UPGRADE PHASE 2: asks the person to confirm they have seen [alert], and
/// says plainly what that does NOT mean. True when they confirm.
Future<bool?> showAcknowledgeAlertSheet(BuildContext context, AlertInfo alert) {
  final l10n = context.l10n;
  final color = alertCategoryColor(alert.category);
  final urgent = alert.category == AlertCategory.immediate;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AlertSeverityHeader(
              icon: urgent ? Icons.front_hand : Icons.campaign,
              color: color,
              title: alertCategoryLabel(l10n, alert.category),
              subtitle: alert.escalated ? l10n.alertEscalated : null,
              critical: urgent,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.alertAckTitle, style: AppTextStyles.titleLarge),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.alertAckMeansSeen, style: AppTextStyles.bodyLarge),
            const SizedBox(height: AppSpacing.sm),
            Container(
              key: const ValueKey('alert-ack-disclaimer'),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.stop.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.stop.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: AppColors.stop),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      urgent
                          ? l10n.alertAckNotControlled
                          : l10n.alertAckNotCompleted,
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              key: const ValueKey('alert-ack-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: AppColors.onColor(color),
                minimumSize: const Size.fromHeight(AppSpacing.minTouchTarget),
              ),
              onPressed: () => Navigator.of(sheetContext).pop(true),
              icon: const Icon(Icons.visibility),
              label: Text(l10n.alertAckConfirm),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSpacing.minTouchTarget),
              ),
              onPressed: () => Navigator.of(sheetContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
          ],
        ),
      ),
    ),
  );
}

/// UPGRADE PHASE 2: for a Site Manager or Safety Officer, who was sent the
/// urgent alerts about [notification]'s record and who has acknowledged
/// (seen) them. Acknowledged never means controlled — the sheet says so.
Future<void> showAlertAcknowledgementsSheet(
  BuildContext context, {
  required NotificationService service,
  required String organizationId,
  required AppNotification notification,
}) {
  final future = service.alertAcknowledgements(
    organizationId: organizationId,
    relatedEntityType: notification.relatedEntityType!,
    relatedEntityId: notification.relatedEntityId!,
  );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: FutureBuilder<AlertAcknowledgements>(
            future: future,
            builder: (context, snapshot) {
              final children = <Widget>[
                Text(l10n.alertWhoSeen, style: AppTextStyles.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(l10n.alertAckSheetNote, style: AppTextStyles.bodyMedium),
                const SizedBox(height: AppSpacing.md),
              ];
              final error = snapshot.error;
              final data = snapshot.data;
              if (error != null) {
                children.add(
                  AuthErrorBanner(
                    message: error is AppException
                        ? localizedNotificationError(l10n, error)
                        : l10n.notifUpdateFailed,
                  ),
                );
              } else if (data == null) {
                children.add(
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              } else if (data.recipients.isEmpty) {
                children.add(
                  Text(l10n.alertNobodyAlerted, style: AppTextStyles.bodyLarge),
                );
              } else {
                children.add(
                  StatusBadge(
                    label: l10n.alertAckSummary(
                      data.acknowledged,
                      data.alerted,
                    ),
                    color: data.acknowledged == data.alerted
                        ? AppColors.go
                        : AppColors.stop,
                  ),
                );
                children.add(const SizedBox(height: AppSpacing.sm));
                for (final r in data.recipients) {
                  final acknowledged = r.acknowledgedAt != null;
                  children.add(
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        acknowledged
                            ? Icons.check_circle
                            : r.readAt != null
                            ? Icons.drafts
                            : Icons.mark_email_unread,
                        color: acknowledged ? AppColors.go : AppColors.stop,
                      ),
                      title: Text(r.name.isEmpty ? l10n.alertUnnamed : r.name),
                      subtitle: Text(
                        acknowledged
                            ? '${l10n.alertAcknowledged} · '
                                  '${localizedNotificationTime(l10n, r.acknowledgedAt)}'
                            : r.readAt != null
                            ? l10n.alertRecipientRead
                            : l10n.alertRecipientUnread,
                      ),
                    ),
                  );
                }
              }
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                children: children,
              );
            },
          ),
        ),
      );
    },
  );
}

/// Safety Officer composes an alert: site, title, message. Sent to
/// the site's Foremen and crew; each recipient acknowledges
/// ("seen") in their inbox like every other alert.
class _SendSafetyAlertDialog extends StatefulWidget {
  const _SendSafetyAlertDialog({required this.organizationId});

  final String organizationId;

  @override
  State<_SendSafetyAlertDialog> createState() => _SendSafetyAlertDialogState();
}

class _SendSafetyAlertDialogState extends State<_SendSafetyAlertDialog> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  String? _siteId;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ready =
        _siteId != null &&
        _title.text.trim().isNotEmpty &&
        _message.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(l10n.alertSendTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportSitePicker(
              organizationId: widget.organizationId,
              siteIds: null,
              selectedSiteId: _siteId,
              onChanged: (id) => setState(() => _siteId = id),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _title,
              maxLength: 140,
              decoration: InputDecoration(labelText: l10n.alertSendTitle),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _message,
              maxLines: 4,
              maxLength: 2000,
              decoration: InputDecoration(labelText: l10n.alertSendMessage),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop((
                  siteId: _siteId!,
                  title: _title.text.trim(),
                  message: _message.text.trim(),
                )),
          child: Text(l10n.alertSendTitle),
        ),
      ],
    );
  }
}
