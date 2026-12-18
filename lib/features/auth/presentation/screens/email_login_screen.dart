import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/login_failure_text.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_form_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether [email] looks like an address: something, an @, and a domain with
/// a dot. The backend checks nothing, so this keeps typos out.
bool isPlausibleEmail(String email) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim());

/// The password lengths the backend takes for a new password.
const emailPasswordMinLength = 8;
const emailPasswordMaxLength = 20;

enum EmailLoginMode { signIn, register, resetPassword }

/// Email and password sign-in, for people without a Google, Apple or phone
/// sign-in. It is the website's account: one made here signs in there too,
/// and the other way round. A new account works at once; like the website,
/// the email is not verified first.
class EmailLoginScreen extends ConsumerStatefulWidget {
  const EmailLoginScreen({
    super.key,
    required this.source,
    this.initialMode = EmailLoginMode.signIn,
  });

  /// Where the login started, for analytics.
  final AuthSource source;

  final EmailLoginMode initialMode;

  /// Opens above everything, including the login drawer's sheet.
  static Future<void> open(BuildContext context, {required AuthSource source}) {
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'email_login'),
        builder: (_) => EmailLoginScreen(source: source),
      ),
    );
  }

  @override
  ConsumerState<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends ConsumerState<EmailLoginScreen>
    with CloseWhenSignedIn {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  late EmailLoginMode _mode = widget.initialMode;
  bool _busy = false;
  bool _showPassword = false;

  String? _nameError;
  String? _lastNameError;
  String? _emailError;
  String? _passwordError;
  String? _confirmError;
  LoginFailureReason? _error;

  /// The email a reset link was asked for; the screen then says so.
  String? _resetSentTo;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  void _switchTo(EmailLoginMode mode) {
    setState(() {
      _mode = mode;
      _nameError = null;
      _lastNameError = null;
      _confirmError = null;
      _emailError = null;
      _passwordError = null;
      _error = null;
      _resetSentTo = null;
    });
  }

  void _clearErrors() {
    if (_nameError == null &&
        _lastNameError == null &&
        _emailError == null &&
        _passwordError == null &&
        _confirmError == null &&
        _error == null) {
      return;
    }
    setState(() {
      _nameError = null;
      _lastNameError = null;
      _confirmError = null;
      _emailError = null;
      _passwordError = null;
      _error = null;
    });
  }

  /// Checks the fields of the current mode; true when they can be sent.
  bool _validate() {
    final l10n = context.l10n;
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    String? nameError;
    String? lastNameError;
    String? passwordError;
    String? confirmError;
    final emailError =
        isPlausibleEmail(email) ? null : l10n.email_login_error_invalid_email;
    switch (_mode) {
      case EmailLoginMode.signIn:
        if (password.isEmpty) {
          passwordError = l10n.email_login_error_password_required;
        }
      case EmailLoginMode.register:
        if (_firstNameController.text.trim().isEmpty) {
          nameError = l10n.email_login_error_name_required;
        }
        // The website asks for both names, and so does this.
        if (_lastNameController.text.trim().isEmpty) {
          lastNameError = l10n.email_login_error_last_name_required;
        }
        if (password.length < emailPasswordMinLength ||
            password.length > emailPasswordMaxLength) {
          passwordError = l10n.email_login_password_length;
        }
        if (_confirmController.text != password) {
          confirmError = l10n.email_login_error_passwords_differ;
        }
      case EmailLoginMode.resetPassword:
        break;
    }
    setState(() {
      _nameError = nameError;
      _lastNameError = lastNameError;
      _emailError = emailError;
      _passwordError = passwordError;
      _confirmError = confirmError;
      _error = null;
    });
    return nameError == null &&
        lastNameError == null &&
        emailError == null &&
        passwordError == null &&
        confirmError == null;
  }

  Future<void> _submit() async {
    if (_busy || !_validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final auth = ref.read(authProvider.notifier);
    final email = _emailController.text.trim();
    final LoginFailure? failure;
    switch (_mode) {
      case EmailLoginMode.signIn:
        failure = await auth.loginWithEmail(
          email: email,
          password: _passwordController.text,
          source: widget.source,
        );
      case EmailLoginMode.register:
        failure = await auth.registerWithEmail(
          firstName: _firstNameController.text.trim(),
          lastName: _lastNameController.text.trim(),
          email: email,
          password: _passwordController.text,
          source: widget.source,
        );
      case EmailLoginMode.resetPassword:
        failure = await auth.requestPasswordReset(
          email,
          source: widget.source,
        );
        if (!mounted) return;
        setState(() {
          _busy = false;
          if (failure == null) {
            _resetSentTo = email;
          } else {
            _error = failure.reason;
          }
        });
        return;
    }
    if (!mounted) return;
    // Signed in: the screen is closing, keep the spinner until it does.
    if (failure == null) return;
    setState(() {
      _busy = false;
      _error = failure!.reason;
    });
  }

  @override
  Widget build(BuildContext context) {
    closeWhenSignedIn();
    // No leaving while a request is out: the answer would still arrive, and
    // could sign in someone who thought they had backed out.
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: switch (_mode) {
                  EmailLoginMode.signIn ||
                  EmailLoginMode.register => _accountForm(context),
                  EmailLoginMode.resetPassword => _resetForm(context),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _accountForm(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final registering = _mode == EmailLoginMode.register;
    final error = _error == null ? null : loginFailureText(l10n, _error!);
    return [
      LoginFormHeader(
        title: registering ? l10n.email_register_title : l10n.email_login_title,
        subtitle:
            registering
                ? l10n.email_register_subtitle
                : l10n.email_login_subtitle,
      ),
      const SizedBox(height: 32),
      if (registering) ...[
        TextField(
          key: const Key('email_login_first_name'),
          controller: _firstNameController,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.givenName],
          style: theme.textTheme.titleMedium,
          onChanged: (_) => _clearErrors(),
          decoration: loginFieldDecoration(
            context,
            hintText: l10n.email_login_first_name_hint,
            errorText: _nameError,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('email_login_last_name'),
          controller: _lastNameController,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.familyName],
          style: theme.textTheme.titleMedium,
          onChanged: (_) => _clearErrors(),
          decoration: loginFieldDecoration(
            context,
            hintText: l10n.email_login_last_name_hint,
            errorText: _lastNameError,
          ),
        ),
        const SizedBox(height: 12),
      ],
      _emailField(context, next: true),
      const SizedBox(height: 12),
      TextField(
        key: const Key('email_login_password'),
        controller: _passwordController,
        focusNode: _passwordFocus,
        enabled: !_busy,
        obscureText: !_showPassword,
        enableSuggestions: false,
        autocorrect: false,
        textInputAction:
            registering ? TextInputAction.next : TextInputAction.done,
        autofillHints: [
          registering ? AutofillHints.newPassword : AutofillHints.password,
        ],
        inputFormatters: [
          // Longer is refused by the backend; not cut short when signing in,
          // where an older password is checked as it is.
          if (registering)
            LengthLimitingTextInputFormatter(emailPasswordMaxLength),
        ],
        style: theme.textTheme.titleMedium,
        onChanged: (_) => _clearErrors(),
        onSubmitted:
            (_) => registering ? _confirmFocus.requestFocus() : _submit(),
        decoration: loginFieldDecoration(
          context,
          hintText: l10n.email_login_password_hint,
          errorText: _passwordError,
        ).copyWith(
          helperText: registering ? l10n.email_login_password_length : null,
          suffixIcon: IconButton(
            tooltip:
                _showPassword
                    ? l10n.email_login_hide_password
                    : l10n.email_login_show_password,
            icon: Icon(
              _showPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
      ),
      if (registering) ...[
        const SizedBox(height: 12),
        TextField(
          key: const Key('email_login_confirm_password'),
          controller: _confirmController,
          focusNode: _confirmFocus,
          enabled: !_busy,
          obscureText: !_showPassword,
          enableSuggestions: false,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          inputFormatters: [
            LengthLimitingTextInputFormatter(emailPasswordMaxLength),
          ],
          style: theme.textTheme.titleMedium,
          onChanged: (_) => _clearErrors(),
          onSubmitted: (_) => _submit(),
          decoration: loginFieldDecoration(
            context,
            hintText: l10n.email_login_confirm_password_hint,
            errorText: _confirmError,
          ),
        ),
      ],
      if (!registering)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed:
                _busy ? null : () => _switchTo(EmailLoginMode.resetPassword),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
            ),
            child: Text(l10n.email_login_forgot_password),
          ),
        )
      else
        const SizedBox(height: 16),
      if (error != null) _ErrorLine(text: error),
      const SizedBox(height: 8),
      LoginFormButton(
        label:
            registering
                ? l10n.email_login_create_account
                : l10n.email_login_sign_in,
        busy: _busy,
        onPressed: _submit,
      ),
      const SizedBox(height: 8),
      Center(
        child: TextButton(
          key: const Key('email_login_switch_mode'),
          onPressed:
              _busy
                  ? null
                  : () => _switchTo(
                    registering
                        ? EmailLoginMode.signIn
                        : EmailLoginMode.register,
                  ),
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.onSurface,
          ),
          child: Text(
            registering
                ? l10n.email_login_have_account
                : l10n.email_login_no_account,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ];
  }

  List<Widget> _resetForm(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final sentTo = _resetSentTo;
    // A failure with no particular reason is about the link, not a sign-in.
    final error = switch (_error) {
      null => null,
      LoginFailureReason.unknown ||
      LoginFailureReason.notConfigured => l10n.email_reset_error_generic,
      final reason => loginFailureText(l10n, reason),
    };
    return [
      LoginFormHeader(
        title: l10n.email_reset_title,
        subtitle:
            sentTo == null
                ? l10n.email_reset_subtitle
                : l10n.email_reset_sent(sentTo),
      ),
      const SizedBox(height: 32),
      if (sentTo == null) ...[
        _emailField(context, next: false),
        const SizedBox(height: 16),
        if (error != null) _ErrorLine(text: error),
        const SizedBox(height: 8),
        LoginFormButton(
          label: l10n.email_reset_send,
          busy: _busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 8),
      ],
      Center(
        child: TextButton(
          onPressed: _busy ? null : () => _switchTo(EmailLoginMode.signIn),
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.onSurface,
          ),
          child: Text(l10n.email_reset_back),
        ),
      ),
    ];
  }

  Widget _emailField(BuildContext context, {required bool next}) {
    final theme = Theme.of(context);
    return TextField(
      key: const Key('email_login_email'),
      controller: _emailController,
      enabled: !_busy,
      autofocus: _mode == EmailLoginMode.signIn,
      keyboardType: TextInputType.emailAddress,
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: next ? TextInputAction.next : TextInputAction.done,
      autofillHints: const [AutofillHints.email],
      inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
      style: theme.textTheme.titleMedium,
      onChanged: (_) => _clearErrors(),
      onSubmitted: (_) => next ? _passwordFocus.requestFocus() : _submit(),
      decoration: loginFieldDecoration(
        context,
        hintText: context.l10n.email_login_email_hint,
        errorText: _emailError,
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}
