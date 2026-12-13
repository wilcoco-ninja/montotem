import 'package:go_router/go_router.dart';

import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/core/router/session_restore_error_screen.dart';
import 'package:montotem/features/auth/presentation/email_otp_verify_screen.dart';
import 'package:montotem/features/auth/presentation/otp_verify_screen.dart';
import 'package:montotem/features/auth/presentation/password_setup_screen.dart';
import 'package:montotem/features/auth/presentation/phone_entry_screen.dart';
import 'package:montotem/features/auth/presentation/politique_confidentialite_screen.dart';
import 'package:montotem/features/auth/presentation/quick_signup_screen.dart';

final List<RouteBase> sharedRoutes = [
  GoRoute(
    path: RouteGuard.routeVerificationIndisponible,
    builder: (_, _) => const SessionRestoreErrorScreen(
      onRetry: AppRouter.retrySessionRestore,
    ),
  ),
  GoRoute(
    path: '/confidentialite',
    builder: (_, _) => const PolitiqueConfidentialiteScreen(),
  ),
  GoRoute(
    path: '/forgot-password',
    builder: (_, _) => const PasswordSetupScreen(isReset: true),
  ),
  GoRoute(
    path: '/register/phone',
    builder: (_, s) => PhoneEntryScreen(role: s.uri.queryParameters['role']),
  ),
  GoRoute(
    path: '/register/verify-phone',
    builder: (_, s) => OtpVerifyScreen(
      phone: s.extra as String? ?? s.uri.queryParameters['phone'] ?? '',
      role: s.uri.queryParameters['role'],
    ),
  ),
  GoRoute(
    path: '/register/signup',
    builder: (_, s) =>
        QuickSignupScreen(role: s.uri.queryParameters['role']),
  ),
  GoRoute(
    path: '/register/password',
    builder: (_, _) => const PasswordSetupScreen(),
  ),
  GoRoute(
    path: '/register/verify/email',
    builder: (_, s) => EmailOtpVerifyScreen(
      email: s.uri.queryParameters['email'] ?? '',
      pendingDestination: null,
    ),
  ),
];
