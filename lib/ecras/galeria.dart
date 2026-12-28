import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../dados/galeria.dart';
import '../dados/palavras.dart';
import '../ui/aparelho.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';

/// Traz as miniaturas aos poucos. As últimas pedidas passam à frente, e as que saíram do ecrã já não se trazem.
class _Miniaturas {
  final _feitas = <int, Uint8List>{}, _fila = <int, Completer<Uint8List?>>{};
  int _aTrazer = 0;
  bool _parada = false;

  Uint8List? tem(int id) {
    final b = _feitas.remove(id);
    return b == null ? null : _feitas[id] = b;
  }

  Future<Uint8List?> pede(int id) {
    final c = _fila.remove(id) ?? Completer<Uint8List?>();
    _fila[id] = c;
    _anda();
    return c.future;
  }

  void larga(int id) => _fila.remove(id)?.complete(null);

  /// Enquanto se puxa a barra não vale a pena trazer nada.
  set parada(bool b) {
    _parada = b;
    _anda();
  }

  void _anda() {
    while (!_parada && _aTrazer < 6 && _fila.isNotEmpty) {
      final id = _fila.keys.last, c = _fila.remove(id)!;
      _aTrazer++;
      Aparelho.miniatura(id).then<Uint8List?>((b) => b, onError: (Object e) => null).then((b) {
        _aTrazer--;
        if (b != null) {
          _feitas[id] = b;
          while (_feitas.length > 700) {
            _feitas.remove(_feitas.keys.first);
          }
        }
        c.complete(b);
        _anda();
      });
    }
  }

  void fecha() {
    _parada = true;
    for (final c in _fila.values) {
      c.complete(null);
    }
    _fila.clear();
  }
}

/// As fotos do telemóvel, com a barra ao lado para saltar para qualquer data.
/// Devolve os números das escolhidas ou, em texto, a outra app onde se quer escolher.
class EcraGaleria extends StatefulWidget {
  const EcraGaleria({super.key, this.inicio, this.fim});

  /// Os dias da viagem, se já houver. Numa viagem nova abre nas mais recentes.
  final DateTime? inicio, fim;

  @override
  State<EcraGaleria> createState() => _EcraGaleriaState();
}

class _EcraGaleriaState extends State<EcraGaleria> with WidgetsBindingObserver {
  static const _titulo = 50.0, _vao = 2.0, _pega = 52.0;
  final _mini = _Miniaturas(), _sim = <int>{};
  GrelhaDeFotos? _g;
  ScrollController? _rolo;

  /// "tudo", "algumas" ou "recusado". Vazio enquanto não se sabe.
  String _acesso = '';
  bool _aLer = false, _puxa = false;
  double _puxada = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _le(pedir: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mini.fecha();
    _rolo?.dispose();
    super.dispose();
  }

  /// Ao voltar das definições, vê se o acesso mudou. Não volta a perguntar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && _acesso.isNotEmpty && _acesso != 'tudo') _le();
  }

  Future<void> _le({bool pedir = false}) async {
    if (_aLer) return;
    _aLer = true;
    try {
      var r = await Aparelho.galeria();
      if (pedir && r.$1 != 'tudo') r = await Aparelho.galeria(pedir: true);
      if (!mounted) return;
      final g = GrelhaDeFotos(r.$2);
      setState(() {
        _acesso = r.$1;
        _g = g;
        _rolo?.dispose();
        _rolo = null;
        _sim.removeWhere((id) => !r.$2.any((f) => f.$1 == id));
      });
    } catch (e) {
      debugPrint('[PINSTALGIA_GALERIA] $e');
      if (mounted) setState(() => _acesso = 'recusado');
    } finally {
      _aLer = false;
    }
  }

  /// O ecrã de escolha é da outra app. O que se escolher lá volta para aqui.
  Future<void> _outraApp() async {
    final google = await Aparelho.temGoogleFotos();
    if (!mounted) return;
    final de = await escolherPalavra<String>(context, 'Escolher noutra app', [
      if (google) ('Google Fotos', 'Também as que só estão na nuvem', 'google'),
      ('Galeria do telemóvel', 'Por álbuns', 'galeria'),
      ('Ficheiros e Drive', 'Uma pasta ou outra app', 'ficheiros'),
    ]);
    if (de != null && mounted) Navigator.pop<Object>(context, de);
  }

  bool _todas(Iterable<int> l) => l.isNotEmpty && l.every(_sim.contains);
  void _troca(Iterable<int> l) => setState(() => _todas(l) ? _sim.removeAll(l) : _sim.addAll(l));

  @override
  Widget build(BuildContext context) {
    final g = _g, a = widget.inicio, b = widget.fim, daViagem = g == null || a == null || b == null ? const <int>[] : g.entre(a, b);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
            child: Row(children: [
              Ligacao('Cancelar', () => Navigator.pop(context), corpo: 17),
              const Spacer(),
              Ligacao(_sim.isEmpty ? 'Escolher' : 'Escolher ${_sim.length}', _sim.isEmpty ? null : () => Navigator.pop<Object>(context, _sim.toList()),
                  corpo: 18, cor: _sim.isEmpty ? context.tons.suave : context.tons.destaque),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 2),
            child: Row(children: [
              Expanded(
                child: daViagem.isNotEmpty
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Ligacao('${_todas(daViagem) ? 'Tirar' : 'Escolher'} ${a == b ? 'este dia' : 'os dias da viagem'}', () => _troca(daViagem), corpo: 15))
                    : Text(g != null && g.dias.isNotEmpty && a != null ? a == b ? 'Não há fotos deste dia no telemóvel' : 'Não há fotos destes dias no telemóvel' : '', style: context.italico.copyWith(fontSize: 15)),
              ),
              Ligacao('Outra app', _outraApp, corpo: 17),
            ]),
          ),
          if (_acesso == 'algumas')
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
              child: Row(children: [
                Expanded(child: Text('Só aparecem as fotos a que deste acesso.', style: context.italico.copyWith(fontSize: 15))),
                Ligacao('Dar mais', () => _le(pedir: true), corpo: 15),
              ]),
            ),
          Expanded(child: _acesso.isEmpty ? Center(child: Text('A abrir as fotos…', style: context.italico)) : g == null || g.dias.isEmpty ? _semFotos() : _grelha(g)),
        ]),
      ),
    );
  }

  Widget _semFotos() => Padding(
        padding: const EdgeInsets.fromLTRB(22, 40, 22, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_acesso == 'recusado') ...[
            Text('A app não pode ver as fotos', style: context.titulo(28)),
            const SizedBox(height: 8),
            Text('Dá-lhe acesso às fotos nas definições do telemóvel. Nenhuma sai daqui. Também podes escolhê-las noutra app.', style: context.nota),
            const SizedBox(height: 18),
            Botao('Abrir as definições', () => Aparelho.definicoes('app'), cheio: true),
            const SizedBox(height: 10),
            Botao('Escolher noutra app', _outraApp),
          ] else ...[
            Text('Não há fotos neste telemóvel.', style: context.italico),
            const SizedBox(height: 18),
            Botao('Escolher noutra app', _outraApp),
          ],
        ]),
      );

  Widget _grelha(GrelhaDeFotos g) => LayoutBuilder(builder: (context, l) {
        final quadrado = l.maxWidth / g.colunas, fundo = MediaQuery.viewPaddingOf(context).bottom + 12;
        g.mede(_titulo, quadrado);
        final fim = math.max(0.0, g.altura + fundo - l.maxHeight), curso = l.maxHeight - _pega - 12;
        final rolo = _rolo ??= ScrollController(initialScrollOffset: widget.fim == null ? 0 : g.ondeComeca(g.diaDaViagem(widget.fim!)).clamp(0.0, fim));
        return Stack(children: [
          ListView.builder(
            controller: rolo,
            padding: EdgeInsets.only(bottom: fundo),
            itemCount: g.linhas.length,
            itemExtentBuilder: (i, _) => i < g.linhas.length ? g.alturaDe(i) : null,
            itemBuilder: (context, i) => _linha(g, g.linhas[i], quadrado),
          ),
          if (fim > l.maxHeight)
            AnimatedBuilder(
              animation: rolo,
              builder: (context, _) {
                final y = rolo.hasClients ? rolo.offset.clamp(0.0, fim) : rolo.initialScrollOffset, onde = (_puxa ? _puxada : y / fim) * curso;
                return Stack(children: [
                  if (_puxa)
                    for (final (ano, f) in g.anos(34 / curso))
                      Positioned(
                        right: 52,
                        top: (f * g.altura / fim).clamp(0.0, 1.0) * curso + _pega / 2 - 13,
                        child: IgnorePointer(child: _Etiqueta('$ano')),
                      ),
                  if (_puxa)
                    Positioned(
                      right: 52,
                      top: onde + _pega / 2 - 21,
                      child: IgnorePointer(child: _Etiqueta(dataLonga(g.dias[g.diaEm(y)].dia), grande: true)),
                    ),
                  Positioned(
                    right: 0,
                    top: onde,
                    width: 44,
                    height: _pega,
                    child: Semantics(
                      label: 'Barra de datas',
                      value: dataLonga(g.dias[g.diaEm(y)].dia),
                      onIncrease: () => _salta(g, rolo, fim, g.diaEm(y) + 1),
                      onDecrease: () => _salta(g, rolo, fim, g.diaEm(y) - 1),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragDown: (_) {
                          rolo.jumpTo(y);
                          _mini.parada = true;
                          setState(() {
                            _puxada = y / fim;
                            _puxa = true;
                          });
                        },
                        onVerticalDragUpdate: (d) {
                          _puxada = (_puxada + d.delta.dy / curso).clamp(0.0, 1.0);
                          rolo.jumpTo(_puxada * fim);
                        },
                        onVerticalDragEnd: (_) => _solta(),
                        onVerticalDragCancel: _solta,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Container(width: _puxa ? 5 : 3, height: _pega - 8, margin: const EdgeInsets.only(right: 5), color: context.tons.destaque),
                        ),
                      ),
                    ),
                  ),
                ]);
              },
            ),
        ]);
      });

  void _salta(GrelhaDeFotos g, ScrollController r, double fim, int dia) => r.jumpTo(g.ondeComeca(dia.clamp(0, g.dias.length - 1)).clamp(0.0, fim));

  void _solta() {
    if (!mounted) return;
    _mini.parada = false;
    if (_puxa) setState(() => _puxa = false);
  }

  Widget _linha(GrelhaDeFotos g, (int, int) x, double lado) {
    final d = g.dias[x.$1], t = context.tons;
    if (x.$2 < 0) {
      final todas = _todas(d.fotos);
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(dataLonga(d.dia), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.nome.copyWith(fontSize: 18)))),
          Ligacao(todas ? 'Tirar' : 'Escolher', () => _troca(d.fotos), corpo: 15, cor: todas ? t.destaque : t.suave),
        ]),
      );
    }
    return Row(children: [
      for (var k = x.$2; k < x.$2 + g.colunas; k++)
        SizedBox(
          width: lado,
          height: lado,
          child: k >= d.fotos.length
              ? null
              : Padding(
                  padding: const EdgeInsets.all(_vao / 2),
                  child: _Quadrado(d.fotos[k], _mini, _sim.contains(d.fotos[k]), () => _troca([d.fotos[k]]), key: ValueKey(d.fotos[k])),
                ),
        ),
    ]);
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {this.grande = false});
  final String texto;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: grande ? 14 : 8, vertical: grande ? 9 : 3),
      decoration: BoxDecoration(color: grande ? t.tinta : t.papel, border: Border.all(color: grande ? t.tinta : t.linha)),
      child: Text(texto, style: TextStyle(fontSize: grande ? 17 : 13, height: 1.2, color: grande ? t.papel : t.tinta)),
    );
  }
}

class _Quadrado extends StatefulWidget {
  const _Quadrado(this.id, this.mini, this.sim, this.aoTocar, {super.key});
  final int id;
  final _Miniaturas mini;
  final bool sim;
  final VoidCallback aoTocar;

  @override
  State<_Quadrado> createState() => _QuadradoState();
}

class _QuadradoState extends State<_Quadrado> {
  late Uint8List? _b = widget.mini.tem(widget.id);

  @override
  void initState() {
    super.initState();
    if (_b == null) {
      widget.mini.pede(widget.id).then((b) {
        if (mounted && b != null) setState(() => _b = b);
      });
    }
  }

  @override
  void dispose() {
    if (_b == null) widget.mini.larga(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons, b = _b;
    return Semantics(
      button: true,
      selected: widget.sim,
      label: 'Foto',
      child: GestureDetector(
        onTap: widget.aoTocar,
        child: Container(
          color: t.linha.withOpacity(.5),
          foregroundDecoration: widget.sim ? BoxDecoration(border: Border.all(color: t.destaque, width: 4)) : null,
          child: Stack(fit: StackFit.expand, children: [
            if (b != null)
              Opacity(
                  opacity: widget.sim ? .6 : 1,
                  child: Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, __, ___) => const SizedBox())),
          ]),
        ),
      ),
    );
  }
}
