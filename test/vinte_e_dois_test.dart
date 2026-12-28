import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/aeroportos.dart';
import 'package:pinstalgia/dados/encontrar_fotos.dart';
import 'package:pinstalgia/dados/especie.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/serpentina.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List _d(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final l = Lugares.ler(_d('localidades.tsv'), _d('sitios.tsv'), _d('patrimonio.tsv'));

  Viagem baden(Coord foto, {int auto = 1, String nome = 'Faro', String texto = ''}) {
    final faro = Paragem(nome, const Coord(37.0194, -7.9304), seguinte: Transporte.aviao, fotos: ['a.webp'], tiradas: {'a.webp': Tirada(DateTime(2026, 12, 11, 6), foto)}, texto: texto)..auto = auto;
    final v = Viagem('Baden', DateTime(2026, 12, 11), [
      Dia([faro, Paragem('Baden-Baden', const Coord(48.7606, 8.2397))]),
      Dia([Paragem('Baden-Baden', const Coord(48.7606, 8.2397))]),
    ], feita: true);
    marcarCasa(v, ('Albufeira', const Coord(37.0891, -8.2479)), l);
    return v;
  }

  test('fotos no aeroporto não são uma visita, no centro são', () {
    expect((noAeroporto(const Coord(37.0144, -7.9659)), noAeroporto(const Coord(37.0137, -7.9350))), (true, false));
    expect((noAeroporto(const Coord(38.7742, -9.1342)), noAeroporto(const Coord(38.7078, -9.1366))), (true, false));
    bool conta(Viagem v) => visita(v.paragens.first, l);
    expect(conta(baden(const Coord(37.0170, -7.9690))), false);
    expect(conta(baden(const Coord(37.0137, -7.9350))), true);
    // O nome da rua do aeroporto, dado pela app, não muda nada.
    expect(conta(baden(const Coord(37.0170, -7.9690), auto: 3, nome: 'Avenida Pinto de Almeida')), false);
    // Se escreveste sobre lá, conta.
    expect(conta(baden(const Coord(37.0170, -7.9690), texto: 'Jantar em Faro')), true);
  });

  test('os monumentos da viagem, pela ordem e só uma vez', () {
    final v = Viagem('Roma', DateTime(2026, 6, 1), [
      Dia([Paragem('Coliseu', const Coord(41.8902, 12.4922)), Paragem('Panteão', const Coord(41.8986, 12.4769)), Paragem('Aeroporto de Fiumicino', const Coord(41.80, 12.25))]),
      Dia([Paragem('Coliseu', const Coord(41.8902, 12.4922)), Paragem('Hotel Roma', const Coord(41.95, 12.60))]),
    ], feita: true);
    final m = monumentosDe(v, l);
    expect([for (final x in m) x.nome].join('|'), 'Coliseu|Panteão');
    expect((m.first.icone, m.first.mundial, m.last.icone), (13, true, 12));
    // Uma cidade com uma foto ao lado de um monumento.
    final w = Viagem('Roma', DateTime(2026, 6, 1), [
      Dia([Paragem('Roma', const Coord(41.9, 12.48), fotos: ['a.webp'], tiradas: {'a.webp': Tirada(DateTime(2026, 6, 1, 10), const Coord(41.9009, 12.4834))})..auto = 1]),
    ], feita: true);
    expect(monumentosDe(w, l).single.nome, 'Fontana di Trevi');
  });

  test('encontra as fotos com o relógio noutro fuso, e não inventa', () async {
    final q = DateTime(2026, 7, 4, 15, 30);
    final fotos = {1: ('00ff00ff00ff00ff', q.add(const Duration(hours: 2, seconds: 30))), 2: ('ffff0000ffff0000', q), 3: ('1111222233334444', q.add(const Duration(days: 3)))};
    Future<Map<String, int>> procura(String r) => encontrar([(nome: 'x', quando: q, retrato: r)], [for (final e in fotos.entries) (e.key, e.value.$2)], (ids) async => [for (final i in ids) fotos[i]!.$1]);
    expect((await procura('00ff00ff00ff00ff'))['x'], 1);
    expect((await procura('ffff0000ffff0003'))['x'], 2);
    // Noutro dia não se procura.
    expect((await procura('1111222233334444')).isEmpty, true);
    expect((diferenca('ffff0000ffff0000', 'ffff0000ffff0003'), diferenca('', 'ffff0000ffff0000')), (2, 64));
  });
}
