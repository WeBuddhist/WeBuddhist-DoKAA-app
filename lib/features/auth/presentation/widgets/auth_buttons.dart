// Widget for authentication buttons (social logins, guest login)
import 'package:flutter_pecha/core/platform/platform_info.dart';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/apple_button_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/guest_name_sheet.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_form_widgets.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/social_login_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AuthButtons extends ConsumerWidget {
  const AuthButtons({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Apple sign-in: on iOS, and on web through Firebase's popup.
    final showApple = PlatformInfo.isIOS || PlatformInfo.isWeb;
    final l10n = context.l10n;
    final loginError = ref.watch(authProvider.select((s) => s.loginError));
    final apple = AppleButtonColors.of(context);

    return Column(
      children: [
        LoginErrorText(reason: loginError),
        if (showApple) ...[
          SocialLoginButton(
            connection: 'apple',
            icon: Icons.apple,
            iconColor: apple.foreground,
            label: l10n.continueWithApple,
            backgroundColor: apple.background,
            foregroundColor: apple.foreground,
            iconWidget: Icon(Icons.apple, color: apple.foreground, size: 24),
            source: AuthSource.loginPage,
          ),
          const SizedBox(height: 12),
        ],
        SocialLoginButton(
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
          source: AuthSource.loginPage,
        ),
        // Web preview: phone sign-in needs a reCAPTCHA flow it doesn't have.
        if (!PlatformInfo.isWeb) ...[
          const SizedBox(height: 12),
          SocialLoginButton(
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
            source: AuthSource.loginPage,
          ),
        ],
        // For anyone without Google, Apple or a phone sign-in.
        const SizedBox(height: 12),
        SocialLoginButton(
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
          source: AuthSource.loginPage,
        ),
        const SizedBox(height: 24),
        TextButton(
          onPressed:
              () => continueAsGuestAccount(
                context,
                ref,
                source: AuthSource.loginPage,
                fallBackToLocalGuest: true,
              ),
          child: Text(
            l10n.exploreAsGuest,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
