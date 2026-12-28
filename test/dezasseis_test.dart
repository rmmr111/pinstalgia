import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/enquadrar.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/pdf.dart';
import 'package:pinstalgia/dados/plantas.dart';
import 'package:pinstalgia/dados/sugestoes.dart';
import 'package:pinstalgia/dados/texto.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';
import 'package:pinstalgia/mapa/troco.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));
Paragem p(String n, double a, double b, [Transporte t = Transporte.pe]) => Paragem(n, Coord(a, b), seguinte: t);
List<List<Troco>> diretos(Viagem v) => [
      for (final d in v.dias)
        [
          for (var i = 0; i + 1 < d.paragens.length; i++)
            Troco(d.paragens[i], d.paragens[i + 1], d.paragens[i].seguinte, [d.paragens[i].coord, d.paragens[i + 1].coord], km(d.paragens[i].coord, d.paragens[i + 1].coord))
        ]
    ];

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));

  Viagem grecia() {
    final v = Viagem('Grécia', DateTime(2023, 11, 14), [
      Dia([p('Faro', 37.0194, -7.9304, Transporte.carro), p('Aeroporto de Lisboa', 38.774, -9.134, Transporte.aviao), p('Aeroporto de Atenas', 37.9364, 23.9445)]),
      Dia([p('Ermou', 37.9766, 23.7270), p('Pnyx', 37.9717, 23.7193), p('Philopappos', 37.9673, 23.7212), p('Syntagma', 37.9755, 23.7348), p('Marina', 37.9300, 23.6850)]),
      Dia([p('Cabo Súnio', 37.6502, 24.0245), p('Areópago', 37.9722, 23.7236)]),
      Dia([p('Meteora', 39.7217, 21.6306), p('Mosteiro de Rousanos', 39.7235, 21.6330)]),
      Dia([p('Museu Arqueológico', 37.9891, 23.7327), p('Aeroporto de Atenas', 37.9364, 23.9445, Transporte.aviao), p('Aeroporto de Lisboa', 38.774, -9.134, Transporte.carro), p('Faro', 37.0194, -7.9304)]),
    ]);
    marcarCasa(v, ('Faro', const Coord(37.0194, -7.9304)), lugares);
    return v;
  }

  test('sítios isolados vão em círculos, e os vizinhos juntos', () {
    final v = grecia(), l = plantasDe(v, diretos(v), lugares);
    expect(l.length, 1);
    expect(l.first.sitios.length, 6);
    expect([for (final c in l.first.fora) c.sitios.length].join(' '), '1 1 2');
    // Nenhum sítio se perde pelo caminho.
    expect(l.first.sitios.length + l.first.fora.fold(0, (n, c) => n + c.sitios.length), 10);
  });

  test('muitos sítios isolados têm folha própria', () {
    final v = Viagem('Andaluzia', DateTime(2026, 5, 2), [
      Dia([p('Ronda', 36.7423, -5.1671), p('Cádis', 36.5297, -6.2927)]),
      Dia([p('Málaga', 36.7213, -4.4214), p('Nerja', 36.7580, -3.8713)]),
    ]);
    final l = plantasDe(v, diretos(v), lugares);
    expect(l.length, 1);
    expect(l.first.sitios.isEmpty && l.first.fora.length == 4, true);
  });

  test('o mapa da viagem mostra o destino, e o voo sai pela margem', () {
    final v = grecia(), e = Enquadramento.de([for (final d in v.dias) d.paragens], diretos(v), const [], lugares);
    expect(e.pontos.every((c) => c.lon > 15), true);
    expect(e.fora.length, 1);
    expect(e.fora.first.$1, 'Lisboa');
    // De carro, a partida continua no mapa.
    final c = Viagem('Sevilha', DateTime(2026), [Dia([p('Faro', 37.0194, -7.9304, Transporte.carro), p('Giralda', 37.3862, -5.9926)])]);
    marcarCasa(c, ('Faro', const Coord(37.0194, -7.9304)), lugares);
    expect(Enquadramento.de([for (final d in c.dias) d.paragens], diretos(c), const [], lugares).pontos.any((c) => c.lon < -7), true);
  });

  test('acentos soltos juntam-se às letras, também em grego', () {
    expect(compor('Μαρι\u0301να'), 'Μαρ\u03afνα');
    expect(compor('Sa\u0303o Joa\u0303o'), 'São João');
    expect(compor('Évora'), 'Évora');
    Fonte f(String n) => Fonte(File('assets/letra/$n.ttf').readAsBytesSync());
    final l = Letras4({Letra.texto: f('Newsreader-Texto'), Letra.outras: f('Outras')});
    final x = l.partes('Rua Μαρίνα', Letra.texto);
    expect(x.length, 2);
    expect(x.last.$1 == Letra.outras, true);
    expect(l.largura('Μαρίνα', 10) > 20, true);
  });

  test('só com os contornos, os tanques saem e o rio fica', () {
    final tanque = Int32List.fromList([1000, 1000, 1060, 1000, 1060, 1060, 1000, 1060]);
    final rio = Int32List.fromList([0, 2000, 4096, 2100, 4096, 2200, 0, 2100]);
    final m = MapaDeCidade('a', 'Ronda', [
      QuadroDaCidade(1, 1, [PecaDoMapa(Coisa.agua, [tanque, rio]), PecaDoMapa(Coisa.rua, [rio])]),
      QuadroDaCidade(2, 1, [PecaDoMapa(Coisa.agua, [tanque])]),
    ]).aliviado();
    expect(m.quadros.first.pecas.length, 1);
    expect(m.quadros.first.pecas.first.linhas.length, 1);
    expect(m.quadros.last.pecas.isEmpty, true);
  });

  final s = Sugestoes(lugares);
    Viagem sevilha() => Viagem('Sevilha', DateTime(2027, 5, 18), [Dia([p('Hotel', 37.3890, -5.9950)]), Dia()]);

    test('na zona vêm perto, com a UNESCO e os monumentos', () {
      final z = s.naZona(sevilha(), 0);
      expect(z.primeiras.length, 3);
      expect(z.principais.any((x) => x.lugar.mundial > 0) && z.principais.any((x) => x.lugar.mundial == 0), true);
      expect(z.principais.every((x) => x.km <= 10), true);
      expect(z.arredores.every((x) => Sugestao.minutos(x.km) <= 60), true);
      // Um dia vazio conta a partir dos outros.
      expect(s.naZona(sevilha(), 1).vazio, false);
    });

    test('para um dia fora são terras a mais de uma hora', () {
      final l = s.diasFora(sevilha());
      expect(l.any((t) => t.nome.startsWith('C') && t.mundial), true);
      expect(l.every((t) => Sugestao.minutos(t.km) >= 55 && t.sitios.isNotEmpty), true);
    });

    test('o que já está na viagem ou se escondeu não volta', () {
      final v = sevilha(), a = s.naZona(v, 0).primeiras;
      v.dias[0].paragens.add(Paragem(a[0].nome, a[0].lugar.coord));
      v.escondidos.add(a[1].chave);
      final b = [for (final x in s.naZona(v, 0).principais) x.chave];
      expect(b.contains(a[0].chave) || b.contains(a[1].chave), false);
      v.semSugestoes = true;
      final w = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
      expect(w.semSugestoes && w.escondidos.contains(a[1].chave), true);
      expect(Sugestoes.pode(w), false);
    });

    test('nas viagens já feitas não aparecem', () {
      expect(Sugestoes.pode(sevilha()), true);
      expect(Sugestoes.pode(sevilha()..aconteceu = true), false);
    });
}
