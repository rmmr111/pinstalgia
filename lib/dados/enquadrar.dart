import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/troco.dart';
import 'especie.dart';
import 'modelos.dart';
import 'terras.dart';

/// O que o mapa impresso mostra: os sítios visitados. De onde se veio de avião fica de fora, e a linha sai pela margem.
class Enquadramento {
  Enquadramento(this.pontos, this.fora);
  final List<Coord> pontos;

  /// Os voos que saem do mapa e o que se escreve ao lado, como "de Lisboa".
  final List<(String, List<Coord>)> fora;

  static const _longe = 100.0;

  factory Enquadramento.de(List<List<Paragem>> dias, List<List<Troco>> trocos, Iterable<Coord> camas, Lugares? l) {
    final todas = [for (final d in dias) ...d], grupo = {for (final (i, p) in todas.indexed) p: i};
    void junta(Paragem a, Paragem b) {
      final x = grupo[a], y = grupo[b];
      if (x == null || y == null || x == y) return;
      grupo.updateAll((_, g) => g == y ? x : g);
    }

    for (final t in trocos.expand((t) => t)) {
      if (t.modo != Transporte.aviao) junta(t.a, t.b);
    }
    for (var i = 1; i < todas.length; i++) {
      if (km(todas[i - 1].coord, todas[i].coord) < 60) junta(todas[i - 1], todas[i]);
    }
    final comVisita = {for (final p in todas) if (visita(p, l)) grupo[p]!};
    final centro = [for (final p in todas) if (comVisita.contains(grupo[p])) p.coord];
    bool dentro(Paragem p) => centro.isEmpty || comVisita.contains(grupo[p]) || centro.any((c) => km(c, p.coord) < _longe);

    final pontos = [
      for (final t in trocos.expand((t) => t)) if (dentro(t.a) && dentro(t.b)) ...t.pontos,
      for (final p in todas) if (dentro(p)) p.coord,
      ...camas,
    ];
    final voos = <String, (bool, bool, List<Coord>)>{};
    for (final t in trocos.expand((t) => t)) {
      if (dentro(t.a) == dentro(t.b)) continue;
      final ida = dentro(t.b), p = ida ? t.a : t.b;
      final nome = p.casa && visitaNome(p, l) ? p.nome : l?.cidadeEm(p.coord)?.nome ?? l?.maisPerto(p.coord)?.$1.nome ?? nomeDePassagem(p.nome);
      final x = voos[nome];
      voos[nome] = ((x?.$1 ?? false) || ida, (x?.$2 ?? false) || !ida, x?.$3 ?? t.pontos);
    }
    return Enquadramento(pontos, [
      for (final e in voos.entries) ('${e.value.$1 && e.value.$2 ? '' : e.value.$1 ? 'de ' : 'para '}${e.key}', e.value.$3),
    ]);
  }

  /// O nome dado à casa serve, se não for o do aeroporto.
  static bool visitaNome(Paragem p, Lugares? l) => !especieDe(Paragem(p.nome, p.coord), l).passagem;
}
