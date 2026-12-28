import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../dados/especie.dart';
import '../dados/modelos.dart';
import '../dados/monumentos.dart';
import '../dados/paises.dart';
import '../dados/palavras.dart';
import '../dados/patrimonio.dart';
import '../dados/sugestoes.dart';
import '../dados/texto.dart';
import '../dados/trajeto.dart';
import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'mundo.dart';
import 'viagem.dart';

/// Os que a pessoa marcou e os que a app reconhece nas viagens feitas. Um "não" da pessoa vale mais.
Set<int> visitadosDoPatrimonio(Casa casa) => {
      for (final e in casa.armazem.patrimonio.entries)
        if (e.value) e.key,
      for (final n in mundiaisVisitados(casa.armazem.viagens, casa.cartas.lugares))
        if (casa.armazem.patrimonio[n] != false) n,
    };

/// Os monumentos das viagens feitas e os que a pessoa marcou.
Set<Lugar> monumentosVisitados(Casa casa) => switch (casa.cartas.lugares) {
      final l? => Monumentos.de(l).visitados(casa.armazem.viagens, casa.armazem.monumentos, visitadosDoPatrimonio(casa)),
      _ => const {},
    };

String _codigo(Casa casa, Lugar l, {String? pais}) =>
    pais != null && nacoes.containsKey(pais) ? casa.cartas.lugares?.nacaoDe(l.coord) ?? '' : casa.cartas.codigoDe(l.coord);

/// Marca ou desmarca. Um monumento que é um sítio do Património Mundial conta nas duas listas.
void marcarVisita(Casa casa, Lugar l, bool sim) {
  final a = casa.armazem, lugares = casa.cartas.lugares;
  final p = l.mundial > 0 ? lugares?.mundial(l.mundial) : lugares?.mundialDoSitio(l), inteiro = l.mundial > 0 || (lugares?.eMundial(l) ?? false);
  // Quem esteve numa parte esteve no sítio. Tirar uma parte não tira o resto.
  if (p != null && (sim || inteiro)) a.marcarPatrimonio({p.id: sim});
  if (l.mundial == 0) a.marcarMonumentos({Sugestao.chaveDe(l): sim});
  if (l.mundial > 0) {
    final iguais = lugares?.iguaisAoMundial(l.mundial) ?? const <Lugar>[];
    if (iguais.isNotEmpty) a.marcarMonumentos({for (final x in iguais) Sugestao.chaveDe(x): sim});
  }
}

/// Se fica neste país ou nesta nação do Reino Unido.
bool _fica(Casa casa, Patrimonio p, String pais) => nacoes.containsKey(pais)
    ? p.paises.contains('GB') && p.locais.any((x) => casa.cartas.lugares?.nacaoDe(x.coord) == pais)
    : p.paises.contains(pais);

/// Linha que abre a lista, com quantos já se visitaram.
class EntradaDoPatrimonio extends StatelessWidget {
  const EntradaDoPatrimonio({super.key, this.pais});
  final String? pais;

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final todos = casa.cartas.lugares?.mundiais ?? const <Patrimonio>[], fui = visitadosDoPatrimonio(casa);
        final l = pais == null ? todos : todos.where((p) => _fica(casa, p, pais!)).toList();
        if (todos.isEmpty) return const SizedBox();
        final mon = monumentosVisitados(casa).where((x) => pais == null || _codigo(casa, x, pais: pais) == pais).length;
        return Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => abrirEcra<void>(context, EcraPatrimonio(pais: pais)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
              child: Row(children: [
                const SeloPonto(28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(pais == null ? 'Património e monumentos' : 'Monumentos em ${nomeDoPais(pais) ?? pais}', style: context.nome),
                    Text([conta(mon, 'visitado', 'visitados'), if (l.isNotEmpty) '${l.where((p) => fui.contains(p.id)).length} de ${l.length} do Património Mundial'].join(', '),
                        style: context.italico.copyWith(fontSize: 15)),
                  ]),
                ),
                Icone(Tracos.voltar, virado: true, cor: context.tons.suave),
              ]),
            ),
          ),
        );
      });
}

/// Um sítio escolhido no mapa ou na lista: marcar como visitado ou juntar a uma viagem.
class FichaDoSitio extends StatelessWidget {
  const FichaDoSitio(this.l, this.aoSair, {super.key});
  final Lugar l;
  final VoidCallback aoSair;

  Future<void> _juntar(BuildContext context, Casa casa, Patrimonio? p) async {
    final v = await _escolherViagem(context);
    if (v == null || !context.mounted) return;
    final nome = l.parte.isEmpty ? l.nome : l.parte;
    final q = Ponto(nome, l.coord, l.icone < 0 ? 8 : l.icone, nota: p == null || l.parte.isEmpty ? '' : p.nome);
    // Se algum dia passar por perto, entra logo no trajeto. Senão, fica à espera na viagem.
    Lugarzinho? x;
    final dia = diaMaisPerto(v, q.coord), anular = casa.armazem.mudar(v, () => dia == null ? v.pontos.add(q) : x = ligarPonto(v, q, dia: dia));
    avisar(context, x == null ? 'Juntou-se a ${v.nome}, sem dia marcado' : 'Entrou em ${v.nome} ${ondeEntrou(v, x!)}', anular: anular);
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final lugares = casa.cartas.lugares, inteiro = l.mundial > 0 || (lugares?.eMundial(l) ?? false);
        final p = l.mundial > 0 ? lugares?.mundial(l.mundial) : lugares?.mundialDoSitio(l);
        final fui = l.mundial > 0 ? visitadosDoPatrimonio(casa).contains(l.mundial) : monumentosVisitados(casa).contains(l);
        final codigos = inteiro && p != null ? p.paises : [casa.cartas.codigoDe(l.coord)];
        return ListView(padding: EdgeInsets.fromLTRB(22, 14, 22, 30 + MediaQuery.viewPaddingOf(context).bottom), children: [
          Text(inteiro && p != null ? p.nome : l.nome, style: context.titulo(28)),
          const SizedBox(height: 4),
          Text([if (l.mundial == 0) Sugestao(l, 0).tipo, if (l.parte.isNotEmpty) l.parte, if (l.mundial == 0) lugares?.cidadeEm(l.coord)?.nome ?? ''].where((x) => x.isNotEmpty).join(', '), style: context.italico),
          if (p != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                const MarcaMundial(),
                const SizedBox(width: 9),
                Expanded(child: Text(inteiro ? Patrimonio.tipo : 'Faz parte do ${Patrimonio.tipo}: ${p.nome}', style: context.nota.copyWith(fontSize: 16))),
              ]),
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 16, runSpacing: 8, children: [
            for (final k in codigos)
              if (k.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Bandeira(k, largura: 24),
                  const SizedBox(width: 8),
                  Text(paises[k] ?? k, style: context.nota),
                ]),
          ]),
          if (inteiro && p != null && p.partes.length > 1) ...[
            const SizedBox(height: 10),
            Text('Tem ${p.partes.length} partes. Conta como um só sítio.', style: context.nota),
          ],
          const SizedBox(height: 16),
          if (fui)
            Row(children: [
              Expanded(child: Text('Já lá estiveste', style: context.nome.copyWith(color: context.tons.destaque))),
              Ligacao('Desmarcar', () => marcarVisita(casa, l, false), cor: context.tons.suave),
            ])
          else
            Botao('Marcar como visitado', () => marcarVisita(casa, l, true), cheio: true),
          const SizedBox(height: 12),
          Botao('Juntar a uma viagem', () => _juntar(context, casa, p)),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: Ligacao('Voltar à lista', aoSair)),
        ]);
      });
}

Future<Viagem?> _escolherViagem(BuildContext context) {
  final l = Casa.de(context).armazem.viagens.where((v) => !v.exemplo).toList()..sort((a, b) => b.inicio.compareTo(a.inicio));
  return abrirFolha<Viagem>(
      context,
      'A que viagem?',
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (l.isEmpty) Text('Ainda não tens viagens. Cria uma e volta aqui.', style: c.corpo),
            for (final v in l)
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(c, v),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: c.tons.linha))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.nome, style: c.nome),
                      Text(periodo(v), style: c.italico.copyWith(fontSize: 15)),
                    ]),
                  ),
                ),
              ),
          ]));
}

/// O mapa com o ícone de cada sítio e, por baixo, a lista por país, com pesquisa e filtro.
class EcraPatrimonio extends StatefulWidget {
  const EcraPatrimonio({super.key, this.pais, this.escolhido});
  final String? pais;

  /// O sítio que já vem escolhido, quando se vem da procura.
  final Lugar? escolhido;

  @override
  State<EcraPatrimonio> createState() => _EcraPatrimonioState();
}

class _EcraPatrimonioState extends State<EcraPatrimonio> {
  final _c = TextEditingController();
  late final _abertos = {if (widget.pais != null) widget.pais!};
  final _mapa = GlobalKey<EstadoMapa>();
  int _filtro = 0;

  /// 0 é o Património Mundial, 1 são todos os monumentos.
  late int _aba = widget.escolhido != null && widget.escolhido!.mundial == 0 ? 1 : 0;

  /// 'Todos', 'Visitados' ou um dos géneros.
  String _genero = _todos;
  static const _todos = 'Todos', _visitados = 'Visitados';

  /// O que o mapa mostra: a lista dos monumentos anda com ele.
  Zona? _zona;
  final _rolo = ScrollController();
  bool Function(Lugar)? _so(Set<Lugar> fui) {
    if (_genero == _todos) return null;
    if (_genero == _visitados) return fui.contains;
    final t = generosDeMonumento.firstWhere((g) => g.$1 == _genero).$2;
    return (l) => eDoGenero(l, t);
  }

  void _escolheGenero(String g, Set<Lugar> fui) {
    setState(() => _genero = g);
    if (g != _visitados) return;
    final c = [for (final x in fui) if (widget.pais == null || _codigo(Casa.de(context), x, pais: widget.pais) == widget.pais) x.coord];
    if (c.isNotEmpty) _mapa.currentState?.enquadrar(c);
  }

  /// Vai ver os monumentos de uma terra.
  void _aTerra(Lugar t) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _c.clear());
    WidgetsBinding.instance.addPostFrameCallback((_) => _mapa.currentState?.irPara(Camara(t.coord.lon, t.v, 1800)));
  }

  /// O que se tocou no mapa ou na lista.
  late Lugar? _sel = widget.escolhido;

  void _daLista(Lugar l) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _sel = l);
    // Se o teclado tinha escondido o mapa, espera que ele volte.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final m = _mapa.currentState;
      if (m != null) m.irPara(Camara(l.coord.lon, l.v, math.max(m.destino.k, l.mundial > 0 ? 45 : 600)));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _rolo.dispose();
    super.dispose();
  }

  Widget _sitio(Casa casa, Patrimonio p, bool fui, {bool comPais = false}) {
    final t = context.tons;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _daLista(p.lugar),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            SeloPonto(p.lugar.icone, mundial: true, leve: !fui),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.nome, style: context.nome.copyWith(fontSize: 18)),
                if (comPais)
                  Text([for (final k in p.paises.take(3)) paises[k] ?? k, if (p.paises.length > 3) 'e outros'].join(', '),
                      style: context.italico.copyWith(fontSize: 15)),
              ]),
            ),
            if (fui) Text('visitado', style: context.italico.copyWith(fontSize: 15, color: t.destaque)),
          ]),
        ),
      ),
    );
  }

  Widget _monumento(Casa casa, Lugar x, bool fui) {
    final t = context.tons, l = casa.cartas.lugares!, mundial = l.mundialDoSitio(x) != null, cidade = l.cidadeEm(x.coord)?.nome ?? '';
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _daLista(x),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            SeloPonto(x.icone < 0 ? 8 : x.icone, mundial: mundial, leve: !fui),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.nome, style: context.nome.copyWith(fontSize: 18)),
                Text([Sugestao(x, 0).tipo, if (cidade.isNotEmpty && cidade != x.nome) cidade].join(', '), style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                if (mundial) Text(Patrimonio.tipo, style: context.italico.copyWith(fontSize: 15, height: 1.2, color: t.destaque)),
              ]),
            ),
            if (fui) Text('visitado', style: context.italico.copyWith(fontSize: 15, color: t.destaque)),
          ]),
        ),
      ),
    );
  }

  /// A lista de todos os monumentos: os que o mapa mostra, os visitados por país ou o que se procurou.
  List<Widget Function()> _monumentos(Casa casa, Set<Lugar> fui, String q) {
    final t = context.tons, lugares = casa.cartas.lugares;
    if (lugares == null) return [() => Padding(padding: const EdgeInsets.only(top: 14), child: Text('A carregar a lista…', style: context.italico))];
    final m = Monumentos.de(lugares), nome = nomeDoPais(widget.pais), so = _so(fui);
    final porPais = <String, List<Lugar>>{};
    for (final x in fui) {
      final k = _codigo(casa, x, pais: widget.pais);
      if (widget.pais == null || k == widget.pais) (porPais[k] ??= []).add(x);
    }
    final n = porPais.values.fold<int>(0, (a, l) => a + l.length);
    Widget nota(String s) => Padding(padding: const EdgeInsets.only(top: 14), child: Text(s, style: context.italico));
    final o = <Widget Function()>[
      () => Text(
          n == 0
              ? 'Ainda nenhum visitado${nome == null ? '' : ' em $nome'}'
              : '${conta(n, 'visitado', 'visitados')}${nome != null ? ' em $nome' : porPais.length > 1 ? ' em ${porPais.length} países' : ''}',
          style: context.italico.copyWith(fontSize: 18)),
      () => const SizedBox(height: 8),
      () => Campo('Procurar', _c, dica: 'Nome do monumento ou da cidade', aoMudar: (_) => setState(() {})),
      () => const SizedBox(height: 6),
    ];
    if (q.length > 1) {
      final a = m.procurar(q, so: so), terra = lugares.procurar(q, limite: 1, soTerras: true).firstOrNull;
      o.addAll([
        if (terra != null && terra.chave.startsWith(q)) () => Align(alignment: Alignment.centerLeft, child: Ligacao('Ver o que há em ${terra.nome}', () => _aTerra(terra))),
        for (final x in a) () => _monumento(casa, x, fui.contains(x)),
        if (a.isEmpty) () => nota('Sem resultados.'),
      ]);
      return o;
    }
    if (_genero == _visitados) {
      final ordem = porPais.keys.toList()..sort((a, b) => porPais[b]!.length.compareTo(porPais[a]!.length));
      for (final k in ordem) {
        final l = porPais[k]!..sort((a, b) => lugares.fama(a).compareTo(lugares.fama(b)));
        if (widget.pais == null) {
          o.add(() => Seccao(paises[k] ?? 'Outros', acao: Text('${l.length}', style: context.italico)));
        }
        o.addAll([for (final x in l) () => _monumento(casa, x, true)]);
      }
      if (n == 0) o.add(() => nota('Os das tuas viagens entram sozinhos. Os outros, toca neles e marca.'));
      return o;
    }
    final z = _zona, aqui = z == null ? const <Lugar>[] : m.em(z, so).take(80).toList();
    if (z == null) return o;
    o.add(() => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Text(aqui.isEmpty ? 'Nada nesta zona. Afasta ou move o mapa.' : 'Nesta zona, dos mais conhecidos para os menos', style: context.nota.copyWith(fontSize: 15, color: t.suave))));
    o.addAll([for (final x in aqui) () => _monumento(casa, x, fui.contains(x))]);
    return o;
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final t = context.tons, fui = visitadosDoPatrimonio(casa), q = simplificar(_c.text), estive = _aba == 1 ? monumentosVisitados(casa) : const <Lugar>{};
        final mundo = casa.cartas.lugares?.mundiais ?? const <Patrimonio>[];
        final todos = widget.pais == null ? mundo : mundo.where((p) => _fica(casa, p, widget.pais!)).toList();
        final l = todos.where((p) => _filtro == 0 || fui.contains(p.id) == (_filtro == 1)).toList();
        final sugeridos = _filtro == 1 || q.isNotEmpty
            ? const <Patrimonio>[]
            : Patrimonio.sugeridos(todos, casa.armazem.viagens, casa.armazem.patrimonio);

        final linhas = _aba == 1 ? _monumentos(casa, estive, q) : <Widget Function()>[
          () => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(widget.pais == null ? Patrimonio.tipo : nomeDoPais(widget.pais) ?? Patrimonio.tipo, style: context.titulo(28)),
              ),
          () => Text(
              '${widget.pais == null ? '' : '${Patrimonio.tipo}, '}${todos.where((p) => fui.contains(p.id)).length} de ${todos.length} visitados',
              style: context.italico.copyWith(fontSize: 18)),
          if (sugeridos.isNotEmpty) ...[
            () => const Seccao('Estiveste aqui?'),
            () => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('As tuas viagens passaram a menos de 2 km.', style: context.nota.copyWith(fontSize: 15))),
            for (final p in sugeridos.take(30))
              () => Container(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
                    child: Row(children: [
                      Expanded(child: Text(p.nome, style: context.nome.copyWith(fontSize: 18))),
                      const SizedBox(width: 12),
                      Ligacao('Sim', () => casa.armazem.marcarPatrimonio({p.id: true}), cor: t.destaque),
                      const SizedBox(width: 20),
                      Ligacao('Não', () => casa.armazem.marcarPatrimonio({p.id: false}), cor: t.suave),
                    ]),
                  ),
          ],
          () => const SizedBox(height: 22),
          () => Campo('Procurar', _c, dica: 'Nome do sítio ou do país', aoMudar: (_) => setState(() {})),
          () => Separadores(const [(0, 'Todos'), (1, 'Visitados'), (2, 'Por visitar')], _filtro, (f) => setState(() => _filtro = f)),
        ];
        if (_aba == 1) {
          // Já está tudo.
        } else if (q.length > 1) {
          final a = l
              .where((p) =>
                  p.chave.contains(q) || p.outros.contains(q) || p.paises.any((k) => simplificar(paises[k] ?? '').contains(q)))
              .toList();
          linhas.addAll([
            for (final p in a) () => _sitio(casa, p, fui.contains(p.id), comPais: true),
            if (a.isEmpty) () => Padding(padding: const EdgeInsets.only(top: 14), child: Text('Sem resultados.', style: context.italico)),
          ]);
        } else if (l.isEmpty) {
          linhas.add(() => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(mundo.isEmpty ? 'A carregar a lista…' : _filtro == 1 ? 'Ainda não marcaste nenhum.' : 'Já visitaste todos.',
                  style: context.italico)));
        } else if (widget.pais != null) {
          linhas.addAll([for (final p in l) () => _sitio(casa, p, fui.contains(p.id))]);
        } else {
          final porPais = <String, List<Patrimonio>>{};
          for (final p in l) {
            for (final k in p.paises) {
              (porPais[k] ??= []).add(p);
            }
          }
          final ordem = porPais.keys.toList()
            ..sort((a, b) => simplificar(paises[a] ?? a).compareTo(simplificar(paises[b] ?? b)));
          for (final k in ordem) {
            final on = _filtro == 1 || _abertos.contains(k), x = porPais[k]!;
            linhas.add(() => Semantics(
                  button: true,
                  expanded: on,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _abertos.contains(k) ? _abertos.remove(k) : _abertos.add(k)),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 54),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? t.tinta : t.linha))),
                      child: Row(children: [
                        Bandeira(k, largura: 28),
                        const SizedBox(width: 14),
                        Expanded(child: Text(paises[k] ?? k, style: context.nome)),
                        Text('${x.length}', style: context.italico),
                        const SizedBox(width: 8),
                        if (_filtro != 1) Icone(on ? Tracos.cima : Tracos.baixo, cor: t.suave, tamanho: 20),
                      ]),
                    ),
                  ),
                ));
            if (on) linhas.addAll([for (final p in x) () => _sitio(casa, p, fui.contains(p.id))]);
          }
        }
        final vistos = [for (final p in l) if (fui.contains(p.id)) p], teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
        // Abre onde já se esteve ou, num país, no país todo.
        final inicio = [for (final p in widget.pais != null || vistos.isEmpty ? (widget.pais == null ? const <Patrimonio>[] : todos) : vistos) p.lugar.coord];
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 16, 2),
                child: Row(children: [
                  BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context)),
                  const SizedBox(width: 4),
                  Expanded(child: Text(widget.pais == null ? 'Património e monumentos' : 'Monumentos em ${nomeDoPais(widget.pais) ?? widget.pais}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.titulo(25))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Separadores(const [(0, 'Património Mundial'), (1, 'Monumentos')], _aba, (a) => setState(() {
                      _aba = a;
                      _sel = null;
                      _c.clear();
                    })),
              ),
              Expanded(
                child: MapaELista(
                  mapa: _mapa,
                  cima: _aba == 0 || _sel != null || teclado
                      ? null
                      : SizedBox(
                          height: 48,
                          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 0, 14, 6), children: [
                            for (final g in [_todos, _visitados, for (final (n, _) in generosDeMonumento) n])
                              Padding(padding: const EdgeInsets.only(right: 7), child: Escolhido(g, _genero == g, () => _escolheGenero(g, estive))),
                          ]),
                        ),
                  // A escrever, a lista fica com o ecrã.
                  soLista: teclado,
                  filhos: [
                    VistaMapa(
                      casa.cartas,
                      _aba == 1
                          ? CenaMapa(escolhido: _sel, comMonumentos: true, porFama: true, vistos: estive, so: _so(estive))
                          : CenaMapa(mundiais: l, estive: fui, escolhido: _sel, comMonumentos: _filtro != 1),
                      key: _mapa,
                      descricao: 'Mapa do património e dos monumentos',
                      camara: widget.escolhido != null
                          ? Camara(widget.escolhido!.coord.lon, widget.escolhido!.v, 45)
                          : inicio.isEmpty
                              ? Camara(0, vert(32), Palco.larguraDoMapa(context) / 360)
                              : null,
                      inicio: inicio,
                      margens: const [30, 66, 30, 30],
                      ate: 40,
                      reservado: [(s) => Rect.fromLTWH(s.width - 66, s.height - 164, 66, 164)],
                      aoParar: (z) {
                        _zona = z;
                        if (_aba == 1 && _sel == null && _c.text.isEmpty) {
                          if (_rolo.hasClients && _rolo.offset > 0) _rolo.jumpTo(0);
                          setState(() {});
                        }
                      },
                      aoTocar: (_, o) => setState(() => _sel = o is Lugar ? o : null),
                    ),
                    BotoesZoom(_mapa),
                  ],
                  lista: _sel != null
                      ? FichaDoSitio(_sel!, () => setState(() => _sel = null))
                      : ListView.builder(
                          key: PageStorageKey('patrimonio$_aba'),
                          controller: _aba == 1 ? _rolo : null,
                          padding: const EdgeInsets.fromLTRB(22, 0, 22, 40), itemCount: linhas.length, itemBuilder: (_, i) => linhas[i]()),
                ),
              ),
            ]),
          ),
        );
      });
}
