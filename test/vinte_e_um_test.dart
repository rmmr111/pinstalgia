import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/plantas.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final l = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  const cl = Coord(38.7169, -9.1399);
  Paragem p(String n, double a, double b, [Transporte t = Transporte.pe]) => Paragem(n, Coord(a, b), seguinte: t);
  Paragem lx() => Paragem('Lisboa', cl, seguinte: Transporte.aviao);
  List<Paragem> roma() => [p('Coliseu', 41.8902, 12.4922), p('Panteão', 41.8986, 12.4769), p('Fontana di Trevi', 41.9009, 12.4833, Transporte.aviao)];
  Viagem v(List<List<Paragem>> d) => Viagem('x', DateTime(2024, 6, 1), [for (final x in d) Dia(x)], feita: true);
  String mapas(Viagem v) => [for (final x in plantasDe(v, [for (final _ in v.dias) []], l)) for (final y in [x, ...x.fora]) if (y.sitios.isNotEmpty) y.nome].join(',');
  String ruas(Viagem v) => ([for (final z in Cidades.zonas(v, l)) z.nome]..sort()).join(',');

  test('a cidade de onde só se voa não tem mapa', () {
    for (final x in [
      v([[lx(), ...roma(), lx()]]),
      v([[lx(), ...roma()]]),
      v([[lx(), ...roma()], [lx()]]),
      v([[p('Aeroporto de Lisboa', 38.774, -9.134, Transporte.aviao), ...roma()]]),
      v([[Paragem('Lisboa', cl, seguinte: Transporte.carro), p('Aeroporto de Lisboa', 38.774, -9.134, Transporte.aviao), ...roma()]]),
    ]) {
      expect((mapas(x), ruas(x)), ('Roma', 'Roma'));
      expect(plantaDoDia(x, 0, [], l)!.fora.length, 0);
    }
  });

  test('uma escala também não', () {
    expect(mapas(v([[p('Torre dos Clérigos', 41.1458, -8.6139, Transporte.aviao), Paragem('Madrid', const Coord(40.4168, -3.7038), seguinte: Transporte.aviao), ...roma()]])), 'Porto,Roma');
  });

  test('uma cidade visitada continua a ter mapa', () {
    // Viu-se lá alguma coisa.
    expect(mapas(v([[lx(), ...roma()], [p('Castelo de São Jorge', 38.7139, -9.1335), lx()]])).contains('Lisboa'), true);
    // Tem uma foto ou uma nota.
    expect(mapas(v([[lx()..texto = 'Pequeno-almoço na Baixa.', ...roma()]])).contains('Lisboa'), true);
    // Dormiu-se lá.
    final d = v([[lx(), ...roma()]])..alojamentos = [Alojamento('Hotel', cl, noites: {0})];
    expect(mapas(d).contains('Lisboa'), true);
    // O destino, mesmo sem mais nada marcado, não é a partida.
    final paris = v([[lx(), Paragem('Paris', const Coord(48.8566, 2.3522), seguinte: Transporte.aviao)], [lx()]]);
    expect(mapas(paris), 'Paris');
    // Só ida, a acabar noutra cidade.
    expect(mapas(v([[lx(), Paragem('Paris', const Coord(48.8566, 2.3522))]])), 'Paris');
  });

  test('fica no mapa da viagem', () {
    final x = v([[lx(), ...roma(), lx()]]);
    expect((x.paragens.length, soDePassagem(x, l).length), (5, 2));
  });

  test('uma semana em Lisboa com um salto a Sintra', () {
    Paragem porto() => Paragem('Porto', const Coord(41.1496, -8.6110), seguinte: Transporte.aviao);
    List<List<Paragem>> dias(List<Paragem> a, List<Paragem> b) => [
          [porto(), ...a],
          [p('Palácio da Pena', 38.7876, -9.3906)],
          [...b, porto()],
        ];
    String folhas(Viagem v) => [for (final x in plantasDe(v, [for (final _ in v.dias) []], l)) '${x.nome}(${x.sitios.length}) círculos: ${[for (final y in x.fora) y.nome].join(',')}'].join(' | ');
    final cheia = v(dias([p('Castelo de São Jorge', 38.7139, -9.1335), p('Sé de Lisboa', 38.7098, -9.1326)], [p('Praça do Comércio', 38.7075, -9.1364, Transporte.aviao)]));
    print(folhas(cheia));
    expect(folhas(cheia), 'Lisboa(3) círculos: Sintra');
    // Só com o nome da cidade e onde se dormiu.
    final simples = v(dias([p('Lisboa', 38.7169, -9.1399)], [p('Lisboa', 38.7169, -9.1399, Transporte.aviao)]))..alojamentos = [Alojamento('Hotel', cl, noites: {0, 1})];
    print(folhas(simples));
    expect(folhas(simples).contains('Porto'), false);
    expect(folhas(simples).contains('Lisboa') && folhas(simples).contains('Sintra'), true);
    // Quem vive em Lisboa e passeia por lá também tem mapa.
    final ca = v([[Paragem('Lisboa', cl), p('Castelo de São Jorge', 38.7139, -9.1335), p('Sé de Lisboa', 38.7098, -9.1326), p('Praça do Comércio', 38.7075, -9.1364)], [p('Palácio da Pena', 38.7876, -9.3906)]]);
    marcarCasa(ca, ('Lisboa', cl), l);
    print(folhas(ca));
    expect(folhas(ca), 'Lisboa(3) círculos: Sintra');
  });
}
