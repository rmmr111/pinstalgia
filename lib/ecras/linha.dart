import 'dart:convert';

import 'package:flutter/material.dart';

import '../dados/linha_do_tempo.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../mapa/atlas.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'ficheiros.dart';
import 'reconhecer.dart';
import 'ruas.dart';

/// Escolhem-se as fotos, a app lê-lhes a hora e o local e mostra o itinerário já corrigido, para aceitar.
Future<void> acertarPelasFotos(BuildContext context, Viagem v, [int? dia]) async {
  final casa = Casa.de(context), l = casa.cartas.lugares;
  if (l == null) return avisar(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
  final r = await escolherMomentos(context, v: v, dia: dia);
  final viva = casa.armazem.viagem(v.id);
  if (r == null || viva == null || !context.mounted) return;
  final x = await abrirFolha<LinhaDoTempo>(context, 'Pelas tuas fotos', (_) => ListaDoTempo(viva, r.$1, l, r.$2));
  if (x == null || !context.mounted) return;
  final agora = casa.armazem.viagem(v.id);
  if (agora == null) return;
  final antes = jsonEncode(agora.paraJson());
  casa.armazem.repor(jsonEncode(x.viagem.paraJson()));
  avisar(context, 'Itinerário acertado pelas fotos', anular: () => casa.armazem.repor(antes));
  final nova = casa.armazem.viagem(v.id);
  if (nova != null) await perguntarRuas(context, nova);
}

/// A linha temporal corrigida, dia a dia. O que muda vem marcado e pode desmarcar-se.
class ListaDoTempo extends StatefulWidget {
  const ListaDoTempo(this.v, this.momentos, this.l, this.semLocal, {super.key});
  final Viagem v;
  final List<Momento> momentos;
  final Lugares l;
  final int semLocal;

  @override
  State<ListaDoTempo> createState() => _ListaDoTempoState();
}

class _ListaDoTempoState extends State<ListaDoTempo> {
  final _sem = <String>{}, _nomes = <String, String>{};
  late LinhaDoTempo _x = linhaDoTempo(widget.v, widget.momentos, widget.l);

  void _refaz() => setState(() => _x = linhaDoTempo(widget.v, widget.momentos, widget.l, sem: _sem, nomes: _nomes));

  /// Quantas mudanças entram mesmo.
  int get _quantas => _x.dias.fold(0, (n, d) => n + d.where((p) => p.muda && !_sem.contains(p.chave)).length);

  String _diz(Passo p) {
    final v = widget.v, fora = _sem.contains(p.chave);
    return [
      if (fora) (p.novo || p.deDia == -1 ? 'não entra' : 'fica como estava')
      else if (p.novo) 'sítio novo'
      else if (p.deDia == -1) 'estava sem dia'
      else if (p.deDia != null) 'estava no dia ${v.data(p.deDia!).day}'
      else if (p.outraOrdem) 'mudou de ordem'
      else if (p.outraHora) 'hora acertada',
      if (p.fotos > 0) conta(p.fotos, 'foto', 'fotos'),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons, v = widget.v, n = _quantas;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(
          [
            '${conta(widget.momentos.length, 'foto', 'fotos')} com hora e local',
            if (widget.semLocal > 0) '${widget.semLocal} sem isso, de fora',
            if (_x.foraDasDatas > 0) '${_x.foraDasDatas} de outras datas, de fora',
          ].join('. '),
          style: context.italico),
      const SizedBox(height: 6),
      Text(
          _x.foraDasDatas == widget.momentos.length
              ? 'Nenhuma destas fotos é dos dias desta viagem. Vê se as datas estão certas.'
              : _x.mudancas == 0 && _sem.isEmpty
                  ? 'O itinerário já bate certo com as fotos.'
                  : 'É assim que o itinerário fica. Desmarca o que não quiseres mudar. Toca num sítio novo para lhe mudar o nome.',
          style: context.nota),
      for (final (i, d) in _x.dias.indexed)
        if (d.any((p) => p.muda || p.fotos > 0 || _sem.contains(p.chave))) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.tinta))),
            child: Text(v.semDatas ? 'Momentos' : nomeDoDia(v, i), style: context.titulo(22)),
          ),
          for (final p in d) _linha(p),
        ],
      const SizedBox(height: 18),
      Botao(n == 0 ? 'Nada a mudar' : 'Aceitar ${conta(n, 'mudança', 'mudanças')}', n == 0 ? null : () => Navigator.pop(context, _x), cheio: true),
      const SizedBox(height: 8),
      Text('As fotos não ficam guardadas na app.', style: context.italico.copyWith(fontSize: 15)),
    ]);
  }

  Widget _linha(Passo p) {
    final t = context.tons, fora = _sem.contains(p.chave), escolhe = p.muda || fora, nota = _diz(p);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
      child: Row(children: [
        SizedBox(width: 50, child: Text(fora && p.novo ? '' : p.hora, style: context.italico.copyWith(fontSize: 15))),
        Expanded(
          child: Semantics(
            button: p.novo,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !p.novo || fora
                  ? null
                  : () async {
                      final n = await escolherNome(context, p.p.nome, p.outros);
                      if (n == null || n.isEmpty || !mounted) return;
                      _nomes[p.chave] = n;
                      _refaz();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.p.nome, style: context.nome.copyWith(fontSize: 18, color: fora || !escolhe ? t.suave : null)),
                  if (nota.isNotEmpty) Text(nota, style: context.italico.copyWith(fontSize: 15, height: 1.2, color: escolhe && !fora ? t.destaque : null)),
                  if (!fora)
                    if (talvez(p.p.nome, p.outros, p.duvida) case final n when n.isNotEmpty)
                      Text(n, style: context.italico.copyWith(fontSize: 15, height: 1.2, color: t.tinta)),
                ]),
              ),
            ),
          ),
        ),
        if (escolhe)
          Semantics(
            label: 'Mudar ${p.p.nome}',
            child: Checkbox(
                value: !fora,
                shape: const RoundedRectangleBorder(),
                side: BorderSide(color: t.tinta),
                onChanged: (b) {
                  b ?? false ? _sem.remove(p.chave) : _sem.add(p.chave);
                  _refaz();
                }),
          ),
      ]),
    );
  }
}
