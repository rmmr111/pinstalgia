import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/sugestoes.dart';
import '../dados/trajeto.dart';
import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'percurso.dart' show EscolhaDeDia;

Sugestoes? _feitas;

/// As sugestões, sobre os monumentos que já vêm na app. Nulo enquanto não se abrem.
Sugestoes? sugestoesDe(Casa casa) {
  final l = casa.cartas.lugares;
  if (l == null) return null;
  if (!identical(_feitas?.l, l) || !identical(_feitas?.base, casa.cartas.base)) _feitas = Sugestoes(l, casa.cartas.base);
  return _feitas;
}

/// O sítio do mapa em que se tocou, com a distância ao dia que lhe fica mais perto.
void abrirSugestaoDoMapa(BuildContext context, Viagem v, Lugar l, int? dia) {
  final d = dia ?? diaMaisPerto(v, l.coord) ?? 0, c = sugestoesDe(Casa.de(context))?.centros(v, d) ?? const <Coord>[];
  abrirSugestao(context, v, Sugestao(l, c.isEmpty ? 0 : c.map((e) => km(e, l.coord)).reduce((a, b) => a < b ? a : b)), d);
}

String _nomeDoDia(Viagem v, int dia) => v.semDatas ? 'à viagem' : 'ao dia ${v.data(dia).day}';

/// Junta sítios sugeridos a um dia, cada um onde obriga a andar menos. Sem dia, ficam à parte.
void juntarSugeridos(BuildContext context, Viagem v, List<Sugestao> l, int? dia) {
  final casa = Casa.de(context), viva = casa.armazem.viagem(v.id);
  if (viva == null || l.isEmpty || dia != null && dia >= viva.dias.length) return;
  Lugarzinho? x;
  final anular = casa.armazem.mudar(viva, () {
    for (final s in l) {
      if (dia == null) {
        viva.pontos.add(Ponto(s.nome, s.lugar.coord, s.lugar.icone < 0 ? 8 : s.lugar.icone));
      } else {
        x = juntarAoTrajeto(viva, Paragem(s.nome, s.lugar.coord, icone: s.lugar.icone < 0 ? null : s.lugar.icone), dia);
        viva.dias[dia].fechado = false;
      }
    }
    if (viva.local.isEmpty || viva.local == 'Destino por definir') viva.local = casa.cartas.lugares?.paisDe(l.first.lugar.coord) ?? viva.local;
  });
  final quem = l.length == 1 ? l.first.nome : conta(l.length, 'sítio', 'sítios');
  avisar(context, dia == null ? '$quem, sem dia marcado' : l.length == 1 && x != null ? '$quem entrou ${ondeEntrou(viva, x!)}' : '$quem no dia ${viva.semDatas ? 1 : viva.data(dia).day}', anular: anular);
}

/// Uma sugestão: o nome abre o painel, o mais junta logo.
class LinhaDeSugestao extends StatelessWidget {
  const LinhaDeSugestao(this.s, {super.key, required this.aoAbrir, this.aoJuntar, this.fim, this.nota});
  final Sugestao s;

  /// Em vez do que é e do tempo até lá.
  final String? nota;
  final VoidCallback aoAbrir;
  final VoidCallback? aoJuntar;
  final Widget? fim;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
        child: Row(children: [
          Expanded(
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: aoAbrir,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Row(children: [
                    SeloPonto(s.lugar.icone < 0 ? 8 : s.lugar.icone, leve: true, mundial: s.lugar.mundial > 0),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.nome, style: context.nome.copyWith(fontSize: 18)),
                        Text(nota ?? s.diz, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          if (fim != null) fim! else if (aoJuntar != null) BotaoIcone(Tracos.mais, 'Juntar ${s.nome}', aoJuntar, cor: context.tons.destaque),
        ]),
      );
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto, {this.acao});
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(texto, style: context.italico.copyWith(fontSize: 17, color: context.tons.tinta)))),
          if (acao != null) acao!,
        ]),
      );
}

/// Por baixo dos sítios de um dia por fazer: três sugestões da zona.
class SugeridoNaZona extends StatelessWidget {
  const SugeridoNaZona(this.v, this.dia, {super.key});
  final Viagem v;
  final int dia;

  @override
  Widget build(BuildContext context) {
    final z = sugestoesDe(Casa.de(context))?.naZona(v, dia);
    if (z == null || z.vazio) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 2, 8, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _Titulo('Sugerido na zona', acao: Ligacao('Ver todas', () => verSugestoes(context, v, dia), corpo: 15)),
        for (final s in z.primeiras) LinhaDeSugestao(s, aoAbrir: () => abrirSugestao(context, v, s, dia), aoJuntar: () => juntarSugeridos(context, v, [s], dia)),
      ]),
    );
  }
}

/// Todas as sugestões para um dia, em três grupos.
Future<void> verSugestoes(BuildContext fora, Viagem v, int dia) => abrirFolha<void>(
    fora,
    'Por perto',
    (_) => Atento((c, casa) {
          final viva = casa.armazem.viagem(v.id), s = sugestoesDe(casa);
          if (viva == null || dia >= viva.dias.length) return const SizedBox();
          if (s == null) return Text('A carregar os monumentos…', style: c.italico);
          final z = s.naZona(viva, dia);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (z.vazio) Text('Não conheço monumentos por aqui. Podes sempre juntar um sítio à mão, no +.', style: c.italico),
            for (final (nome, l) in [('A não perder', z.principais), ('Menos conhecidos', z.outros), ('Nos arredores', z.arredores)])
              if (l.isNotEmpty) ...[
                _Titulo(nome),
                for (final x in l)
                  LinhaDeSugestao(x, aoAbrir: () => abrirSugestao(fora, viva, x, dia), aoJuntar: () => juntarSugeridos(fora, viva, [x], dia)),
                const SizedBox(height: 12),
              ],
            if (!viva.memoria())
              Align(
                alignment: Alignment.centerLeft,
                child: viva.semSugestoes
                    ? Ligacao('Voltar a mostrar no diário', () => casa.armazem.mudar(viva, () => viva.semSugestoes = false), corpo: 15)
                    : Ligacao('Desligar sugestões nesta viagem', () {
                        Navigator.pop(c);
                        avisar(fora, 'Sugestões desligadas. Continuam no + de cada dia.', anular: casa.armazem.mudar(viva, () => viva.semSugestoes = true));
                      }, corpo: 15, cor: c.tons.suave),
              ),
          ]);
        }));

/// O que é, a que distância fica e em que dia entra.
Future<void> abrirSugestao(BuildContext fora, Viagem v, Sugestao s, int? dia) => abrirFolha<void>(fora, s.nome, (_) => _Painel(fora, v, s, dia));

class _Painel extends StatefulWidget {
  const _Painel(this.fora, this.v, this.s, this.dia);
  final BuildContext fora;
  final Viagem v;
  final Sugestao s;
  final int? dia;

  @override
  State<_Painel> createState() => _PainelState();
}

class _PainelState extends State<_Painel> {
  late int? _dia = widget.dia;

  @override
  Widget build(BuildContext context) {
    final v = widget.v, s = widget.s, casa = Casa.de(context), onde = casa.cartas.lugares?.cidadeEm(s.lugar.coord)?.nome ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text([s.diz, if (onde.isNotEmpty && onde != s.nome) onde].join(', '), style: context.italico.copyWith(fontSize: 17)),
      if (s.lugar.parte.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Faz parte de: ${s.lugar.nome}', style: context.nota)),
      if (v.dias.length > 1) ...[
        const SizedBox(height: 16),
        Text('Em que dia?', style: context.italico.copyWith(fontSize: 15)),
        const SizedBox(height: 8),
        EscolhaDeDia(v, _dia, (i) => setState(() => _dia = i), marcado: true),
      ],
      const SizedBox(height: 18),
      Botao(_dia == null ? 'Guardar sem dia' : 'Juntar ${_nomeDoDia(v, _dia!)}', () {
        Navigator.pop(context);
        juntarSugeridos(widget.fora, v, [s], _dia);
      }, cheio: true),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: Ligacao('Não me interessa', () {
          final viva = casa.armazem.viagem(v.id);
          Navigator.pop(context);
          if (viva == null) return;
          avisar(widget.fora, 'Não volta a ser sugerido', anular: casa.armazem.mudar(viva, () => viva.escondidos.add(s.chave)));
        }, corpo: 15, cor: context.tons.suave),
      ),
    ]);
  }
}

/// No fim dos dias: terras a mais de uma hora, para um dia inteiro.
class ParaUmDiaFora extends StatelessWidget {
  const ParaUmDiaFora(this.v, {super.key});
  final Viagem v;

  @override
  Widget build(BuildContext context) {
    final l = sugestoesDe(Casa.de(context))?.diasFora(v) ?? const <TerraFora>[];
    if (l.isEmpty) return const SizedBox();
    Widget linha(BuildContext c, TerraFora t, VoidCallback f) => Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: f,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.tons.linha))),
              child: Row(children: [
                SizedBox(width: 28, child: Icone(Tracos.carro, cor: c.tons.suave, tamanho: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.nome, style: c.nome.copyWith(fontSize: 18)),
                    Text([t.tempo, if (t.mundial) 'Património Mundial', if (t.sitios.first.nome != t.nome) '${t.sitios.first.nome}${t.sitios.length > 1 ? ' e mais ${t.sitios.length - 1}' : ''}'].join(', '),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: c.italico.copyWith(fontSize: 15, height: 1.2)),
                  ]),
                ),
                Icone(Tracos.voltar, virado: true, cor: c.tons.suave, tamanho: 20),
              ]),
            ),
          ),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(22, 18, 22, 6),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tons.tinta))),
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _Titulo('Para um dia fora',
            acao: l.length < 4
                ? null
                : Ligacao(
                    'Ver todas',
                    () => abrirFolha<void>(
                        context,
                        'Para um dia fora',
                        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                              for (final t in l)
                                linha(c, t, () {
                                  Navigator.pop(c);
                                  _abrirTerra(context, v, t);
                                }),
                            ])),
                    corpo: 15)),
        for (final t in l.take(3)) linha(context, t, () => _abrirTerra(context, v, t)),
      ]),
    );
  }
}

Future<void> _abrirTerra(BuildContext fora, Viagem v, TerraFora t) => abrirFolha<void>(fora, t.nome, (_) => _PainelDaTerra(fora, v, t));

class _PainelDaTerra extends StatefulWidget {
  const _PainelDaTerra(this.fora, this.v, this.t);
  final BuildContext fora;
  final Viagem v;
  final TerraFora t;

  @override
  State<_PainelDaTerra> createState() => _PainelDaTerraState();
}

class _PainelDaTerraState extends State<_PainelDaTerra> {
  late final _sim = {for (final s in widget.t.sitios.take(3)) s};

  /// O primeiro dia ainda vazio ou, se não houver, o último.
  late int _dia = () {
    final i = widget.v.dias.indexWhere((d) => d.paragens.every((p) => p.casa));
    return i < 0 ? widget.v.dias.length - 1 : i;
  }();

  @override
  Widget build(BuildContext context) {
    final v = widget.v, t = widget.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('${t.tempo} de carro, para cada lado', style: context.italico.copyWith(fontSize: 17)),
      const SizedBox(height: 10),
      const _Titulo('O que queres ver'),
      for (final s in t.sitios)
        MergeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _sim.contains(s) ? _sim.remove(s) : _sim.add(s)),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
              child: Row(children: [
                SeloPonto(s.lugar.icone < 0 ? 8 : s.lugar.icone, leve: true, mundial: s.lugar.mundial > 0),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.nome, style: context.nome.copyWith(fontSize: 18)),
                    Text(s.tipo, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                  ]),
                ),
                Checkbox(
                    value: _sim.contains(s),
                    shape: const RoundedRectangleBorder(),
                    side: BorderSide(color: context.tons.tinta),
                    onChanged: (b) => setState(() => b ?? false ? _sim.add(s) : _sim.remove(s))),
              ]),
            ),
          ),
        ),
      if (v.dias.length > 1) ...[
        const SizedBox(height: 14),
        Text('Em que dia?', style: context.italico.copyWith(fontSize: 15)),
        const SizedBox(height: 8),
        EscolhaDeDia(v, _dia, (i) => setState(() => _dia = i ?? _dia), semDia: false),
      ],
      const SizedBox(height: 18),
      Botao(
          'Juntar ${_nomeDoDia(v, _dia)}',
          _sim.isEmpty
              ? null
              : () {
                  Navigator.pop(context);
                  juntarSugeridos(widget.fora, v, [for (final s in t.sitios) if (_sim.contains(s)) s], _dia);
                },
          cheio: true),
    ]);
  }
}
