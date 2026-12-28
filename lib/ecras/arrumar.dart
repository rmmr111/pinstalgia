import 'dart:convert';

import 'package:flutter/material.dart';

import '../dados/fotos_por_dia.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'mundo.dart';
import 'ruas.dart';

String _oQueMudou(Arrumacao a) => [
      if (a.novos.isNotEmpty) conta(a.novos.length, 'sítio novo', 'sítios novos'),
      if (a.mexidas > 0) conta(a.mexidas, 'foto mudou de sítio', 'fotos mudaram de sítio'),
      if (a.porArrumar > 0) '${conta(a.porArrumar, 'foto', 'fotos')} por arrumar',
      if (a.nomeAntigo.isNotEmpty) 'nome corrigido',
    ].join(', ');

/// Passa as viagens antigas para os sítios certos. Uma só vez, e com a versão anterior guardada.
Future<void> arrumarTodas(BuildContext context) async {
  final a = Casa.de(context).armazem, l = Casa.de(context).cartas.lugares;
  if (l == null || a.arrumou) return;
  final feitas = <(String, Arrumacao)>[];
  try {
    for (final id in [for (final v in a.viagens) if (!v.exemplo) v.id]) {
      // Um passo de cada vez, para o ecrã não prender.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final v = a.viagem(id), x = v == null ? null : arrumarViagem(v, l);
      if (x == null) continue;
      await a.arrumar(x.viagem);
      feitas.add((id, x));
      debugPrint('[PINSTALGIA_ARRUMAR] ${x.viagem.nome}: ${_oQueMudou(x)}');
    }
    await a.fecharArrumacao();
  } catch (e, s) {
    debugPrint('[PINSTALGIA_ARRUMAR] ERRO $e\n$s');
  }
  if (feitas.isEmpty || !context.mounted) return;
  await _mostrar(context, {for (final (id, x) in feitas) id: _oQueMudou(x)});
}

/// As viagens que ainda podem voltar a como estavam.
Future<void> folhaDasArrumadas(BuildContext context) => _mostrar(context, const {});

Future<void> _mostrar(BuildContext context, Map<String, String> notas) => abrirFolha<void>(
    context,
    'Viagens arrumadas',
    (_) => Atento((c, casa) {
          final a = casa.armazem, l = [for (final v in a.viagens) if (a.arrumadas.contains(v.id)) v]..sort((x, y) => y.inicio.compareTo(x.inicio));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(l.isEmpty ? 'Está tudo como antes.' : 'Cada foto está agora no sítio onde foi tirada, mais separada do que antes. Se preferires como estava, volta atrás.', style: c.nota),
            const SizedBox(height: 10),
            for (final v in l)
              Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.tons.linha))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.nome, style: c.nome),
                      if (notas[v.id] case final n?) Text(n, style: c.nota.copyWith(fontSize: 15, height: 1.2)),
                    ]),
                  ),
                  Ligacao('Voltar atrás', () => a.voltarAtras(v.id), corpo: 15),
                ]),
              ),
            if (notas.isEmpty && l.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('Voltar atrás perde o que mudaste nessa viagem depois de arrumada.', style: c.nota.copyWith(fontSize: 15))),
            if (l.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Botao('Voltar atrás em todas', () async {
                  for (final v in l) {
                    await a.voltarAtras(v.id);
                  }
                }),
              ),
            if (a.viagens.any((v) => !v.exemplo && casa.cartas.porNomear(v) > 0)) ...[
              const SizedBox(height: 14),
              Text('Falta o nome das ruas. Vem com o mapa de cada cidade, que se apaga a seguir.', style: c.nota),
              const SizedBox(height: 10),
              Botao('Acertar mapas', () {
                Navigator.pop(c);
                folhaDosMapas(context);
              }),
            ],
            if (casa.definicoes.lar == null) ...[
              const SizedBox(height: 14),
              Text('Falta dizer onde vives, para a partida e o regresso deixarem de contar como visita.', style: c.nota),
              const SizedBox(height: 10),
              Botao('Definir casa', () => folhaDaCasa(c)),
            ],
            const SizedBox(height: 12),
            Botao('Está bem', () => Navigator.pop(c), cheio: true),
          ]);
        }));

/// Arruma só uma viagem, a pedido.
Future<void> arrumarUma(BuildContext context, Viagem v) async {
  final a = Casa.de(context).armazem, l = Casa.de(context).cartas.lugares, viva = a.viagem(v.id);
  if (l == null || viva == null) return avisar(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
  final x = arrumarViagem(viva, l);
  if (x == null) return avisar(context, 'As fotos já estão nos sítios certos');
  final antes = jsonEncode(viva.paraJson());
  a.repor(jsonEncode(x.viagem.paraJson()));
  final s = _oQueMudou(x);
  avisar(context, s[0].toUpperCase() + s.substring(1), anular: () => a.repor(antes));
}

/// Escolher à mão o sítio das fotos que não trazem local.
Future<void> folhaPorArrumar(BuildContext context, Viagem v, int dia) => abrirFolha<void>(context, 'Fotos por arrumar', (_) => _PorArrumar(v.id, dia));

class _PorArrumar extends StatefulWidget {
  const _PorArrumar(this.id, this.dia);
  final String id;
  final int dia;

  @override
  State<_PorArrumar> createState() => _PorArrumarState();
}

class _PorArrumarState extends State<_PorArrumar> {
  final _escolhidas = <String>{};

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id), t = context.tons;
        if (v == null || widget.dia >= v.dias.length) return const SizedBox();
        final d = v.dias[widget.dia], l = d.porArrumar;
        if (l.isEmpty) return Text('Está tudo arrumado.', style: context.nota);
        _escolhidas.removeWhere((f) => !l.contains(f));
        void poe(Paragem p) {
          final f = _escolhidas.isEmpty ? [...l] : [..._escolhidas];
          casa.armazem.mudar(v, () {
            for (final x in f) {
              moverFoto(v, x, p);
            }
          });
          _escolhidas.clear();
          if (d.porArrumar.isEmpty) Navigator.pop(context);
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Não trazem o local. Toca nas que são do mesmo sítio e escolhe-o em baixo.', style: context.nota),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 3,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final f in l)
                Semantics(
                  selected: _escolhidas.contains(f),
                  child: Container(
                    foregroundDecoration: _escolhidas.contains(f) ? BoxDecoration(border: Border.all(color: t.destaque, width: 4)) : null,
                    child: Foto(f, proporcao: 1, aoTocar: () => setState(() => _escolhidas.contains(f) ? _escolhidas.remove(f) : _escolhidas.add(f))),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(_escolhidas.isEmpty ? 'Pôr todas em' : 'Pôr ${conta(_escolhidas.length, 'foto', 'fotos')} em', style: context.italico),
          for (final p in d.paragens)
            if (!p.casa) Align(alignment: Alignment.centerLeft, child: Ligacao(p.nome, () => poe(p))),
        ]);
      });
}
