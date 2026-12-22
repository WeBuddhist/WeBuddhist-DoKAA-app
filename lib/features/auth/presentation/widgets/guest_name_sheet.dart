import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/error/error_message_mapper.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/login_failure_text.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Continues as a guest with an account on the backend.
///
/// This device's guest is brought back without a question when it has one.
/// Otherwise the guest is asked for their name ([GuestNameSheet]), which
/// makes them one. Returns true once the guest is signed in.
///
/// [fallBackToLocalGuest]: when the account cannot be had (offline, too
/// many guests from this network, a server error), go on as a guest without
/// an account, as the login page always let people do. Closing the name
/// sheet still stays put.
Future<bool> continueAsGuestAccount(
  BuildContext context,
  WidgetRef ref, {
  required AuthSource source,
  bool fallBackToLocalGuest = false,
}) async {
  final notifier = ref.read(authProvider.notifier);
  // While the guest is being signed in, the login page swaps its buttons
  // for a spinner, so [context] (the button's) is gone by the answer. The
  // app's navigator stays, and the sheet opens on it anyway.
  final host = Navigator.of(context, rootNavigator: true).context;
  // What asked: the login page, or a sign-in drawer the user can close
  // meanwhile. Closed, nothing more is asked.
  final origin = ModalRoute.of(context);
  final failure = await notifier.startGuestAccount(source: source);
  if (failure == null) return true;
  if (!host.mounted || (origin != null && !origin.isActive)) return false;
  if (failure.reason == LoginFailureReason.guestNameRequired) {
    return await GuestNameSheet.show(
          host,
          source: source,
          fallBackToLocalGuest: fallBackToLocalGuest,
        ) ??
        false;
  }
  if (fallBackToLocalGuest && failure.reason != LoginFailureReason.cancelled) {
    await notifier.continueAsGuest(source: source);
    return true;
  }
  final text = loginFailureText(host.l10n, failure.reason);
  if (text != null) {
    ScaffoldMessenger.maybeOf(
      host,
    )?.showSnackBar(SnackBar(content: Text(text)));
  }
  return false;
}

/// Makes sure a guest has said what to call them before others see their name
/// for the first time: on a comment, a chat message or a blessing request.
/// Asks when they skipped it in onboarding; anyone else is not asked. False
/// when they close the sheet instead: nothing is to be sent then, and what
/// they wrote is to stay.
Future<bool> ensureGuestNamed(BuildContext context, WidgetRef ref) async {
  if (!ref.read(guestNeedsNameProvider)) return true;
  await GuestNameSheet.showForGuest(context);
  // Or they signed in from the sheet, and are no guest any more.
  return context.mounted && !ref.read(guestNeedsNameProvider);
}

/// Asks a guest for their name. Pops with true once that is done.
///
/// Without an account yet, the name makes their guest account ([show]). With
/// one, whose name the backend picked, it becomes theirs ([showForGuest]).
class GuestNameSheet extends ConsumerStatefulWidget {
  const GuestNameSheet({
    super.key,
    required this.source,
    this.fallBackToLocalGuest = false,
  }) : hasAccount = false;

  const GuestNameSheet.forGuest({super.key})
    : source = AuthSource.automatic,
      fallBackToLocalGuest = false,
      hasAccount = true;

  final AuthSource source;

  /// The guest has an account; only its name is missing.
  final bool hasAccount;

  /// See [continueAsGuestAccount].
  final bool fallBackToLocalGuest;

  static Future<bool?> show(
    BuildContext context, {
    required AuthSource source,
    bool fallBackToLocalGuest = false,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder:
          (_) => GuestNameSheet(
            source: source,
            fallBackToLocalGuest: fallBackToLocalGuest,
          ),
    );
  }

  static Future<bool?> showForGuest(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => const GuestNameSheet.forGuest(),
    );
  }

  @override
  ConsumerState<GuestNameSheet> createState() => _GuestNameSheetState();
}

class _GuestNameSheetState extends ConsumerState<GuestNameSheet> {
  /// The backend keeps 50 characters of a guest's name.
  static const _maxLength = 50;

  final _controller = TextEditingController();
  bool _submitting = false;
  LoginFailureReason? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = LoginFailureReason.guestNameRequired);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    if (widget.hasAccount) return _saveName(name);
    final notifier = ref.read(authProvider.notifier);
    final failure = await notifier.startGuestAccount(
      name: name,
      source: widget.source,
    );
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
      return;
    }
    if (widget.fallBackToLocalGuest &&
        failure.reason != LoginFailureReason.guestNameRequired) {
      // Closed first: becoming a guest moves the login page away, and the
      // sheet with it.
      Navigator.of(context).pop(true);
      await notifier.continueAsGuest(source: widget.source);
      return;
    }
    setState(() {
      _submitting = false;
      _error = failure.reason;
    });
  }

  Future<void> _saveName(String name) async {
    final notifier = ref.read(userProvider.notifier);
    // What else the profile has is sent back with the name, so it has to be
    // there.
    if (ref.read(userProvider).user == null) await notifier.refreshUser();
    if (!mounted) return;
    final user = ref.read(userProvider).user;
    final error =
        user == null
            ? ''
            : await notifier.saveProfile(
              displayName: name,
              aboutMe: user.aboutMe,
              avatarUrl: user.avatarUrl,
            );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error =
          ErrorMessageMapper.isNetworkError(error)
              ? LoginFailureReason.network
              : LoginFailureReason.unknown;
    });
  }

  /// Signing in instead: their account has a name.
  Future<void> _logIn() async {
    await LoginDrawer.show(
      context,
      ref,
      useRootNavigator: true,
      feature: 'guest_name',
      offersGuest: false,
    );
    if (mounted && !ref.read(guestNeedsNameProvider)) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final error = _error;
    final errorText = error == null ? null : loginFailureText(l10n, error);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.guest_name_title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              widget.hasAccount
                  ? l10n.onboarding_profile_subtitle
                  : l10n.guest_name_subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !_submitting,
              maxLength: _maxLength,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: l10n.guest_name_hint,
                errorText: errorText,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child:
                  _submitting
                      ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : Text(l10n.onboarding_continue),
            ),
            if (widget.hasAccount) ...[
              const SizedBox(height: 8),
              Center(
                child: OnboardingTextButton(
                  prefix: l10n.onboarding_have_account,
                  label: l10n.onboarding_log_in,
                  onPressed: _submitting ? null : _logIn,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
