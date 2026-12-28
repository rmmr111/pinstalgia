import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../dados/cores.dart';
import '../dados/modelos.dart';
import 'casa.dart';
import 'estilo.dart';
import 'icones.dart';
import 'pecas.dart';
import 'tracos.dart';

/// Paleta, últimas cores usadas e roda. Com [comPadrao], também se pode não escolher nenhuma.
class EscolhaDeCor extends StatelessWidget {
  const EscolhaDeCor(this.cor, this.aoMudar, {super.key, this.comPadrao = false});
  final int? cor;
  final ValueChanged<int?> aoMudar;
  final bool comPadrao;

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), d = casa.definicoes, b = Theme.of(context).brightness;
    final outras = [for (final c in d.recentes) if (!paleta.any((p) => p.$2 == c)) c];
    if (cor != null && !paleta.any((p) => p.$2 == cor) && !outras.contains(cor)) outras.insert(0, cor!);
    Widget bola(int c, String nome, {bool padrao = false}) {
      final on = padrao ? cor == null : cor == c, t = Tons.para(b, d.papel, c);
      return Semantics(
        button: true,
        selected: on,
        label: nome,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => aoMudar(padrao ? null : c),
          child: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            child: Container(
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(3.5),
              decoration: BoxDecoration(
                  shape: BoxShape.circle, border: Border.all(color: on ? t.tinta : const Color(0x00000000), width: 1.3)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: padrao ? null : t.destaque, border: Border.all(color: t.destaque, width: 1.3)),
                child: padrao ? Center(child: Icone(Tracos.pino, cor: t.destaque, tamanho: 18)) : null,
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ExcludeSemantics(child: _Amostra(Tons.para(b, d.papel, cor ?? d.cor))),
      const SizedBox(height: 10),
      Wrap(children: [
        if (comPadrao) bola(d.cor, 'Cor da app', padrao: true),
        for (final (n, c) in paleta) bola(c, n),
        for (final c in outras.take(6)) bola(c, nomeDaCor(c)),
        Semantics(
          button: true,
          label: 'Escolher na roda',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final c = await abrirFolha<int>(context, 'Escolher cor', (_) => _Roda(cor ?? d.cor));
              if (c == null) return;
              casa.aoMudar(casa.definicoes.com(recentes: [c, ...d.recentes.where((x) => x != c)].take(6).toList()));
              aoMudar(c);
            },
            child: SizedBox(
              width: 46,
              height: 46,
              child: Center(
                child: Container(
                  width: 31,
                  height: 31,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(colors: [
                        Color(0xFFB4232A), Color(0xFF94660F), Color(0xFF3F6B45), Color(0xFF1F6F78), Color(0xFF3F4A8A),
                        Color(0xFF7A2E52), Color(0xFFB4232A), //
                      ])),
                  child: Icon(Icons.add, size: 17, color: context.tons.papel),
                ),
              ),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 4),
      Text(cor == null ? 'Usa a cor da app' : nomeDaCor(cor!), style: context.italico.copyWith(fontSize: 15)),
    ]);
  }
}

/// Um percurso e dois pinos, para ver a cor no papel escolhido.
class _Amostra extends StatelessWidget {
  const _Amostra(this.t);
  final Tons t;

  @override
  Widget build(BuildContext context) => Container(
        height: 92,
        decoration: BoxDecoration(border: Border.all(color: t.linha)),
        child: CustomPaint(painter: _PintorAmostra(t), size: Size.infinite),
      );
}

class _PintorAmostra extends CustomPainter {
  const _PintorAmostra(this.t);
  final Tons t;

  @override
  void paint(Canvas c, Size s) {
    Paint p(Color cor, double w) => Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = s.width, h = s.height;
    c
      ..clipRect(Offset.zero & s)
      ..drawRect(Offset.zero & s, Paint()..color = t.mar);
    final terra = Path()
      ..moveTo(0, h * .55)
      ..cubicTo(w * .2, h * .2, w * .3, h * .7, w * .5, h * .34)
      ..cubicTo(w * .65, h * .1, w * .8, h * .35, w, h * .16)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c
      ..drawPath(terra, Paint()..color = t.terra)
      ..drawPath(terra, p(t.costa, .8));
    final a = Offset(w * .24, h * .82), b = Offset(w * .74, h * .74);
    c.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(w * .4, h * .55, w * .55, h * 1.05, b.dx, b.dy),
        p(t.destaque, 2));
    for (final (o, icone, fav) in [(a, 25, false), (b, 11, true)]) {
      const r = 15.0;
      final m = o - const Offset(0, r * 1.7);
      c
        ..drawLine(m + const Offset(0, r), o, p(t.destaque, 1))
        ..drawCircle(o, 1.6, Paint()..color = t.destaque)
        ..drawCircle(m, r, Paint()..color = t.papel)
        ..drawCircle(m, r, p(t.destaque, 1));
      desenharPonto(c, icone, m, 20, t.destaque);
      if (fav) {
        final q = m + const Offset(r * .78, -r * .74);
        c.drawCircle(q, 7.4, Paint()..color = t.papel);
        desenharTraco(c, Tracos.coracao, q, 12, Paint()..color = t.destaque);
      }
    }
  }

  @override
  bool shouldRepaint(_PintorAmostra o) => !identical(o.t, t);
}

class _Roda extends StatefulWidget {
  const _Roda(this.inicio);
  final int inicio;

  @override
  State<_Roda> createState() => _RodaState();
}

class _RodaState extends State<_Roda> {
  Gama? _gama;
  late double _h, _s, _claro;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final escuro = Theme.of(context).brightness == Brightness.dark, fundo = context.tons.terra.value & 0xFFFFFF;
    final antes = _gama == null ? widget.inicio : _cor;
    _gama = Gama(fundo, escuro);
    final (h, s, claro) = _gama!.onde(legivel(antes, fundo, contrasteMinimo(escuro)));
    _h = h;
    _s = s;
    _claro = claro;
  }

  int get _cor => _gama!.cor(_h, _s, _claro);

  void _toca(Offset o, double lado) {
    final d = o - Offset(lado / 2, lado / 2), r = lado / 2 - 12;
    setState(() {
      _h = (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
      _s = (d.distance / r).clamp(0.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), t = context.tons;
    final certo = Tons.para(Theme.of(context).brightness, casa.definicoes.papel, _cor);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      LayoutBuilder(builder: (c, l) {
        final lado = math.min(l.maxWidth, 250.0);
        return Center(
          child: Semantics(
            label: 'Roda de cores',
            // Ganha ao deslizar da folha, para o dedo escolher a cor em vez de a fechar.
            child: GestureDetector(
              onTapDown: (d) => _toca(d.localPosition, lado),
              onVerticalDragUpdate: (d) => _toca(d.localPosition, lado),
              onHorizontalDragUpdate: (d) => _toca(d.localPosition, lado),
              child: CustomPaint(size: Size.square(lado), painter: _PintorRoda(_gama!, _h, _s, _claro, _cor)),
            ),
          ),
        );
      }),
      const SizedBox(height: 10),
      Row(children: [
        Text('Escura', style: context.italico.copyWith(fontSize: 15)),
        Expanded(
          child: Slider(
            value: _claro,
            activeColor: t.tinta,
            inactiveColor: t.linha,
            semanticFormatterCallback: (v) => '${(v * 100).round()} por cento',
            onChanged: (v) => setState(() => _claro = v),
          ),
        ),
        Text('Clara', style: context.italico.copyWith(fontSize: 15)),
      ]),
      const SizedBox(height: 6),
      ExcludeSemantics(child: _Amostra(certo)),
      const SizedBox(height: 14),
      Botao('Usar esta cor', () => Navigator.pop(context, _cor), cheio: true),
    ]);
  }
}

class _PintorRoda extends CustomPainter {
  const _PintorRoda(this.gama, this.h, this.s, this.claro, this.cor);
  final Gama gama;
  final double h, s, claro;
  final int cor;

  @override
  void paint(Canvas c, Size t) {
    final m = t.center(Offset.zero), r = t.width / 2 - 12;
    // De fora para dentro, cada círculo com menos cor.
    const aneis = 36;
    for (var i = aneis; i > 0; i--) {
      c.drawCircle(
          m,
          r * i / aneis,
          Paint()
            ..shader = SweepGradient(
                    colors: [for (var g = 0; g <= 360; g += 15) Color(0xFF000000 | gama.cor(g % 360, i / aneis, claro))])
                .createShader(Rect.fromCircle(center: m, radius: r)));
    }
    final p = m + Offset(math.cos(h * math.pi / 180), math.sin(h * math.pi / 180)) * (s * r);
    c
      ..drawCircle(p, 13, Paint()..color = const Color(0xFF000000))
      ..drawCircle(p, 12, Paint()..color = const Color(0xFFFFFFFF))
      ..drawCircle(p, 10, Paint()..color = Color(0xFF000000 | cor));
  }

  @override
  bool shouldRepaint(_PintorRoda o) => o.h != h || o.s != s || o.claro != claro || !identical(o.gama, gama);
}

/// Mostra o que está dentro com a cor desta viagem.
class ComCor extends StatelessWidget {
  const ComCor(this.v, this.child, {super.key});
  final Viagem? v;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final d = Casa.de(context).definicoes;
    return Theme(data: comOutraCor(Theme.of(context), d.papel, v?.cor ?? d.cor, d.cor), child: child);
  }
}
