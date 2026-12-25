import 'package:go_router/go_router.dart';

import 'package:montotem/features/provider_account/presentation/provider_identity_screen.dart';
import 'package:montotem/features/provider_account/presentation/provider_wallet_screen.dart';

final List<RouteBase> providerAccountRoutes = [
  GoRoute(
    path: '/provider/identity',
    builder: (_, _) => const ProviderIdentityScreen(),
  ),
  GoRoute(
    path: '/provider/wallet',
    builder: (_, _) => const ProviderWalletScreen(),
  ),
];
