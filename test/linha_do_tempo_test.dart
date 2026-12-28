import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/linha_do_tempo.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));
const giralda = Coord(37.3862, -5.9926), espanha = Coord(37.3772, -5.9869), ouro = Coord(37.3824, -5.9963), setas = Coord(37.3932, -5.9917);

void main() {
  final l = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  Momento m(int dia, int h, int min, Coord c) => Momento(DateTime(2024, 5, dia, h, min), Coord(c.lat + .0001, c.lon));
  Viagem sevilha() => Viagem('Sevilha', DateTime(2024, 5, 18), [
        Dia([Paragem('La Giralda', giralda), Paragem('Um café', const Coord(37.3870, -5.9930)), Paragem('Plaza de España', espanha)]),
        Dia([Paragem('Setas de Sevilla', setas)]),
      ])..aconteceu = true;
  String nomes(LinhaDoTempo x, int dia) => [for (final p in x.viagem.dias[dia].paragens) p.nome].join(', ');

  test('a ordem e a hora vêm das fotos, e quem não tem fotos segue quem o antecedia', () {
    final v = sevilha(), x = linhaDoTempo(v, [m(18, 16, 0, giralda), m(18, 10, 5, espanha), m(18, 10, 20, espanha)], l);
    expect(nomes(x, 0), 'Plaza de España, La Giralda, Um café');
    expect(x.dias[0].first.hora, '10:05');
    expect(x.dias[0].first.fotos, 2);
    expect(x.dias[0].where((p) => p.outraOrdem).length, 1);
    // A viagem verdadeira não muda antes de se aceitar, e as fotos não entram.
    expect(v.dias[0].paragens.first.nome, 'La Giralda');
    expect(x.viagem.fotos.isEmpty, true);
  });

  test('um sítio novo entra pela hora, e pode recusar-se', () {
    final f = [m(18, 10, 0, giralda), m(18, 12, 0, ouro), m(18, 17, 0, espanha)], x = linhaDoTempo(sevilha(), f, l);
    final novo = x.dias[0].where((p) => p.novo).single;
    expect(x.dias[0].indexOf(novo), 2);
    expect(novo.hora, '12:00');
    final y = linhaDoTempo(sevilha(), f, l, sem: {novo.chave});
    expect(y.viagem.dias[0].paragens.length, 3);
    expect(y.dias[0].any((p) => p.chave == novo.chave), true);
    final z = linhaDoTempo(sevilha(), f, l, nomes: {novo.chave: 'A torre'});
    expect(nomes(z, 0).contains('A torre'), true);
  });

  test('um sítio no dia errado muda de dia, e um sem dia ganha um', () {
    final v = sevilha()..pontos.add(Ponto('Torre del Oro', ouro, 8));
    final x = linhaDoTempo(v, [m(18, 18, 0, setas), m(19, 11, 0, ouro)], l);
    expect(nomes(x, 0).endsWith('Setas de Sevilla'), true);
    expect(nomes(x, 1), 'Torre del Oro');
    expect(x.viagem.pontos.isEmpty, true);
    expect(x.dias[0].last.deDia, 1);
    expect(x.dias[1].single.deDia, -1);
    // Recusado, fica onde estava.
    final y = linhaDoTempo(v, [m(18, 18, 0, setas)], l, sem: {v.dias[1].paragens.single.id});
    expect(nomes(y, 1), 'Setas de Sevilla');
  });

  test('a casa, o alojamento e outras datas não contam', () {
    final v = sevilha();
    v.alojamentos.add(Alojamento('Hotel', const Coord(37.3900, -5.9990), noites: {0}));
    v.dias[0].paragens.insert(0, Paragem('Faro', const Coord(37.0194, -7.9304)));
    v.dias[1].paragens.add(Paragem('Faro', const Coord(37.0194, -7.9304)));
    marcarCasa(v, ('Faro', const Coord(37.0194, -7.9304)), l);
    final x = linhaDoTempo(v, [m(18, 8, 0, const Coord(37.0194, -7.9304)), m(18, 9, 0, const Coord(37.3899, -5.9990)), m(25, 9, 0, giralda)], l);
    expect(x.foraDasDatas, 1);
    expect(x.mudancas, 0);
    final y = linhaDoTempo(v, [m(18, 16, 0, giralda), m(18, 10, 5, espanha)], l);
    expect(nomes(y, 0), 'Faro, Plaza de España, La Giralda, Um café');
    expect(y.viagem.dias[1].paragens.last.casa, true);
  });

  test('a hora escrita à mão fica quando bate certo', () {
    final v = sevilha();
    v.dias[0].paragens.first.hora = '10:00';
    expect(linhaDoTempo(v, [m(18, 10, 40, giralda)], l).mudancas, 0);
    expect(linhaDoTempo(v, [m(18, 15, 0, giralda)], l).dias[0].any((p) => p.outraHora && p.hora == '15:00'), true);
  });
}
