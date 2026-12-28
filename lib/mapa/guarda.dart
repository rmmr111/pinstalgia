/// O que se pode largar da memória: o mais antigo, desde que já não esteja à vista.
/// Numa janela grande cabe muito mais do que [maximo], e largar o que se vê obrigava a abri-lo outra vez, sem parar.
List<K> aLargar<K>(Iterable<K> porOrdem, Map<K, DateTime> usos, DateTime agora, int maximo) {
  final l = porOrdem.toList(), o = <K>[];
  for (final n in l) {
    if (l.length - o.length <= maximo) break;
    final u = usos[n];
    if (u == null || agora.difference(u).inSeconds >= 10) o.add(n);
  }
  return o;
}
