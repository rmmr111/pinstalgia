import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'estilo.dart';
import 'tracos.dart';

/// Lê o desenho de um ícone (sintaxe "d" do SVG: M L H V C S A Z, maiúsculas e minúsculas).
Path lerTraco(String d) {
  final p = Path()..fillType = PathFillType.evenOdd;
  final t = RegExp(r'[a-zA-Z]|-?(?:\d*\.\d+|\d+)').allMatches(d).map((m) => m[0]!).toList();
  var i = 0, cmd = 'M', x = 0.0, y = 0.0, ix = 0.0, iy = 0.0, cx = 0.0, cy = 0.0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    if (RegExp('[a-zA-Z]').hasMatch(t[i])) cmd = t[i++];
    final r = cmd == cmd.toLowerCase(), ox = r ? x : 0.0, oy = r ? y : 0.0;
    var curva = false;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + n();
        y = oy + n();
        p.moveTo(ix = x, iy = y);
        cmd = r ? 'l' : 'L';
      case 'L':
        x = ox + n();
        y = oy + n();
        p.lineTo(x, y);
      case 'H':
        x = ox + n();
        p.lineTo(x, y);
      case 'V':
        y = oy + n();
        p.lineTo(x, y);
      case 'C':
      case 'S':
        final s = cmd.toUpperCase() == 'S';
        final ax = s ? 2 * x - cx : ox + n(), ay = s ? 2 * y - cy : oy + n();
        cx = ox + n();
        cy = oy + n();
        x = ox + n();
        y = oy + n();
        p.cubicTo(ax, ay, cx, cy, x, y);
        curva = true;
      case 'A':
        final rx = n(), ry = n(), rot = n(), grande = n() != 0, horario = n() != 0;
        x = ox + n();
        y = oy + n();
        p.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: grande, clockwise: horario);
      case 'Z':
        p.close();
        x = ix;
        y = iy;
      default:
        throw FormatException('Comando desconhecido: $cmd', d);
    }
    if (!curva) {
      cx = x;
      cy = y;
    }
  }
  return p;
}

final _tracos = <String, Path>{};
Path traco(String d) => _tracos[d] ??= lerTraco(d);

/// Desenha um ícone centrado, com a espessura pedida em píxeis.
void desenharTraco(Canvas c, String d, Offset centro, double tamanho, Paint pincel) {
  final f = tamanho / 24, w = pincel.strokeWidth;
  c.save();
  c.translate(centro.dx - tamanho / 2, centro.dy - tamanho / 2);
  c.scale(f);
  c.drawPath(traco(d), pincel..strokeWidth = w / f);
  c.restore();
  pincel.strokeWidth = w;
}

/// Desenha o ícone de um tipo de sítio. Com [aura], deixa uma margem limpa à volta.
void desenharPonto(Canvas c, int icone, Offset centro, double tamanho, Color cor, {Color? aura}) {
  final d = iconesPontos[icone].desenho;
  if (aura != null) desenharTraco(c, d, centro, tamanho, Paint()
    ..color = aura
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round);
  desenharTraco(c, d, centro, tamanho, Paint()..color = cor);
}

class IconePonto extends StatelessWidget {
  const IconePonto(this.icone, {super.key, this.cor, this.tamanho = 24});
  final int icone;
  final Color? cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return CustomPaint(size: Size.square(tamanho), painter: _PintorPonto(icone, cor ?? t.tinta));
  }
}

class _PintorPonto extends CustomPainter {
  const _PintorPonto(this.icone, this.cor);
  final int icone;
  final Color cor;

  @override
  void paint(Canvas c, Size s) => desenharPonto(c, icone, s.center(Offset.zero), s.width, cor);

  @override
  bool shouldRepaint(_PintorPonto o) => o.icone != icone || o.cor != cor;
}

class Icone extends StatelessWidget {
  const Icone(this.desenho, {super.key, this.cor, this.tamanho = 24, this.cheio = false, this.virado = false});
  final String desenho;
  final Color? cor;
  final double tamanho;
  final bool cheio, virado;

  @override
  Widget build(BuildContext context) {
    final cor = this.cor ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);
    final w = CustomPaint(size: Size.square(tamanho), painter: _Pintor(desenho, cor, cheio));
    return virado ? Transform.rotate(angle: math.pi, child: w) : w;
  }
}

class _Pintor extends CustomPainter {
  const _Pintor(this.d, this.cor, this.cheio);
  final String d;
  final Color cor;
  final bool cheio;

  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    desenharTraco(c, d, s.center(Offset.zero), s.width, p);
    if (cheio) desenharTraco(c, d, s.center(Offset.zero), s.width, p..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_Pintor o) => o.d != d || o.cor != cor || o.cheio != cheio;
}
