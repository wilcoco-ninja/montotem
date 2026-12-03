// lib/features/fun/domain/sondage.dart
//
// Mini-sondages communautaires (item 4, espace d'apaisement pendant
// l'attente). Modèle PUR : aucune dépendance Flutter ni réseau — parse
// simplement le JSON renvoyé par les RPC `sondage_actuel` / `sondage_voter`
// (script F-32). Tolérant aux champs manquants : un sondage mal formé
// devient simplement invisible, jamais un plantage.

/// Une option du sondage, avec son nombre de voix agrégé côté SQL.
class OptionSondage {
  const OptionSondage({
    required this.id,
    required this.libelle,
    required this.voix,
  });

  final String id;
  final String libelle;
  final int voix;

  /// Parse une option ; renvoie null si le JSON est mal formé (l'option est
  /// alors ignorée plutôt que de casser tout le sondage).
  static OptionSondage? depuisJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final libelle = j['libelle'];
    if (id is! String || id.isEmpty) return null;
    if (libelle is! String || libelle.isEmpty) return null;
    return OptionSondage(
      id: id,
      libelle: libelle,
      voix: (j['voix'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Un sondage actif : question, options, vote courant de l'utilisateur.
class Sondage {
  const Sondage({
    required this.id,
    required this.question,
    required this.options,
    this.monVote,
  });

  final String id;
  final String question;
  final List<OptionSondage> options;

  /// Identifiant de l'option votée par l'utilisateur, ou null s'il n'a pas
  /// encore voté.
  final String? monVote;

  /// Total des voix exprimées (pour les pourcentages affichés).
  int get totalVoix => options.fold(0, (t, o) => t + o.voix);

  /// Parse la réponse des RPC ; renvoie null si absente ou inexploitable
  /// (pas de sondage actif, script F-32 non exécuté, format inattendu).
  static Sondage? depuisJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final question = j['question'];
    if (id is! String || id.isEmpty) return null;
    if (question is! String || question.isEmpty) return null;
    final brutOptions = j['options'];
    final options = <OptionSondage>[];
    if (brutOptions is List) {
      for (final o in brutOptions) {
        final option = OptionSondage.depuisJson(o);
        if (option != null) options.add(option);
      }
    }
    if (options.isEmpty) return null;
    final vote = j['mon_vote'];
    return Sondage(
      id: id,
      question: question,
      options: options,
      monVote: vote is String && vote.isNotEmpty ? vote : null,
    );
  }
}
