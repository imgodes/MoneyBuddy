// Gera as variantes do ícone a partir de assets/icon/source.png.
// Uso: dart run tool/make_icons.dart && dart run flutter_launcher_icons
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

void main() {
  final src = img.decodePng(File('assets/icon/source.png').readAsBytesSync())!;
  final square = img.copyResize(src, width: 1024, height: 1024, interpolation: img.Interpolation.cubic);

  // Ícone "cheio" (Windows, Linux, uso no app).
  File('assets/icon/icon.png').writeAsBytesSync(img.encodePng(square));

  // macOS: quadrado arredondado no grid da Apple (824px centrado em 1024, raio ~185).
  const size = 1024, body = 824, radius = 185.0;
  const off = (size - body) ~/ 2;
  final mac = img.Image(width: size, height: size, numChannels: 4);
  final scaled = img.copyResize(square, width: body, height: body, interpolation: img.Interpolation.cubic);
  for (var y = 0; y < body; y++) {
    for (var x = 0; x < body; x++) {
      final a = _roundedAlpha(x + 0.5, y + 0.5, body.toDouble(), radius);
      if (a <= 0) continue;
      final p = scaled.getPixel(x, y);
      mac.setPixelRgba(x + off, y + off, p.r, p.g, p.b, (a * 255).round());
    }
  }
  File('assets/icon/icon_macos.png').writeAsBytesSync(img.encodePng(mac));
  stdout.writeln('Ícones gerados em assets/icon/');
}

/// Cobertura (0..1) de um ponto dentro de um quadrado arredondado, com antialias simples.
double _roundedAlpha(double x, double y, double s, double r) {
  final cx = x < r ? r : (x > s - r ? s - r : x);
  final cy = y < r ? r : (y > s - r ? s - r : y);
  final d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
  return (r - d + 0.5).clamp(0.0, 1.0);
}
