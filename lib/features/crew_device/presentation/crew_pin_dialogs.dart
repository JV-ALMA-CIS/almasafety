import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/pin_login_service.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../authentication/presentation/pin_widgets.dart';
import '../data/crew_device_service.dart';

/// Asks [member] for their PIN. Null when cancelled; a null session means
/// they must choose a new PIN first.
Future<({CrewSession? session})?> enterCrewPin(
  BuildContext context,
  CrewDeviceService service, {
  required String organizationId,
  required String siteId,
  required CrewMember member,
}) => showDialog(
  context: context,
  builder: (_) => _EnterPinDialog(
    member: member,
    open: (pin) => service.open(
      organizationId: organizationId,
      siteId: siteId,
      workerUid: member.uid,
      pin: pin,
    ),
  ),
);

class _EnterPinDialog extends StatefulWidget {
  const _EnterPinDialog({required this.member, required this.open});

  final CrewMember member;
  final Future<CrewSession> Function(String pin) open;

  @override
  State<_EnterPinDialog> createState() => _EnterPinDialogState();
}

class _EnterPinDialogState extends State<_EnterPinDialog> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await widget.open(_pin.text);
      if (mounted) Navigator.of(context).pop((session: session));
    } on AppException catch (e) {
      if (!mounted) return;
      final problem = e is PinLoginException ? e.problem : null;
      if (problem == PinProblem.passwordNeeded) {
        Navigator.of(context).pop((session: null));
        return;
      }
      _pin.clear();
      setState(() {
        _busy = false;
        _error = problem == PinProblem.locked
            ? context.l10n.crewPinLocked
            : localizedPinError(context.l10n, e);
      });
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.pinEnterFor(widget.member.name)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PinEntryField(
            controller: _pin,
            focusNode: _focus,
            busy: _busy,
            onEntered: _submit,
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            AuthErrorBanner(message: _error!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        // Forgotten: a new one, with their own password.
        TextButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).pop((session: null)),
          child: Text(l10n.crewForgotPin),
        ),
      ],
    );
  }
}

/// [member] chooses their PIN, once, with their own email and password.
/// True when saved, null when cancelled.
Future<bool?> chooseCrewPin(
  BuildContext context,
  CrewDeviceService service,
  CrewMember member,
) => showDialog<bool>(
  context: context,
  builder: (_) => _ChooseCrewPinDialog(service: service, member: member),
);

class _ChooseCrewPinDialog extends StatefulWidget {
  const _ChooseCrewPinDialog({required this.service, required this.member});

  final CrewDeviceService service;
  final CrewMember member;

  @override
  State<_ChooseCrewPinDialog> createState() => _ChooseCrewPinDialogState();
}

class _ChooseCrewPinDialogState extends State<_ChooseCrewPinDialog> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.choosePin(
        workerUid: widget.member.uid,
        email: _email.text.trim(),
        password: _password.text,
        pin: _pin.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is NetworkException
            ? context.l10n.pinOffline
            : context.l10n.crewSignInFailed(widget.member.name);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.crewChoosePinTitle(widget.member.name)),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.crewChoosePinBody, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.authEmail,
                prefixIcon: const Icon(Icons.mail_outline),
              ),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? l10n.authEnterEmail : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              decoration: InputDecoration(
                labelText: l10n.authPassword,
                prefixIcon: const Icon(Icons.lock_outline),
              ),
              validator: (value) =>
                  (value ?? '').isEmpty ? l10n.authEnterPassword : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            NewPinField(controller: _pin, enabled: !_busy, onSubmitted: _save),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              AuthErrorBanner(message: _error!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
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
