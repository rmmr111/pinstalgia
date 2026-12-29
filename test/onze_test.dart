import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/especie.dart';
import 'package:pinstalgia/dados/fotos_por_dia.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/palavras.dart';
import 'package:pinstalgia/dados/terras.dart';
import 'package:pinstalgia/dados/visitados.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cartografia.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mar.dart';
import 'package:pinstalgia/mapa/terreno.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

// Uma quadrícula de ruas, no formato em que vem da internet.
List<int> _num(int n) {
  final o = <int>[];
  while (n > 127) {
    o.add(n & 127 | 128);
    n >>= 7;
  }
  return o..add(n);
}

List<int> _campo(int n, List<int> b) => [..._num(n << 3 | 2), ..._num(b.length), ...b];
int _zz(int n) => n < 0 ? -n * 2 - 1 : n * 2;

Uint8List _quadricula() {
  List<int> linha(int x, int y, int dx, int dy) => _campo(2, [
        ..._campo(2, [0, 0]),
        ..._num(3 << 3), 2,
        ..._campo(4, [..._num(9), ..._num(_zz(x)), ..._num(_zz(y)), ..._num(8 << 3 | 2), for (var i = 0; i < 8; i++) ...[..._num(_zz(dx)), ..._num(_zz(dy))]]),
      ]);
  return Uint8List.fromList(_campo(3, [
    ..._campo(1, utf8.encode('transportation')),
    for (var i = 0; i <= 8; i++) ...[...linha(i * 512, 0, 0, 512), ...linha(0, i * 512, 512, 0)],
    ..._campo(3, utf8.encode('class')),
    ..._campo(4, _campo(1, utf8.encode('minor'))),
    ..._num(5 << 3), ..._num(4096),
    ..._num(15 << 3), 2, //
  ])
    ..addAll(_campo(3, [
      ..._campo(1, utf8.encode('transportation_name')),
      for (var i = 0; i <= 8; i++) ...linha(0, i * 512, 512, 0),
      ..._campo(3, utf8.encode('name')),
      ..._campo(4, _campo(1, utf8.encode('Rua Comprida'))),
      ..._num(5 << 3), ..._num(4096),
      ..._num(15 << 3), 2, //
    ])));
}

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  Paragem p(String n, double a, double b, [Transporte t = Transporte.pe]) => Paragem(n, Coord(a, b), seguinte: t);

  test('o que cada sítio é: ícone, Património Mundial e passagem', () {
    expect(especieDe(p('Aeroporto de Lisboa', 38.774, -9.134), lugares).passagem, true);
    expect(especieDe(p('Venezia Santa Lucia Station', 45.441, 12.321), lugares).passagem, true);
    expect(especieDe(p('Torre de Belém', 38.6916, -9.2160), lugares).mundial > 0, true);
    final m = especieDe(p('Mercado do Bolhão', 41.1496, -8.6068), lugares);
    expect((m.icone, m.mundial, m.passagem), (38, 0, false));
    expect(especieDe(p('Colosseo', 41.8902, 12.4922), lugares).mundial > 0, true);
    expect(especieDe(p('Sagrada Família', 41.4036, 2.1744), lugares).mundial > 0, true);
    // O Porto é uma cidade, não um porto.
    final porto = especieDe(p('Porto', 41.1496, -8.6110), lugares);
    expect((porto.icone, porto.passagem), (-1, false));
    // O que a pessoa diz vale mais.
    final a = p('Aeroporto de Lisboa', 38.774, -9.134)..passagem = false;
    expect(visita(a, lugares), true);
  });

  test('sítios de passagem não dão nome ao dia nem contam como visita', () {
    final v = Viagem('Itália', DateTime(2022, 10, 1), [
      Dia([p('Aeroporto de Lisboa', 38.774, -9.134, Transporte.aviao), p('Aeroporto Marco Polo', 45.505, 12.352), p('São Marcos', 45.4341, 12.3388), p('Rialto', 45.4380, 12.3359)]),
    ], feita: true);
    expect(tituloPorTerras(v, v.dias[0], lugares), 'Veneza');
    expect(terrasDe(v.paragens, lugares).map((t) => t.nome).toList(), ['Veneza']);
  });

  test('um bairro fica dentro da cidade certa', () {
    final v = Viagem('Florença', DateTime(2022, 10, 1), [
      Dia([p('Duomo di Firenze', 43.7731, 11.2560), p('Mercato di Sant Ambrogio', 43.7708, 11.2676), p('Piazzale Michelangelo', 43.7629, 11.2650)]),
    ]);
    expect(terrasDe(v.paragens, lugares).map((t) => t.nome).toList(), ['Florença']);
  });

  test('de barco contorna-se a terra', () {
    final t = Terreno.ler(dados('terreno.txt'));
    const a = Coord(45.43, 12.33), b = Coord(42.66, 18.08);
    List<Coord>? r;
    for (final (x0, y0, x1, y1) in PedidoDeMar.zonas(a, b)) {
      r ??= caminhoNoMar(PedidoDeMar(a, b, x0, y0, x1, y1, [
        for (final m in t.terra)
          if (m.toca(x0, y0, x1, y1)) [for (final q in m.aneis) q.p]
      ]));
    }
    expect(r != null, true);
    expect(comprimento(r!) / km(a, b) > 1 && comprimento(r) / km(a, b) < 1.4, true);
  });

  test('cruzeiro: dormir a bordo, dia no mar, e tudo se guarda', () {
    final v = Viagem('Cruzeiro', DateTime(2024, 6, 1), [
      Dia([p('Barcelona', 41.38, 2.18, Transporte.cruzeiro)..icone = 5..favorito = true..passagem = false..morada = 'Rua']),
      Dia(),
      Dia([p('Nápoles', 40.85, 14.27)]),
    ])
      ..alojamentos = [Alojamento('Navio', const Coord(41.38, 2.18), noites: {0, 1})..meio = Transporte.cruzeiro]
      ..ruas = true;
    expect(noMar(v, 1), true);
    final x = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!, q = x.dias[0].paragens.single;
    expect((q.icone, q.favorito, q.passagem, q.morada, q.seguinte), (5, true, false, 'Rua', Transporte.cruzeiro));
    expect((x.ruas, x.alojamentos.single.bordo, noMar(x, 1)), (true, true, true));
  });

  test('fotos: a mesma guarda-se uma vez e a leve toma o lugar da antiga', () async {
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_onze'), a = Armazem(pasta);
    await a.abrir();
    final antiga = Uint8List.fromList([0xFF, 0xD8, for (var i = 0; i < 3000; i++) i * 7 % 256]);
    final n = await a.guardarFoto(antiga);
    expect(await a.guardarFoto(antiga), n);
    expect(n.endsWith('.jpg'), true);
    final s = p('Sítio', 41, -8)
      ..fotos.add(n)
      ..nomes[n] = 'Jardim';
    final v = Viagem('Fotos', DateTime(2024), [Dia([s])])..capa = n;
    a.mudar(v, () {});
    await a.esperar();
    expect(a.fotosAntigas.toList(), [n]);
    final leve = Uint8List.fromList([...'RIFF'.codeUnits, 1, 0, 0, 0, ...'WEBP'.codeUnits, for (var i = 0; i < 900; i++) i % 251]);
    await a.trocarFoto(n, leve);
    final x = a.viagem(v.id)!, nova = x.fotos.single;
    expect(nova.endsWith('.webp'), true);
    expect((x.capa, x.paragens.single.nomes[nova]), (nova, 'Jardim'));
    expect((a.fotosAntigas.isEmpty, a.ficheiroDaFoto(n).existsSync(), a.ficheiroDaFoto(nova).lengthSync()), (true, false, leve.length));
    // Fechar e abrir.
    final b = Armazem(pasta);
    await b.abrir();
    expect(b.viagem(v.id)!.capa, nova);
    expect(b.ficheiroDaFoto(nova).existsSync(), true);
    pasta.deleteSync(recursive: true);
  });

  test('acertar mapa: descarrega, guarda os percursos e apaga as ruas', () async {
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_acertar');
    var corta = 1 << 30, pedidos = 0;
    final c = Cidades(pasta, buscar: (u) async {
      if (!u.path.endsWith('.pbf')) return Uint8List.fromList(utf8.encode('{"tiles":["https://exemplo.test/{z}/{x}/{y}.pbf"]}'));
      if (pedidos++ >= corta) throw const SocketException('sem rede');
      return _quadricula();
    });
    await c.abrir();
    final m = Cartografia(c)
      ..lugares = lugares
      ..base = MapaBase.ler(File('assets/dados/mundo.txt').readAsBytesSync(), File('assets/dados/detalhe.txt').readAsBytesSync(),
          File('assets/dados/fronteiras.txt').readAsBytesSync(), dados('paises.txt'));
    final v = Viagem('Portugal', DateTime(2026), [
      Dia([p('A', 41.1496, -8.6109), p('B', 41.1455, -8.6150)]),
      Dia([p('C', 38.7139, -9.1394), p('D', 38.7100, -9.1330)]),
    ]);
    v.dias[1].semPassagem = true;
    expect(m.porAcertar(v).length, 2);
    expect(m.aDescarregar(v) > 0, true);
    // Um sítio que a app fez, à espera do nome da rua.
    v.dias[1].paragens.first.auto = 1;
    v.dias[1].paragens.first.nome = 'Lisboa';
    expect(m.porNomear(v), 1);
    // A ligação falha a meio: a primeira cidade fica feita.
    final porto = Cidades.zonas(v, lugares).first.quadros.length;
    corta = porto;
    Object? erro;
    try {
      await m.acertar(v, [v]);
    } catch (e) {
      erro = e;
    }
    expect(erro is SemRede, true);
    expect((m.porAcertar(v).length, m.aAcertar), (1, null));
    // Outra vez, e fica tudo certo e sem ruas.
    corta = 1 << 30;
    await m.acertar(v, [v], aoNomear: (n) => darNomes(v, n));
    expect((m.porNomear(v), v.dias[1].paragens.first.nome), (0, 'Rua Comprida'));
    expect(m.porAcertar(v).length, 0);
    expect(c.guardados.isNotEmpty && c.guardados.every((g) => g.leve), true);
    final antes = c.ocupado;
    expect(m.trocos(v.dias[0]).single.pontos.length > 2, true);
    // Manter as ruas traz tudo de volta; largar apaga, e os percursos ficam.
    v.ruas = true;
    await m.acertar(v, [v]);
    expect(c.guardados.any((g) => !g.leve) && c.ocupado > antes, true);
    v.ruas = false;
    await m.largarRuas(v, [v]);
    expect(c.guardados.every((g) => g.leve), true);
    expect(m.porAcertar(v).length, 0);
    await c.apagarTudo();
    expect((c.guardados.length, m.porAcertar(v).length), (0, 2));
    pasta.deleteSync(recursive: true);
  });
}
