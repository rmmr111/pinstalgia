import 'dart:convert';
import 'dart:typed_data';

import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'modelos.dart';
import 'texto.dart';

/// Um sítio do Património Mundial. Alguns têm várias partes, às vezes em países diferentes.
class Patrimonio {
  Patrimonio(this.id, this.nome, this.outros, this.paises, Coord c, int icone, List<(Coord, String)> partes, [this.cidades = ''])
      : chave = simplificar(nome),
        lugar = _lugar(id, nome, c, icone, '', outros),
        partes = [for (final p in partes) _lugar(id, nome, p.$1, icone, p.$2, '')];
  final int id;
  final String nome, chave;

  /// Nomes noutras línguas, já sem acentos e separados por barras.
  final String outros;

  /// Cidades onde fica, quando o nome não o diz. Só serve para procurar.
  final String cidades;
  final List<String> paises;
  final Lugar lugar;
  final List<Lugar> partes;

  List<Lugar> get locais => partes.isEmpty ? [lugar] : partes;

  static const tipo = 'Património Mundial';
  static Lugar _lugar(int id, String nome, Coord c, int icone, String parte, String outros) =>
      Lugar(nome, c, icone: icone, tipo: tipo, outros: outros, mundial: id, parte: parte);

  static List<Patrimonio> ler(Uint8List b) => [
        for (final l in const LineSplitter().convert(utf8.decode(b)))
          if (l.split('\t') case final r when r.length >= 7)
            Patrimonio(int.parse(r[0]), r[1], r[2], r[3].split(','), Coord(double.parse(r[4]), double.parse(r[5])), int.parse(r[6]), [
              if (r.length > 7 && r[7].isNotEmpty)
                for (final p in r[7].split('|'))
                  if (p.split(';') case final q when q.length > 2) (Coord(double.parse(q[0]), double.parse(q[1])), q[2])
            ], r.length > 8 ? r[8] : '')
      ];

  /// Sítios por onde as viagens já feitas passaram perto e a que ainda não se respondeu.
  static List<Patrimonio> sugeridos(List<Patrimonio> todos, Iterable<Viagem> viagens, Map<int, bool> marcas,
      {double ate = 2}) {
    final perto = <(int, int), Coord>{};
    for (final v in viagens.where((v) => !v.exemplo && v.memoria())) {
      for (final p in v.paragens) {
        for (final c in [p.coord, for (final f in p.fotos) if (p.tiradas[f]?.coord case final c?) c]) {
          perto[((c.lat * 200).round(), (c.lon * 200).round())] = c;
        }
      }
    }
    if (perto.isEmpty) return const [];
    bool toca(Lugar l) =>
        perto.values.any((c) => (c.lat - l.coord.lat).abs() < ate / 100 && km(c, l.coord) <= ate);
    return [for (final p in todos) if (!marcas.containsKey(p.id) && p.locais.any(toca)) p];
  }
}
