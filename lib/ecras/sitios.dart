import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../dados/paises.dart';
import '../dados/palavras.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'marcar.dart';
import 'viagem.dart';

/// Todos os sítios de todas as viagens, num só mapa.
class EcraSitios extends StatefulWidget {
  const EcraSitios({super.key});

  @override
  State<EcraSitios> createState() => _EcraSitiosState();
}

class _Sitio {
  _Sitio(this.p, this.v, this.dia);
  final Paragem p;
  final Viagem v;
  final int dia;
}

class _EcraSitiosState extends State<EcraSitios> {
  final _mapa = GlobalKey<EstadoMapa>();
  final _paisDe = <String, String>{};

  void _abrir(_Sitio s) => abrirEcra<void>(context, EcraViagem(s.v.id, dia: s.dia));

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final l = <_Sitio>[];
        for (final v in casa.armazem.viagens) {
          for (final (i, d) in v.dias.indexed) {
            for (final p in d.paragens) {
              if (!l.any((s) => km(s.p.coord, p.coord) < 1.5)) l.add(_Sitio(p, v, i));
            }
          }
        }
        final d = casa.definicoes, claro = Theme.of(context).brightness;
        Color cor(Viagem v) => Tons.para(claro, d.papel, v.cor ?? d.cor).destaque;
        final lugares = casa.cartas.lugares, grupos = <String, List<_Sitio>>{};
        for (final s in l) {
          var pais = _paisDe[s.p.id];
          if (pais == null && lugares != null) {
            pais = _paisDe[s.p.id] = paises[lugares.maisPerto(s.p.coord)?.$1.pais] ?? 'Outros';
          }
          (grupos[pais ?? 'Sítios'] ??= []).add(s);
        }
        final ordem = grupos.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
        final topo = MediaQuery.paddingOf(context).top, margens = [topo + 70, 64.0, 40.0, 60.0];
        return Scaffold(
          body: Column(children: [
            MapaComBotoes([
              VistaMapa(
                casa.cartas,
                CenaMapa(
                  linhas: [
                    for (final v in casa.armazem.viagens)
                      for (final d in v.dias)
                        for (final t in casa.cartas.trocos(d)) LinhaMapa(t.pontos, t.modo, cor: cor(v)),
                  ],
                  paragens: [for (final s in l) MarcaMapa(s.p.nome, s.p.coord, origem: s, cor: cor(s.v))],
                ),
                key: _mapa,
                descricao: 'Mapa com todos os sítios',
                inicio: [for (final s in l) s.p.coord],
                margens: margens,
                reservado: zonasDosBotoes(context),
                aoTocar: (_, o) {
                  if (o is _Sitio) _abrir(o);
                },
              ),
              Positioned(
                  left: 14,
                  top: topo + 12,
                  child: BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context), noMapa: true)),
              BotoesGps(_mapa, topo: topo + 12),
              BotoesZoom(_mapa),
            ], fracao: .5),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(22, 16, 22, 30), children: [
                Text('Todos os sítios', style: context.titulo(36)),
                const SizedBox(height: 4),
                Text(
                    l.isEmpty
                        ? 'Ainda não há sítios. Cria uma viagem para começar.'
                        : lugares == null
                            ? conta(l.length, 'sítio', 'sítios')
                            : '${conta(l.length, 'sítio', 'sítios')} em ${conta(ordem.length, 'país', 'países')}',
                    style: context.italico.copyWith(fontSize: 18)),
                for (final g in ordem) ...[
                  Seccao(g.key,
                      acao: Ligacao('Ver no mapa',
                          () => _mapa.currentState?.enquadrar([for (final s in g.value) s.p.coord], margens: margens))),
                  for (final s in g.value)
                    Semantics(
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _abrir(s),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(s.p.nome, style: context.nome),
                            Row(children: [
                              Container(
                                  width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: cor(s.v))),
                              const SizedBox(width: 8),
                              Expanded(child: Text(s.v.nome, style: context.nota.copyWith(fontSize: 15))),
                            ]),
                          ]),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
          ]),
        );
      });
}
