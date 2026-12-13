/// One invoiced part used on a mission, visible to the client and provider.
class LigneFactureMission {
  const LigneFactureMission({
    required this.pieceCode,
    required this.libelle,
    required this.etat,
    required this.quantite,
    required this.annule,
  });

  factory LigneFactureMission.fromJson(Map<String, dynamic> json) =>
      LigneFactureMission(
        pieceCode: (json['piece_code'] as String?) ?? '',
        libelle:
            (json['libelle'] as String?) ??
            ((json['piece_code'] as String?) ?? ''),
        etat: (json['etat'] as String?) ?? 'neuf',
        quantite: (json['quantite'] as num?)?.toInt() ?? 0,
        annule: json['annule_le'] != null,
      );

  final String pieceCode;
  final String libelle;
  final String etat;
  final int quantite;
  final bool annule;

  String get libelleEtat => etat == 'occasion' ? 'Occasion' : 'Neuf';
}
