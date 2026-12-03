// lib/features/admin/presentation/admin_sos_screen.dart
//
// Supervision SOS temps réel (contrôle backoffice) : chaque alerte
// SOS_ALERT déclenchée sur le terrain remonte immédiatement dans la
// console — position GPS exacte, identité du client, véhicule/panne,
// niveau de sécurité et statut de prise en charge. Mise à jour sans
// recharger l'écran grâce au canal Realtime de `sos_interventions`
// (policy `sos_interventions_admin`, migration 20261203000002).
//
// Contacts liés : par conception, les contacts de confiance du client
// restent sur son téléphone (SMS directs, aucune donnée personnelle de
// tiers en base) — la console voit l'identité du demandeur et peut
// l'appeler en un geste.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:montotem/features/emergency/data/emergency_actions.dart'
    show ouvrirNavigation;
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/widgets/app_ui.dart';

/// Statuts d'une intervention SOS (contrainte serveur : ENVOYEE, ATTACHEE,
/// ANNULEE ; l'orthographe historique ENVOYE reste acceptée en lecture).
class _SosAlerte {
  _SosAlerte.fromMap(Map<String, dynamic> j)
    : id = '${j['id']}',
      clientId = j['client_id'] == null ? null : '${j['client_id']}',
      clientNom = _nomClient(j['client']),
      clientTel = _telClient(j['client']),
      vehiculeCode = (j['vehicule_code'] as String?) ?? '?',
      panneCode = (j['panne_code'] as String?) ?? '?',
      niveauSecurite = j['niveau_securite'] as String?,
      gpsLat = (j['gps_lat'] as num?)?.toDouble(),
      gpsLng = (j['gps_lng'] as num?)?.toDouble(),
      repere = (j['repere_local'] as String?)?.trim(),
      statut = (j['statut'] as String?) ?? 'ENVOYEE',
      createdAt =
          DateTime.tryParse('${j['created_at']}') ?? DateTime.now();

  final String id;
  final String? clientId;
  final String? clientNom;
  final String? clientTel;
  final String vehiculeCode;
  final String panneCode;
  final String? niveauSecurite;
  final double? gpsLat;
  final double? gpsLng;
  final String? repere;
  final String statut;
  final DateTime createdAt;

  /// PostgREST retourne l'embed sous forme d'objet (ou de liste d'un élément,
  /// ou null si aucune ligne jointe) : on extrait « Prénom Nom » proprement.
  static String? _nomClient(dynamic embed) {
    Map<String, dynamic>? m;
    if (embed is Map) m = Map<String, dynamic>.from(embed);
    if (embed is List && embed.isNotEmpty && embed.first is Map) {
      m = Map<String, dynamic>.from(embed.first as Map);
    }
    if (m == null) return null;
    final p = '${m['first_name'] ?? ''}'.trim();
    final n = '${m['last_name'] ?? ''}'.trim();
    final nom = '$p $n'.trim();
    return nom.isEmpty ? null : nom;
  }

  static String? _telClient(dynamic embed) {
    Map<String, dynamic>? m;
    if (embed is Map) m = Map<String, dynamic>.from(embed);
    if (embed is List && embed.isNotEmpty && embed.first is Map) {
      m = Map<String, dynamic>.from(embed.first as Map);
    }
    final t = '${m?['phone'] ?? ''}'.trim();
    return t.isEmpty ? null : t;
  }

  bool get annulee => statut.toUpperCase().startsWith('ANNULE');
  bool get attachee => statut.toUpperCase().startsWith('ATTACH');
}

class AdminSosScreen extends StatefulWidget {
  const AdminSosScreen({super.key});

  @override
  State<AdminSosScreen> createState() => _AdminSosScreenState();
}

class _AdminSosScreenState extends State<AdminSosScreen> {
  final SupabaseClient _sb = Supabase.instance.client;
  RealtimeChannel? _canal;

  List<_SosAlerte> _alertes = const [];
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _charger();
    // Temps réel : toute nouvelle alerte (ou changement de statut) repeint
    // la liste immédiatement, sans rechargement manuel de l'écran.
    _canal = _sb
        .channel('admin-sos-interventions')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sos_interventions',
          callback: (_) => _charger(),
        )
        .subscribe();
  }

  @override
  void dispose() {
    final c = _canal;
    if (c != null) _sb.removeChannel(c);
    super.dispose();
  }

  Future<void> _charger() async {
    try {
      final lignes = await _sb
          .from('sos_interventions')
          .select(
            'id, client_id, vehicule_code, panne_code, niveau_securite, '
            'gps_lat, gps_lng, repere_local, statut, created_at, '
            'client:profiles!sos_interventions_client_id_fkey('
            'first_name, last_name, phone)',
          )
          .order('created_at', ascending: false)
          .limit(60);
      if (!mounted) return;
      setState(() {
        _alertes = lignes
            .map((e) => _SosAlerte.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        _chargement = false;
        _erreur = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chargement = false;
        _erreur = 'Alertes indisponibles : $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alertes SOS — temps réel'),
        actions: [
          IconButton(
            tooltip: 'Rafraîchir',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => unawaited(_charger()),
          ),
        ],
      ),
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _erreur!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            )
          : _alertes.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Aucune alerte SOS enregistrée pour le moment.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _charger,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                itemCount: _alertes.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _carteAlerte(_alertes[i], scheme),
                ),
              ),
            ),
    );
  }

  Widget _carteAlerte(_SosAlerte a, ColorScheme scheme) {
    final enCours = !a.annulee;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.emergency_rounded,
                size: 28,
                color: enCours ? AppTheme.errorColor : scheme.onSurface,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.clientNom == null || a.clientNom!.isEmpty
                          ? 'Client ${a.clientId ?? 'inconnu'}'
                          : a.clientNom!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${a.vehiculeCode} · ${a.panneCode}'
                      '${a.niveauSecurite == null ? '' : ' · sécurité ${a.niveauSecurite}'}',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: a.statut,
                color: a.annulee
                    ? AppColors.textTertiaryLight
                    : a.attachee
                    ? AppTheme.successColor
                    : AppTheme.errorColor,
                icon: a.annulee
                    ? Icons.cancel_outlined
                    : a.attachee
                    ? Icons.link_rounded
                    : Icons.notifications_active_rounded,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (a.repere != null && a.repere!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                a.repere!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: context.textSecondary),
              ),
            ),
          Text(
            'GPS : ${a.gpsLat?.toStringAsFixed(5) ?? '?'}, '
            '${a.gpsLng?.toStringAsFixed(5) ?? '?'} · '
            '${_heure(a.createdAt)}',
            style: TextStyle(
              fontSize: 13,
              color: context.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed:
                    a.gpsLat == null || a.gpsLng == null
                        ? null
                        : () => unawaited(
                          ouvrirNavigation(
                            lat: a.gpsLat!,
                            lng: a.gpsLng!,
                            libelle: 'Client SOS',
                          ),
                        ),
                icon: const Icon(Icons.navigation_rounded, size: 20),
                label: const Text('Y aller'),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed:
                    a.clientTel == null || a.clientTel!.isEmpty
                        ? null
                        : () => unawaited(
                          launchUrl(
                            Uri(scheme: 'tel', path: a.clientTel!),
                          ),
                        ),
                icon: const Icon(Icons.call_rounded, size: 20),
                label: const Text('Appeler'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _heure(DateTime d) {
    final h = d.toLocal().hour.toString().padLeft(2, '0');
    final m = d.toLocal().minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
