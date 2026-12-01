// Garde de session du poste admin (R7-F, flavor admin).
//
// Session courte : déconnexion automatique après inactivité, délai lu dans
// app_config ('admin.session.inactivite_min', défaut 15 minutes). Aucune
// décision de sécurité côté client : la vraie porte reste côté serveur
// (aal2 / admin_peut_partenaires) — cette garde limite juste la fenêtre
// d'exposition d'une console laissée ouverte.
//
// Usage : envelopper chaque écran /admin/* (hors /admin/login) dans le router.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/router/app_router.dart';

class AdminSessionGarde extends StatefulWidget {
  const AdminSessionGarde({super.key, required this.child});

  final Widget child;

  @override
  State<AdminSessionGarde> createState() => _AdminSessionGardeState();
}

class _AdminSessionGardeState extends State<AdminSessionGarde> {
  static const Duration _delaiDefaut = Duration(minutes: 15);

  Timer? _minuteur;
  Duration _delai = _delaiDefaut;
  bool _deconnexionEnCours = false;

  @override
  void initState() {
    super.initState();
    _chargerDelai();
    _rearmier();
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  /// Lit le délai d'inactivité dans app_config (valeur modifiable à chaud).
  /// En cas d'échec : délai par défaut — l'écran ne bloque jamais.
  Future<void> _chargerDelai() async {
    try {
      final row = await Supabase.instance.client
          .from('app_config')
          .select('value_int')
          .eq('key', 'admin.session.inactivite_min')
          .maybeSingle();
      final minutes = row?['value_int'];
      if (minutes is int && minutes >= 1 && !mounted) return;
      if (minutes is int && minutes >= 1) {
        setState(() => _delai = Duration(minutes: minutes));
        _rearmier();
      }
    } catch (_) {
      // Délai par défaut conservé.
    }
  }

  void _rearmier() {
    _minuteur?.cancel();
    _minuteur = Timer(_delai, _deconnecter);
  }

  Future<void> _deconnecter() async {
    if (_deconnexionEnCours || !mounted) return;
    _deconnexionEnCours = true;
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      // Même en cas d'échec réseau, on quitte l'écran protégé.
    }
    if (!mounted) return;
    // Retour à la porte admin avec message d'expiration.
    AppRouter.router.go('/admin/login?inactif=1');
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _rearmier(),
      onPointerMove: (_) => _rearmier(),
      onPointerCancel: (_) => _rearmier(),
      child: widget.child,
    );
  }
}
