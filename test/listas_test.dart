import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/pronto.dart';
import 'package:pinstalgia/mapa/terreno.dart';

Uint8List _gz(String n) => File('assets/dados/$n.gz').readAsBytesSync();
Uint8List _abre(String n) => Uint8List.fromList(gzip.decode(_gz(n)));

void main() {
  test('as listas guardadas dão exatamente o mesmo que os dados', () async {
    final d = await Directory.systemTemp.createTemp('listas');
    final a = Lugares.ler(_abre('localidades.tsv'), _abre('sitios.tsv'), _abre('patrimonio.tsv'), _abre('nacoes.txt'));
    final f = File('${d.path}/terras_1'), velho = File('${d.path}/terras_0')..writeAsStringSync('velho');
    gravarLugares(f, a.terras, a.sitios);
    expect(velho.existsSync(), false);
    final b = Lugares.comListas(lerLugares(f), _abre('patrimonio.tsv'), _abre('nacoes.txt'));
    expect((b.terras.length, b.sitios.length), (a.terras.length, a.sitios.length));
    String r(Lugar l) => '${l.nome}|${l.chave}|${l.outros}|${l.pais}|${l.tipo}|${l.gente}|${l.icone}|${l.coord.lat}|${l.coord.lon}|${l.v}|${l.mundial}|${l.parte}';
    var mal = 0;
    for (final (x, y) in [(a.terras, b.terras), (a.sitios, b.sitios)]) {
      for (var i = 0; i < x.length; i++) {
        if (r(x[i]) != r(y[i])) mal++;
      }
    }
    expect(mal, 0);
    for (final q in ['lisboa', 'Praga', 'Dancing House', 'são', 'Zürich']) {
      expect(b.procurar(q).map(r).toList(), a.procurar(q).map(r).toList());
    }
    expect(b.nomeDe(const Coord(41.15, -8.61)), a.nomeDe(const Coord(41.15, -8.61)));

    final t = Terreno.ler(_abre('terreno.txt')), g = File('${d.path}/relevo_1');
    gravarTerreno(g, t);
    final u = lerTerreno(g);
    List<Object> linhas(Terreno t) => [
          for (final m in [...t.terra, ...t.lagos]) for (final x in m.aneis) ...[x.p.length, x.p.first, x.p.last, x.x0, x.x1, x.y0, x.y1],
          for (final l in [t.cidades, t.costa, t.fronteiras, ...t.rios]) for (final x in l) ...[x.p.length, x.p.first, x.p.last, x.x0, x.y1],
          for (final n in t.nomes) '${n.tipo}${n.nome}${n.x}${n.y}${n.angulo}${n.de}${n.ate}',
          (t.quadros.toList()..sort()).join(','),
        ];
    expect(linhas(u), linhas(t));

    // Estragadas ou a meio: não se lê lixo.
    for (final (x, le) in <(File, void Function(File))>[(f, lerLugares), (g, lerTerreno)]) {
      final b = x.readAsBytesSync();
      for (final mau in [b.sublist(0, b.length ~/ 2), Uint8List(0), Uint8List.fromList([9, ...b.skip(1)])]) {
        x.writeAsBytesSync(mau);
        var falhou = false;
        try {
          le(x);
        } catch (_) {
          falhou = true;
        }
        expect(falhou, true);
      }
    }
    expect(assinatura([_gz('localidades.tsv')]) == assinatura([_gz('sitios.tsv')]), false);
    await d.delete(recursive: true);
  });

  test('preparar as viagens aos poucos', () async {
    final d = await Directory.systemTemp.createTemp('poucos'), a = Armazem(d), vistas = <String>[];
    await a.abrir();
    for (var i = 0; i < 5; i++) {
      a.viagens.add(Viagem('V$i', DateTime(2026), [Dia()], id: '$i'));
    }
    a.aoPreparar = (v) {
      vistas.add(v.id);
      sleep(const Duration(milliseconds: 7));
    };
    expect(await a.prepararAosPoucos(), true);
    expect(vistas.join(), '01234');
    // Uma mudança a meio faz tudo de uma vez, e a que ia a meio desiste.
    vistas.clear();
    final meio = a.prepararAosPoucos();
    a.prepararTodas();
    expect(await meio, false);
    expect(vistas.join(), '001234');
    await d.delete(recursive: true);
  });
}
