import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'modelos.dart';

/// A viagem que decorre neste dia, se houver. Uma memória já fechada não conta.
Viagem? viagemDeHoje(Iterable<Viagem> l, DateTime agora) {
  final h = DateTime(agora.year, agora.month, agora.day);
  return l.where((v) => !v.exemplo && !v.feita && !v.semDatas && !h.isBefore(v.data(0)) && h.isBefore(v.data(v.dias.length))).firstOrNull;
}

/// Dia da viagem mais próximo desta data.
int diaMaisProximo(Viagem v, DateTime agora) {
  if (v.semDatas) return 0;
  final a = DateTime.utc(v.inicio.year, v.inicio.month, v.inicio.day);
  return DateTime.utc(agora.year, agora.month, agora.day).difference(a).inDays.clamp(0, v.dias.length - 1);
}

/// Nome e ícone para o sítio onde se está: o monumento ao lado ou a localidade.
(String, int) sitioAqui(Coord c, Lugares? l) {
  if (l == null) return ('${c.lat.toStringAsFixed(4)}, ${c.lon.toStringAsFixed(4)}', 8);
  final perto = l.porPerto([c], ate: .3)..sort((a, b) => a.$2.compareTo(b.$2));
  if (perto.isNotEmpty) return (perto.first.$1.nome, perto.first.$1.icone);
  return (l.nomeDe(c), 8);
}

/// Ícones já usados nas viagens, do mais ao menos frequente.
List<int> iconesMaisUsados(Iterable<Viagem> l, [int quantos = 5]) {
  final n = <int, int>{};
  for (final v in l) {
    for (final p in v.pontos) {
      n[p.icone] = (n[p.icone] ?? 0) + 1;
    }
  }
  final o = n.keys.toList()..sort((a, b) => n[a] != n[b] ? n[b]!.compareTo(n[a]!) : a.compareTo(b));
  return o.take(quantos).toList();
}
