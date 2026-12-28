import 'package:flutter/material.dart';

import '../dados/especie.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/terras.dart';
import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';

/// O número de cada sítio visitado, seguido na viagem toda.
Map<Paragem, int> numerosDaViagem(Viagem v, Lugares? l) {
  var n = 0;
  return {for (final p in v.paragens) if (visita(p, l)) p: ++n};
}

/// Todos os sítios da viagem no mapa. A casa fica de fora: desenha-se à parte. Os escolhidos vêm no fim, por cima.
List<MarcaMapa> marcasDaViagem(Viagem v, Lugares? l, Set<String> escolhidos, Tons t, {bool Function(Paragem)? mostra}) {
  final n = numerosDaViagem(v, l), cidades = nomesDasTerras(v, l);
  final o = [
    for (final p in v.paragens)
      if (mostra?.call(p) ?? true) if (especieDe(p, l) case final e when !(p.casa && !_deEmbarque(p, l)))
        MarcaMapa(p.nome, p.coord,
            origem: p, numero: n[p] ?? 0, icone: e.passagem ? e.icone : -1, mundial: e.mundial > 0, passagem: e.passagem, favorito: p.favorito,
            cidade: cidades[p] ?? '', cor: escolhidos.contains(p.id) ? (p.favorito ? t.favorito : t.destaque) : null),
  ];
  return [...o.where((m) => m.cor == null), ...o.where((m) => m.cor != null)];
}

bool _deEmbarque(Paragem p, Lugares? l) => especieDe(Paragem(p.nome, p.coord), l).passagem;

/// Onde está a casa de onde se partiu ou aonde se voltou.
Coord? casaNoMapa(Viagem v, Lugares? l) => v.paragens.where((p) => p.casa && !_deEmbarque(p, l)).firstOrNull?.coord;

List<MarcaMapa> marcasDasCamas(Viagem v) => [
      for (final a in v.alojamentos)
        if (!a.bordo) MarcaMapa(a.nome, a.coord, origem: a),
    ];

Paragem paragemDoAchado(Achado a) {
  final i = a.web?.icone ?? ((a.lugar?.monumento ?? false) ? a.lugar!.icone : null);
  return Paragem(a.nome, a.coord, icone: i == 8 || i == 42 || i == 43 || i == 44 ? null : i, morada: a.morada);
}

/// Pergunta em que dia. Devolve -1 para ficar sem dia.
Future<int?> escolherDia(BuildContext context, Viagem v, {bool semDia = true}) async {
  if (v.dias.length == 1 && !semDia) return 0;
  return abrirFolha<int>(context, 'Em que dia?', (c) => EscolhaDeDia(v, null, (i) => Navigator.pop(c, i ?? -1), semDia: semDia));
}

/// Os dias em quadrados pequenos, para tocar num.
class EscolhaDeDia extends StatelessWidget {
  const EscolhaDeDia(this.v, this.dia, this.aoMudar, {super.key, this.semDia = true, this.marcado = false});
  final Viagem v;
  final int? dia;
  final ValueChanged<int?> aoMudar;
  final bool semDia;

  /// Mostrar o escolhido, mesmo quando é "sem dia".
  final bool marcado;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    Widget um(int? i, String nome) {
      final on = i == dia && (i != null || marcado);
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          onTap: () => aoMudar(i),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 62),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(color: on ? t.tinta : null, border: Border.all(color: on ? t.tinta : t.linha)),
            child: Text(nome, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: on ? t.papel : t.tinta)),
          ),
        ),
      );
    }

    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < v.dias.length; i++) um(i, v.semDatas ? 'Momentos' : '${diaCurto(v.data(i))} ${v.data(i).day}'),
      if (semDia) um(null, 'Sem dia'),
    ]);
  }
}
