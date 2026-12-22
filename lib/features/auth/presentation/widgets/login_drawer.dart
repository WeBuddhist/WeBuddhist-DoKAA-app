import 'package:flutter_pecha/core/brand/brand_logo.dart';
import 'package:flutter_pecha/core/platform/platform_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:go_router/go_router.dart';
import 'apple_button_colors.dart';
import 'guest_name_sheet.dart';
import 'login_form_widgets.dart';
import 'social_login_button.dart';

/// Modern bottom sheet drawer for guest user login
class LoginDrawer extends ConsumerStatefulWidget {
  const LoginDrawer({
    super.key,
    required this.feature,
    this.offersGuest = true,
  });

  /// What asked for login, carried on the login prompt events.
  final String feature;

  /// False leaves out "explore as guest" where the person is a guest anyway.
  final bool offersGuest;

  /// Show the login drawer as a bottom sheet
  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    bool useRootNavigator = false,
    String? feature,
    bool offersGuest = true,
  }) => showOver(
    context,
    useRootNavigator: useRootNavigator,
    feature: feature,
    offersGuest: offersGuest,
  );

  /// [show] for code without a [WidgetRef], such as a network callback.
  static Future<void> showOver(
    BuildContext context, {
    bool useRootNavigator = false,
    String? feature,
    bool offersGuest = true,
  }) {
    final promptFeature = feature ?? _featureOf(context);
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: useRootNavigator,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      enableDrag: true,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder:
          (context) =>
              LoginDrawer(feature: promptFeature, offersGuest: offersGuest),
    );
  }

  /// Names the current screen so no call site has to pass a feature.
  static String _featureOf(BuildContext context) {
    final routeName = ModalRoute.of(context)?.settings.name;
    if (routeName != null && routeName.isNotEmpty) return routeName;
    return GoRouter.maybeOf(context)?.state.name ?? 'unknown';
  }

  @override
  ConsumerState<LoginDrawer> createState() => _LoginDrawerState();
}

class _LoginDrawerState extends ConsumerState<LoginDrawer>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late final AuthAnalytics _analytics;
  bool _loggedIn = false;

  /// A sign-in button in this drawer was tapped. Google and Apple then run in
  /// place and phone sign-in opens its own screen, so the auth state cannot
  /// say this for all three; the buttons do.
  bool _loginAttempted = false;

  void _markLoginAttempted() => _loginAttempted = true;

  Future<void> _continueAsGuest() async {
    _markLoginAttempted();
    final signedIn = await continueAsGuestAccount(
      context,
      ref,
      source: AuthSource.loginDrawer,
    );
    if (!signedIn || !mounted) return;
    _loggedIn = true;
    Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    _analytics = ref.read(authAnalyticsProvider);
    _analytics.loginPromptShown(feature: widget.feature);
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );

    _animationController.forward();
  }

  @override
  void dispose() {
    // Closed by drag, barrier or back. login_attempted says whether the person
    // tried to sign in first (and cancelled or failed) or left without trying.
    if (!_loggedIn) {
      _analytics.loginPromptDismissed(
        feature: widget.feature,
        loginAttempted: _loginAttempted,
      );
    }
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    // Apple sign-in: on iOS, and on web through Firebase's popup.
    final showApple = PlatformInfo.isIOS || PlatformInfo.isWeb;
    final l10n = context.l10n;
    final apple = AppleButtonColors.of(context);

    // Auto-close when user successfully authenticates. A guest account is
    // not enough: such a guest opens this drawer to sign in.
    if (authState.hasFullAccount) {
      _loggedIn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop();
        }
      });
    }

    return FadeTransition(
      opacity: _fadeAnimation,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
        ),
        child: SafeArea(
          // The sheet is isScrollControlled, so it must cap its own height and
          // scroll: at large text scales the logo, copy and three sign-in
          // buttons can otherwise exceed the screen and overflow.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.9,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Drag handle
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 24),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    // App logo
                    const BrandLogo(height: 80, width: 80),
                    const SizedBox(height: 24),
                    // Title
                    Text(
                      l10n.auth_drawer_title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    // Subtitle
                    Text(
                      l10n.auth_drawer_subtitle,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    // Sign-in buttons
                    if (authState.isLoading || authState.isSigningIn)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: CircularProgressIndicator(),
                      )
                    else
                      Column(
                        children: [
                          LoginErrorText(reason: authState.loginError),
                          SizedBox(
                            width: double.infinity,
                            child: SocialLoginButton(
                              connection: 'google',
                              icon: Icons.g_mobiledata,
                              iconColor: Colors.black,
                              label: l10n.continueWithGoogle,
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              iconWidget: Image.asset(
                                'assets/images/google-icon.png',
                                width: 20,
                                height: 20,
                              ),
                              isBorder: true,
                              source: AuthSource.loginDrawer,
                              onStarted: _markLoginAttempted,
                            ),
                          ),
                          if (showApple) ...[
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: SocialLoginButton(
                                connection: 'apple',
                                icon: Icons.apple,
                                iconColor: apple.foreground,
                                label: l10n.continueWithApple,
                                backgroundColor: apple.background,
                                foregroundColor: apple.foreground,
                                iconWidget: Icon(
                                  Icons.apple,
                                  color: apple.foreground,
                                  size: 24,
                                ),
                                source: AuthSource.loginDrawer,
                                onStarted: _markLoginAttempted,
                              ),
                            ),
                          ],
                          // Web preview: phone sign-in needs a reCAPTCHA
                          // flow it doesn't have.
                          if (!PlatformInfo.isWeb) ...[
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: SocialLoginButton(
                                connection: 'sms',
                                icon: Icons.phone_android,
                                iconColor: Colors.black,
                                label: l10n.continueWithPhone,
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                iconWidget: const Icon(
                                  Icons.phone_android,
                                  color: Colors.black,
                                  size: 20,
                                ),
                                isBorder: true,
                                source: AuthSource.loginDrawer,
                                onStarted: _markLoginAttempted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: SocialLoginButton(
                              connection: AuthNotifier.emailConnection,
                              icon: Icons.mail_outline,
                              iconColor: Colors.black,
                              label: l10n.continueWithEmail,
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              iconWidget: const Icon(
                                Icons.mail_outline,
                                color: Colors.black,
                                size: 20,
                              ),
                              isBorder: true,
                              source: AuthSource.loginDrawer,
                              onStarted: _markLoginAttempted,
                            ),
                          ),
                          // Signed out, or a guest without an account: a
                          // guest account does what was asked, no sign-in.
                          if (widget.offersGuest && !authState.hasSession) ...[
                            const SizedBox(height: 16),
                            TextButton(
                              onPressed: _continueAsGuest,
                              child: Text(l10n.exploreAsGuest),
                            ),
                          ],
                        ],
                      ),
                    SizedBox(height: MediaQuery.of(context).viewInsets.bottom),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
