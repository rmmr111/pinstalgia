import 'dart:typed_data';

import 'geo.dart';
import 'terreno.dart';

/// Um quadrado de dez graus com a costa ao pormenor.
class QuadroDeCosta {
  final terra = <Mancha>[], lagos = <Mancha>[], ilhas = <Mancha>[];
  final ribeiros = <Risco>[], costa = <Risco>[], margens = <Risco>[];

  /// [i] e [j] são o canto de baixo à esquerda, em graus.
  static QuadroDeCosta ler(Uint8List b, int i, int j) {
    final o = QuadroDeCosta();
    var n = 0;
    int num_() {
      var r = 0, s = 0;
      while (true) {
        final v = b[n++];
        r |= (v & 127) << s;
        if (v < 128) return r;
        s += 7;
      }
    }

    int zig() {
      final v = num_();
      return (v >> 1) ^ -(v & 1);
    }

    while (n < b.length) {
      final tipo = num_(), aneis = <Risco>[];
      for (var k = num_(); k > 0; k--) {
        final m = num_(), p = Float32List(m * 2);
        final beira = Uint8List(m);
        var x = 0, y = 0;
        for (var q = 0; q < m; q++) {
          x += zig();
          y += zig();
          p[q * 2] = i + x / 1e4;
          p[q * 2 + 1] = vert((j + y / 1e4).clamp(-84.0, 84.0));
          // Lados do quadrado, que não são costa.
          if (x <= -19 || x >= 100019) beira[q] |= 1;
          if (y <= -19 || y >= 100019 || j + y / 1e4 >= 83.99 || j + y / 1e4 <= -84.9) beira[q] |= 2;
        }
        aneis.add(Risco(p));
        if (tipo == 3) continue;
        final destino = tipo == 1 ? o.margens : o.costa;
        var seg = <double>[];
        void fecha() {
          if (seg.length > 3) destino.add(Risco(Float32List.fromList(seg)));
          seg = [];
        }

        for (var q = 0; q + 1 < m; q++) {
          if (beira[q] & beira[q + 1] != 0) {
            fecha();
            continue;
          }
          if (seg.isEmpty) seg.addAll([p[q * 2], p[q * 2 + 1]]);
          seg.addAll([p[q * 2 + 2], p[q * 2 + 3]]);
          // Bocados curtos, para só se desenhar o que se vê.
          if (seg.length > 240) fecha();
        }
        fecha();
      }
      if (aneis.isEmpty) continue;
      switch (tipo) {
        case 0:
          o.terra.add(Mancha(aneis));
        case 1:
          o.lagos.add(Mancha(aneis));
        case 2:
          o.ilhas.add(Mancha(aneis));
        default:
          o.ribeiros.addAll(aneis);
      }
    }
    return o;
  }
}
