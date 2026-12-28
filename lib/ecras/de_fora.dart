import 'package:flutter/material.dart';

import '../dados/marcar.dart';
import '../dados/lar.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/partilha.dart';
import '../mapa/geo.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'dormir.dart';
import 'percurso.dart';

/// Um sítio que chegou de outra app, por exemplo com "Partilhar" no Google Maps.
Future<void> juntarDeFora(BuildContext context, String texto) {
  final (nome, c) = lerPartilha(texto);
  return abrirFolha<void>(context, 'Juntar um sítio', (_) => _FolhaDeFora(context, nome, c));
}

class _FolhaDeFora extends StatefulWidget {
  const _FolhaDeFora(this.fora, this.texto, this.coord);
  final BuildContext fora;
  final String texto;
  final Coord? coord;

  @override
  State<_FolhaDeFora> createState() => _FolhaDeForaState();
}

class _FolhaDeForaState extends State<_FolhaDeFora> {
  late Achado? _a = widget.coord == null ? null : Achado(widget.texto.split(',').first, widget.coord!);
  String? _viagem;
  int? _dia;
  bool _comecou = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    final l = Casa.de(context).armazem.viagens;
    _viagem = (viagemDeHoje(l, DateTime.now()) ?? _ordem(l).firstOrNull)?.id;
  }

  /// Primeiro as que estão para vir, da mais próxima à mais distante.
  List<Viagem> _ordem(Iterable<Viagem> l) {
    final planos = [for (final v in l) if (!v.exemplo && !v.memoria()) v]..sort((a, b) => a.inicio.compareTo(b.inicio));
    final feitas = [for (final v in l) if (!v.exemplo && v.memoria()) v]..sort((a, b) => b.inicio.compareTo(a.inicio));
    return [...planos, ...feitas];
  }

  String get _nome => (_a?.nome.isNotEmpty ?? false) ? _a!.nome : 'Sítio';

  void _ponto() {
    final armazem = Casa.de(context).armazem, v = armazem.viagem(_viagem ?? ''), a = _a;
    if (v == null || a == null) return;
    final p = paragemDoAchado(Achado(_nome, a.coord, lugar: a.lugar, morada: a.morada, web: a.web));
    final anular = armazem.mudar(v, () {
      final dia = _dia;
      dia == null ? v.pontos.add(Ponto(p.nome, p.coord, p.icone ?? 8, morada: p.morada)) : juntarAoDia(v, dia.clamp(0, v.dias.length - 1), p);
    });
    Navigator.pop(context);
    if (widget.fora.mounted) avisar(widget.fora, '$_nome juntou-se a ${v.nome}', anular: anular);
  }

  void _dormir() {
    final armazem = Casa.de(context).armazem, v = armazem.viagem(_viagem ?? ''), a = _a;
    if (v == null || a == null) return;
    final novo = Alojamento(_nome, a.coord, morada: a.morada);
    armazem.mudar(v, () => v.dormirEm(novo, {if (v.semDatas) 0 else ...noitesPorMarcar(v)}));
    Navigator.pop(context);
    // Para escolher logo as noites.
    if (widget.fora.mounted) folhaDoAlojamento(widget.fora, v, a: novo);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons, l = _ordem(Casa.de(context).armazem.viagens), a = _a, pronto = a != null && _viagem != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (l.isEmpty)
        Text('Cria primeiro uma viagem, para lhe juntares este sítio.', style: context.nota)
      else ...[
        if (widget.coord == null) Procura('Qual é o sítio', (x) => setState(() => _a = x), rede: true, limpar: false, texto: widget.texto),
        if (a != null) Text([_nome, a.morada].where((s) => s.isNotEmpty).join(', '), style: context.nome),
        const Seccao('Em que viagem'),
        for (final v in l.take(6))
          Semantics(
            button: true,
            selected: v.id == _viagem,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _viagem = v.id;
                _dia = null;
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                decoration: BoxDecoration(
                    border: Border(
                        left: BorderSide(color: v.id == _viagem ? t.destaque : const Color(0x00000000), width: 2.5),
                        bottom: BorderSide(color: t.linha))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v.nome, style: context.nome),
                  Text(periodo(v), style: context.italico.copyWith(fontSize: 15)),
                ]),
              ),
            ),
          ),
        if (l.where((v) => v.id == _viagem).firstOrNull case final v?) ...[
          const Seccao('Em que dia'),
          const SizedBox(height: 10),
          EscolhaDeDia(v, _dia, (i) => setState(() => _dia = i), marcado: true),
        ],
        const SizedBox(height: 16),
        Botao('Juntar à viagem', pronto ? _ponto : null, cheio: true),
        const SizedBox(height: 10),
        Botao('É onde vou dormir', pronto ? _dormir : null),
      ],
    ]);
  }
}
