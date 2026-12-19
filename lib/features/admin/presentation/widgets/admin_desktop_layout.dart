import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/features/admin/presentation/widgets/admin_style.dart';

class AdminDesktopLayout extends StatefulWidget {
  const AdminDesktopLayout({
    super.key,
    required this.missions,
    required this.operations,
    required this.map,
    required this.finance,
    required this.reports,
    required this.onMissionTap,
  });

  final List<Map<String, dynamic>> missions;
  final Widget operations;
  final Widget map;
  final Widget finance;
  final Widget reports;
  final void Function(Map<String, dynamic>) onMissionTap;

  @override
  State<AdminDesktopLayout> createState() => _AdminDesktopLayoutState();
}

class _AdminDesktopLayoutState extends State<AdminDesktopLayout> {
  int _selected = 0;

  static const _nav = <(String, IconData, String)>[
    ('Tableau de bord', Icons.dashboard_outlined, '/admin/dashboard'),
    ('Partenaires', Icons.handshake_outlined, '/admin/providers'),
    ('Signalements', Icons.report_gmailerrorred_outlined, '/admin/reports'),
    ('Finance', Icons.account_balance_wallet_outlined, '/admin/finance'),
  ];

  @override
  Widget build(BuildContext context) {
    final views = <Widget>[
      _DashboardGrid(
        map: widget.map,
        missions: widget.missions,
        onMissionTap: widget.onMissionTap,
      ),
      widget.operations,
      widget.finance,
      widget.reports,
    ];
    return Scaffold(
      backgroundColor: AdminStyle.bg,
      body: Row(
        children: [
          SizedBox(
            width: 236,
            child: Container(
              decoration: const BoxDecoration(
                color: AdminStyle.panel,
                border: Border(right: BorderSide(color: AdminStyle.line)),
              ),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 20),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Icon(
                            Icons.admin_panel_settings_rounded,
                            color: AdminStyle.accent,
                          ),
                          SizedBox(width: 10),
                          Text(
                            'MONTOTEM',
                            style: TextStyle(
                              color: AdminStyle.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    for (var i = 0; i < _nav.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                        child: Material(
                          color: i == _selected
                              ? AdminStyle.accent.withValues(alpha: 0.14)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: () {
                              if (i == 0) {
                                setState(() => _selected = 0);
                              } else {
                                context.go(_nav[i].$3);
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _nav[i].$2,
                                    size: 20,
                                    color: i == _selected
                                        ? AdminStyle.accent
                                        : AdminStyle.inkDim,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _nav[i].$1,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: i == _selected
                                            ? AdminStyle.ink
                                            : AdminStyle.inkDim,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: AdminStyle.accent,
                            child: Icon(
                              Icons.person_rounded,
                              size: 18,
                              color: AdminStyle.bg,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Administrateur',
                              style: TextStyle(
                                color: AdminStyle.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 68,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: const BoxDecoration(
                    color: AdminStyle.bg,
                    border: Border(bottom: BorderSide(color: AdminStyle.line)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        _nav[_selected].$1.toUpperCase(),
                        style: AdminStyle.label(
                          14,
                          color: AdminStyle.ink,
                          letterSpacing: 2,
                        ),
                      ),
                      const Spacer(),
                      SizedBox(
                        width: 280,
                        child: TextField(
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Rechercher',
                            hintStyle: const TextStyle(
                              color: AdminStyle.inkFaint,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              color: AdminStyle.inkDim,
                            ),
                            filled: true,
                            fillColor: AdminStyle.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AdminStyle.line,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AdminStyle.line,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        tooltip: 'Notifications',
                        onPressed: () => context.push('/admin/notifications'),
                        icon: const Icon(
                          Icons.notifications_outlined,
                          color: AdminStyle.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: views[_selected]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardGrid extends StatelessWidget {
  const _DashboardGrid({
    required this.map,
    required this.missions,
    required this.onMissionTap,
  });

  final Widget map;
  final List<Map<String, dynamic>> missions;
  final void Function(Map<String, dynamic>) onMissionTap;

  @override
  Widget build(BuildContext context) {
    final active = missions.take(8).toList();
    return Container(
      color: AdminStyle.bg,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              children: [
                Expanded(
                  flex: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: map,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  flex: 2,
                  child: _FinancialRegistry(missions: missions),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 300,
            child: Container(
              decoration: BoxDecoration(
                color: AdminStyle.panel,
                border: Border.all(color: AdminStyle.line),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'OPÉRATIONS EN DIRECT',
                      style: TextStyle(
                        color: AdminStyle.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AdminStyle.line),
                  Expanded(
                    child: active.isEmpty
                        ? const Center(
                            child: Text(
                              'Aucune opération active',
                              style: TextStyle(color: AdminStyle.inkDim),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(10),
                            itemCount: active.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final mission = active[i];
                              final status =
                                  '${mission['status'] ?? 'pending'}';
                              final success = status == 'completed';
                              return Material(
                                color: AdminStyle.surface,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap: () => onMissionTap(mission),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: success
                                                ? AdminStyle.live
                                                : AdminStyle.warn,
                                            borderRadius: BorderRadius.circular(
                                              99,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${mission['problem'] ?? 'Opération'}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: AdminStyle.ink,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '#${mission['id'] ?? '-'}',
                                                style: const TextStyle(
                                                  color: AdminStyle.inkDim,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FinancialRegistry extends StatelessWidget {
  const _FinancialRegistry({required this.missions});

  final List<Map<String, dynamic>> missions;

  @override
  Widget build(BuildContext context) {
    final rows = missions.take(6).toList();
    return Container(
      decoration: BoxDecoration(
        color: AdminStyle.panel,
        border: Border.all(color: AdminStyle.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'REGISTRE FINANCIER',
              style: TextStyle(
                color: AdminStyle.ink,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.4,
              ),
            ),
          ),
          const Divider(height: 1, color: AdminStyle.line),
          Expanded(
            child: ListView(
              children: [
                for (final mission in rows)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AdminStyle.lineSoft),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(
                            '#${mission['id'] ?? '-'}',
                            style: const TextStyle(
                              color: AdminStyle.inkDim,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            '${mission['problem'] ?? 'Mission'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AdminStyle.ink,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: '${mission['status'] ?? ''}' == 'completed'
                                ? AdminStyle.live.withValues(alpha: 0.14)
                                : AdminStyle.danger.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '${mission['status'] ?? 'pending'}'
                                    .toLowerCase()
                                    .contains('complete')
                                ? 'VALIDÉ'
                                : 'EN ATTENTE',
                            style: TextStyle(
                              color: '${mission['status'] ?? ''}' == 'completed'
                                  ? AdminStyle.live
                                  : AdminStyle.danger,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
