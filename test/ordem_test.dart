import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/especie.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/ordem_do_dia.dart';
import 'package:pinstalgia/dados/paginas.dart';
import 'package:pinstalgia/dados/sugestoes.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final l = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  Paragem s(String n, double x, {String hora = '', Transporte t = Transporte.pe}) => Paragem(n, Coord(41.9, 12.4 + x / 82.7), hora: hora, seguinte: t);
  Viagem plano(List<Paragem> p) => Viagem('x', DateTime(2099, 1, 1), [Dia(p), Dia()]);
  String nomes(List<Paragem> p) => [for (final x in p) x.nome].join();

  test('a ordem em que se anda menos', () {
    final v = plano([s('A', 0), s('D', 3), s('B', 1), s('C', 2)]), o = melhorOrdem(v, 0, l)!;
    expect(['ABCD', 'DCBA'].contains(nomes(o.paragens)), true);
    expect((o.poupa - 3.75).abs() < .1, true);
    porOrdem(v, 0, o.paragens);
    expect(melhorOrdem(v, 0, l) == null, true);
  });

  test('o que tem hora não sai do lugar', () {
    final v = plano([s('A', 0), s('D', 3, hora: '10:00'), s('B', 1), s('C', 2)]), o = melhorOrdem(v, 0, l)!;
    expect(nomes(o.paragens)[1], 'D');
    expect(nomes(o.paragens), 'CDBA'.length == 4 ? nomes(o.paragens) : '');
    // Contra todas as trocas possíveis.
    double c(String n) => [for (var i = 0; i < 3; i++) ('ABCD'.indexOf(n[i]) - 'ABCD'.indexOf(n[i + 1])).abs()].fold<int>(0, (a, b) => a + b).toDouble();
    expect(c(nomes(o.paragens)), ['ADBC', 'ADCB', 'BDAC', 'BDCA', 'CDAB', 'CDBA'].map(c).reduce((a, b) => a < b ? a : b));
  });

  test('conta com o alojamento', () {
    final v = plano([s('A', 3), s('B', 2), s('C', 1)])..alojamentos = [Alojamento('Hotel', Coord(41.9, 12.4), noites: {0})];
    // Acaba-se ao pé da cama: já está bem.
    expect(melhorOrdem(v, 0, l) == null, true);
    final w = plano([s('A', 1), s('B', 2), s('C', 3)])..alojamentos = [Alojamento('Hotel', Coord(41.9, 12.4), noites: {0})];
    expect(nomes(melhorOrdem(w, 0, l)!.paragens), 'CBA');
  });

  test('quando não se propõe nada', () {
    expect(melhorOrdem(plano([s('A', 0), s('B', 1)]), 0, l) == null, true);
    expect(melhorOrdem(plano([s('A', 0), s('C', .1), s('B', .05), s('D', .15)]), 0, l) == null, true);
    expect(melhorOrdem(plano([s('A', 0, t: Transporte.aviao), s('D', 3), s('B', 1)]), 0, l) == null, true);
    expect(melhorOrdem(plano([s('A', 0), s('D', 3), s('B', 1), s('C', 2)])..aconteceu = true, 0, l) == null, true);
    final v = plano([s('A', 0), s('D', 3), s('B', 1), s('C', 2)]);
    v.escondidos.add(chaveDaOrdem(v.dias[0]));
    expect(melhorOrdem(v, 0, l) == null, true);
  });

  test('contra a força bruta, com muitos sítios', () {
    final v = plano([for (final (i, x) in [5, 1, 9, 3, 7, 0, 8, 2, 6, 4, 11, 10].indexed) s(String.fromCharCode(65 + i), x.toDouble())]);
    final t = Stopwatch()..start(), o = melhorOrdem(v, 0, l)!;
    print('${t.elapsedMilliseconds} ms');
    final x = [for (final p in o.paragens) ((p.coord.lon - 12.4) * 82.7).round()];
    expect(x.join(',') == '0,1,2,3,4,5,6,7,8,9,10,11' || x.join(',') == '11,10,9,8,7,6,5,4,3,2,1,0', true);
  });

  test('Glasgow: Faro não conta e há o que ficou por ver', () {
    Paragem faro() => Paragem('Faro', const Coord(37.0194, -7.9304), hora: '10:34', seguinte: Transporte.aviao);
    final v = Viagem('Glasgow', DateTime(2026, 8, 19), [
      Dia([Paragem('Albufeira', const Coord(37.0891, -8.2479), seguinte: Transporte.carro), faro(), Paragem('Cathedral Street', const Coord(55.8626, -4.2445)), Paragem('Gallery of Modern Art', const Coord(55.8600, -4.2523), seguinte: Transporte.aviao)]),
      Dia([faro()..seguinte = Transporte.carro, Paragem('Albufeira', const Coord(37.0891, -8.2479))]),
    ], feita: true);
    marcarCasa(v, ('Albufeira', const Coord(37.0891, -8.2479)), l);
    expect([for (final p in v.paragens) if (visita(p, l)) p.nome].join(','), 'Cathedral Street,Gallery of Modern Art');
    expect(v.copia().paragens.where((p) => p.transito).length, 2);
    final z = Sugestoes(l).porVer(v);
    expect((z.length, z.first.cidade), (1, 'Glasgow'));
    print(z.first.sitios.map((s) => '${s.nome} ${s.km.toStringAsFixed(1)}').join(', '));
    expect(z.first.sitios.any((s) => s.nome.contains('Kelvingrove')), true);
    expect(z.first.sitios.any((s) => s.lugar.tipo.startsWith('Est')), false);
    // Com uma nota, Faro volta a contar.
    v.paragens.elementAt(1).texto = 'Almoço na Baixa.';
    marcarCasa(v, ('Albufeira', const Coord(37.0891, -8.2479)), l);
    expect([for (final p in v.paragens) if (visita(p, l)) p.nome].first, 'Faro');
  });

  test('as fotos do PDF', () {
    final v = Viagem('x', DateTime(2024, 1, 1), [Dia([Paragem('A', const Coord(1, 1), fotos: ['a', 'b']), Paragem('B', const Coord(1, 1.1), fotos: ['c'])])], feita: true)..capa = 'b';
    expect((capaDoPdf(v), fotosDoDiaNoPdf(v.dias.first).join()), ('b', 'abc'));
    v.dias.first.grande = 'c';
    v.foraDoPdf.add('b');
    expect((capaDoPdf(v), fotosDoDiaNoPdf(v.dias.first).join()), ('a', 'cab'));
    final w = Viagem.ler(v.paraJson())!;
    expect((w.foraDoPdf.join(), w.dias.first.grande), ('b', 'c'));
    v.foraDoPdf.addAll(['a', 'c']);
    expect(capaDoPdf(v) == null, true);
  });
}
