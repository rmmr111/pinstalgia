import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import 'estilo.dart';
import 'icones.dart';
import 'tracos.dart';

/// Botão largo. Cheio (tinta) ou só com contorno.
class Botao extends StatelessWidget {
  const Botao(this.texto, this.aoTocar,
      {super.key, this.cheio = false, this.perigo = false, this.icone, this.contorno = true});
  final String texto;
  final VoidCallback? aoTocar;
  final bool cheio, perigo, contorno;
  final String? icone;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, cor = cheio ? t.papel : (perigo ? t.perigo : t.tinta);
    return Semantics(
      button: true,
      enabled: aoTocar != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Opacity(
          opacity: aoTocar == null ? .45 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: cheio ? t.tinta : null, border: contorno && !cheio ? Border.all(color: t.tinta) : null),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icone != null) ...[Icone(icone!, cor: cor), const SizedBox(width: 9)],
              Flexible(
                  child: Text(texto,
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 18, height: 1.2, color: cor))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Barra do fundo do ecrã, com um ou dois botões.
class Fundo extends StatelessWidget {
  const Fundo(this.botoes, {super.key});
  final List<Botao> botoes;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Container(
      decoration: BoxDecoration(color: t.papel, border: Border(top: BorderSide(color: t.tinta))),
      child: SafeArea(
        top: false,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, b) in botoes.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: t.tinta),
              Expanded(child: b),
            ]
          ]),
        ),
      ),
    );
  }
}

/// Botão só com ícone. Sobre o mapa leva fundo e contorno.
class BotaoIcone extends StatelessWidget {
  const BotaoIcone(this.desenho, this.nome, this.aoTocar,
      {super.key, this.noMapa = false, this.virado = false, this.texto, this.cor, this.cheio = false, this.noCanto = false});
  final String desenho, nome;
  final VoidCallback? aoTocar;
  final bool noMapa, virado, cheio;

  /// O desenho encostado ao canto de cima, à direita. Toca-se no mesmo espaço.
  final bool noCanto;
  final Color? cor;
  final String? texto;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      container: true,
      button: true,
      label: nome,
      excludeSemantics: true,
      onTap: aoTocar,
      enabled: aoTocar != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Container(
          height: 46,
          constraints: const BoxConstraints(minWidth: 46),
          padding: noCanto ? const EdgeInsets.only(top: 1, right: 5) : texto == null ? null : const EdgeInsets.symmetric(horizontal: 13),
          decoration: noMapa ? BoxDecoration(color: t.papel, border: Border.all(color: t.linha)) : null,
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: noCanto ? MainAxisAlignment.end : MainAxisAlignment.center, crossAxisAlignment: noCanto ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
            Icone(desenho, cor: aoTocar == null ? t.linha : cor ?? t.tinta, virado: virado, cheio: cheio || desenho == Tracos.menu),
            if (texto != null) ...[
              const SizedBox(width: 8),
              Text(texto!, style: TextStyle(fontSize: 16, color: t.tinta)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Ação discreta: itálico sublinhado, com ou sem ícone.
class Ligacao extends StatelessWidget {
  const Ligacao(this.texto, this.aoTocar, {super.key, this.icone, this.cor, this.cheio = false, this.corpo = 17});
  final String texto;
  final VoidCallback? aoTocar;
  final String? icone;
  final Color? cor;
  final bool cheio;
  final double corpo;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icone != null) ...[Icone(icone!, cor: cor ?? t.tinta, cheio: cheio), const SizedBox(width: 8)],
            Flexible(
              child: Container(
                padding: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cor ?? t.suave, width: .8))),
                child: Text(texto,
                    style: TextStyle(fontSize: corpo, fontStyle: FontStyle.italic, height: 1.2, color: cor ?? t.tinta)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Separadores com um traço de cor por baixo do escolhido.
class Separadores<T> extends StatelessWidget {
  const Separadores(this.opcoes, this.valor, this.aoMudar, {super.key, this.forte = false});
  final List<(T, String)> opcoes;
  final T valor;
  final ValueChanged<T> aoMudar;

  /// Linha de baixo em tinta, para separar partes do ecrã.
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: forte ? t.tinta : t.linha))),
      child: Row(children: [
        for (final (v, nome) in opcoes)
          Expanded(
            child: Semantics(
              button: true,
              selected: v == valor,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => aoMudar(v),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: v == valor ? t.destaque : const Color(0x00000000), width: 2))),
                  child: Text(nome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 17, color: v == valor ? t.tinta : t.suave)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Uma escolha entre várias, numa caixa fina. Escolhida, fica cheia.
class Escolhido extends StatelessWidget {
  const Escolhido(this.nome, this.valor, this.aoTocar, {super.key});
  final String nome;
  final bool valor;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      button: true,
      selected: valor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.fromLTRB(13, 8, 13, 9),
          decoration: BoxDecoration(color: valor ? t.tinta : null, border: Border.all(color: valor ? t.tinta : t.linha)),
          child: Text(nome, style: TextStyle(fontSize: 16, height: 1.3, color: valor ? t.papel : t.tinta)),
        ),
      ),
    );
  }
}

/// Título de secção em itálico, com linha por baixo.
class Seccao extends StatelessWidget {
  const Seccao(this.texto, {super.key, this.acao});
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 26),
        constraints: const BoxConstraints(minHeight: 40),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.tinta))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Semantics(header: true, child: Text(texto, style: context.italico.copyWith(fontSize: 17, color: context.tons.tinta)))),
          if (acao != null) acao!,
        ]),
      );
}

class Campo extends StatelessWidget {
  const Campo(this.nome, this.controlo,
      {super.key, this.dica, this.linhas = 1, this.teclado, this.foco = false, this.aoMudar, this.aoTocar});
  final String nome;
  final TextEditingController controlo;
  final String? dica;
  final int linhas;
  final TextInputType? teclado;
  final bool foco;
  final ValueChanged<String>? aoMudar;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controlo,
        autofocus: foco,
        readOnly: aoTocar != null,
        onTap: aoTocar,
        onChanged: aoMudar,
        minLines: linhas > 1 ? linhas : null,
        maxLines: linhas > 1 ? 14 : 1,
        keyboardType: linhas > 1 ? TextInputType.multiline : teclado,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 19, height: 1.4, color: t.tinta),
        decoration: InputDecoration(
          labelText: nome,
          hintText: dica,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: TextStyle(fontSize: 19, fontStyle: FontStyle.italic, color: t.suave),
          hintStyle: TextStyle(fontStyle: FontStyle.italic, color: t.suave.withOpacity(.75)),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: t.tinta)),
          focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: t.destaque, width: 1.5)),
        ),
      ),
    );
  }
}

/// Folha que sobe do fundo do ecrã.
Future<T?> abrirFolha<T>(BuildContext context, String titulo, WidgetBuilder corpo) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const Border(),
      backgroundColor: const Color(0x00000000),
      elevation: 0,
      // A cor vem de dentro, para acompanhar quem muda o papel com a folha aberta.
      builder: (c) => Material(
        color: c.tons.papel,
        shape: Border(top: BorderSide(color: c.tons.tinta)),
        child: Padding(
        // O teclado ou os botões do sistema, o que ocupar mais.
        padding: EdgeInsets.only(bottom: math.max(MediaQuery.viewInsetsOf(c).bottom, MediaQuery.viewPaddingOf(c).bottom)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: Text(titulo, style: c.titulo(30))),
                BotaoIcone(Tracos.fechar, 'Fechar', () => Navigator.pop(c)),
              ]),
              const SizedBox(height: 12),
              corpo(c),
            ]),
          ),
        ),
      )),
    );

/// Uma folha só com palavras: o nome de cada escolha e, se fizer falta, uma linha a explicar. Devolve o valor da escolhida.
Future<T?> escolherPalavra<T>(BuildContext context, String titulo, List<(String, String, T)> l, {Widget Function(BuildContext)? cabeca, T? perigo}) => abrirFolha<T>(
    context,
    titulo,
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (cabeca != null) cabeca(c),
          for (final (nome, nota, x) in l)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(c, x),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: c.tons.linha))),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(nome, style: perigo != null && x == perigo ? c.nome.copyWith(color: c.tons.perigo) : c.nome),
                    if (nota.isNotEmpty) Text(nota, style: c.italico.copyWith(fontSize: 15, height: 1.2)),
                  ]),
                ),
              ),
            ),
        ]));

/// O "+" por cima de uma página. Esconde-se ao descer e volta ao subir, e está sempre no princípio e no fim da página.
class ComMais extends StatefulWidget {
  const ComMais(this.nome, this.aoTocar, {super.key, required this.child});
  final String nome;
  final VoidCallback aoTocar;
  final Widget child;

  /// O espaço que a página deixa no fim, para o botão não tapar nada.
  static const espaco = 92.0;

  @override
  State<ComMais> createState() => _ComMaisState();
}

class _ComMaisState extends State<ComMais> {
  bool _fora = false;

  bool _rolou(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final antes = _fora;
    var f = antes;
    if (n is UserScrollNotification) {
      if (n.direction == ScrollDirection.reverse) f = true;
      if (n.direction == ScrollDirection.forward) f = false;
    }
    if (n is! UserScrollNotification && (n.metrics.extentAfter < 1 || n.metrics.extentBefore < 1)) f = false;
    if (f != antes) setState(() => _fora = f);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons, d = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200);
    return Stack(fit: StackFit.expand, children: [
      NotificationListener<ScrollNotification>(onNotification: _rolou, child: widget.child),
      Positioned(
        right: 18,
        bottom: 18 + MediaQuery.viewPaddingOf(context).bottom,
        child: IgnorePointer(
          ignoring: _fora,
          child: AnimatedOpacity(
            opacity: _fora ? 0 : 1,
            duration: d,
            child: AnimatedSlide(
              offset: Offset(0, _fora ? .6 : 0),
              duration: d,
              child: Semantics(
                container: true,
                button: true,
                label: widget.nome,
                excludeSemantics: true,
                onTap: widget.aoTocar,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.aoTocar,
                  child: Container(
                    width: 58,
                    height: 58,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: t.destaque),
                    child: Icone(Tracos.mais, cor: t.papel, tamanho: 28),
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

/// Lista de ações sobre uma coisa. A folha fecha-se antes de cada ação.
Future<void> menu(BuildContext context, String titulo, List<(String, String, VoidCallback, bool)> acoes) async {
  final f = await abrirFolha<VoidCallback>(
      context,
      titulo,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            for (final (icone, nome, f, perigo) in acoes)
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(c, f),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: c.tons.linha))),
                    child: Row(children: [
                      Icone(icone, cor: perigo ? c.tons.perigo : c.tons.tinta),
                      const SizedBox(width: 14),
                      Expanded(child: Text(nome, style: c.nome.copyWith(color: perigo ? c.tons.perigo : null))),
                    ]),
                  ),
                ),
              ),
          ]));
  f?.call();
}

/// Mensagem curta no fundo, com "Anular" quando faz sentido.
void avisar(BuildContext context, String texto, {VoidCallback? anular, String acao = 'Anular'}) {
  final t = context.tons, m = ScaffoldMessenger.of(context);
  m
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      backgroundColor: t.tinta,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      duration: Duration(milliseconds: anular == null ? 3200 : 5000),
      padding: const EdgeInsets.fromLTRB(22, 4, 12, 4),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(child: Text(texto, style: TextStyle(fontFamily: 'Newsreader', fontSize: 16.5, color: t.papel))),
          if (anular != null)
            Ligacao(acao, () {
              m.hideCurrentSnackBar();
              anular();
            }, cor: t.papel),
        ]),
      ),
    ));
}

/// Círculo fino com o ícone de um sítio. O coração fica em cima, o "U" do Património Mundial em baixo.
class SeloPonto extends StatelessWidget {
  const SeloPonto(this.icone, {super.key, this.favorito = false, this.leve = false, this.mundial = false, this.passagem = false, this.dormir = false});
  final int icone;
  final bool favorito, leve;
  final bool mundial;

  /// Aeroporto, porto ou estação: mais pequeno e discreto.
  final bool passagem;

  /// Onde se dorme: quadrado e com o contorno mais grosso.
  final bool dormir;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, duplo = mundial && !passagem && !dormir;
    final cor = passagem ? t.suave : favorito ? t.favorito : duplo ? t.destaque : t.tinta, lado = passagem ? 28.0 : dormir ? 36.0 : duplo ? 34.0 : 40.0;
    return SizedBox(
      width: 42,
      height: 42,
      child: Stack(children: [
        Align(
          alignment: passagem || dormir ? Alignment.center : Alignment.bottomLeft,
          child: _contorno(duplo, cor, Container(
            width: lado,
            height: lado,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                shape: dormir ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: dormir ? BorderRadius.circular(8) : null,
                border: Border.all(color: leve && !passagem && !duplo ? t.linha : cor, width: dormir ? 2 : 1)),
            child: icone < 0
                ? Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: cor))
                : IconePonto(icone, cor: cor, tamanho: passagem ? 16 : duplo ? 20 : 23),
          )),
        ),
        if (favorito)
          Align(
            alignment: Alignment.topRight,
            child: Container(
              width: 17,
              height: 17,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: t.papel, shape: BoxShape.circle),
              child: Icone(Tracos.coracao, cor: cor, tamanho: 13, cheio: true),
            ),
          ),
      ]),
    );
  }

  static Widget _contorno(bool duplo, Color cor, Widget w) =>
      duplo ? Padding(padding: const EdgeInsets.only(left: 3.2, bottom: 3.2), child: ContornoDuplo(w, cor: cor)) : w;
}

/// Dois círculos, um dentro do outro: a marca do Património Mundial. O emblema da UNESCO é protegido e não se usa.
class MarcaMundial extends StatelessWidget {
  const MarcaMundial({super.key, this.cheio = true, this.lado = 18});

  /// Falso quando só fica dentro de um sítio da lista.
  final bool cheio;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final cor = cheio ? context.tons.destaque : context.tons.suave;
    return ExcludeSemantics(
      child: Container(
        width: lado,
        height: lado,
        padding: EdgeInsets.all(lado * .14),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cor, width: .9)),
        child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cor, width: 1.2))),
      ),
    );
  }
}

/// A segunda linha à volta de um círculo, que diz que é Património Mundial.
class ContornoDuplo extends StatelessWidget {
  const ContornoDuplo(this.child, {super.key, this.cor});
  final Widget child;
  final Color? cor;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Património Mundial',
        child: Stack(clipBehavior: Clip.none, children: [
          child,
          Positioned(
            left: -3.2,
            top: -3.2,
            right: -3.2,
            bottom: -3.2,
            child: IgnorePointer(
                child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cor ?? context.tons.destaque, width: .9)))),
          ),
        ]),
      );
}

/// Uma escolha entre várias.
class Opcao extends StatelessWidget {
  const Opcao(this.nome, this.valor, this.aoTocar, {super.key, this.nota = '', this.linha = false});
  final String nome, nota;
  final bool valor, linha;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: valor,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: linha ? BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))) : null,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(top: 3, right: 14),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: valor ? t.destaque : t.suave, width: 1.4)),
              child: valor ? DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: t.destaque)) : null,
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.corpo),
                if (nota.isNotEmpty) Text(nota, style: context.italico),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
