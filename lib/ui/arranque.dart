import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'estilo.dart';

/// Enquanto o mapa abre, o logótipo desenha-se por cima da app: do ponto de partida até ao círculo de chegada, na cor da pessoa.
/// O traço anda com o que já está pronto. No fim, ou se demorar demais, desaparece.
class Arranque extends StatefulWidget {
  const Arranque({super.key, required this.quanto, required this.primeira, required this.limite, required this.child});

  /// De 0 a 1.
  final ValueNotifier<double> quanto;

  /// É a vez em que as listas se fazem, e demora mais.
  final bool primeira;
  final Duration limite;
  final Widget child;

  @override
  State<Arranque> createState() => _ArranqueState();
}

class _ArranqueState extends State<Arranque> with TickerProviderStateMixin {
  late final _traco = AnimationController(vsync: this);
  late final _sai = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Timer? _demais;
  bool _fim = false, _foi = false;

  @override
  void initState() {
    super.initState();
    widget.quanto.addListener(_anda);
    _demais = Timer(widget.limite, _acaba);
    _anda();
  }

  @override
  void dispose() {
    widget.quanto.removeListener(_anda);
    _demais?.cancel();
    _traco.dispose();
    _sai.dispose();
    super.dispose();
  }

  void _anda() {
    if (_fim) return;
    final q = widget.quanto.value;
    if (q >= 1) {
      _acaba();
      return;
    }
    // Vai andando devagar para lá do que já está feito, para nunca parecer parado.
    _traco.animateTo(math.min(q + .3, .92), duration: Duration(milliseconds: widget.primeira ? 2600 : 700), curve: Curves.easeOut);
  }

  Future<void> _acaba() async {
    if (_fim) return;
    _fim = true;
    _demais?.cancel();
    try {
      await _traco.animateTo(1, duration: Duration(milliseconds: (120 + 260 * (1 - _traco.value)).round())).orCancel;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (!mounted) return;
      await _sai.forward().orCancel;
    } on TickerCanceled {
      return;
    }
    if (mounted) setState(() => _foi = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Stack(children: [
      widget.child,
      if (!_foi)
        Positioned.fill(
          child: AbsorbPointer(
            child: FadeTransition(
              opacity: ReverseAnimation(_sai),
              child: Semantics(
                label: 'Pinstalgia, a abrir',
                child: ExcludeSemantics(
                  child: Material(
                    color: t.papel,
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 210, height: 139, child: CustomPaint(painter: _Logotipo(_traco, t.papel, t.tinta, t.destaque))),
                        const SizedBox(height: 8),
                        Text('Pinstalgia', style: context.titulo(46)),
                        const SizedBox(height: 4),
                        Text(widget.primeira ? 'A preparar o mapa, só desta vez' : 'A abrir o mapa', style: context.italico.copyWith(fontSize: 18)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// O logótipo da app, com as medidas do ícone: partida, caminho e chegada.
class _Logotipo extends CustomPainter {
  _Logotipo(this.quanto, this.papel, this.tinta, this.cor) : super(repaint: quanto);
  final Animation<double> quanto;
  final Color papel, tinta, cor;

  // De uma roda à outra, a acabar debaixo de cada uma.
  static final _caminho = Path()
    ..moveTo(5.66, 13.9)
    ..cubicTo(6.6, 11.3, 9, 9.75, 12.75, 10.3);

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 22, v = quanto.value;
    c
      ..scale(k)
      ..translate(-1, -4 + (s.height / k - 15.5) / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    double feito(double de, double ate) => ((v - de) / (ate - de)).clamp(0.0, 1.0);
    void caminho(double f, Color x) {
      if (f <= 0) return;
      p.color = x;
      for (final m in _caminho.computeMetrics()) {
        c.drawPath(m.extractPath(0, m.length * f), p);
      }
    }

    void roda(Offset o, double r, double de, double f, Color x) {
      if (f <= 0) return;
      p.color = x;
      // Fechada a toda a volta, sem emenda.
      if (f >= 1) return c.drawCircle(o, r, p);
      c.drawArc(Rect.fromCircle(center: o, radius: r), de, math.pi * 2 * f, false, p);
    }

    const a = Offset(5, 16), b = Offset(17, 10);
    final palido = Color.lerp(papel, tinta, .13)!;
    for (final (f1, f2, f3, x, y) in [(1.0, 1.0, 1.0, palido, palido), (feito(0, .28), feito(.28, .52), feito(.52, 1), tinta, cor)]) {
      caminho(f2, x);
      roda(a, 2, -1.25, f1, x);
      roda(b, 4, 3.07, f3, y);
    }
  }

  @override
  bool shouldRepaint(_Logotipo o) => o.papel != papel || o.tinta != tinta || o.cor != cor;
}
