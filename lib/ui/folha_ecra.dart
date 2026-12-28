import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../dados/mapa_impresso.dart';
import '../dados/pdf.dart';
import '../dados/texto.dart';
import '../mapa/costa_fina.dart';
import '../mapa/relevo.dart';

/// Desenha no ecrã as mesmas ordens que vão para o PDF.
class FolhaEcra implements Folha {
  FolhaEcra(this._c, this.w, this.h, this._fotos);
  final Canvas _c;
  @override
  final double w, h;
  final Map<String, ui.Image> _fotos;

  static Path _caminho(List<Linha> l, bool fecha) {
    final p = Path()..fillType = PathFillType.evenOdd;
    for (final r in l) {
      p.addPolygon([for (final (x, y) in r) Offset(x, y)], fecha);
    }
    return p;
  }

  @override
  void cheio(List<Linha> aneis, int cor) => _c.drawPath(_caminho(aneis, true), Paint()..color = Color(0xFF000000 | cor));

  @override
  void traco(List<Linha> linhas, int cor, double grossura, [List<double> tracejado = const []]) {
    final p = Paint()
      ..color = Color(0xFF000000 | cor)
      ..style = PaintingStyle.stroke
      ..strokeWidth = grossura
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (tracejado.length < 2) {
      _c.drawPath(_caminho(linhas, false), p);
      return;
    }
    final cheio = tracejado[0], ciclo = cheio + tracejado[1], o = Path();
    for (final l in linhas) {
      var fase = 0.0;
      for (var i = 1; i < l.length; i++) {
        final a = Offset(l[i - 1].$1, l[i - 1].$2), d = Offset(l[i].$1, l[i].$2) - a, n = d.distance;
        if (n == 0) continue;
        for (var s = -fase; s < n; s += ciclo) {
          final x = math.max(s, 0.0), y = math.min(s + cheio, n);
          if (y <= x) continue;
          final e = a + d * (x / n), f = a + d * (y / n);
          o
            ..moveTo(e.dx, e.dy)
            ..lineTo(f.dx, f.dy);
        }
        fase = (fase + n) % ciclo;
      }
    }
    _c.drawPath(o, p);
  }

  @override
  void texto(String s, double x, double y, double corpo,
          [Letra letra = Letra.texto, int cor = 0x17191A, Lado lado = Lado.esquerda]) =>
      _escreve(s, x, y, corpo, letra, lado, Paint()..color = Color(0xFF000000 | cor));

  void _escreve(String s, double x, double y, double corpo, Letra letra, Lado lado, Paint tinta) {
    if (s.isEmpty) return;
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 1,
      text: TextSpan(
        text: compor(s),
        style: TextStyle(
          fontFamily: letra == Letra.titulo ? 'NewsreaderTitulo' : 'Newsreader',
          fontFamilyFallback: const ['Outras'],
          fontWeight: letra == Letra.medio ? FontWeight.w500 : FontWeight.w400,
          fontStyle: letra == Letra.italico ? FontStyle.italic : FontStyle.normal,
          fontFeatures: const [ui.FontFeature.disable('kern'), ui.FontFeature.disable('liga')],
          fontSize: corpo,
          foreground: tinta,
        ),
      ),
    )..layout();
    final l = switch (lado) { Lado.esquerda => 0.0, Lado.centro => t.width / 2, Lado.direita => t.width };
    t.paint(_c, Offset(x - l, y - t.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    t.dispose();
  }

  @override
  void imagem(Imagem im, double x, double y, double w, double h) {
    final f = _fotos[im.nome], onde = Rect.fromLTWH(x, y, w, h);
    if (f == null) {
      _c.drawRect(onde, Paint()..color = const Color(0xFFE9EEF0));
    } else {
      _c.drawImageRect(f, Offset.zero & Size(f.width.toDouble(), f.height.toDouble()), onde,
          Paint()..filterQuality = FilterQuality.medium);
    }
  }

  @override
  void recorta(double x, double y, double w, double h) => _c
    ..save()
    ..clipRect(Rect.fromLTWH(x, y, w, h));
  @override
  void recortaCirculo(double x, double y, double r) => _c
    ..save()
    ..clipPath(Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r)));
  @override
  void larga() => _c.restore();
  @override
  void roda(double x, double y, double angulo) => _c
    ..save()
    ..translate(x, y)
    ..rotate(angulo);
  @override
  void aura(String s, double x, double y, double corpo, Letra letra, int cor, double grossura, [Lado lado = Lado.esquerda]) =>
      _escreve(
          s,
          x,
          y,
          corpo,
          letra,
          lado,
          Paint()
            ..color = Color(0xFF000000 | cor)
            ..style = PaintingStyle.stroke
            ..strokeWidth = grossura
            ..strokeJoin = StrokeJoin.round);
}

class PintorDeFolha extends CustomPainter {
  PintorDeFolha(this.pagina, this.numero, this.total, this.folha, this.fotos, {this.fundo = 0xFFFFFF});

  /// Nulo deixa ver o que está por trás.
  final int? fundo;
  final void Function(Folha, int, int) pagina;
  final int numero, total;
  final Size folha;
  final Map<String, ui.Image> fotos;

  @override
  void paint(Canvas c, Size s) {
    c
      ..save()
      ..clipRect(Offset.zero & s);
    if (fundo case final f?) c.drawRect(Offset.zero & s, Paint()..color = Color(0xFF000000 | f));
    c.scale(s.width / folha.width);
    pagina(FolhaEcra(c, folha.width, folha.height, fotos), numero, total);
    c.restore();
  }

  @override
  bool shouldRepaint(PintorDeFolha o) => !identical(o.pagina, pagina) || o.fundo != fundo;
}

/// Pinta mar, terra e relevo numa imagem, com [escala] píxeis por ponto.
Future<ui.Image> pintarFundo(MapaImpresso m, Zona f, double escala) async {
  final c = f.c, t = m.terreno, w = f.w, h = f.h;
  final x0 = c.x - w / 2 / c.k, y0 = c.y - h / 2 / c.k, x1 = c.x + w / 2 / c.k, y1 = c.y + h / 2 / c.k;
  if (c.k >= 50) await CostaFina.eu.garantir(x0, y0, x1, y1);
  final com = t == null ? null : await Relevo.eu.garantir(Relevo.quadros(t, x0, y0, x1, y1, c.k), m.cores);
  final g = ui.PictureRecorder(), t0 = Canvas(g)..scale((w * escala).round() / w, (h * escala).round() / h);
  m.chao(FolhaEcra(t0, w, h, const {}), c, 0, 0, w, h);
  if (t != null) {
    Relevo.eu.desenha(t0, t, m.cores, x0, y0, x1, y1, c.k, (a) => (a - c.x) * c.k + w / 2, (b) => (b - c.y) * c.k + h / 2, com: com);
  }
  final p = g.endRecording(), o = await p.toImage((w * escala).round(), (h * escala).round());
  p.dispose();
  return o;
}
