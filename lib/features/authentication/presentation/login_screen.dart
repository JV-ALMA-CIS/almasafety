import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../routing/app_routes.dart';
import '../../../core/services/pin_login_service.dart';
import 'auth_error_banner.dart';
import 'pin_widgets.dart';
import '../../../core/widgets/auth_scaffold.dart';

/// Sign-in, two ways: the person's name and 4-digit PIN on a device they
/// have signed in on before, or email and password.
///
/// Users may self-register (see [RegisterScreen]), but registering grants no
/// access: a new account is `pending` until an authorized organizational user
/// approves it and assigns an organization.
///
/// On success this widget does not navigate. [SessionController] observes
/// Firebase auth state, loads the profile, and the router redirects away
/// automatically once the session resolves — to the app if approved, to the
/// pending screen if not.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isSubmitting = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  /// Who can use their PIN on this device.
  List<PinAccount> _pinAccounts = const [];
  bool _usePassword = false;

  @override
  void initState() {
    super.initState();
    _loadPinAccounts();
  }

  Future<void> _loadPinAccounts() async {
    final accounts = await context
        .read<SessionController>()
        .pinLogin
        .accounts();
    if (mounted) setState(() => _pinAccounts = accounts);
  }

  /// This device no longer accepts their PIN: the password brings it back.
  Future<void> _passwordNeeded(PinAccount account) async {
    await context.read<SessionController>().pinLogin.forget(account.uid);
    if (!mounted) return;
    setState(() {
      _usePassword = true;
      _errorMessage = context.l10n.pinPasswordNeeded;
    });
    await _loadPinAccounts();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await context.read<SessionController>().signIn(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
    } on AppException catch (e) {
      // Message is already user-safe; raw Firebase details stay in
      // AppException.cause and are never surfaced here.
      if (!mounted) return;
      setState(() => _errorMessage = localizedAccountError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pinAccounts.isNotEmpty && !_usePassword) {
      return AuthScaffold(
        subtitle: context.l10n.authSignInSubtitle,
        child: PinSignIn(
          // A new page when someone is taken off the device.
          key: ValueKey(_pinAccounts.length),
          accounts: _pinAccounts,
          onUsePassword: () => setState(() => _usePassword = true),
          onPasswordNeeded: _passwordNeeded,
          onForgotten: _loadPinAccounts,
        ),
      );
    }
    return AuthScaffold(
      subtitle: context.l10n.authSignInSubtitle,
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [AutofillHints.email],
              enabled: !_isSubmitting,
              decoration: InputDecoration(
                labelText: context.l10n.authEmail,
                prefixIcon: Icon(Icons.mail_outline),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.l10n.authEnterEmail;
                }
                if (!value.contains('@')) {
                  return context.l10n.authInvalidEmail;
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              enabled: !_isSubmitting,
              decoration: InputDecoration(
                labelText: context.l10n.authPassword,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? context.l10n.authShowPassword
                      : context.l10n.authHidePassword,
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                ),
              ),
              onFieldSubmitted: (_) => _submit(),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.l10n.authEnterPassword;
                }
                return null;
              },
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacing.md),
              AuthErrorBanner(message: _errorMessage!),
            ],
            const SizedBox(height: AppSpacing.lg),
            // Explicit minimum height keeps the primary action at
            // the 48px field-use touch target on every platform.
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submit,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(context.l10n.authSignIn),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_pinAccounts.isNotEmpty)
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() {
                        _usePassword = false;
                        _errorMessage = null;
                      }),
                icon: const Icon(Icons.pin_outlined),
                label: Text(context.l10n.pinUsePin),
              )
            else
              Text(
                context.l10n.pinFirstTimeHint,
                style: AppTextStyles.bodyMedium,
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () => context.go(AppRoutes.register),
              child: Text(context.l10n.authCreateAccount),
            ),
          ],
        ),
      ),
    );
  }
}
