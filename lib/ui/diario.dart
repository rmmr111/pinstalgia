import 'package:flutter/material.dart';

import '../dados/ordem.dart';
import 'estilo.dart';
import 'icones.dart';
import 'pecas.dart';
import 'tracos.dart';

/// Um texto do diário. Vazio, é só um convite discreto. Tocar abre a folha para escrever.
class Nota extends StatelessWidget {
  const Nota(this.texto, this.convite, this.aoTocar, {super.key, this.corpo, this.titulo = ''});
  final String texto, convite, titulo;
  final VoidCallback aoTocar;

  /// Outra forma de mostrar o texto, em vez da normal.
  final Widget? corpo;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      button: true,
      hint: 'Tocar para escrever',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: texto.isEmpty
            ? Container(
                constraints: const BoxConstraints(minHeight: 46),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
                child: Row(children: [
                  Icone(Tracos.lapis, cor: t.destaque, tamanho: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(convite, style: context.italico.copyWith(fontSize: 17))),
                ]),
              )
            : Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 46),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (titulo.isNotEmpty) Text(titulo, style: context.italico),
                  corpo ?? Text(texto, style: context.corpo),
                ]),
              ),
      ),
    );
  }
}

/// Folha para escrever. O que lá estiver fica guardado, feche-se como se fechar. Nulo se nada mudou.
Future<String?> escrever(BuildContext context, String titulo, String texto, {String dica = '', String ajuda = ''}) async {
  final c = TextEditingController(text: texto);
  await abrirFolha<void>(
      context,
      titulo,
      (f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (ajuda.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(ajuda, style: f.nota)),
            Campo('Texto', c, linhas: 7, foco: true, dica: dica),
            Botao('Guardar', () => Navigator.pop(f), cheio: true),
          ]));
  final novo = c.text.trim();
  largar([c]);
  return novo == texto.trim() ? null : novo;
}

/// Larga os campos só depois de a folha acabar de descer.
void largar(List<TextEditingController> l) => Future<void>.delayed(const Duration(seconds: 1), () {
      for (final c in l) {
        c.dispose();
      }
    });

/// Cinco pinos ligados, como um percurso.
class Pinos extends StatelessWidget {
  const Pinos(this.valor, {super.key, this.aoMudar, this.altura = 44});
  final int valor;
  final ValueChanged<int>? aoMudar;
  final double altura;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: altura,
        child: CustomPaint(
          painter: _PintorPinos(valor, context.tons),
          child: aoMudar == null
              ? Semantics(label: valor == 0 ? 'Sem balanço' : '$valor de 5, ${balancos[valor - 1]}', child: const SizedBox.expand())
              : Row(children: [
                  for (var i = 1; i <= 5; i++)
                    Expanded(
                      child: Semantics(
                        container: true,
                        button: true,
                        selected: i == valor,
                        label: '$i de 5, ${balancos[i - 1]}',
                        child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => aoMudar!(i == valor ? 0 : i),
                            child: const SizedBox.expand()),
                      ),
                    ),
                ]),
        ),
      );
}

class _PintorPinos extends CustomPainter {
  const _PintorPinos(this.valor, this.t);
  final int valor;
  final Tons t;

  @override
  void paint(Canvas c, Size s) {
    final passo = s.width / 5, r = s.height * .27;
    Paint p(Color cor, double w) => Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    // Os pés sobem e descem um pouco, para parecer um caminho.
    Offset pe(int i) => Offset(passo * (i + .5), s.height - 3 - (i.isOdd ? s.height * .14 : 0));
    for (var i = 0; i < 4; i++) {
      final a = pe(i), b = pe(i + 1), m = (a.dx + b.dx) / 2;
      c.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..cubicTo(m, a.dy, m, b.dy, b.dx, b.dy),
          p(i + 1 < valor ? t.destaque : t.linha, i + 1 < valor ? 2 : 1.2));
    }
    for (var i = 0; i < 5; i++) {
      final on = i < valor, cor = on ? t.destaque : t.suave, o = pe(i), centro = Offset(o.dx, o.dy - r * 2.1);
      c
        ..drawLine(centro + Offset(0, r), o, p(cor, 1.2))
        ..drawCircle(o, 1.8, Paint()..color = cor)
        ..drawCircle(centro, r, Paint()..color = on ? t.destaque : t.papel)
        ..drawCircle(centro, r, p(cor, 1.2));
      if (on) c.drawCircle(centro, r * .36, Paint()..color = t.papel);
    }
  }

  @override
  bool shouldRepaint(_PintorPinos o) => o.valor != valor || !identical(o.t, t);
}
