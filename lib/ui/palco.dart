import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'estilo.dart';
import 'icones.dart';
import 'pc/janelas.dart';
import 'tracos.dart';

/// O que está no lado esquerdo do ecrã, num computador: o mapa, as fotos ou as folhas a imprimir.
/// Cada página põe lá o seu. Vê-se o da última que abriu, e os outros ficam à espera como estavam.
class Cena extends ChangeNotifier {
  final _l = <(Object, Widget, ThemeData)>[];

  /// A largura que tem, para quem precisa de a saber antes de desenhar.
  double largura = 0;

  void _poe(Object dono, Widget w, ThemeData tema) {
    final i = _l.indexWhere((x) => identical(x.$1, dono));
    i < 0 ? _l.add((dono, w, tema)) : _l[i] = (dono, w, tema);
    notifyListeners();
  }

  void _tira(Object dono) {
    _l.removeWhere((x) => identical(x.$1, dono));
    notifyListeners();
  }
}

/// Diz às páginas se há lado esquerdo.
class Palco extends InheritedWidget {
  const Palco(this.cena, {super.key, required super.child});

  /// Nula quando a janela é estreita e se vê tudo como no telemóvel.
  final Cena? cena;

  static Cena? de(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Palco>()?.cena;
  static bool largo(BuildContext c) => de(c) != null;

  /// A largura do mapa: a do lado esquerdo ou, sem ele, a do ecrã.
  static double larguraDoMapa(BuildContext c) => de(c)?.largura ?? MediaQuery.sizeOf(c).width;

  @override
  bool updateShouldNotify(Palco o) => !identical(o.cena, cena);
}

/// Mostra [child] no lado esquerdo enquanto esta página existir. Aqui não ocupa lugar.
class NoPalco extends StatefulWidget {
  const NoPalco(this.child, {super.key});
  final Widget child;

  @override
  State<NoPalco> createState() => _NoPalcoState();
}

class _NoPalcoState extends State<NoPalco> with AutomaticKeepAliveClientMixin {
  /// Numa página que desliza, sair da vista não o tira do outro lado.
  @override
  bool get wantKeepAlive => true;

  Cena? _cena;
  bool _marcado = false;

  /// O outro lado do ecrã só pode mudar depois de este acabar de se desenhar.
  void _leva() {
    if (_marcado) return;
    _marcado = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _marcado = false;
      if (mounted) _cena?._poe(this, widget.child, Theme.of(context));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = Palco.de(context);
    Theme.of(context);
    if (!identical(c, _cena)) _sai();
    _cena = c;
    _leva();
  }

  @override
  void didUpdateWidget(NoPalco o) {
    super.didUpdateWidget(o);
    _leva();
  }

  void _sai() {
    final c = _cena;
    if (c != null) WidgetsBinding.instance.addPostFrameCallback((_) => c._tira(this));
  }

  @override
  void dispose() {
    _sai();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox.shrink();
  }
}

/// Corre [f] assim que o que se pôs no lado esquerdo lá estiver.
void quandoHouver(bool Function() ha, VoidCallback f, [int vezes = 6]) => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ha()) return f();
      if (vezes == 0) return;
      quandoHouver(ha, f, vezes - 1);
      WidgetsBinding.instance.scheduleFrame();
    });

/// A janela inteira num computador: à esquerda a [Cena], à direita a app, com a forma que tem no telemóvel.
class Moldura extends StatefulWidget {
  const Moldura({super.key, required this.child});
  final Widget child;

  /// A partir desta largura há dois lados.
  static const minimo = 900.0;

  /// Vê que páginas se abrem.
  static final vigia = _Vigia();

  /// A janela tapa o ecrã todo.
  static final inteiro = ValueNotifier(false);
  static List<int>? _antes;

  static Future<void> alternarInteiro() async {
    try {
      if (_antes case final a?) {
        _antes = null;
        await Janelas.repor(a);
        inteiro.value = false;
      } else {
        _antes = await Janelas.encher();
        inteiro.value = _antes != null;
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_JANELA] $e');
    }
  }

  @override
  State<Moldura> createState() => _MolduraState();
}

class _Vigia extends NavigatorObserver {
  final _abertas = <Route<dynamic>>[];
  VoidCallback? aoAbrir;

  /// Por cima de tudo está uma folha ou uma caixa, que o Esc fecha.
  bool get folha => _abertas.isNotEmpty && _abertas.last is PopupRoute;

  @override
  void didPush(Route<dynamic> r, Route<dynamic>? antes) {
    _abertas.add(r);
    if (antes != null) aoAbrir?.call();
  }

  @override
  void didPop(Route<dynamic> r, Route<dynamic>? antes) => _abertas.remove(r);
  @override
  void didRemove(Route<dynamic> r, Route<dynamic>? antes) => _abertas.remove(r);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _abertas.remove(oldRoute);
    if (newRoute != null) _abertas.add(newRoute);
  }
}

class _MolduraState extends State<Moldura> {
  final _cena = Cena();
  double _painel = 480;

  /// Para onde vai a linha do meio, enquanto se arrasta.
  double? _linha;
  bool _escondido = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_tecla);
    // O que se abre tem de se ver.
    Moldura.vigia.aoAbrir = () {
      if (!_escondido) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _escondido = false);
      });
    };
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_tecla);
    Moldura.vigia.aoAbrir = null;
    _cena.dispose();
    super.dispose();
  }

  bool _tecla(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    if (e.logicalKey == LogicalKeyboardKey.f11 || e.logicalKey == LogicalKeyboardKey.escape && Moldura.inteiro.value && !Moldura.vigia.folha) {
      Moldura.alternarInteiro();
      return true;
    }
    return false;
  }

  double _cabe(double x, double w) => x.clamp(400.0, math.max(400.0, math.min(760.0, w - 420)));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, q) {
        final w = q.maxWidth, largo = w >= Moldura.minimo, p = largo ? _cabe(_painel, w) : w, fora = largo && _escondido, t = context.tons;
        _cena.largura = fora ? w : w - p;
        return Palco(
          largo ? _cena : null,
          child: Material(
            color: t.papel,
            child: Stack(clipBehavior: Clip.hardEdge, children: [
              if (largo) Positioned(key: const ValueKey('palco'), left: 0, top: 0, bottom: 0, width: _cena.largura, child: _Lado(_cena)),
              // A app fica sempre no mesmo sítio da árvore, para nada se perder quando a janela muda de forma.
              Positioned(
                key: const ValueKey('painel'),
                top: 0,
                bottom: 0,
                right: fora ? -p : 0,
                width: p,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(size: Size(p, q.maxHeight)),
                  child: ExcludeFocus(
                    excluding: fora,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(border: largo ? Border(left: BorderSide(color: t.tinta)) : null),
                      child: ClipRect(child: widget.child),
                    ),
                  ),
                ),
              ),
              if (largo && !fora)
                Positioned(
                  key: const ValueKey('linha'),
                  top: 0,
                  bottom: 0,
                  right: (_linha ?? p) - 4,
                  width: 9,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) => setState(() => _linha = p),
                      onHorizontalDragUpdate: (d) => setState(() => _linha = _cabe((_linha ?? p) - d.delta.dx, w)),
                      onHorizontalDragCancel: () => setState(() => _linha = null),
                      // O mapa só se volta a desenhar ao largar.
                      onHorizontalDragEnd: (_) => setState(() {
                        _painel = _linha ?? _painel;
                        _linha = null;
                      }),
                      child: _linha == null ? null : Center(child: SizedBox(width: 3, height: double.infinity, child: ColoredBox(color: t.destaque))),
                    ),
                  ),
                ),
              if (largo)
                Positioned(
                  key: const ValueKey('esconder'),
                  right: fora ? 0 : p - 1,
                  top: q.maxHeight / 2 - 26,
                  child: Semantics(
                    button: true,
                    label: fora ? 'Mostrar o painel' : 'Esconder o painel',
                    excludeSemantics: true,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _escondido = !_escondido),
                        child: Container(
                          width: 34,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: t.papel, border: Border.all(color: t.tinta)),
                          child: Icone(Tracos.voltar, cor: t.tinta, tamanho: 20, virado: !fora),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });
}

/// Desenha a cena que está por cima. As outras ficam vivas, sem se verem.
class _Lado extends StatelessWidget {
  const _Lado(this.cena);
  final Cena cena;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: cena,
      builder: (context, _) => Stack(fit: StackFit.expand, children: [
            for (final (i, (dono, w, tema)) in cena._l.indexed)
              Offstage(
                key: ObjectKey(dono),
                offstage: i != cena._l.length - 1,
                child: TickerMode(
                  enabled: i == cena._l.length - 1,
                  child: Theme(data: tema, child: Builder(builder: (c) => Material(color: c.tons.papel, child: w))),
                ),
              ),
          ]));
}

/// Uma fila que se percorre para o lado também com a roda do rato.
class DeLado extends StatelessWidget {
  const DeLado(this.rolo, {super.key, required this.child});
  final ScrollController rolo;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent || !rolo.hasClients || e.scrollDelta.dy == 0) return;
          GestureBinding.instance.pointerSignalResolver.register(e, (x) {
            final p = rolo.position;
            rolo.jumpTo((p.pixels + (x as PointerScrollEvent).scrollDelta.dy).clamp(p.minScrollExtent, p.maxScrollExtent));
          });
        },
        child: child,
      );
}
