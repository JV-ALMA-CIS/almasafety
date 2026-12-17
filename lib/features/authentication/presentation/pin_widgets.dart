import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/pin_login_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import 'auth_error_banner.dart';

/// What to tell the person about a PIN problem.
String localizedPinError(AppLocalizations l10n, AppException error) {
  if (error is! PinLoginException) return localizedAccountError(l10n, error);
  return switch (error.problem) {
    PinProblem.wrongPin => l10n.pinWrong,
    PinProblem.locked => l10n.pinLocked,
    PinProblem.passwordNeeded => l10n.pinPasswordNeeded,
    PinProblem.offline => l10n.pinOffline,
    PinProblem.other => l10n.authSomethingWrong,
  };
}

final _digitsOnly = [
  FilteringTextInputFormatter.digitsOnly,
  LengthLimitingTextInputFormatter(4),
];

/// Entering one's PIN. Four digits are the whole PIN: no button to press.
class PinEntryField extends StatelessWidget {
  const PinEntryField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.busy,
    required this.onEntered,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool busy;
  final VoidCallback onEntered;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    autofocus: true,
    // Read-only rather than disabled while it checks, so the number keys
    // stay up for another try.
    readOnly: busy,
    obscureText: true,
    keyboardType: TextInputType.number,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 32, letterSpacing: 18),
    inputFormatters: _digitsOnly,
    decoration: InputDecoration(labelText: context.l10n.pinLabel),
    onChanged: (value) {
      if (isFourDigits(value)) onEntered();
    },
  );
}

/// Choosing a PIN: registration, Settings and the dashboard card.
class NewPinField extends StatefulWidget {
  const NewPinField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onSubmitted;

  @override
  State<NewPinField> createState() => _NewPinFieldState();
}

class _NewPinFieldState extends State<NewPinField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TextFormField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _obscure,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      inputFormatters: _digitsOnly,
      decoration: InputDecoration(
        labelText: l10n.pinNewLabel,
        helperText: l10n.pinNewHelp,
        helperMaxLines: 3,
        prefixIcon: const Icon(Icons.pin_outlined),
        suffixIcon: IconButton(
          tooltip: _obscure ? l10n.pinShow : l10n.pinHide,
          icon: Icon(
            _obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
      validator: (value) {
        final pin = value ?? '';
        if (!isFourDigits(pin)) return l10n.pinFourDigits;
        if (isObviousPin(pin)) return l10n.pinTooEasy;
        return null;
      },
    );
  }
}

/// The sign-in page on a device people have used before: tap your name,
/// type 4 digits, and you are in.
class PinSignIn extends StatefulWidget {
  const PinSignIn({
    super.key,
    required this.accounts,
    required this.onUsePassword,
    required this.onPasswordNeeded,
    required this.onForgotten,
  });

  final List<PinAccount> accounts;
  final VoidCallback onUsePassword;

  /// The server wants this person's password once more.
  final ValueChanged<PinAccount> onPasswordNeeded;

  /// Someone was taken off this device.
  final VoidCallback onForgotten;

  @override
  State<PinSignIn> createState() => _PinSignInState();
}

class _PinSignInState extends State<PinSignIn> {
  static const _colors = [
    AppColors.primaryBright,
    AppColors.people,
    AppColors.compliance,
    AppColors.hazards,
    AppColors.projects,
  ];

  final _pin = TextEditingController();
  final _pinFocus = FocusNode();

  /// With one person on the device there is nobody to choose.
  late PinAccount? _account = widget.accounts.length == 1
      ? widget.accounts.single
      : null;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _submit(PinAccount account) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<SessionController>().signInWithPin(account, _pin.text);
    } on AppException catch (e) {
      if (!mounted) return;
      if (e is PinLoginException && e.problem == PinProblem.passwordNeeded) {
        widget.onPasswordNeeded(account);
        return;
      }
      _pin.clear();
      setState(() => _error = localizedPinError(context.l10n, e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_error != null) _pinFocus.requestFocus();
      }
    }
  }

  Future<void> _forget(PinAccount account) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.pinRemoveName(account.name)),
        content: Text(l10n.pinRemoveBody(account.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.pinRemove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<SessionController>().pinLogin.forget(account.uid);
    if (mounted) widget.onForgotten();
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (account == null) ..._names(context) else ..._enterPin(account),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          onPressed: _busy ? null : widget.onUsePassword,
          icon: const Icon(Icons.mail_outline),
          label: Text(context.l10n.pinUsePassword),
        ),
      ],
    );
  }

  List<Widget> _names(BuildContext context) {
    final l10n = context.l10n;
    return [
      Text(l10n.pinWhoAreYou, style: AppTextStyles.titleLarge),
      for (final (index, account) in widget.accounts.indexed)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Material(
            color: _colors[index % _colors.length].withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: _colors[index % _colors.length],
                foregroundColor: AppColors.onColor(
                  _colors[index % _colors.length],
                ),
                child: Text(
                  account.name.trim().isEmpty
                      ? '?'
                      : account.name.trim().characters.first.toUpperCase(),
                ),
              ),
              title: Text(account.name),
              trailing: IconButton(
                tooltip: l10n.pinRemoveName(account.name),
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => _forget(account),
              ),
              onTap: () => setState(() => _account = account),
            ),
          ),
        ),
    ];
  }

  List<Widget> _enterPin(PinAccount account) {
    final l10n = context.l10n;
    final error = _error;
    return [
      Text(
        l10n.pinEnterFor(account.name),
        style: AppTextStyles.titleLarge,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: AppSpacing.md),
      PinEntryField(
        controller: _pin,
        focusNode: _pinFocus,
        busy: _busy,
        onEntered: () => _submit(account),
      ),
      if (_busy) ...[
        const SizedBox(height: AppSpacing.md),
        const LinearProgressIndicator(),
      ],
      if (error != null) ...[
        const SizedBox(height: AppSpacing.md),
        AuthErrorBanner(message: error),
      ],
      if (widget.accounts.length > 1)
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _account = null;
                  _error = null;
                  _pin.clear();
                }),
          child: Text(l10n.pinNotYou),
        )
      else
        TextButton(
          onPressed: _busy ? null : () => _forget(account),
          child: Text(l10n.pinRemoveName(account.name)),
        ),
    ];
  }
}

/// Chooses (or changes) the signed-in person's own PIN. True when saved.
Future<bool> choosePin(BuildContext context) async {
  final session = context.read<SessionController>();
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _ChoosePinDialog(session: session),
  );
  if (saved == true && context.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(context.l10n.pinSaved)));
  }
  return saved ?? false;
}

class _ChoosePinDialog extends StatefulWidget {
  const _ChoosePinDialog({required this.session});

  final SessionController session;

  @override
  State<_ChoosePinDialog> createState() => _ChoosePinDialogState();
}

class _ChoosePinDialogState extends State<_ChoosePinDialog> {
  final _formKey = GlobalKey<FormState>();
  final _pin = TextEditingController();
  final _password = TextEditingController();

  /// Asked only when the server says the last password sign-in is too old.
  bool _askPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.setPin(
        _pin.text,
        password: _askPassword ? _password.text : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        if (!_askPassword &&
            e is PinLoginException &&
            e.problem == PinProblem.passwordNeeded) {
          _askPassword = true;
        } else {
          _error = localizedPinError(context.l10n, e);
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = _error;
    return AlertDialog(
      title: Text(l10n.pinSettingsTitle),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NewPinField(
                controller: _pin,
                enabled: !_busy,
                onSubmitted: _save,
              ),
              if (_askPassword) ...[
                const SizedBox(height: AppSpacing.md),
                Text(l10n.pinConfirmPassword, style: AppTextStyles.bodyMedium),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _password,
                  enabled: !_busy,
                  autofocus: true,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l10n.authPassword,
                    prefixIcon: const Icon(Icons.lock_outline),
                  ),
                  onFieldSubmitted: (_) => _save(),
                  validator: (value) =>
                      (value ?? '').isEmpty ? l10n.authEnterPassword : null,
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: AppSpacing.md),
                AuthErrorBanner(message: error),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.actionSave),
        ),
      ],
    );
  }
}

/// A floating dashboard card for someone with no PIN on this device yet.
/// Closing it is remembered; Settings always offers the same.
class PinPrompt extends StatefulWidget {
  const PinPrompt({super.key});

  @override
  State<PinPrompt> createState() => _PinPromptState();
}

class _PinPromptState extends State<PinPrompt> {
  bool _show = false;

  static String _closedKey(String uid) => 'pin_prompt_closed:$uid';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final session = context.read<SessionController>();
    final uid = session.profile?.uid;
    if (uid == null) return;
    await session.pinChecked;
    if (await session.pinLogin.isSetUpFor(uid)) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(_closedKey(uid)) ?? false) return;
    } on Object {
      // Cannot remember a "no" here — better not to ask each time.
      return;
    }
    if (mounted) setState(() => _show = true);
  }

  Future<void> _close() async {
    final uid = context.read<SessionController>().profile?.uid;
    setState(() => _show = false);
    if (uid == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_closedKey(uid), true);
  }

  Future<void> _choose() async {
    if (await choosePin(context) && mounted) setState(() => _show = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    const color = AppColors.people;
    final l10n = context.l10n;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Material(
          elevation: 8,
          shadowColor: Colors.black54,
          borderRadius: BorderRadius.circular(14),
          color: Theme.of(context).colorScheme.surface,
          child: Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: color.withValues(alpha: 0.6),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.pin_outlined, color: color),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.pinPromptTitle,
                        style: AppTextStyles.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: AppColors.onColor(color),
                          minimumSize: const Size(0, 40),
                        ),
                        onPressed: _choose,
                        icon: const Icon(Icons.pin_outlined, size: 18),
                        label: Text(l10n.pinChoose),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.actionClose,
                  onPressed: _close,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
