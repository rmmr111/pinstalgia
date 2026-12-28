import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/mapa/geo.dart';

const w = 412.0, h = 420.0;
Camara em(double lat, double lon, double k) => Camara(lon, vert(lat), k);

/// O maior salto do que se vê, em píxeis, entre duas imagens a 60 por segundo.
double salto(Voo v) {
  final n = (v.ms / 1000 * 60).ceil();
  var m = 0.0;
  for (var i = 1; i <= n; i++) {
    final a = v.em((i - 1) / n), b = v.em(i / n);
    final dx = (b.x - a.x) * a.k, dy = (b.y - a.y) * a.k;
    m = math.max(m, math.sqrt(dx * dx + dy * dy));
  }
  return m;
}

void main() {
  final voos = {
    'dentro de Atenas': (em(37.9715, 23.7257, 4000), em(37.9838, 23.7436, 4000)),
    'Atenas a Meteora': (em(37.9715, 23.7257, 4000), em(39.7217, 21.6306, 4000)),
    'Lisboa a Atenas': (em(38.7169, -9.1399, 4000), em(37.9715, 23.7257, 4000)),
    'do mapa todo à cidade': (em(39, 22, 60), em(37.9715, 23.7257, 4000)),
    'só aproximar': (em(39, 22, 60), em(39, 22, 120)),
  };

  test('A câmara começa e acaba no sítio certo e nunca dá saltos', () {
    for (final (a, b) in voos.values) {
      final v = Voo(a, b, w, h);
      for (final (t, c) in [(1e-9, a), (1 - 1e-9, b)]) {
        final q = v.em(t);
        expect(((q.x - c.x) * c.k).abs() < .1 && ((q.y - c.y) * c.k).abs() < .1 && (q.k / c.k - 1).abs() < .001, true);
      }
      expect(v.ms >= 300 && v.ms <= 1400, true);
      expect(salto(v) < w * .25, true);
    }
  });

  test('Longe afasta-se para se ver o caminho; perto quase não mexe na escala', () {
    double menor(Voo v) => [for (var i = 0; i <= 100; i++) v.em(i / 100).k].reduce(math.min);
    final (a, b) = voos['dentro de Atenas']!;
    final (c, d) = voos['Atenas a Meteora']!;
    expect(menor(Voo(a, b, w, h)) > 4000 * .85, true);
    expect(menor(Voo(c, d, w, h)) < 400, true);
  });

  test('Mudar de destino a meio não trava', () {
    final (a, b) = voos['dentro de Atenas']!;
    final v = Voo(a, b, w, h), aqui = v.em(.4);
    final (vx, vy, _) = v.ritmo(.4);
    final n = Voo(aqui, em(37.9620, 23.7300, 4000), w, h, ritmo: v.ritmo(.4));
    final (nx, ny, _) = n.ritmo(1e-6);
    expect((nx - vx).abs() < vx.abs() * .15 + 25 && (ny - vy).abs() < vy.abs() * .15 + 25, true);
  });

  test('Há sempre mapa para mostrar, e poucos para desenhar', () {
    for (final (a, b) in voos.values) {
      final v = Voo(a, b, w, h), l = v.degraus(a, w, h, .6);
      expect(l.length < 14, true);
      var agora = a, k = 0;
      for (var i = 0; i <= 1500; i++) {
        while (k < l.length && l[k].$1 <= i / 1500) {
          agora = l[k++].$2;
        }
        expect(Voo.serve(agora, v.em(i / 1500), w, h, .6, menos: .45, mais: 2.1), true);
      }
      expect((agora.k / b.k - 1).abs() < .021, true);
    }
  });
}
