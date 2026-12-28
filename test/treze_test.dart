import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/especie.dart';
import 'package:pinstalgia/dados/fotos_por_dia.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/resumo.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  final dia = DateTime(2026, 12, 12);

  /// Uma viagem como a 0.12 a deixou: dez fotos espalhadas num só "Perto de".
  Viagem antiga() {
    final onde = [(48.7597, 8.2425), (48.7598, 8.2427), (48.7620, 8.2400), (48.7621, 8.2402), (48.7575, 8.2410)];
    final p = Paragem('Perto de Fabergé Museum', const Coord(48.7602, 8.2413),
        hora: '10:29',
        fotos: [for (var i = 0; i < onde.length; i++) 'f$i'],
        tiradas: {for (final (i, (a, b)) in onde.indexed) 'f$i': Tirada(dia.add(Duration(hours: 10, minutes: i * 20)), Coord(a, b))});
    final longe = Paragem('Baden-Baden, sítio 2', const Coord(48.80, 8.30), hora: '14:00', fotos: ['g'], tiradas: {'g': Tirada(dia.add(const Duration(hours: 14)), const Coord(48.80, 8.30))});
    final meu = Paragem('O nosso café', const Coord(48.7640, 8.2300), texto: 'Bolo.', fotos: ['m'], tiradas: {'m': Tirada(dia.add(const Duration(hours: 16)), const Coord(48.7640, 8.2300))});
    return Viagem('Natal', dia, [Dia([p, longe, meu])], feita: true);
  }

  test('os sítios da versão anterior separam-se e perdem o nome do monumento distante', () {
    final v = antiga(), a = arrumarViagem(v, lugares)!, w = a.viagem;
    expect(w.fotos.length, 7);
    expect(w.paragens.any((p) => p.nome.contains('Fabergé')), false);
    expect(w.paragens.where((p) => p.fotos.contains('f0')).single.fotos.join(','), 'f0,f1');
    expect(w.paragens.where((p) => p.fotos.contains('f2')).single.fotos.join(','), 'f2,f3');
    expect(w.paragens.where((p) => p.nome == 'O nosso café').single.texto, 'Bolo.');
    expect(arrumarViagem(w, lugares), null);
    // Mais de cinco quilómetros não se dão como feitos a pé.
    for (final d in w.dias) {
      for (var k = 0; k + 1 < d.paragens.length; k++) {
        if (km(d.paragens[k].coord, d.paragens[k + 1].coord) > 3.5) expect(d.paragens[k].seguinte, Transporte.carro);
      }
    }
  });

  test('nomes das ruas: a mais próxima, sem mexer nos nomes da pessoa', () {
    // Duas ruas num quadro: uma na horizontal, outra na vertical.
    const c = Coord(48.7597, 8.2425);
    final (x, y) = QuadroDaCidade.de(c);
    final (gx, gy) = QuadroDaCidade.global(c);
    final px = (gx - x * 4096).round(), py = (gy - y * 4096).round();
    final m = MapaDeCidade('b', 'Baden-Baden', [
      QuadroDaCidade(x, y, [
        PecaDoMapa(Coisa.nome, [Int32List.fromList([px - 200, py + 8, px + 200, py + 8])], 'Sophienstraße'),
        PecaDoMapa(Coisa.nome, [Int32List.fromList([px + 60, py - 300, px + 60, py + 300])], 'Lange Straße'),
      ])
    ]);
    expect(ruaEm(m, c), 'Sophienstraße');
    expect(ruaEm(m, QuadroDaCidade.doGlobal(gx + 55, gy - 200)), 'Lange Straße');
    expect(ruaEm(m, QuadroDaCidade.doGlobal(gx - 1500, gy - 1500)), '');
    expect(ruaEm(MapaDeCidade.ler(m.escrever()), c), 'Sophienstraße');

    final w = arrumarViagem(antiga(), lugares)!.viagem, falta = semRua(w, lugares), antes = w.fotos.length;
    expect(falta.length > 2, true);
    darNomes(w, {for (final (i, p) in falta.indexed) p.id: i == 0 ? 'Rua da Igreja' : i == 1 ? 'Sophienstraße' : ''});
    expect((w.paragens.first.nome, w.paragens.first.auto), ('Rua da Igreja', 3));
    // Uma rua com nome de igreja não é uma igreja.
    expect(especieDe(w.paragens.first, lugares).icone, -1);
    expect((semRua(w, lugares).length, w.fotos.length), (0, antes));
    expect(w.paragens.any((p) => p.nome == 'O nosso café'), true);
    expect(arrumarViagem(w, lugares), null);
    final q = Viagem.ler(jsonDecode(jsonEncode(w.paraJson())))!;
    expect(q.paragens.first.auto, 3);
  });

  test('nomes das ruas num mapa verdadeiro', () {
    final pasta = Directory('/tmp/omt/t');
    if (!pasta.existsSync()) return;
    final m = MapaDeCidade('z', 'Zurique', [
      for (final f in pasta.listSync().whereType<File>())
        () {
          final p = f.uri.pathSegments.last.split('.').first.split('_').map(int.parse).toList();
          return QuadroDaCidade.daRede(p[0], p[1], f.readAsBytesSync());
        }()
    ]);
    print('Bahnhofstrasse? ${ruaEm(m, const Coord(47.3717, 8.5389))}; Niederdorfstrasse? ${ruaEm(m, const Coord(47.3745, 8.5440))}; Limmatquai? ${ruaEm(m, const Coord(47.3715, 8.5432))}');
  });

  test('distância e tempo entre sítios', () {
    expect(duracao(minutosDe(Transporte.pe, 1.2)), '15 min');
    expect(duracao(3), '3 min');
    expect(duracao(80), '1 h 20');
    expect(duracao(minutosDe(Transporte.carro, 300)), '3 h 45');
    expect(duracao(60), '1 h');
    expect(duracao(3 * 1440), '3 dias');
  });

  test('abrir uma cópia: iguais, mudadas e novas', () async {
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_treze'), a = Armazem(pasta);
    await a.abrir();
    final v = antiga(), outra = Viagem('Outra', DateTime(2025), [Dia([Paragem('A', const Coord(1, 1))])]), igual = Viagem('Igual', DateTime(2024), [Dia([Paragem('B', const Coord(1, 1))])]);
    for (final x in [v, outra, igual]) {
      a.mudar(x, () {});
    }
    await a.esperar();
    final f = File('${pasta.path}/copia.zip');
    await escreverCopia(f, a, a.viagens, fotos: false, definicoes: {'lar': {'nome': 'Lisboa', 'lat': 38.7, 'lon': -9.1}});
    a.mudar(v, () => v.paragens.last.texto = 'Mudei isto.');
    a.apagar(outra);
    final r = await abrirFicheiro(f, a) as Recuperado;
    expect((r.viagens.map((x) => x.nome).join(), r.mudadas.map((x) => x.nome).join(), r.repetidas), ('Outra', 'Natal', 0 + r.repetidas));
    expect(r.mudadas.single.id, v.id);
    expect((r.definicoes as Map)['lar'] is Map, true);
    // Manter as duas dá outro código à da cópia.
    final c = comOutroCodigo(r.mudadas.single);
    expect(c.id != v.id && c.paragens.length == v.paragens.length, true);
    a.repor(jsonEncode(r.mudadas.single.paraJson()));
    expect((a.viagens.length, a.viagem(v.id)!.paragens.last.texto), (2, 'Bolo.'));
    await a.esperar();
    pasta.deleteSync(recursive: true);
  });
}
