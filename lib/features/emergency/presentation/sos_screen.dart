import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:montotem/core/map/gps_adaptatif.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/utils/responsive.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:montotem/features/emergency/data/emergency_actions.dart';
import 'package:montotem/features/emergency/data/emergency_connectivity.dart';
import 'package:montotem/features/emergency/data/emergency_numbers_repository.dart';
import 'package:montotem/features/emergency/data/emergency_places_repository.dart';
import 'package:montotem/features/emergency/data/emergency_preparation.dart';
import 'package:montotem/features/emergency/domain/emergency_models.dart';

/// SOS : situation, questions, choix du service, confirmation, appel.
/// Aucun appel n'est lancé sans que l'utilisateur l'ait confirmé.
/// Aucun compte requis, aucune requête réseau nécessaire.
class SosScreen extends StatefulWidget {
  const SosScreen({super.key, this.initialType, this.partageDirect = false});

  /// Ouvre directement les questions d'une situation (ex. accident de la route).
  final EmergencyType? initialType;

  /// Protocole nuit / SOS_ALERT : démarre le partage de position en direct
  /// dès l'ouverture de l'écran, sans geste supplémentaire.
  final bool partageDirect;

  @override
  State<SosScreen> createState() => _SosScreenState();
}

enum _Etape { choix, questions, resume }

class _SosScreenState extends State<SosScreen> {
  final EmergencyNumbersRepository _numeros =
      EmergencyNumbersRepository.instance;
  final EmergencyPlacesRepository _lieux = EmergencyPlacesRepository.instance;

  _Etape _etape = _Etape.choix;
  EmergencyType? _type;
  int _index = 0;
  final Map<String, Reponse> _reponses = {};
  SosPlan? _plan;

  Position? _pos;
  bool _horsLigne = false;
  StreamSubscription<bool>? _connSub;
  String? _contact;
  String? _appelLance;

  // Partage de position en direct : flux GPS adaptatif tant que la personne
  // en a besoin ; l'ecran reste allume et les coordonnees se rafraichissent.
  GpsAdaptatif? _partageGps;
  StreamSubscription<Position>? _partageSub;
  Timer? _chronoPartage;
  DateTime? _debutPartage;

  bool get _partageActif => _partageSub != null;

  ResolutionPays get _resolution =>
      _numeros.resolution(lat: _pos?.latitude, lng: _pos?.longitude);

  @override
  void initState() {
    super.initState();
    final t = widget.initialType;
    if (t != null) {
      _type = t;
      _etape = _Etape.questions;
    }
    _numeros.init().then((_) {
      if (mounted) setState(() {});
    });
    _lieux.charger().then((_) {
      if (mounted) setState(() {});
    });
    SosContactStore.lire().then((c) {
      if (mounted) setState(() => _contact = c);
    });
    estHorsLigne().then((v) {
      if (mounted) setState(() => _horsLigne = v);
    });
    _connSub = horsLigneStream().listen((v) {
      if (mounted) setState(() => _horsLigne = v);
    });
    _localiser();
    if (widget.partageDirect) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _partageActif) return;
        _basculerPartage();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Partage de position en direct activé (protocole nuit).',
            ),
            backgroundColor: AppColors.navy,
            behavior: SnackBarBehavior.floating,
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _partageSub?.cancel();
    _chronoPartage?.cancel();
    unawaited(_partageGps?.arreter());
    try {
      WakelockPlus.disable();
    } catch (error, stackTrace) {
      developer.log(
        'GPS SOS indisponible',
        error: error,
        stackTrace: stackTrace,
        name: 'SosScreen',
      );
    }
    super.dispose();
  }

  Future<void> _localiser() async {
    final d = await SosLocator.derniere();
    if (mounted && d != null) setState(() => _pos = d);
    final a = await SosLocator.actuelle();
    if (mounted && a != null) {
      setState(() => _pos = a);
      unawaited(EmergencyPreparation.lancer(LatLng(a.latitude, a.longitude)));
    }
  }

  /// Partage de position en direct : active le flux GPS adaptatif (la
  /// position affichée se rafraîchit en continu), maintient l'écran allumé
  /// et chronomètre le partage. Aucune donnée ne quitte le téléphone :
  /// le proche reçoit les SMS que l'utilisateur envoie d'un geste.
  void _basculerPartage() {
    if (_partageActif) {
      _partageSub?.cancel();
      _partageSub = null;
      _chronoPartage?.cancel();
      _chronoPartage = null;
      unawaited(_partageGps?.arreter());
      _partageGps = null;
      _debutPartage = null;
      try {
        WakelockPlus.disable();
      } catch (error, stackTrace) {
        developer.log(
          'partage position SOS indisponible',
          error: error,
          stackTrace: stackTrace,
          name: 'SosScreen',
        );
      }
      if (mounted) setState(() {});
      return;
    }
    final gps = GpsAdaptatif();
    _partageGps = gps;
    _debutPartage = DateTime.now();
    try {
      WakelockPlus.enable();
    } catch (error, stackTrace) {
      developer.log(
        'désactivation écran allumé impossible',
        error: error,
        stackTrace: stackTrace,
        name: 'SosScreen',
      );
    }
    setState(() {});
    _partageSub = gps.demarrer().listen(
      (p) {
        if (mounted) setState(() => _pos = p);
      },
      onError: (error, stackTrace) {
        developer.log(
          'flux GPS partage SOS',
          error: error,
          stackTrace: stackTrace is StackTrace
              ? stackTrace
              : StackTrace.current,
          name: 'SosScreen',
        );
      },
    );
    _chronoPartage = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  String get _dureePartage {
    final d = _debutPartage;
    if (d == null) return '00:00';
    final s = DateTime.now().difference(d).inSeconds;
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // â”€â”€ Déroulement â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  void _choisir(EmergencyType t) {
    setState(() {
      _type = t;
      _index = 0;
      _reponses.clear();
      _etape = _Etape.questions;
    });
  }

  void _repondre(Reponse r) {
    final qs = kQuestions[_type!]!;
    _reponses[qs[_index].id] = r;
    if (_index + 1 < qs.length) {
      setState(() => _index++);
    } else {
      _terminer();
    }
  }

  void _terminer() {
    setState(() {
      _plan = evaluer(_type!, _reponses);
      _appelLance = null;
      _etape = _Etape.resume;
    });
  }

  void _surRetour() {
    switch (_etape) {
      case _Etape.choix:
        Navigator.maybePop(context);
      case _Etape.questions:
        if (_index > 0) {
          setState(() => _index--);
        } else {
          setState(() => _etape = _Etape.choix);
        }
      case _Etape.resume:
        setState(() => _etape = _Etape.choix);
    }
  }

  /// Demande toujours confirmation : le client décide.
  Future<void> _confirmerEtAppeler(String libelle, String numero) async {
    final res = _resolution;
    final pays = res.pays;
    final attention = <String>[
      if (res.ambigu && !res.choisi)
        'Vous êtes près d\'une frontière : vérifiez le pays (${pays.nom}).',
      if (pays.confiance == Confiance.aConfirmer && pays.code != '--')
        'Numéro à confirmer pour ${pays.nom}. Si l\'appel n\'aboutit pas, '
            'essayez le 112.',
    ];

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer l\'appel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Appeler le $numero ?',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(libelle, style: const TextStyle(fontSize: 18)),
            for (final a in attention)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  a,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.35,
                    color: ctx.readable(Theme.of(ctx).colorScheme.tertiary),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non, annuler'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.call_rounded),
            label: const Text('Oui, appeler'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final lance = await appelerNumero(numero);
    if (!mounted) return;
    setState(
      () => _appelLance = lance
          ? context.tr('sosCallLaunched').replaceAll('{number}', numero)
          : null,
    );
    if (!lance) {
      _msg(context.tr('sosCallFailedManual').replaceAll('{number}', numero));
    }
  }

  // â”€â”€ Position, proche, pays â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<bool> _definirContact() async {
    final c = TextEditingController(text: _contact ?? '');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Prévenir un proche'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.phone,
          style: const TextStyle(fontSize: 20),
          decoration: const InputDecoration(
            labelText: 'Numéro du proche',
            hintText: '+229 01 97 00 00 00',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    c.dispose();
    if (res == null || res.isEmpty) return false;
    await SosContactStore.ecrire(res);
    if (mounted) setState(() => _contact = res);
    return true;
  }

  Future<void> _sms() async {
    if (_contact == null && !await _definirContact()) return;
    final ok = await envoyerPositionSms(
      contact: _contact!,
      situation: _type?.libelle ?? 'urgence',
      lat: _pos?.latitude,
      lng: _pos?.longitude,
    );
    if (!ok && mounted) _msg('Impossible d\'ouvrir l\'application de SMS.');
  }

  Future<void> _copier() async {
    final p = _pos;
    if (p == null) return;
    await Clipboard.setData(
      ClipboardData(
        text:
            '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}',
      ),
    );
    if (mounted) _msg('Coordonnées copiées.');
  }

  Future<void> _confirmerPays(CountryNumbers c) async {
    await _numeros.choisirPays(
      c.code,
      lat: _pos?.latitude,
      lng: _pos?.longitude,
    );
    if (mounted) setState(() {});
  }

  void _changerPays() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shrinkWrap: true,
        children: [
          const Text(
            'Pays des secours',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          _ligneChoixPays(
            ctx,
            null,
            'Détection automatique',
            'Selon votre position GPS',
          ),
          for (final p in _numeros.pays)
            _ligneChoixPays(
              ctx,
              p.code,
              p.nom,
              'Police ${p.police} · Pompiers ${p.fire} · Urgences ${p.ambulance}'
              '${p.confiance == Confiance.officiel ? '' : ' · à confirmer'}',
            ),
          _ligneChoixPays(
            ctx,
            '--',
            'Numéro international',
            'Appel du 112 (fonctionne sur de nombreux réseaux)',
          ),
        ],
      ),
    );
  }

  Widget _ligneChoixPays(
    BuildContext ctx,
    String? code,
    String titre,
    String sous,
  ) {
    final actif = _numeros.choixManuel == code;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        onTap: () async {
          await _numeros.choisirPays(
            code,
            lat: _pos?.latitude,
            lng: _pos?.longitude,
          );
          if (ctx.mounted) Navigator.pop(ctx);
          if (mounted) setState(() {});
        },
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titre,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    sous,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              actif
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
            ),
          ],
        ),
      ),
    );
  }

  // â”€â”€ UI â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  @override
  Widget build(BuildContext context) {
    final res = _resolution;
    final pays = res.pays;
    return PopScope(
      canPop: _etape == _Etape.choix,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _surRetour();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SOS Urgence'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Retour',
            onPressed: _surRetour,
          ),
        ),
        body: SafeArea(
          child: ContentWidth(
            maxWidth: 960,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                context.gutter,
                4,
                context.gutter,
                32,
              ),
              children: [
                if (_horsLigne) _banniereHorsLigne(),
                _lignePays(res),
                const SizedBox(height: 8),
                if (_etape == _Etape.questions)
                  ContentWidth(
                    maxWidth: 640,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _questions(),
                    ),
                  )
                else
                  ...switch (_etape) {
                    _Etape.choix => _choix(pays),
                    _Etape.resume => _resume(pays),
                    _Etape.questions => const <Widget>[],
                  },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _banniereHorsLigne() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.tertiary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.tertiary.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            color: context.readable(scheme.tertiary),
            size: 28,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Hors ligne : le SOS fonctionne quand même. Les appels passent '
              'par le réseau téléphonique.',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lignePays(ResolutionPays res) {
    final scheme = Theme.of(context).colorScheme;
    final pays = res.pays;
    final avertissement = context.readable(scheme.tertiary);

    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.public_rounded,
                size: 28,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pays des secours',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.textSecondary,
                      ),
                    ),
                    Text(
                      pays.nom,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: _changerPays, child: const Text('Changer')),
            ],
          ),
          if (res.ambigu && !res.choisi) ...[
            const SizedBox(height: 8),
            Text(
              'Vous êtes près d\'une frontière : confirmez votre pays.',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: avertissement,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in res.candidats)
                  ChoiceChip(
                    label: Text(c.nom, style: const TextStyle(fontSize: 16)),
                    selected: c.code == pays.code,
                    onSelected: (_) => _confirmerPays(c),
                  ),
              ],
            ),
          ],
          if (pays.code == '--')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Pays non reconnu : choisissez-le pour appeler le bon service.',
                style: TextStyle(fontSize: 14.5, color: avertissement),
              ),
            )
          else if (pays.confiance == Confiance.recoupe)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Numéros recoupés entre plusieurs sources publiques, pas encore '
                'confirmés par l\'autorité nationale.',
                style: TextStyle(fontSize: 14, color: context.textSecondary),
              ),
            )
          else if (pays.confiance == Confiance.aConfirmer)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Numéros à confirmer pour ce pays : vérifiez avant d\'appeler.',
                style: TextStyle(fontSize: 14.5, color: avertissement),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _choix(CountryNumbers pays) {
    return [
      const Padding(
        padding: EdgeInsets.only(top: 8, bottom: 6),
        child: Text(
          'Quelle est votre urgence ?',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          'Répondez à quelques questions, puis vous choisirez qui appeler. '
          'Rien n\'est appelé sans votre confirmation.',
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            color: context.textSecondary,
          ),
        ),
      ),
      AdaptiveGrid(
        minItemWidth: 300,
        maxColumns: 2,
        spacing: 12,
        children: [
          for (final t in EmergencyType.values)
            EmergencyTypeTile(type: t, onTap: () => _choisir(t)),
        ],
      ),
      const SectionTitle('Vous connaissez déjà le numéro ?'),
      AdaptiveGrid(
        minItemWidth: 260,
        maxColumns: 3,
        spacing: 10,
        children: [
          for (final k in ServiceKind.values) _boutonAppelDirect(k, pays),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Ce bouton prépare l\'appel au service de secours officiel de votre '
        'pays. MONTOTEM n\'est pas un service de secours.',
        style: TextStyle(
          fontSize: 14.5,
          height: 1.4,
          color: context.textSecondary,
        ),
      ),
    ];
  }

  Widget _boutonAppelDirect(ServiceKind kind, CountryNumbers pays) {
    final button = AppButton(
      label: '${kind.libelle} : ${pays.numero(kind)}',
      icon: Icons.call_rounded,
      variant: AppButtonVariant.secondary,
      onPressed: () => _confirmerEtAppeler(kind.libelle, pays.numero(kind)),
    );
    return kIsWeb ? SelectionArea(child: button) : button;
  }

  List<Widget> _questions() {
    final type = _type!;
    final qs = kQuestions[type]!;
    final q = qs[_index];
    final scheme = Theme.of(context).colorScheme;

    return [
      const SizedBox(height: 6),
      Row(
        children: [
          Icon(type.icone, color: type.couleur, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              type.libelle,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Question ${_index + 1} sur ${qs.length}',
        style: TextStyle(fontSize: 15.5, color: context.textSecondary),
      ),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: _index / qs.length,
          minHeight: 10,
          backgroundColor: scheme.onSurface.withValues(alpha: 0.1),
        ),
      ),
      const SizedBox(height: 22),
      Text(
        q.texte,
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          height: 1.25,
        ),
      ),
      const SizedBox(height: 24),
      AppButton(
        label: 'Oui',
        icon: Icons.check_rounded,
        onPressed: () => _repondre(Reponse.oui),
      ),
      const SizedBox(height: 12),
      AppButton(
        label: 'Non',
        icon: Icons.close_rounded,
        variant: AppButtonVariant.secondary,
        onPressed: () => _repondre(Reponse.non),
      ),
      const SizedBox(height: 12),
      AppButton(
        label: 'Je ne sais pas',
        variant: AppButtonVariant.text,
        onPressed: () => _repondre(Reponse.nsp),
      ),
      const SizedBox(height: 18),
      Divider(color: scheme.onSurface.withValues(alpha: 0.14)),
      const SizedBox(height: 12),
      AppButton(
        label: 'Passer les questions',
        icon: Icons.skip_next_rounded,
        variant: AppButtonVariant.secondary,
        onPressed: _terminer,
      ),
    ];
  }

  Widget? _avertissementNumeros(ResolutionPays res) {
    if (res.ambigu && !res.choisi) {
      return _carteConsigne(
        'Vous êtes près d\'une frontière : confirmez votre pays en haut de '
        'l\'écran avant d\'appeler.',
      );
    }
    if (res.pays.confiance == Confiance.aConfirmer && res.pays.code != '--') {
      return _carteConsigne(
        'Numéros à confirmer pour ${res.pays.nom}. Vérifiez le numéro avant '
        'd\'appeler. Si l\'appel n\'aboutit pas, essayez le numéro général '
        'ou le 112.',
      );
    }
    return null;
  }

  List<Widget> _resume(CountryNumbers pays) {
    final scheme = Theme.of(context).colorScheme;
    final plan = _plan!;
    final avert = _avertissementNumeros(_resolution);
    const ordre = [ServiceKind.ambulance, ServiceKind.police, ServiceKind.fire];
    final general = pays.general ?? '112';

    return [
      const Padding(
        padding: EdgeInsets.only(top: 8, bottom: 6),
        child: Text(
          'Que voulez-vous faire ?',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
      ),
      Text(
        'C\'est vous qui décidez. Rien n\'est appelé sans votre confirmation.',
        style: TextStyle(
          fontSize: 16.5,
          height: 1.4,
          color: context.textSecondary,
        ),
      ),
      const SizedBox(height: 14),
      if (avert != null) ...[avert, const SizedBox(height: 12)],
      if (_appelLance != null) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.secondary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.secondary.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: context.readable(scheme.secondary),
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _appelLance!,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      AdaptiveGrid(
        minItemWidth: 280,
        maxColumns: 3,
        spacing: 12,
        children: [
          for (final k in ordre)
            _CarteService(
              kind: k,
              numero: pays.numero(k),
              suggere: plan.suggeres.contains(k),
              onAppeler: () => _confirmerEtAppeler(k.libelle, pays.numero(k)),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (pays.confiance == Confiance.aConfirmer)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppButton(
            label: 'Essayer le numéro général : $general',
            icon: Icons.call_rounded,
            variant: AppButtonVariant.secondary,
            onPressed: () => _confirmerEtAppeler('Numéro général', general),
          ),
        ),
      if (plan.consigne != null) ...[_carteConsigne(plan.consigne!)],
      const SectionTitle('Ce que vous pouvez dire à l\'opérateur'),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final ligne in plan.aDire) _puce(ligne),
            if (_pos != null)
              _puce(
                'Ma position : latitude ${_pos!.latitude.toStringAsFixed(5)}, '
                'longitude ${_pos!.longitude.toStringAsFixed(5)}.',
              ),
          ],
        ),
      ),
      const SectionTitle('Ma position'),
      _cartePosition(),
      const SectionTitle('Secours les plus proches'),
      AdaptiveGrid(
        minItemWidth: 320,
        maxColumns: 3,
        spacing: 10,
        children: [for (final k in ordre) _carteProche(k)],
      ),
      const SizedBox(height: 10),
      AppButton(
        label: 'Recommencer',
        icon: Icons.refresh_rounded,
        variant: AppButtonVariant.text,
        onPressed: () => setState(() => _etape = _Etape.choix),
      ),
    ];
  }

  Widget _puce(String texte) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 3),
            child: Icon(Icons.chevron_right_rounded, size: 22),
          ),
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(fontSize: 17, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _carteConsigne(String texte) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: context.readable(scheme.primary),
            size: 28,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartePosition() {
    final p = _pos;
    return SoftCard(
      child: p == null
          ? const Row(
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Recherche de votre position GPS…',
                    style: TextStyle(fontSize: 16.5),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Latitude : ${p.latitude.toStringAsFixed(5)}',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Longitude : ${p.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Précision : environ ${p.accuracy.round()} m',
                  style: TextStyle(fontSize: 15, color: context.textSecondary),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Copier',
                        icon: Icons.copy_rounded,
                        variant: AppButtonVariant.secondary,
                        onPressed: _copier,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppButton(
                        label: 'SMS à un proche',
                        icon: Icons.sms_outlined,
                        onPressed: _sms,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppButton(
                  label: _partageActif
                      ? 'Arrêter le partage en direct'
                      : 'Partager ma position en direct',
                  icon: _partageActif
                      ? Icons.stop_circle_rounded
                      : Icons.wifi_tethering_rounded,
                  variant: _partageActif
                      ? AppButtonVariant.secondary
                      : AppButtonVariant.primary,
                  onPressed: _basculerPartage,
                ),
                if (_partageActif)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.circle,
                          size: 12,
                          color: AppColors.emergency,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Partage en direct depuis $_dureePartage — les '
                            'coordonnées ci-dessus restent actualisées, '
                            'écran maintenu allumé.',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_contact != null)
                  TextButton(
                    onPressed: _definirContact,
                    child: Text('Proche enregistré : $_contact (changer)'),
                  ),
              ],
            ),
    );
  }

  Widget _carteProche(ServiceKind kind) {
    final p = _pos;
    if (p == null) {
      return SoftCard(
        child: Row(
          children: [
            Icon(kind.icone, color: kind.couleur, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${kind.libelleLieu} : disponible dès que votre position est trouvée.',
                style: const TextStyle(fontSize: 15.5),
              ),
            ),
          ],
        ),
      );
    }
    final res = _lieux.plusProches(
      LatLng(p.latitude, p.longitude),
      kind: kind,
      limite: 1,
    );
    if (res.isEmpty) {
      return SoftCard(
        onTap: () => context.push('/emergency'),
        child: Row(
          children: [
            Icon(kind.icone, color: kind.couleur, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${kind.libelleLieu} : aucun établissement enregistré. Ouvrez les '
                'services d\'urgence avec internet pour préparer votre zone.',
                style: const TextStyle(fontSize: 15.5, height: 1.35),
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      );
    }
    final r = res.first;
    return SoftCard(
      onTap: () => context.push('/emergency/route', extra: r.lieu),
      child: Row(
        children: [
          Icon(kind.icone, color: kind.couleur, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.lieu.nom,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${r.km.toStringAsFixed(1)} km à vol d\'oiseau · Itinéraire',
                  style: TextStyle(fontSize: 15, color: context.textSecondary),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class EmergencyTypeTile extends StatelessWidget {
  const EmergencyTypeTile({super.key, required this.type, required this.onTap});

  final EmergencyType type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Semantics(
      button: true,
      label: type.libelle,
      child: Material(
        color: type.couleur,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: Totem.urgenceBordure, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(type.icone, color: AppColors.surfaceLight, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.libelle,
                        style: const TextStyle(
                          color: AppColors.surfaceLight,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        type.description,
                        style: const TextStyle(
                          color: AppColors.surfaceLight,
                          fontSize: 15.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.surfaceLight,
                  size: 32,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un service de secours : numéro et bouton d'appel (avec confirmation).
class _CarteService extends StatelessWidget {
  const _CarteService({
    required this.kind,
    required this.numero,
    required this.suggere,
    required this.onAppeler,
  });

  final ServiceKind kind;
  final String numero;
  final bool suggere;
  final VoidCallback onAppeler;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: kind.couleur.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(kind.icone, color: kind.couleur, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.libelle,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SelectableText(
                      'Numéro : $numero',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (suggere)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StatusPill(
                  label: 'Utile d\'après vos réponses',
                  color: kind.couleur,
                  icon: Icons.info_outline_rounded,
                ),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onAppeler,
            icon: const Icon(Icons.call_rounded, size: 26),
            label: Text('Appeler le $numero'),
            style: FilledButton.styleFrom(
              backgroundColor: kind.couleur,
              foregroundColor: AppColors.surfaceLight,
              minimumSize: const Size.fromHeight(58),
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
