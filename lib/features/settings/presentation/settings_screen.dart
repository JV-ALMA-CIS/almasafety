import '../../../l10n/safety_labels.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/services/theme_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/desktop_alerts_help.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../../core/services/language_controller.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/domain/app_role.dart';
import '../../incidents/data/incident_service.dart';
import '../../authentication/domain/user_profile.dart';
import '../../authentication/presentation/pin_widgets.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';

/// Everything about the signed-in person and this device in one place,
/// reached from the menu ("Settings") on every screen size — the top bar
/// carries only notifications:
///
/// - Account: who they are, their role and work (worker type, trade,
///   assigned sites), and Change password (Firebase emails a reset link).
/// - Appearance: light/dark and text size, for this device.
/// - Notifications on this device.
/// - Saved on this phone: entries waiting for signal, with Send now.
/// - Help & about, then Sign out.
///
/// Stores nothing new: appearance and text size are [ThemeController]'s
/// per-device choices, notifications use [PushNotificationService], saved
/// entries are the [Outbox], and signing out is [SessionController.signOut].
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    this.pushService,
    this.isIosBrowser,
    this.isDesktop,
    this.authService,
    this.outbox,
    this.siteRepository,
  });

  /// Injected in tests.
  final PushNotificationService? pushService;
  final bool? isIosBrowser;
  final bool? isDesktop;
  final AuthService? authService;
  final Outbox? outbox;
  final SiteRepository? siteRepository;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final profile = session.profile;
    final membership = session.activeMembership;
    final role = (profile?.isPlatformAdministrator ?? false)
        ? AppRole.admin
        : membership?.role ?? profile?.platformRole;
    final organizationId = session.activeOrganizationId;
    final siteIds = membership?.siteIds ?? const <String>[];
    final email = profile?.email ?? '';
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.navSettings,
          subtitle: l10n.settingsSubtitle,
          icon: Icons.settings,
          color: AppColors.primaryBright,
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle(l10n.settingsAccount),
        _Group(
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(
                (profile?.name.trim().isNotEmpty ?? false)
                    ? profile!.name
                    : l10n.settingsUnnamedAccount,
              ),
              subtitle: Text(email),
            ),
            if (profile?.phone?.trim().isNotEmpty ?? false)
              ListTile(
                leading: const Icon(Icons.phone_outlined),
                title: Text(profile!.phone!),
              ),
            if (role != null)
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: Text(
                  localizedRole(l10n, role, membership?.officerTitle),
                ),
                subtitle: Text(
                  [
                    if (membership?.workerType != null)
                      localizedWorkerType(l10n, membership!.workerType!),
                    if (membership?.trade?.trim().isNotEmpty ?? false)
                      membership!.trade!,
                    'JV ALMA CIS',
                  ].join(' · '),
                ),
              ),
            if (organizationId != null && siteIds.isNotEmpty)
              _SitesTile(
                repository:
                    siteRepository ??
                    SiteRepository(
                      firestoreService: FirestoreService(),
                      organizationId: organizationId,
                    ),
                siteIds: siteIds,
              ),
            const Divider(height: 1),
            _ChangePasswordTile(
              email: email,
              authService: authService ?? context.read<AuthService>(),
            ),
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: Text(l10n.pinSettingsTitle),
              subtitle: Text(l10n.pinSettingsBody),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => choosePin(context),
            ),
            if (membership != null && membership.role == AppRole.foreman)
              _OwnSafetyOfficerTile(
                organizationId: membership.organizationId,
                name: membership.safetyOfficerName ?? '',
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        // PHASE 3b: the person's app language, saved on their profile.
        _SectionTitle(l10n.settingsLanguage),
        const LanguageChoice(),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle(l10n.settingsAppearance),
        const _AppearanceChoice(),
        const SizedBox(height: AppSpacing.md),
        Text(l10n.settingsTextSize, style: AppTextStyles.label),
        const SizedBox(height: AppSpacing.xs),
        const _TextSizeChoice(),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle(l10n.settingsNotifications),
        _NotificationsTile(
          service: pushService ?? PushNotificationService(),
          isIosBrowser:
              isIosBrowser ??
              (kIsWeb && defaultTargetPlatform == TargetPlatform.iOS),
          isDesktop: isDesktop ?? isDesktopBrowser,
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle(l10n.settingsSavedOnPhone),
        _OutboxTile(outbox: outbox ?? Outbox.instance),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle(l10n.settingsHelpAbout),
        _Group(
          children: [
            ListTile(
              leading: Icon(Icons.help_outline),
              title: Text(l10n.setHelpTitle),
              subtitle: Text(l10n.setHelpBody),
            ),
            ListTile(
              leading: Icon(Icons.health_and_safety_outlined),
              title: Text(AppConstants.appName),
              subtitle: Text(l10n.setAbout),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger),
            minimumSize: const Size.fromHeight(AppSpacing.minTouchTarget),
          ),
          onPressed: () => _confirmSignOut(context, session),
          icon: const Icon(Icons.logout_outlined),
          label: Text(l10n.actionSignOut),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  static Future<void> _confirmSignOut(
    BuildContext context,
    SessionController session,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.signOutConfirmTitle),
        content: Text(dialogContext.l10n.signOutConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.actionCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.l10n.actionSignOut),
          ),
        ],
      ),
    );
    if (confirmed == true) await session.signOut();
  }
}

/// A Foreman's own Safety Officer, who shares the account: their name goes
/// on what it records.
class _OwnSafetyOfficerTile extends StatelessWidget {
  const _OwnSafetyOfficerTile({
    required this.organizationId,
    required this.name,
  });

  final String organizationId;
  final String name;

  Future<void> _change(BuildContext context) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    var typed = name;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.ownSafetyOfficerTitle),
        scrollable: true,
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 120,
          decoration: InputDecoration(
            helperText: l10n.ownSafetyOfficerHint,
            helperMaxLines: 4,
          ),
          onChanged: (value) => typed = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(typed.trim()),
            child: Text(l10n.actionSave),
          ),
        ],
      ),
    );
    if (result == null || result == name) return;
    String message;
    try {
      await IncidentService().setOwnSafetyOfficerName(
        organizationId: organizationId,
        name: result,
      );
      message = l10n.ownSafetyOfficerSaved;
    } on AppException catch (e) {
      message = localizedError(l10n, e);
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.health_and_safety_outlined),
    title: Text(context.l10n.ownSafetyOfficerTitle),
    subtitle: Text(name.isEmpty ? context.l10n.ownSafetyOfficerNone : name),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _change(context),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(text, style: AppTextStyles.titleLarge),
    );
  }
}

/// A card of settings rows.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// The sites the person is assigned to, by name.
class _SitesTile extends StatelessWidget {
  const _SitesTile({required this.repository, required this.siteIds});

  final SiteRepository repository;
  final List<String> siteIds;

  @override
  Widget build(BuildContext context) {
    return LiveStreamBuilder<List<Site>>(
      streamKey: siteIds.join(','),
      stream: () => repository.watchByIds(siteIds),
      builder: (context, snapshot) {
        final sites = snapshot.data;
        final String text;
        if (sites != null) {
          text = sites.isEmpty
              ? context.l10n.setNoSites
              : sites.map((site) => site.name).join(', ');
        } else if (snapshot.hasError) {
          text = context.l10n.setSitesLoadFailed;
        } else {
          text = context.l10n.setLoading;
        }
        return ListTile(
          leading: const Icon(Icons.location_on_outlined),
          title: Text(
            siteIds.length == 1
                ? context.l10n.setYourSite
                : context.l10n.setYourSites,
          ),
          subtitle: Text(text),
        );
      },
    );
  }
}

/// Change password: Firebase emails the person a link to choose a new one.
class _ChangePasswordTile extends StatefulWidget {
  const _ChangePasswordTile({required this.email, required this.authService});

  final String email;
  final AuthService authService;

  @override
  State<_ChangePasswordTile> createState() => _ChangePasswordTileState();
}

class _ChangePasswordTileState extends State<_ChangePasswordTile> {
  bool _sending = false;
  String? _sentTo;
  String? _error;

  Future<void> _send() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.setChangePasswordTitle),
        content: Text(dialogContext.l10n.setChangePasswordBody(widget.email)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.l10n.setSendLink),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.authService.sendPasswordResetEmail(widget.email);
      if (mounted) setState(() => _sentTo = widget.email);
    } on AppException catch (e) {
      debugPrint('Settings: could not send the password email: ${e.message}');
      if (mounted) {
        setState(() => _error = localizedAccountError(context.l10n, e));
      }
    } on Object catch (e) {
      debugPrint('Settings: could not send the password email: $e');
      if (mounted) {
        setState(() => _error = context.l10n.setEmailFailed);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sentTo = _sentTo;
    return ListTile(
      leading: const Icon(Icons.lock_reset_outlined),
      title: Text(context.l10n.setChangePassword),
      subtitle: Text(
        _error ??
            (sentTo != null
                ? context.l10n.setLinkSent(sentTo)
                : context.l10n.setLinkHint),
        style: _error != null
            ? AppTextStyles.bodyMedium.copyWith(color: AppColors.danger)
            : null,
      ),
      trailing: _sending
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      enabled: !_sending && widget.email.isNotEmpty,
      onTap: _send,
    );
  }
}

/// System / Light / Dark for this device — see [ThemeController].
class _AppearanceChoice extends StatelessWidget {
  const _AppearanceChoice();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final l10n = context.l10n;
    return ChoiceList<ThemeMode>(
      allowDeselect: false,
      selected: controller.mode,
      onChanged: (mode) {
        if (mode != null) controller.setMode(mode);
      },
      items: [
        ChoiceItem(
          value: ThemeMode.system,
          title: l10n.appearanceSystem,
          icon: Icons.brightness_auto_outlined,
          color: AppColors.primaryBright,
        ),
        ChoiceItem(
          value: ThemeMode.light,
          title: l10n.appearanceLight,
          icon: Icons.light_mode_outlined,
          color: AppColors.secondary,
        ),
        ChoiceItem(
          value: ThemeMode.dark,
          title: l10n.appearanceDark,
          icon: Icons.dark_mode_outlined,
          color: AppColors.administration,
        ),
      ],
    );
  }
}

/// Normal / Large text for this device — see [AppTextSize].
class _TextSizeChoice extends StatelessWidget {
  const _TextSizeChoice();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final l10n = context.l10n;
    return ChoiceList<AppTextSize>(
      allowDeselect: false,
      selected: controller.textSize,
      onChanged: (size) {
        if (size != null) controller.setTextSize(size);
      },
      items: [
        ChoiceItem(
          value: AppTextSize.normal,
          title: l10n.textSizeNormal,
          icon: Icons.text_fields,
          color: AppColors.primaryBright,
        ),
        ChoiceItem(
          value: AppTextSize.large,
          title: l10n.textSizeLarge,
          subtitle: l10n.textSizeLargeHint,
          icon: Icons.format_size,
          color: AppColors.people,
        ),
      ],
    );
  }
}

/// PHASE 3b: English / Kiswahili for this person, on every device.
///
/// Saved on their own profile through [LanguageController.save]. The app
/// switches only once the server has accepted the choice; until then the
/// options are locked and "Saving…" shows. A refused or failed save keeps
/// the previous language and says why. Plain text options — no symbols.
/// Operational records are never translated.
class LanguageChoice extends StatefulWidget {
  const LanguageChoice({super.key});

  @override
  State<LanguageChoice> createState() => _LanguageChoiceState();
}

class _LanguageChoiceState extends State<LanguageChoice> {
  LanguageSaveOutcome? _failure;

  Future<void> _choose(
    LanguageController languages,
    AppLanguage language,
  ) async {
    setState(() => _failure = null);
    final outcome = await languages.save(
      context.read<SessionController>(),
      language,
    );
    if (!mounted) return;
    setState(() {
      _failure =
          outcome == LanguageSaveOutcome.saved ||
              outcome == LanguageSaveOutcome.busy
          ? null
          : outcome;
    });
  }

  String _message(AppLocalizations l10n, LanguageSaveOutcome failure) =>
      switch (failure) {
        LanguageSaveOutcome.permissionDenied => l10n.settingsLanguageSaveDenied,
        LanguageSaveOutcome.network => l10n.settingsLanguageSaveOffline,
        LanguageSaveOutcome.notSignedIn => l10n.settingsLanguageSaveSignedOut,
        _ => l10n.settingsLanguageSaveFailed,
      };

  @override
  Widget build(BuildContext context) {
    final profile = context.select<SessionController, UserProfile?>(
      (session) => session.profile,
    );
    final languages = context.watch<LanguageController?>();
    final saving = languages?.savingFor(profile);
    final current =
        saving ??
        languages?.languageFor(profile) ??
        AppLanguage.fromCode(profile?.preferredLanguage);
    final l10n = context.l10n;
    final failure = _failure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceList<AppLanguage>(
          allowDeselect: false,
          selected: current,
          // Locked while a save is in flight: one choice at a time.
          enabled: languages != null && profile != null && saving == null,
          onChanged: (language) {
            if (language != null && language != current && languages != null) {
              _choose(languages, language);
            }
          },
          items: [
            ChoiceItem(
              value: AppLanguage.english,
              title: AppLanguage.english.nativeName,
              color: AppColors.primaryBright,
              showBadge: false,
            ),
            ChoiceItem(
              value: AppLanguage.kiswahili,
              title: AppLanguage.kiswahili.nativeName,
              color: AppColors.people,
              showBadge: false,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (saving != null)
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(l10n.settingsLanguageSaving)),
              ],
            ),
          )
        else
          Text(
            l10n.settingsLanguageHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (failure != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(
              _message(l10n, failure),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.danger),
            ),
          ),
        ],
      ],
    );
  }
}

/// Whether this device gets notifications, with a way to turn them on.
class _NotificationsTile extends StatefulWidget {
  const _NotificationsTile({
    required this.service,
    required this.isIosBrowser,
    required this.isDesktop,
  });

  final PushNotificationService service;
  final bool isIosBrowser;

  /// A browser on a computer: offers the "alerts on this computer" how-to.
  final bool isDesktop;

  @override
  State<_NotificationsTile> createState() => _NotificationsTileState();
}

class _NotificationsTileState extends State<_NotificationsTile> {
  PushPermission? _permission;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    widget.service.permission().then((permission) {
      if (mounted) setState(() => _permission = permission);
    });
  }

  Future<void> _turnOn() async {
    setState(() => _asking = true);
    final permission = await widget.service.enable();
    if (mounted) {
      setState(() {
        _permission = permission;
        _asking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final permission = _permission;
    final l10n = context.l10n;
    final (IconData icon, String title, String? detail) = switch (permission) {
      null => (Icons.notifications_none, l10n.setChecking, null),
      PushPermission.allowed => (
        Icons.notifications_active,
        l10n.setNotifyOn,
        null,
      ),
      PushPermission.notAsked => (
        Icons.notifications_off_outlined,
        l10n.setNotifyOff,
        l10n.setNotifyOffBody,
      ),
      PushPermission.blocked => (
        Icons.notifications_off_outlined,
        l10n.setNotifyBlocked,
        l10n.setNotifyBlockedBody,
      ),
      PushPermission.unsupported => (
        Icons.notifications_off_outlined,
        l10n.setNotifyUnavailable,
        widget.isIosBrowser
            ? l10n.setNotifyIphone(AppConstants.appName)
            : l10n.setNotifyBrowser,
      ),
    };
    return _Group(
      children: [
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: detail == null ? null : Text(detail),
        ),
        if (permission == PushPermission.notAsked)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSpacing.minTouchTarget),
              ),
              onPressed: _asking ? null : _turnOn,
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(context.l10n.notifyTurnOn),
            ),
          ),
        if (widget.isDesktop && permission == PushPermission.allowed)
          ListTile(
            leading: const Icon(Icons.computer),
            title: Text(context.l10n.notifyDesktopTitle),
            subtitle: Text(context.l10n.setDesktopBody),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDesktopAlertsHelp(context),
          ),
      ],
    );
  }
}

/// Entries saved with no signal (see [Outbox]): how many are waiting or
/// failed, and Send now.
class _OutboxTile extends StatelessWidget {
  const _OutboxTile({required this.outbox});

  final Outbox outbox;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: outbox,
      builder: (context, _) {
        final waiting = outbox.waiting.length;
        final failed = outbox.failed.length;
        final online = outbox.isOnline;
        final l10n = context.l10n;
        final String title;
        final String? detail;
        if (waiting == 0 && failed == 0) {
          title = l10n.setAllSent;
          detail = l10n.setAllSentBody;
        } else {
          title = [
            if (waiting > 0) l10n.setWaiting(l10n.setEntries(waiting)),
            if (failed > 0) l10n.setFailed(l10n.setEntries(failed)),
          ].join(' · ');
          detail = failed > 0
              ? l10n.setFailedHint
              : online
              ? null
              : l10n.setOfflineHint;
        }
        return _Group(
          children: [
            ListTile(
              leading: Icon(
                waiting == 0 && failed == 0
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_upload_outlined,
              ),
              title: Text(title),
              subtitle: detail == null ? null : Text(detail),
            ),
            if (waiting > 0 && online)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AppSpacing.minTouchTarget,
                    ),
                  ),
                  onPressed: outbox.isSending ? null : outbox.flush,
                  icon: const Icon(Icons.send_outlined),
                  label: Text(
                    outbox.isSending ? l10n.setSending : l10n.setSendNow,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
