import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'geo.dart';

/// Uma linha ou um anel: longitude e vertical do mapa, alternadas.
class Risco {
  Risco(this.p) {
    for (var i = 0; i + 1 < p.length; i += 2) {
      x0 = math.min(x0, p[i]);
      x1 = math.max(x1, p[i]);
      y0 = math.min(y0, p[i + 1]);
      y1 = math.max(y1, p[i + 1]);
    }
  }
  final Float32List p;
  double x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
  bool toca(double a, double b, double c, double d) => x0 < c && x1 > a && y0 < d && y1 > b;
}

/// Uma mancha com buracos. O primeiro anel é o de fora.
class Mancha {
  Mancha(this.aneis);
  final List<Risco> aneis;
  bool toca(double a, double b, double c, double d) => aneis.first.toca(a, b, c, d);
}

/// Nome de um rio, serra, mar, lago ou ilha, com as aproximações em que faz sentido.
class NomeNoMapa {
  NomeNoMapa(this.tipo, this.nome, this.x, double lat, this.angulo, this.de, this.ate) : y = vert(lat);
  NomeNoMapa.pronto(this.tipo, this.nome, this.x, this.y, this.angulo, this.de, this.ate);

  /// r rio, s serra, m mar, l lago, i ilha.
  final String tipo, nome;
  final double x, y, angulo, de, ate;
}

/// Costa fina, rios, lagos, cidades e nomes. Natural Earth, domínio público.
class Terreno {
  final terra = <Mancha>[], lagos = <Mancha>[], cidades = <Risco>[];
  final costa = <Risco>[], fronteiras = <Risco>[];

  /// Dos maiores aos mais pequenos.
  final rios = <List<Risco>>[[], [], []];
  final nomes = <NomeNoMapa>[];

  /// Quadrados de dez graus que têm relevo.
  final quadros = <String>{};

  static Risco? _risco(String s) {
    final o = <double>[];
    var x = 0, y = 0, n = 0, i = 0, sinal = 1, par = true, ha = false;
    void fecha() {
      if (!ha) return;
      if (par) {
        x += n * sinal;
      } else {
        y += n * sinal;
        o
          ..add(x / 1000)
          ..add(vert((y / 1000).clamp(-84.0, 84.0)));
      }
      par = !par;
      n = 0;
      sinal = 1;
      ha = false;
    }

    for (; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 44) {
        fecha();
      } else if (c == 45) {
        sinal = -1;
      } else {
        n = n * 10 + c - 48;
        ha = true;
      }
    }
    fecha();
    return o.length < 4 ? null : Risco(Float32List.fromList(o));
  }

  static Terreno ler(Uint8List b) {
    final t = Terreno();
    for (final l in const LineSplitter().convert(utf8.decode(b))) {
      final k = l.indexOf('|');
      if (k < 1) continue;
      final tipo = l.substring(0, k), r = l.substring(k + 1);
      switch (tipo) {
        case 'T' || 'L':
          final a = r.split(';').map(_risco).nonNulls.toList();
          if (a.isNotEmpty) (tipo == 'T' ? t.terra : t.lagos).add(Mancha(a));
        case 'C':
          if (_risco(r) case final x?) t.costa.add(x);
        case 'B':
          if (_risco(r) case final x?) t.fronteiras.add(x);
        case 'U':
          if (_risco(r) case final x?) t.cidades.add(x);
        case 'R0' || 'R1' || 'R2':
          if (_risco(r) case final x?) t.rios[int.parse(tipo[1])].add(x);
        case 'N':
          final c = r.split('|');
          if (c.length == 7) {
            t.nomes.add(NomeNoMapa(c[0], c[1], double.parse(c[2]), double.parse(c[3]), double.parse(c[4]) * math.pi / 180,
                double.parse(c[5]), double.parse(c[6])));
          }
        case 'G':
          t.quadros.addAll(r.split(','));
      }
    }
    return t;
  }

  /// A partir daqui a costa grosseira nota-se.
  static const fino = 14.0;
}
