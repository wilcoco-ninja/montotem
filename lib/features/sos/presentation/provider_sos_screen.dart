import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_cycle.dart';

/// Liste des interventions SOS adressées au prestataire connecté.
/// Route : /provider/sos (depuis l'accueil Prestataire).
class ProviderSosScreen extends StatefulWidget {
  const ProviderSosScreen({super.key});

  @override
  State<ProviderSosScreen> createState() => _ProviderSosScreenState();
}

class _ProviderSosScreenState extends State<ProviderSosScreen> {
  final SosService _sos = SosService.instance;

  List<SosIntervention> _interventions = const [];
  bool _chargement = true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() => _chargement = true);
    final liste = await _sos.interventionsDuPrestataire();
    if (!mounted) return;
    setState(() {
      _interventions = liste;
      _chargement = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Interventions SOS')),
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _charger,
              child: _interventions.isEmpty
                  ? ListView(
                      children: const [
                        Padding(
                          padding: EdgeInsets.all(48),
                          child: Column(
                            children: [
                              Icon(Icons.volunteer_activism_rounded, size: 56),
                              SizedBox(height: 16),
                              Text(
                                'Aucune intervention SOS pour le moment.\n'
                                'Les demandes des clients arriveront ici.',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final i in _interventions)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Card(
                              elevation: 0,
                              child: ListTile(
                                onTap: () async {
                                  await context.push('/provider/sos/${i.id}');
                                  if (mounted) unawaited(_charger());
                                },
                                leading: Icon(
                                  Icons.report_problem_rounded,
                                  color: i.statut == SosStatut.annulee
                                      ? theme.colorScheme.outline
                                      : AppTheme.errorColor,
                                ),
                                title: Text(
                                  '${i.vehiculeCode} · ${i.panneCode}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  '${i.statut.libelle} · '
                                  '${TimeOfDay.fromDateTime(i.creeLe).format(context)}',
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
    );
  }
}
