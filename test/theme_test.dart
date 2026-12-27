import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/theme.dart';

/// Contraste do WCAG entre duas cores opacas.
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  for (final b in Brightness.values) {
    test('cores financeiras legíveis como texto no tema ${b.name}', () {
      final theme = buildTheme(b);
      final backs = {
        'fundo': theme.scaffoldBackgroundColor,
        'cartão': theme.cardTheme.color!,
      };
      for (final c in financeInks.keys) {
        final ink = c.inkFor(b);
        for (final MapEntry(key: name, value: back) in backs.entries) {
          expect(contrast(ink, back), greaterThanOrEqualTo(4.5), reason: '$c em $name');
          expect(contrast(ink, Color.alphaBlend(c.softFor(b), back)), greaterThanOrEqualTo(4.5), reason: '$c no suave, $name');
        }
      }
    });

    test('textos do esquema legíveis no tema ${b.name}', () {
      final theme = buildTheme(b);
      final s = theme.colorScheme;
      for (final back in [theme.scaffoldBackgroundColor, theme.cardTheme.color!]) {
        for (final ink in [s.onSurface, s.onSurfaceVariant, s.primary, s.error]) {
          expect(contrast(ink, back), greaterThanOrEqualTo(4.5));
        }
      }
      expect(contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(4.5));
      expect(contrast(s.onSecondaryContainer, s.secondaryContainer), greaterThanOrEqualTo(4.5));
    });
  }

  test('texto branco legível no degradê do destaque', () {
    for (final c in heroGradient.colors) {
      expect(contrast(Colors.white, c), greaterThanOrEqualTo(4.5));
    }
  });
}
