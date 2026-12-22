import 'package:flutter_pecha/core/platform/platform_info.dart';
import 'dart:async';

import 'package:flutter_pecha/core/analytics/clarity/clarity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/last_sign_in_method_provider.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/start_sign_in.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/apple_button_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_form_widgets.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_pecha/shared/widgets/main_tab_app_bar.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_days_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_uploads_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/use_case_providers.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_stats_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_traditions_provider.dart';
import 'package:flutter_pecha/features/more/presentation/utils/me_analytics.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_links_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_log_in_button.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_practice_section.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_practice_section_skeleton.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_profile_header.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final localizations = AppLocalizations.of(context)!;
    final isSignedIn = authState.isLoggedIn && !authState.isGuest;
    final username =
        isSignedIn
            ? ref.watch(userProvider.select((s) => s.user?.username))?.trim()
            : null;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: MainTabAppBar(
        // Signed-in users see their username, like Instagram; others see "Me".
        titleWidget:
            (username != null && username.isNotEmpty)
                ? ClarityMask(
                  child: Text(
                    username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    strutStyle: context.tibetanStrutStyle(
                      getLocalizedFontSize(AppTextSize.titleLarge),
                      compact: true,
                    ),
                    style: MainTabAppBar.titleStyle(context),
                  ),
                )
                : MainTabAppBar.buildTitle(context, localizations.nav_me),
        actions: [
          IconButton(
            icon: Icon(
              AppAssets.settings,
              size: 24,
              color: Theme.of(context).iconTheme.color,
            ),
            onPressed: () {
              ref.read(meAnalyticsProvider).itemTapped(MeItem.settings);
              context.push('/home/settings');
            },
          ),
          // Lines the gear up with the page's 20 px edge.
          const SizedBox(width: 8),
        ],
      ),
      body: isSignedIn ? const _LoggedInProfile() : const _GuestView(),
    );
  }
}

class _LoggedInProfile extends ConsumerStatefulWidget {
  const _LoggedInProfile();

  @override
  ConsumerState<_LoggedInProfile> createState() => _LoggedInProfileState();
}

class _LoggedInProfileState extends ConsumerState<_LoggedInProfile>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The day may have changed since the app was left.
      setState(() {});
      unawaited(_refresh());
    }
  }

  /// The stats first: asking for them is what records today on the server.
  /// Asked at the same time, the days can come back without today; the page
  /// asks for them as it opens, so that request must not stand in for this one.
  Future<void> _refresh() async {
    if (ref.read(userTraditionsProvider).hasError) {
      ref.invalidate(userTraditionsProvider);
    }
    final repository = ref.read(userStatsRepositoryProvider);
    await repository.refreshUserStats();
    await repository
        .practiceDaysSource(year: DateTime.now().year)
        .refreshAnew();
  }

  Future<void> _refreshAfterPractice() async {
    if (!mounted) return;
    await ref.read(settlePracticeUploadsProvider)();
    if (mounted) await _refresh();
  }

  void _refreshCounts() {
    if (!mounted) return;
    unawaited(ref.read(userStatsRepositoryProvider).refreshUserStats());
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider).user;
    final today = DateUtils.dateOnly(DateTime.now());
    final statsAsync = ref.watch(userStatsFutureProvider);
    final daysAsync = ref.watch(practiceDaysProvider(today.year));
    final traditions =
        ref.watch(userTraditionsProvider).valueOrNull ?? const [];

    if (user == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final stats = statsAsync.valueOrNull?.fold((_) => null, (stats) => stats);
    // The days are not waited for: the month joins the card when they arrive.
    final isLoading = statsAsync.isLoading && !statsAsync.hasValue;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MeProfileHeader(
                    user: user,
                    traditions: [
                      for (final tradition in traditions)
                        traditionLabel(
                          context.l10n,
                          tradition.traditionCode,
                          serverName: tradition.traditionName,
                        ),
                    ],
                    onEditProfile: () {
                      ref
                          .read(meAnalyticsProvider)
                          .itemTapped(MeItem.editProfile);
                      context.push(AppRoutes.profile);
                    },
                  ),
                  const MeLogInButton(),
                  if (isLoading)
                    const MePracticeSectionSkeleton()
                  else if (stats != null)
                    MePracticeSection(
                      stats: stats,
                      days: daysAsync.valueOrNull?.fold(
                        (_) => null,
                        (days) => days,
                      ),
                      today: today,
                      onPracticeClosed: _refreshAfterPractice,
                    )
                  else
                    // Zeros would read as a lost streak.
                    ErrorStateWidget(
                      error:
                          statsAsync.error ??
                          statsAsync.requireValue.fold(
                            (failure) => failure,
                            (_) => StateError('No stats'),
                          ),
                      onRetry: _refresh,
                    ),
                  // These open without the stats, only without their counts.
                  MeLinksCard(stats: stats, onListClosed: _refreshCounts),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GuestView extends ConsumerWidget {
  const _GuestView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    void startLogin(String connection) {
      startSignIn(
        context,
        ref,
        connection: connection,
        source: AuthSource.meScreen,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final apple = AppleButtonColors.of(context);
    // Apple sign-in: on iOS, and on web through Firebase's popup.
    final showApple = PlatformInfo.isIOS || PlatformInfo.isWeb;
    final lastUsed = ref.watch(lastSignInMethodProvider);

    final localizations = AppLocalizations.of(context)!;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: ConstrainedBox(
            // Keeps the column vertically centred when it fits, and lets it
            // scroll instead of overflowing on short screens or at large text
            // scales, where three sign-in buttons no longer fit.
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 52,
                  backgroundColor: AppColors.grey300,
                  child: Icon(
                    AppAssets.profile,
                    size: 44,
                    color: AppColors.grey600,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  localizations.me_guest_headline,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 34,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  localizations.me_guest_subtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppColors.grey600),
                ),
                const SizedBox(height: 40),
                if (authState.isLoading || authState.isSigningIn)
                  const SizedBox(
                    height: 52,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  LoginErrorText(reason: authState.loginError),
                  _SocialButton(
                    lastUsed: isLastUsedConnection(lastUsed, 'google'),
                    onTap: () => startLogin('google'),
                    backgroundColor: isDark ? AppColors.cardDark : Colors.white,
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                    borderColor:
                        isDark ? AppColors.cardBorderDark : AppColors.grey300,
                    label: localizations.continueWithGoogle,
                    icon: Image.asset(
                      AppAssets.googleIcon,
                      width: 23,
                      height: 23,
                    ),
                  ),
                  if (showApple) ...[
                    const SizedBox(height: 14),
                    _SocialButton(
                      lastUsed: isLastUsedConnection(lastUsed, 'apple'),
                      onTap: () => startLogin('apple'),
                      backgroundColor: apple.background,
                      foregroundColor: apple.foreground,
                      borderColor: Colors.transparent,
                      label: localizations.continueWithApple,
                      icon: Icon(
                        AppAssets.apple,
                        color: apple.foreground,
                        size: 30,
                      ),
                    ),
                  ],
                  // Web: phone sign-in needs a reCAPTCHA flow it doesn't have.
                  if (!PlatformInfo.isWeb) ...[
                    const SizedBox(height: 14),
                    _SocialButton(
                      lastUsed: isLastUsedConnection(lastUsed, 'sms'),
                      onTap: () => startLogin('sms'),
                      backgroundColor:
                          isDark ? AppColors.cardDark : Colors.white,
                      foregroundColor: isDark ? Colors.white : Colors.black87,
                      borderColor:
                          isDark ? AppColors.cardBorderDark : AppColors.grey300,
                      label: localizations.continueWithPhone,
                      icon: Icon(
                        Icons.phone_android,
                        color: isDark ? Colors.white : Colors.black87,
                        size: 23,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _SocialButton(
                    lastUsed: isLastUsedConnection(
                      lastUsed,
                      AuthNotifier.emailConnection,
                    ),
                    onTap: () => startLogin(AuthNotifier.emailConnection),
                    backgroundColor: isDark ? AppColors.cardDark : Colors.white,
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                    borderColor:
                        isDark ? AppColors.cardBorderDark : AppColors.grey300,
                    label: localizations.continueWithEmail,
                    icon: Icon(
                      Icons.mail_outline,
                      color: isDark ? Colors.white : Colors.black87,
                      size: 23,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.onTap,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
    required this.label,
    required this.icon,
    this.lastUsed = false,
  });

  /// Whether this phone last signed in with this method.
  final bool lastUsed;
  final VoidCallback onTap;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
  final String label;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    return LastUsedTag(show: lastUsed, child: _button());
  }

  Widget _button() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          side: BorderSide(color: borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: foregroundColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
