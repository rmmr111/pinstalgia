import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../dados/cores.dart';
import 'mosaico.dart';

/// Nome de uma rua ou de um bairro, já com o sítio e a inclinação.
class NomeDeRua {
  const NomeDeRua(this.nome, this.x, this.y, this.angulo, this.graus, this.bairro);
  final String nome;

  /// Longitude e vertical.
  final double x, y, angulo;

  /// Comprimento do troço, em graus: o nome só se escreve se couber.
  final double graus;
  final bool bairro;
}

/// Um quadro pronto para pintar. Faz-se uma vez e fica guardado enquanto o mapa estiver aberto.
class _Pronto {
  final manchas = <Coisa, ui.Path>{}, linhas = <Coisa, Float32List>{};
  final nomes = <NomeDeRua>[];

  _Pronto(QuadroDaCidade q, {bool leve = false}) {
    final seg = <Coisa, List<double>>{}, escala = (q.x1 - q.x0) / QuadroDaCidade.lado;
    for (final p in q.pecas) {
      // Servem para dar nomes, não para desenhar.
      if (leve && !p.coisa.contorno || p.coisa == Coisa.marco) continue;
      if (p.coisa == Coisa.nome || p.coisa == Coisa.bairro) {
        final n = _nome(q, p, escala);
        if (n != null) nomes.add(n);
        continue;
      }
      if (p.coisa.mancha) {
        final m = manchas[p.coisa] ??= ui.Path()..fillType = ui.PathFillType.evenOdd;
        for (final l in p.linhas) {
          if (leve && QuadroDaCidade.poucaAgua(l)) continue;
          m.addPolygon([for (var i = 0; i < l.length; i += 2) ui.Offset(l[i].toDouble(), l[i + 1].toDouble())], true);
        }
      }
      if (p.coisa.mancha && p.coisa != Coisa.agua) continue;
      final o = seg[p.coisa] ??= [];
      for (final l in p.linhas) {
        if (leve && QuadroDaCidade.poucaAgua(l)) continue;
        for (var i = 2; i < l.length; i += 2) {
          o
            ..add(l[i - 2].toDouble())
            ..add(l[i - 1].toDouble())
            ..add(l[i].toDouble())
            ..add(l[i + 1].toDouble());
        }
        if (p.coisa == Coisa.agua) {
          o
            ..add(l[l.length - 2].toDouble())
            ..add(l.last.toDouble())
            ..add(l[0].toDouble())
            ..add(l[1].toDouble());
        }
      }
    }
    seg.forEach((k, v) => linhas[k] = Float32List.fromList(v));
  }

  static NomeDeRua? _nome(QuadroDaCidade q, PecaDoMapa p, double escala) {
    if (p.coisa == Coisa.bairro) {
      final l = p.linhas.first;
      if (l[0] < 0 || l[1] < 0 || l[0] > QuadroDaCidade.lado || l[1] > QuadroDaCidade.lado) return null;
      return NomeDeRua(p.nome, q.x0 + l[0] * escala, q.y0 + l[1] * escala, 0, 1, true);
    }
    // O bocado mais comprido e mais direito da rua.
    NomeDeRua? b;
    var m = 0.0;
    for (final l in p.linhas) {
      for (var i = 0; i + 3 < l.length; i += 2) {
        var j = i + 2;
        double ax = l[i].toDouble(), ay = l[i + 1].toDouble();
        final a0 = math.atan2(l[i + 3] - ay, l[i + 2] - ax);
        while (j + 3 < l.length) {
          final a = math.atan2((l[j + 3] - l[j + 1]).toDouble(), (l[j + 2] - l[j]).toDouble());
          var d = (a - a0).abs();
          if (d > math.pi) d = 2 * math.pi - d;
          if (d > .3) break;
          j += 2;
        }
        final bx = l[j].toDouble(), by = l[j + 1].toDouble(), n = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
        if (n <= m) continue;
        final cx = (ax + bx) / 2, cy = (ay + by) / 2;
        if (cx < 0 || cy < 0 || cx > QuadroDaCidade.lado || cy > QuadroDaCidade.lado) continue;
        m = n;
        var g = math.atan2(by - ay, bx - ax);
        if (g > math.pi / 2) g -= math.pi;
        if (g < -math.pi / 2) g += math.pi;
        b = NomeDeRua(p.nome, q.x0 + cx * escala, q.y0 + cy * escala, g, n * escala, false);
      }
    }
    return b;
  }
}

final _prontos = Expando<_Pronto>();
_Pronto _de(QuadroDaCidade q, [bool leve = false]) => _prontos[q] ??= _Pronto(q, leve: leve);

/// A partir desta aproximação veem-se as ruas.
const ruasDesde = 1500.0;

/// Pinta os quadros da cidade que tocam nesta zona. [px] e [py] passam longitudes e verticais a píxeis.
/// Com [grossura] ajusta-se a espessura das ruas, para imprimir.
void desenharCidade(ui.Canvas c, MapaDeCidade m, CoresMapa cores, double x0, double y0, double x1, double y1, double k,
    double Function(double) px, double Function(double) py, {double grossura = 1}) {
  ui.Color cor(int v) => ui.Color(0xFF000000 | v);
  final vistos = [for (final q in m.quadros) if (q.x0 < x1 && q.x1 > x0 && q.y0 < y1 && q.y1 > y0) q];
  if (vistos.isEmpty) return;
  // A largura das ruas acompanha a aproximação, sem ficar nem um cabelo nem uma mancha.
  final f = (math.sqrt(k / 12000)).clamp(.55, 2.4) * grossura;
  void cada(void Function(_Pronto, double) faz) {
    for (final q in vistos) {
      final a = px(q.x0), b = py(q.y0), s = (px(q.x1) - a) / QuadroDaCidade.lado;
      c.save();
      c.translate(a, b);
      c.scale(s);
      c.clipRect(const ui.Rect.fromLTRB(0, 0, 4096, 4096), doAntiAlias: false);
      faz(_de(q, m.leve), s);
      c.restore();
    }
  }

  ui.Paint risco(int v, double w, double s) => ui.Paint()
    ..color = cor(v)
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = w / s
    ..strokeCap = ui.StrokeCap.round;
  void linhas(_Pronto p, Coisa q, int v, double w, double s) {
    if (p.linhas[q] case final l?) c.drawRawPoints(ui.PointMode.lines, l, risco(v, w, s));
  }

  cada((p, s) {
    // Só com os contornos, um quadro sem água não tem nada a dizer: fica o mapa geral.
    if (m.leve && p.manchas.isEmpty && p.linhas.isEmpty) return;
    c.drawRect(const ui.Rect.fromLTRB(-1, -1, 4097, 4097), ui.Paint()..color = cor(cores.terra));
    if (!m.leve) {
      if (p.manchas[Coisa.verde] case final v?) c.drawPath(v, ui.Paint()..color = cor(cores.verde));
      if (p.manchas[Coisa.areia] case final v?) c.drawPath(v, ui.Paint()..color = cor(cores.areia));
    }
    linhas(p, Coisa.ribeiro, cores.rio, .9 * grossura, s);
    if (p.manchas[Coisa.agua] case final v?) c.drawPath(v, ui.Paint()..color = cor(cores.mar));
    linhas(p, Coisa.agua, cores.costa, 1.1 * grossura, s);
  });
  if (m.leve) return;
  cada((p, s) {
    if (k >= 9000) linhas(p, Coisa.caminho, cores.rua, .8 * f, s);
    if (k >= 4500) linhas(p, Coisa.rua, cores.rua, 1.7 * f, s);
    if (k >= 4500) linhas(p, Coisa.comboio, cores.fronteira, .7 * f, s);
    if (k >= 4500) linhas(p, Coisa.funicular, cores.fronteira, 1.1 * f, s);
    linhas(p, Coisa.principal, cores.ruaGrande, (k >= 4500 ? 2.7 : 1.5) * f, s);
    linhas(p, Coisa.rapida, cores.ruaGrande, 3.2 * f, s);
  });
}

/// Nomes de ruas e bairros à vista.
List<NomeDeRua> nomesDaCidade(MapaDeCidade m, double x0, double y0, double x1, double y1) => m.leve
    ? const []
    : [
        for (final q in m.quadros)
          if (q.x0 < x1 && q.x1 > x0 && q.y0 < y1 && q.y1 > y0)
            for (final n in _de(q).nomes)
              if (n.x > x0 && n.x < x1 && n.y > y0 && n.y < y1) n
      ];
