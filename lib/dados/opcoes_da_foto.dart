import 'modelos.dart';

/// O que se escolheu para uma foto antes de a guardar.
class OpcoesDaFoto {
  bool sitio = false, dia = false, viagem = false;
  String legenda = '';

  /// Não juntar à viagem.
  bool fora = false;
  bool get mexida => sitio || dia || viagem || legenda.isNotEmpty;
}

/// Onde está uma foto: o dia e o sítio.
(Dia, Paragem)? ondeEsta(Viagem v, String f) {
  for (final d in v.dias) {
    for (final p in d.paragens) {
      if (p.fotos.contains(f)) return (d, p);
    }
  }
  return null;
}

/// Passa para a viagem o que se escolheu para cada foto, pelo nome do ficheiro.
void aplicarOpcoes(Viagem v, Map<String, OpcoesDaFoto> l) {
  for (final MapEntry(key: f, value: o) in l.entries) {
    if (o.fora || !o.mexida) continue;
    final e = ondeEsta(v, f);
    if (e == null) continue;
    final (d, p) = e;
    if (o.sitio) p.capa = f;
    if (o.dia) d.foto = f;
    if (o.viagem) v.capa = f;
    if (o.legenda.isNotEmpty) v.legendas[f] = o.legenda;
  }
}

/// As fotos pela ordem em que se folheiam: dia a dia, sítio a sítio.
List<(String, int, Paragem)> fotosPorOrdem(Viagem v) => [
      for (final (i, d) in v.dias.indexed)
        for (final p in d.paragens)
          for (final f in p.fotos) (f, i, p),
    ];
