import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/palavras.dart';
import 'package:pinstalgia/dados/resumo.dart';
import 'package:pinstalgia/dados/serpentina.dart';
import 'package:pinstalgia/dados/viagem_partilhada.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cartografia.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List _abre(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

const ponte = Coord(50.0865, 14.4114), castelo = Coord(50.0909, 14.4005), palacio = Coord(48.1845, 16.3122), opera = Coord(48.2030, 16.3691);

Viagem praga() => Viagem('Praga e Viena', DateTime(2026, 9, 5), [
      Dia([Paragem('Castelo', castelo, id: 'c'), Paragem('Ponte Carlos', ponte, id: 'p')]),
      Dia([Paragem('Schönbrunn', palacio, id: 's')]),
      Dia([Paragem('Ópera', opera, id: 'o')]),
    ]);

void main() {
  final c = Cartografia()..lugares = Lugares.ler(_abre('localidades.tsv'), _abre('sitios.tsv'), _abre('patrimonio.tsv'), _abre('nacoes.txt'));

  test('de uma cidade para a outra, sem alojamento', () {
    final v = praga();
    expect(c.voltas(v, 0).$1, null);
    final t = c.voltas(v, 1).$1!;
    expect((t.a.nome, t.b.nome, t.modo), ('Ponte Carlos', 'Schönbrunn', Transporte.carro));
    // Em Viena não se muda de cidade.
    expect(c.voltas(v, 2).$1, null);
    v.dias[1].ida = Transporte.autocarro;
    expect(c.voltas(v, 1).$1!.modo, Transporte.autocarro);
    expect(percorrido(c.doDia(v, 1)).contains('de autocarro'), true);
    v.dias[1].semPassagem = true;
    expect(c.voltas(v, 1).$1, null);
    expect(c.passagem(v, 1) != null, true);
  });

  test('com alojamento fica como era', () {
    final v = praga();
    v.dormirEm(Alojamento('Hotel', const Coord(50.08, 14.43), id: 'h'), {0});
    expect(c.passagem(v, 1), null);
    expect(c.voltas(v, 1).$1!.a.nome, 'Hotel');
    v.dias[1].semVolta = true;
    expect(c.voltas(v, 1).$1, null);
  });

  test('dormir a bordo', () {
    for (final m in Alojamento.meios) {
      final v = praga()..dormirEm(Alojamento('X', ponte, meio: m), {0});
      final t = c.voltas(v, 1).$1!;
      expect((t.a.nome, t.modo), ('Ponte Carlos', m));
      expect(c.voltas(v, 0).$2, null);
      expect(noMar(v, 1), m == Transporte.cruzeiro);
      expect(estacoesDe(v, [for (final d in v.dias) c.trocos(d)], c.lugares, voltas: [for (var i = 0; i < 3; i++) c.voltas(v, i)]).first.modo, m);
      final w = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
      expect(w.alojamentos.single.meio, m);
    }
    // O navio continua escrito como nas versões antigas.
    expect(Alojamento('N', ponte, meio: Transporte.cruzeiro).paraJson()['aboard'], true);
    expect(Alojamento.ler({'name': 'N', 'lat': 1, 'lon': 1, 'aboard': 'foguetão'})!.bordo, false);
  });

  test('duas noites a caminho, com um dia vazio pelo meio', () {
    final v = praga();
    v.dias.insert(1, Dia());
    v.dormirEm(Alojamento('Transiberiano', ponte, meio: Transporte.comboio), {0, 1});
    expect(aCaminho(v, 1), true);
    expect(tituloDoDia(v, v.dias[1]), 'Dia a caminho');
    expect(c.voltas(v, 2).$1!.a.nome, 'Ponte Carlos');
  });

  test('gravar e partilhar', () {
    final v = praga();
    v.dias[1]
      ..ida = Transporte.autocarro
      ..semPassagem = true;
    final w = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect((w.dias[1].ida, w.dias[1].semPassagem), (Transporte.autocarro, true));
    // Numa viagem partilhada sem alojamentos, o comboio da noite vê-se na passagem. O hotel não.
    final n = praga()..dormirEm(Alojamento('Noturno', ponte, meio: Transporte.comboio), {0});
    n.dormirEm(Alojamento('Hotel', opera), {1});
    n.dias[2].ida = Transporte.pe;
    final x = Viagem.ler({...dadosDaPartilha(n, leva: Leva.plano), 'id': 'x'})!;
    expect(x.alojamentos, <Alojamento>[]);
    expect(c.voltas(x, 1).$1!.modo, Transporte.comboio);
    expect(x.dias[2].ida, null);
  });

  test('o tempo de autocarro é um pouco maior do que o de carro', () {
    expect(minutosDe(Transporte.autocarro, 300) > minutosDe(Transporte.carro, 300), true);
    expect(Transporte.ler('bus'), Transporte.autocarro);
  });
}
