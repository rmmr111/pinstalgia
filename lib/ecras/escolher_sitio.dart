import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../dados/reconhecer.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'marcar.dart';
import 'viagem.dart';

/// Escolhe um sítio no mapa, tocando ou procurando. Devolve onde fica e, se foi procurado, o que é.
Future<Achado?> escolherNoMapa(BuildContext context, String titulo,
        {Coord? onde, List<Coord> perto = const [], String procurar = '', int icone = 8}) =>
    abrirEcra<Achado>(context, _EcraEscolher(titulo, onde, perto, procurar, icone));

class _EcraEscolher extends StatefulWidget {
  const _EcraEscolher(this.titulo, this.onde, this.perto, this.procurar, this.icone);
  final String titulo, procurar;
  final Coord? onde;

  /// Sítios à volta dos quais o mapa abre.
  final List<Coord> perto;
  final int icone;

  @override
  State<_EcraEscolher> createState() => _EcraEscolherState();
}

class _EcraEscolherState extends State<_EcraEscolher> {
  final _mapa = GlobalKey<EstadoMapa>();
  late Coord? _c = widget.onde;
  Achado? _achado;

  /// Os monumentos ao pé de onde se tocou.
  List<Candidato> _aoPe = const [];

  void _achou(Achado a) {
    setState(() {
      _c = a.coord;
      _achado = a;
      _aoPe = const [];
    });
    _mapa.currentState?.irPara(Camara(a.coord.lon, vert(a.coord.lat), a.web == null && !(a.lugar?.monumento ?? false) ? 3000 : 14000));
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final t = context.tons, c = _c, topo = MediaQuery.paddingOf(context).top;
        return Scaffold(
          bottomNavigationBar: Fundo([
            Botao('Ficar com este sítio', c == null ? null : () => Navigator.pop(context, _achado ?? Achado('', c)), cheio: true),
          ]),
          body: Column(children: [
            MapaComBotoes([
              VistaMapa(
                casa.cartas,
                CenaMapa(
                  paragens: [for (final p in widget.perto) MarcaMapa('', p)],
                  destaque: c == null ? null : Ponto('', c, widget.icone),
                ),
                key: _mapa,
                descricao: 'Mapa. Toca para marcar o sítio.',
                camara: widget.onde == null ? null : Camara(widget.onde!.lon, vert(widget.onde!.lat), 9000),
                inicio: widget.perto,
                reservado: zonasDosBotoes(context, direita: 66, baixo: true),
                aoTocar: (p, _) {
                  if (p.valida) {
                    setState(() {
                      _c = p;
                      _achado = null;
                      final l = casa.cartas.lugares;
                      _aoPe = l == null ? const [] : candidatos([p], l, folga: 3).take(3).toList();
                    });
                  }
                },
              ),
              Positioned(
                  left: 14,
                  top: topo + 12,
                  child: BotaoIcone(Tracos.fechar, 'Fechar sem escolher', () => Navigator.pop(context), noMapa: true)),
              Positioned(
                left: 14,
                bottom: 22,
                child: IgnorePointer(
                  child: Container(
                      color: t.papel,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      child: Text(Aparelho.pc ? 'Carrega no mapa para marcar' : 'Toca no mapa para marcar', style: context.italico.copyWith(color: t.tinta))),
                ),
              ),
              BotoesGps(_mapa, topo: topo + 12, aoUsar: (p) => setState(() {
                    _c = p;
                    _achado = null;
                    final l = casa.cartas.lugares;
                    _aoPe = l == null ? const [] : candidatos([p], l, folga: 3).take(3).toList();
                  })),
              BotoesZoom(_mapa),
            ], fracao: .5),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(22, 14, 22, 24), children: [
                Text(widget.titulo, style: context.titulo(28)),
                const SizedBox(height: 14),
                if (_aoPe.isNotEmpty) ...[
                  Text('É algum destes?', style: context.italico),
                  Wrap(spacing: 18, children: [
                    for (final x in _aoPe) Ligacao(x.nome, () => _achou(Achado(x.nome, x.coord, lugar: x.lugar))),
                  ]),
                  const SizedBox(height: 14),
                ],
                Procura('Procurar', _achou,
                    rede: true, limpar: false, texto: widget.procurar, perto: widget.onde ?? widget.perto.firstOrNull, dica: 'Nome, morada ou coordenadas'),
                if (_achado case final a? when a.nome.isNotEmpty)
                  Text([a.nome, a.morada].where((s) => s.isNotEmpty).join(', '), style: context.nota),
              ]),
            ),
          ]),
        );
      });
}
