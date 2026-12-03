import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'totem_palette.dart';

/// Palette « Mission Control » de l'espace ADMIN (tour de contrôle et
/// finance : surveillance prolongée, écrans sombres assumés).
///
/// SOURCE UNIQUE des couleurs console sombre : les écrans et le design
/// system admin ([AdminStyle]) ne doivent plus écrire de valeur hex
/// localement — tout passe par ici.
class ConsolePalette {
  ConsolePalette._();

  // ── Structure ─────────────────────────────────────────────
  static const Color bg = Color(0xFF0A0E14);
  static const Color surface = Color(0xFF11161E);
  static const Color panel = Color(0xFF161C26);
  static const Color line = Color(0xFF26303D);
  static const Color lineSoft = Color(0xFF1E2733);

  // ── Encres (≥ 7:1 sur [surface]) ──────────────────────────
  static const Color ink = Color(0xFFE9EEF4);
  static const Color inkDim = Color(0xFF8B96A6);
  static const Color inkFaint = Color(0xFF4E5A6B);

  // ── Sémantique console ────────────────────────────────────
  static const Color live = Totem.palme;
  static const Color warn = Totem.safran;

  /// Rouge console sombre — alerte uniquement.
  static const Color danger = Color(0xFFFF4D5E);
  static const Color info = Totem.lagunePale;

  /// Bleu lien / action secondaire (7,0:1 sur [panel]).
  static const Color accent = Color(0xFF5B9FFF);

  /// Violet administrateur (badges de rôle admin).
  static const Color purple = Color(0xFFB47CFF);

  // ── Encres sur bandeau héro (dégradé série froide) — const ──
  static const Color onHero = Color(0xFFFFFFFF);
  static const Color onHero90 = Color(0xE6FFFFFF);
  static const Color onHero85 = Color(0xD9FFFFFF);
  static const Color onHero70 = Color(0xB3FFFFFF);
  static const Color onHero18 = Color(0x2EFFFFFF);

  // ── Séries / graphiques ───────────────────────────────────
  /// Dégradés de séries (bleu = encaissements, dépenses…).
  static const Color serieFroide = Color(0xFF2563EB);
  static const Color serieFroideProfond = Color(0xFF1E40AF);

  // ── Podium (classement) ───────────────────────────────────
  static const Color or = AppColors.amber;
  static const Color argent = Color(0xFF90A4AE);
  static const Color bronze = Color(0xFFCD7F32);
}
