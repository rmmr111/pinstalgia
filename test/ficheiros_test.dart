import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/album.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/continentes.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/cores.dart';
import 'package:pinstalgia/dados/exemplo.dart';
import 'package:pinstalgia/dados/fotos_por_dia.dart';
import 'package:pinstalgia/dados/mapa_impresso.dart';
import 'package:pinstalgia/dados/mapas.dart';
import 'package:pinstalgia/dados/marcar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/ordem.dart';
import 'package:pinstalgia/dados/paginas.dart';
import 'package:pinstalgia/dados/paises.dart';
import 'package:pinstalgia/dados/palavras.dart';
import 'package:pinstalgia/dados/passeio.dart';
import 'package:pinstalgia/dados/patrimonio.dart';
import 'package:pinstalgia/dados/pdf.dart';
import 'package:pinstalgia/dados/plantas.dart';
import 'package:pinstalgia/dados/pontos.dart';
import 'package:pinstalgia/dados/serpentina.dart';
import 'package:pinstalgia/dados/visitados.dart';
import 'package:pinstalgia/dados/zip.dart';
import 'package:pinstalgia/dados/terras.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/terreno.dart';
import 'package:pinstalgia/mapa/troco.dart';
import 'package:pinstalgia/ui/gps.dart';
import 'package:pinstalgia/ui/tracos.dart';

Uint8List dados(String n) {
  final z = File('assets/dados/$n.gz');
  return z.existsSync() ? Uint8List.fromList(gzip.decode(z.readAsBytesSync())) : File('assets/dados/$n').readAsBytesSync();
}

List<List<Troco>> diretos(Viagem v) => [
      for (final d in v.dias)
        [
          for (var i = 0; i + 1 < d.paragens.length; i++)
            Troco(d.paragens[i], d.paragens[i + 1], d.paragens[i].seguinte, [d.paragens[i].coord, d.paragens[i + 1].coord],
                km(d.paragens[i].coord, d.paragens[i + 1].coord))
        ]
    ];

String retrato(Viagem v) => jsonEncode([
      for (final d in v.dias) [for (final p in d.paragens) [p.nome, p.hora, p.plano, p.coord.lat, p.coord.lon]],
      for (final p in v.pontos) [p.nome, p.icone, p.favorito, p.nota, p.morada],
    ]);

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  final mapa = MapaBase.ler(dados('mundo.txt'), dados('detalhe.txt'), dados('fronteiras.txt'), dados('paises.txt'));
  final terreno = Terreno.ler(dados('terreno.txt'));
  final letras = Letras4({
    for (final (l, f) in [
      (Letra.texto, 'Texto'), (Letra.medio, 'Medio'), (Letra.italico, 'Italico'), (Letra.titulo, 'Titulo') //
    ])
      l: Fonte(File('assets/letra/Newsreader-$f.ttf').readAsBytesSync())
  });

  Viagem dificil() => viagemDeExemplo()
    ..nome = 'Verão & "sul" <1>'
    ..pontos.add(Ponto('=SOMA(1)', const Coord(38, -8.5), 2, nota: 'linha 1\nlinha 2, com vírgula', morada: 'Rua "A", 3'));

  test('KML vai e volta sem perder nada', () {
    final v = dificil(), a = v.dias.first.paragens[0], b = v.dias.first.paragens[1];
    v.dias.first.desenhos[Dia.chave(a, b)] = Desenho([a.coord, const Coord(38.45, -8.7), b.coord], 30, Transporte.carro);
    final t = diretos(v)..first[0] = Troco(a, b, Transporte.carro, [a.coord, const Coord(38.45, -8.7), b.coord], 30);
    final m = MapaLido.ler(paraKml(v, t)), n = emViagem(m, lugares);
    expect(m.nome, v.nome);
    expect(m.linhas.length, 9);
    expect(n.dias.length, 5);
    expect(retrato(Viagem('x', v.inicio, n.dias, pontos: n.pontos)), retrato(v));
    expect(n.dias.first.paragens.first.seguinte, Transporte.carro);
    expect(n.dias.first.desenhos.values.single.pontos.length, 3);
    expect(n.dias[1].desenhos.length, 0);
  });

  test('CSV vai e volta e não deixa passar fórmulas', () {
    final v = dificil(), c = paraCsv(v);
    expect(c.contains(",'=") || c.contains("\n'=SOMA(1)"), isTrue);
    final n = emViagem(MapaLido.ler(c), lugares);
    expect(retrato(Viagem('x', v.inicio, n.dias, pontos: n.pontos)), retrato(v));
  });

  test('GPX dá um dia por percurso', () {
    final v = dificil(), n = emViagem(MapaLido.ler(paraGpx(v, diretos(v))), lugares);
    expect(n.dias.length, 5);
    expect(n.dias.first.paragens.map((p) => p.nome).join(','), 'Setúbal,Comporta,Porto Covo');
    expect(n.pontos.length, v.pontos.length);
  });

  test('mapas de fora: My Maps, Takeout, CSV com ponto e vírgula', () {
    final k = MapaLido.ler('<?xml version="1.0"?><!-- a > b --><kml:kml xmlns:kml="x"><Document><name>Meu &amp; teu</name><Folder>'
        '<name>Sítios</name><Placemark><name><![CDATA[Museu <do> Chá]]></name><description><![CDATA[Olá<br>mundo <b>já</b>]]></description>'
        '<Point><coordinates>\n -9.1,38.7,0\n</coordinates></Point></Placemark></Folder></Document></kml:kml>');
    expect(k.nome, 'Meu & teu');
    expect(k.marcas.single.nome, 'Museu <do> Chá');
    expect(k.marcas.single.nota, 'Olá\nmundo já');
    expect(pontoDe(k.marcas.single, lugares).icone, 12);
    final g = MapaLido.ler(
        '{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[-9.1,38.7]},"properties":{"location":{"name":"Praia Grande","address":"Sintra"}}}]}');
    expect(pontoDe(g.marcas.single, lugares).icone, 1);
    final c = MapaLido.ler('Nome;Latitude;Longitude\r\nFaro;37,01;-7,93\r\n');
    expect(c.marcas.single.coord, const Coord(37.01, -7.93));
    for (final mau in ['', 'olá', '<html><p>x</html>', '{"a":1}', '<kml><Document></kml>', '\x00\x01\x02']) {
      Object? e;
      try {
        MapaLido.ler(mau);
      } catch (x) {
        e = x;
      }
      expect(e == null, isFalse);
    }
    expect(nomeDeFicheiro('São Tomé: verão/24?'), 'Sao Tome verao24');
  });

  test('cópia de segurança recupera viagens e fotos, sem repetir', () async {
    final pasta = await Directory.systemTemp.createTemp('copia'), a = Armazem(Directory('${pasta.path}/a'));
    await a.abrir();
    final v = dificil();
    final foto = await a.guardarFoto(Uint8List.fromList(List.generate(5000, (i) => i * 7 % 256)));
    v.dias.first.paragens.first
      ..texto = 'Diário com acentos: ção 😀'
      ..fotos.addAll([foto, 'nao-existe.jpg']);
    a.mudar(v, () {});
    await a.esperar();
    final f = File('${pasta.path}/c.zip');
    expect(await escreverCopia(f, a, a.viagens), 1);

    final b = Armazem(Directory('${pasta.path}/b'));
    await b.abrir();
    final r = await abrirFicheiro(f, b) as Recuperado;
    expect(r.viagens.length, 1);
    expect(r.fotosEmFalta, 1);
    expect(b.ficheiroDaFoto(foto).readAsBytesSync().length, 5000);
    b.mudar(r.viagens.first, () {});
    expect(retrato(b.viagens.single), retrato(v));
    final r2 = await abrirFicheiro(f, b) as Recuperado;
    expect(r2.viagens.length, 0);
    expect(r2.repetidas, 1);
    // Mudada entretanto: vem à parte, para a pessoa decidir.
    b.mudar(b.viagens.single, () => b.viagens.single.nome = 'Mudada');
    final r3 = await abrirFicheiro(f, b) as Recuperado;
    expect(r3.viagens.length, 0);
    expect(r3.mudadas.single.id, v.id);
    expect(b.viagens.single.nome, 'Mudada');

    // Cópia feita no protótipo.
    final p = File('${pasta.path}/p.json')
      ..writeAsStringSync(jsonEncode({
        'tipo': 'copia-de-viagens', 'versao': 1,
        'viagens': [
          {
            'id': '../mau', 'name': 'Nilo', 'from': '2024-03-30', 'kind': 'mem', 'at': null, 'points': [],
            'days': [
              {
                'stops': [
                  {'id': 'a', 'name': 'Luxor', 'lat': 25.7, 'lon': 32.6, 'next': 'train', 'photos': [{'src': 'data:image/jpeg;base64,AQID', 'w': 1, 'h': 1}, {'src': 'x'}]},
                  {'id': 'b', 'name': 'Assuã', 'lat': 24.1, 'lon': 32.9, 'photos': ['../../fora.jpg']},
                ],
                'paths': {'a|b': {'pts': [{'lat': 25.7, 'lon': 32.6}, {'lat': 24.1, 'lon': 32.9}], 'km': 200}},
              }
            ],
          }
        ], //
      }));
    final n = (await abrirFicheiro(p, b) as Recuperado).viagens.single;
    expect(n.id.contains('/'), isFalse);
    expect(n.fotos.length, 1);
    expect(b.ficheiroDaFoto(n.fotos.single).readAsBytesSync().length, 3);
    expect(n.dias.first.desenhos.values.single.modo, Transporte.comboio);
    await b.esperar();
    await pasta.delete(recursive: true);
  });

  test('ZIP de outros programas e ZIP estragado', () async {
    final pasta = await Directory.systemTemp.createTemp('zip'), f = File('${pasta.path}/x.kmz'), z = EscritorZip(f);
    await z.junta('doc.kml', utf8.encode(paraKml(viagemDeExemplo(), diretos(viagemDeExemplo()))), comprimir: true);
    await z.fecha();
    final a = Armazem(pasta);
    expect((await abrirFicheiro(f, a) as MapaLido).nome, 'Costa Vicentina');
    final b = f.readAsBytesSync();
    b[200] ^= 0xFF;
    f.writeAsBytesSync(b);
    Object? e;
    try {
      await abrirFicheiro(f, a);
    } catch (x) {
      e = x;
    }
    expect(e == null, isFalse);
    await pasta.delete(recursive: true);
  });

  test('fotos separadas por dia e por sítio', () {
    final f = [
      FotoLida('a.jpg', DateTime(2024, 3, 30, 9), const Coord(25.697, 32.64)),
      FotoLida('b.jpg', DateTime(2024, 3, 30, 9, 20), const Coord(25.70, 32.641)),
      FotoLida('c.jpg', DateTime(2024, 3, 30, 18), const Coord(24.09, 32.9)),
      FotoLida('d.jpg', DateTime(2024, 4, 1, 10)),
    ];
    final v = Viagem('Nilo', DateTime(2024, 3, 30), List.generate(diasDasFotos(f), (_) => Dia()), feita: true);
    expect(v.dias.length, 3);
    expect(distribuirFotos(v, f, lugares), 0);
    expect(v.dias.first.paragens.map((p) => p.nome).join(','), 'Luxor,Abu Haggag Mosque,Assuã');
    expect(v.dias.first.paragens.first.seguinte, Transporte.pe);
    expect(v.dias.first.paragens[1].seguinte, Transporte.carro);
    expect(v.dias.last.paragens.single.nome, 'Assuã');
    final w = Viagem('Sem local', DateTime(2024, 4, 1), [Dia()], feita: true);
    expect(distribuirFotos(w, [f.last], lugares), 1);
    expect(distribuirFotos(w, [f.last], lugares, onde: const Coord(38.72, -9.14)), 0);
  });

  test('PDF do diário', () {
    final v = dificil();
    v.dias.first.paragens.first.texto = 'Uma frase comprida para encher a folha. ' * 220;
    for (final papel in Papel.values) {
      for (final poupar in [true, false]) {
        final o = Escolhas()
          ..papel = papel
          ..pouparTinta = poupar;
        final m = MapaImpresso(letras, CoresMapa.papelClaro(0xFFFFFF, corDeOrigem, poupar: poupar), base: mapa, terreno: terreno, lugares: lugares, relevo: !poupar);
        final p = Paginas(v, diretos(v), letras, o, m).compor(), l = LivroPdf(letras, titulo: v.nome);
        expect(p.length, greaterThan(1));
        for (final (i, f) in p.indexed) {
          f(l.folha(papel.w, papel.h), i + 1, p.length);
        }
        expect(m.pedidos.isEmpty, poupar);
        final b = l.bytes(), t = latin1.decode(b);
        expect(t.startsWith('%PDF-1.5'), isTrue);
        expect('/Type/Page/'.allMatches(t).length, p.length);
        // O índice do PDF aponta mesmo para cada objeto.
        final x = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(t)![1]!), linhas = t.substring(x).split('\n');
        for (var i = 3; linhas[i].endsWith(' n '); i++) {
          expect(t.startsWith('${i - 2} 0 obj', int.parse(linhas[i].substring(0, 10))), isTrue);
        }
      }
    }
    expect(letras.linhas('a' * 500, 100, 12).every((l) => letras.largura(l, 12) <= 100), isTrue);
  });

  test('mapa em imagem, cidades de perto e serpentina', () {
    final v = dificil(), t = diretos(v), m = MapaImpresso(letras, CoresMapa.papelClaro(0xFAF5EA, corDeOrigem), base: mapa, terreno: terreno, lugares: lugares);
    void desenha(Peca p) {
      expect(p.w > 0 && p.h > 0 && p.cm > 0, isTrue);
      p.desenha(FolhaVazia(p.w, p.h));
      p.desenha(LivroPdf(letras).folha(p.w, p.h));
    }

    for (final x in Medida.values) {
      for (final (deitado, borda, nome) in [(false, false, true), (true, true, true), (false, true, false)]) {
        final p = mapaEmImagem(v, t, m, EscolhasMapa()
          ..medida = x
          ..deitado = deitado
          ..ateBorda = borda
          ..titulo = nome);
        final largura = (deitado && !x.quadrada ? x.h : x.w) + (borda ? .6 : 0);
        expect((p.cm - largura).abs() < 1e-9, isTrue);
        desenha(p);
      }
    }
    for (final c in plantasDe(v, t, lugares)) {
      for (final borda in [true, false]) {
        desenha(mapaEmImagem(v, t, m, EscolhasMapa()..ateBorda = borda, cidade: c, pais: 'Portugal'));
      }
    }

    // Vinte paragens num dia: continua a ser uma só tira, que cabe numa folha.
    final longa = Viagem('Longa', DateTime(2026, 3, 1), [Dia([for (var i = 0; i < 20; i++) Paragem('Sítio $i', Coord(40 + i / 10, -8))])]);
    for (final deitada in [true, false]) {
      final l = serpentinas(letras, longa, diretos(longa), corDeOrigem, deitada: deitada);
      expect(l.length, 1);
      expect(l.single.cm <= 21 && l.single.cm * l.single.h / l.single.w <= 28, isTrue);
      l.forEach(desenha);
    }
    // Numa só cidade contam os sítios.
    final so = Viagem('Só uma', DateTime(2026, 3, 1), [Dia([Paragem('Évora', const Coord(38.57, -7.91)), Paragem('Perto de Évora', const Coord(38.58, -7.9))])]);
    expect(estacoesDe(so, diretos(so), lugares).length, 2);
    serpentinas(letras, so, diretos(so), corDeOrigem, lugares: lugares).forEach(desenha);
    // Uma viagem vazia não rebenta.
    final vazia = Viagem('Vazia', DateTime(2026, 3, 1), [Dia()]);
    desenha(mapaEmImagem(vazia, diretos(vazia), m, EscolhasMapa()));
    expect(serpentinas(letras, vazia, diretos(vazia), corDeOrigem).isEmpty, isTrue);
    expect(paisPerto(mapa, const Coord(37.005, -8.945)), 'PT');
  });

  test('PNG leva o tamanho de impressão', () {
    final png = Uint8List.fromList([for (var i = 0; i < 60; i++) i]), r = comResolucao(png, 300), d = ByteData.sublistView(r);
    expect(r.length, 81);
    expect(latin1.decode(r.sublist(37, 41)), 'pHYs');
    expect(d.getUint32(41), 11811);
    expect(d.getUint32(50), crc32(r.sublist(37, 50)));
    expect(r[54], 33);
  });

  test('cores: leem-se em qualquer papel e vão com a viagem', () {
    for (final fundo in [0xFFFFFF, 0xFAF5EA, 0xF1F2F2, 0x1B1E1F, 0x101213, 0x18203A]) {
      for (final c in [for (final p in paleta) p.$2, 0xFFFF00, 0x000000, 0xFFFFFF, 0x0000FF, 0x00FF00]) {
        expect(contraste(legivel(c, fundo), fundo), greaterThan(4.45));
      }
    }
    expect(legivel(corDeOrigem, 0xFFFFFF), corDeOrigem);
    for (final (_, c) in paleta) {
      final (h, s, v) = paraHsv(c);
      final d = deHsv(h, s, v);
      expect(((c >> 16) - (d >> 16)).abs() <= 1 && ((c & 255) - (d & 255)).abs() <= 1, isTrue);
    }
    final v = dificil()..cor = 0x1F6F78;
    expect(Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!.cor, 0x1F6F78);
    expect(Viagem.ler(dificil().paraJson())!.cor, isNull);
    final k = paraKml(v, diretos(v));
    expect(k.contains('<LineStyle><color>ff786f1f</color>'), isTrue);
    expect(MapaLido.ler(k).mais['cor'], '1f6f78');
  });

  test('ícones: cada um está num só grupo', () {
    final l = [for (final g in gruposIcones) ...g.$2]..sort();
    expect(l.join(','), [for (var i = 0; i < iconesPontos.length; i++) i].join(','));
    for (final i in iconesPontos) {
      for (final d in [i.desenho]) {
        final p = linhasDoIcone(d).expand((l) => l).toList();
        expect(p.length > 3 && p.every((q) => q.$1 >= -.5 && q.$1 <= 24.5 && q.$2 >= -.5 && q.$2 <= 24.5), isTrue);
      }
    }
    expect(lugares.sitios.every((s) => s.icone < iconesPontos.length), isTrue);
    expect(iconesPontos[iconePeloNome('Lago de Como')].nome, 'Lago');
    expect(iconesPontos[lugares.procurar('Blue Mosque').first.icone].nome, 'Mesquita');
  });

  test('marcar aqui escolhe a viagem, o dia e o nome', () {
    final v = Viagem('Alemanha', DateTime(2026, 12, 11), [Dia(), Dia(), Dia()]);
    expect(viagemDeHoje([v], DateTime(2026, 12, 13, 23))?.nome, 'Alemanha');
    expect(viagemDeHoje([v], DateTime(2026, 12, 14)), isNull);
    expect(diaMaisProximo(v, DateTime(2026, 12, 12, 1)), 1);
    expect(diaMaisProximo(v, DateTime(2027, 1, 1)), 2);
    expect(diaMaisProximo(v, DateTime(2026)), 0);
    expect(sitioAqui(const Coord(48.8584, 2.2945), lugares).$1, 'Torre Eiffel');
    expect(sitioAqui(const Coord(48.7606, 8.2397), lugares).$1.isNotEmpty, isTrue);
    v.pontos.addAll([for (final i in [3, 11, 11]) Ponto('x', const Coord(1, 1), i)]);
    expect(iconesMaisUsados([v]).join(','), '11,3');
    final h = DateTime(2026, 12, 12, 15);
    final boa = Posicao(const Coord(1, 1), 8, h);
    expect(Gps.melhor(boa, Posicao(const Coord(1, 1), 60, h.add(const Duration(seconds: 3)))), isFalse);
    expect(Gps.melhor(boa, Posicao(const Coord(1, 1), 60, h.add(const Duration(seconds: 20)))), isTrue);
    expect(Gps.melhor(boa, Posicao(const Coord(1, 1), 5, h.subtract(const Duration(minutes: 2)))), isFalse);
  });

  test('a terra mais próxima é mesmo a mais próxima', () {
    for (var i = 0; i < 150; i++) {
      final c = Coord((i * 37.7) % 150 - 75, (i * 83.3) % 360 - 180);
      final f = math.cos(c.lat * math.pi / 180);
      var m = double.infinity;
      for (final t in lugares.terras) {
        final y = t.coord.lat - c.lat;
        var x = (t.coord.lon - c.lon).abs();
        if (x > 180) x = 360 - x;
        m = math.min(m, y * y + x * x * f * f);
      }
      final p = lugares.maisPerto(c)!.$1.coord;
      var x = (p.lon - c.lon).abs();
      if (x > 180) x = 360 - x;
      expect((p.lat - c.lat) * (p.lat - c.lat) + x * x * f * f, closeTo(m, 1e-9));
    }
  });

  test('países: contornos, bandeiras e continentes', () {
    for (final (c, lat, lon) in [
      ('PT', 38.57, -7.9), ('DE', 48.76, 8.24), ('EG', 24.09, 32.9), ('RU', 66.0, -175.0), ('FJ', -17.8, 178.0),
      ('FR', 48.85, 2.35), ('GF', 4.0, -53.0), ('US', 64.0, -150.0), ('', 35.0, -40.0) //
    ]) {
      expect(mapa.paisEm(Coord(lat, lon)), c);
    }
    for (final c in paises.keys) {
      expect(File('assets/bandeiras/${c.toLowerCase()}.png').existsSync(), isTrue);
      expect(continenteDe(c).isNotEmpty, isTrue);
    }
  });

  test('visitados: só viagens feitas, por país, e o mais longe de casa', () {
    String codigo(Coord c) => lugares.maisPerto(c)!.$1.pais;
    Viagem v(String n, DateTime d, List<Paragem> p, {bool feita = false}) => Viagem(n, d, [Dia(p)], feita: feita);
    const lisboa = Coord(38.72, -9.14), porto = Coord(41.15, -8.61), assua = Coord(24.09, 32.9), berlim = Coord(52.52, 13.4);
    final l = [
      v('Norte', DateTime(2025, 5, 1), [Paragem('Porto', porto), Paragem('Lisboa', lisboa)])..aconteceu = true,
      v('Lisboa', DateTime(2026, 1, 1), [Paragem('Lisboa outra vez', lisboa)])..aconteceu = true,
      v('Nilo', DateTime(2024, 3, 30), [Paragem('Assuã', assua)])..aconteceu = true,
      v('Berlim', DateTime(2027, 3, 30), [Paragem('Berlim', berlim)]),
      Viagem('Sem sítios', DateTime(2020), [Dia()], feita: true, centro: berlim),
    ];
    final r = Visitados.de(l, codigo);
    expect(r.paisesPorOrdem.map((p) => '${p.codigo}${p.viagens.length}${p.sitios.length}').join(','), 'PT22,EG11,DE10');
    expect(r.viagens.first.nome, 'Lisboa');
    expect(r.continentes, 2);
    expect(r.maisLonge(lisboa)!.$1.p.nome, 'Assuã');
    l.first.dias.first.paragens.first.pais = 'ES';
    expect(Visitados.de(l, codigo).pais('ES')!.sitios.single.p.nome, 'Porto');
    expect(Paragem.ler(l.first.dias.first.paragens.first.paraJson())!.pais, 'ES');
    expect(Visitados.de(const [], codigo).paisesPorOrdem.length, 0);
  });

  test('passeio na cidade: sítios, distância a pé e nomes', () {
    DateTime h(int a, int b) => DateTime(2026, 12, 12, a, b);
    final fotos = [
      FotoLida('a.jpg', h(10, 5), const Coord(48.7606, 8.2397)),
      FotoLida('b.jpg', h(10, 9), const Coord(48.7609, 8.2399)),
      FotoLida('c.jpg', h(10, 40), const Coord(48.7560, 8.2420)),
      FotoLida('d.jpg', h(11, 55), const Coord(48.7450, 8.2500)),
      // Três quilómetros em seis minutos não é a andar.
      FotoLida('e.jpg', h(12, 1), const Coord(48.7700, 8.2300)),
      FotoLida('f.jpg', h(12, 30)),
    ];
    final v = Viagem('Baden', DateTime(2026, 12, 12), [
      Dia([Paragem('Baden-Baden', fotos.first.coord!, fotos: [for (final f in fotos) f.nome], tiradas: {for (final f in fotos) f.nome: Tirada(f.quando, f.coord)})])
    ], feita: true);
    final p = v.paragens.single, x = Passeio.de(p)!;
    expect(p.nome, 'Baden-Baden');
    expect(p.fotos.length, 6);
    expect(x.passos.map((s) => s.fotos.length).join(','), '2,1,1,1');
    expect(x.bocados.map((b) => b.aPe).join(','), 'true,true,false');
    expect(x.km, closeTo(2.3, .3));
    expect(x.resumo.startsWith('10:05 às 12:01, cerca de 2,'), isTrue);
    p.nomes['c.jpg'] = 'Jardim';
    expect(x.nomes(p, lugares)[1], 'Jardim');
    expect(x.nomes(p, null).join(','), 'Sítio 1,Jardim,Sítio 3,Sítio 4');
    final q = Paragem.ler(jsonDecode(jsonEncode(p.paraJson())))!;
    expect(Passeio.de(q)!.resumo, x.resumo);
    expect(q.nomes['c.jpg'], 'Jardim');
    q.fotos.removeWhere((f) => f != 'a.jpg' && f != 'b.jpg');
    expect(Passeio.de(q), isNull);
    expect(lugares.monumentoPerto(const Coord(48.8584, 2.2945))!.nome, 'Torre Eiffel');
    expect(kmDePasseio(v.paragens), closeTo(x.km, 1e-9));
  });

  test('exemplo: marcado, e o das versões antigas reconhecido', () {
    expect(viagemDeExemplo().exemplo, isTrue);
    final j = viagemDeExemplo().paraJson()..remove('example');
    expect(Viagem.ler(j)!.exemplo, isTrue);
    j['name'] = 'Outra';
    expect(Viagem.ler(j)!.exemplo, isFalse);
    final k = (viagemDeExemplo()..paragens.first.texto = 'Já escrevi aqui').paraJson()..remove('example');
    expect(Viagem.ler(k)!.exemplo, isFalse);
  });

  test('património mundial: lista completa, procura, vizinhança e sugestões', () {
    final m = lugares.mundiais;
    expect(m.length, 1268);
    expect({for (final p in m) p.id}.length, m.length);
    expect(m.where((p) => p.paises.contains('PT')).length, 17);
    for (final p in m) {
      expect(p.nome.isNotEmpty && p.paises.isNotEmpty && p.paises.every(paises.containsKey), isTrue);
      expect(p.locais.every((l) => l.coord.valida && l.icone >= 0 && l.icone < iconesPontos.length && l.mundial == p.id), isTrue);
    }
    // Um só resultado para o que também era monumento.
    final b = lugares.procurar('Mosteiro da Batalha').where((l) => l.nome == 'Mosteiro da Batalha').toList();
    expect(b.length, 1);
    expect(b.single.mundial, 264);
    const baden = Coord(48.7606, 8.2397);
    final perto = lugares.porPerto([baden]).where((e) => e.$1.mundial == 1613).single;
    expect(perto.$1.parte, 'Baden-Baden');
    final v = Viagem('Baden', DateTime(2025, 12, 12), [Dia([Paragem('Baden-Baden', baden)])], feita: true);
    expect(Patrimonio.sugeridos(m, [v], {}).map((p) => p.id).join(','), '1613');
    expect(Patrimonio.sugeridos(m, [v], {1613: false}), isEmpty);
    expect(Patrimonio.sugeridos(m, [viagemDeExemplo()], {}), isEmpty);
  });

  test('património visitado: guarda, volta a abrir e vai na cópia completa', () async {
    final d = Directory.systemTemp.createTempSync('pin_pat'), e = Directory.systemTemp.createTempSync('pin_pat2');
    final a = Armazem(d);
    await a.abrir();
    a.mudar(Viagem('Um', DateTime(2025), [Dia()]), () {});
    a.marcarPatrimonio({264: true, 265: false});
    await a.esperar();
    final a2 = Armazem(d);
    await a2.abrir();
    expect(a2.patrimonio[264], isTrue);
    expect(a2.patrimonio[265], isFalse);
    final z = File('${d.path}/c.zip');
    await escreverCopia(z, a2, a2.viagens);
    final o = Armazem(e);
    await o.abrir();
    o.marcarPatrimonio({265: true});
    await abrirFicheiro(z, o);
    expect(o.patrimonio[264], isTrue);
    expect(o.patrimonio[265], isTrue);
    await o.esperar();
  });

  test('roda de cores: tudo o que mostra lê-se e não precisa de acertos', () {
    for (final (fundo, escuro) in [
      (0xFFFFFF, false), (0xFAF5EA, false), (0xF1F2F2, false), (0x1B1E1F, true), (0x101213, true), (0x18203A, true), //
    ]) {
      final g = Gama(fundo, escuro);
      for (var h = 0; h < 360; h += 15) {
        for (final s in [0.0, .5, 1.0]) {
          for (final t in [0.0, .5, 1.0]) {
            final c = g.cor(h.toDouble(), s, t);
            expect(legivel(c, fundo, contrasteMinimo(escuro)), c);
            // Voltar a abrir a roda mostra a mesma cor.
            final (a, b, d) = g.onde(c);
            final e = g.cor(a, b, d);
            for (final k in [16, 8, 0]) {
              expect(((c >> k & 255) - (e >> k & 255)).abs() <= 3, isTrue);
            }
          }
        }
      }
    }
  });

  test('pontos: a ver, se der tempo, vistos e para a próxima', () {
    final hoje = DateTime(2026, 6, 10);
    final a = Ponto('A', const Coord(1, 1), 0), b = Ponto('B', const Coord(1, 1), 0, opcional: true);
    final v = Viagem('x', DateTime(2026, 6, 9), List.generate(3, (_) => Dia()), pontos: [a, b]);
    String g() => gruposDePontos(v, v.pontos).map((e) => '${e.$1}:${e.$2.map((p) => p.nome).join()}').join('|');
    expect(g(), 'A ver:A|Se der tempo:B');
    expect(aDecorrer(v, hoje), isTrue);
    expect(aDecorrer(v, DateTime(2026, 6, 8)), isFalse);
    expect(aDecorrer(v, DateTime(2026, 7)), isFalse);
    v.aconteceu = true;
    expect(g(), ':AB');
    a.visto = true;
    expect(g(), 'Vistos:A|Ficou para a próxima:B');
    final q = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect(q.pontos.first.visto, true);
    expect(q.pontos.last.visto, null);
    expect(q.pontos.last.opcional, isTrue);
  });

  test('cidades das fotos: nomes, ordem, nome da viagem e correção', () {
    DateTime h(int d, int a) => DateTime(2026, 12, d, a);
    final fotos = [
      (h(12, 10), const Coord(48.7606, 8.2397)), (h(12, 11), const Coord(48.7450, 8.2580)),
      (h(11, 10), const Coord(48.5819, 7.7510)), (h(11, 12), const Coord(48.5780, 7.7400)),
      (h(13, 9), const Coord(49.4122, 8.7100)), (h(13, 10), null), //
    ];
    final c = cidadesDasFotos(fotos, lugares);
    expect(c.map((x) => '${x.nome}:${x.fotos}').join(','), 'Estrasburgo:2,Baden-Baden:2,Heidelberg:1');
    expect(nomePelasCidades(c), 'Estrasburgo, Baden-Baden e Heidelberg');
    expect(nomePelasCidades(c.take(1).toList()), 'Estrasburgo');
    c[1].nome = 'Baden';
    final v = Viagem('x', DateTime(2026, 12, 11), List.generate(3, (_) => Dia()), feita: true);
    distribuirFotos(v, [for (final (i, f) in fotos.indexed) FotoLida('$i.jpg', f.$1, f.$2)], lugares, cidades: c);
    expect(v.dias.map((d) => d.paragens.map((p) => p.nome).join('+')).join(','), 'Cathedral of Our Lady of Strasbourg+Estrasburgo,Baden+Baden, sítio 2,Church of the Holy Spirit, Heidelberg');
    expect(terrasDe(v.paragens, lugares).map((t) => t.nome).join(','), 'Estrasburgo,Baden-Baden,Heidelberg');
    expect(v.fotoDeCapa(), v.fotos.first);
    v.capa = '0.jpg';
    expect(Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!.fotoDeCapa(), '0.jpg');
    v.dias[1].paragens.clear();
    expect(v.fotoDeCapa(), v.fotos.first);
    expect(lugares.cidadeEm(const Coord(38.7139, -9.1335))!.nome, 'Lisboa');
    expect(lugares.cidadeEm(const Coord(41.1406, -8.6110))!.nome, 'Porto');
  });

  test('entrada: a decorrer, próxima, última, e memórias por ano', () {
    final hoje = DateTime(2026, 12, 25, 15);
    Viagem v(String n, DateTime d, int dias, {bool feita = false}) => Viagem(n, d, List.generate(dias, (_) => Dia()), feita: feita);
    final natal = v('Natal', DateTime(2026, 12, 11), 3)..aconteceu = true, eslo = v('Eslovénia', DateTime(2026, 12, 3), 6, feita: true);
    final velha = v('Velha', DateTime(2024, 5, 1), 2)..aconteceu = true;
    var o = Ordem.de([eslo, velha, natal, viagemDeExemplo()], hoje);
    expect('${o.destaque!.nome}, ${o.legenda}', 'Natal, Última viagem');
    expect(o.memorias.map((m) => '${m.$1}:${m.$2.map((v) => v.nome).join('+')}').join(','), '2026:Eslovénia,2024:Velha');
    final perto = v('Perto', DateTime(2027, 1, 6), 2), longe = v('Longe', DateTime(2027, 6, 25), 2);
    o = Ordem.de([longe, natal, perto], hoje);
    expect(o.legenda, 'Próxima viagem, daqui a 12 dias');
    expect(o.destaque!.nome, 'Perto');
    expect(o.planeadas.single.nome, 'Longe');
    expect(o.memorias.single.$2.single.nome, 'Natal');
    final agora = v('Agora', DateTime(2026, 12, 24), 5);
    o = Ordem.de([perto, agora, natal], hoje);
    expect('${o.destaque!.nome}, ${o.legenda}', 'Agora, A decorrer, dia 2 de 5');
    expect(o.planeadas.single.nome, 'Perto');
    expect(daquiA(DateTime(2026, 12, 26), hoje), 'amanhã');
    expect(daquiA(DateTime(2027, 6, 25), hoje), 'daqui a 6 meses');
    expect(Ordem.de([viagemDeExemplo()], hoje).destaque, null);
  });

  test('diário: dia, sítio e balanço guardam-se e vão na cópia e no PDF', () async {
    final p = Paragem('Liubliana', const Coord(46.05, 14.5), fotos: ['a.jpg', 'b.jpg', 'c.jpg'], tiradas: {
      'a.jpg': Tirada(DateTime(2025, 12, 3, 10), const Coord(46.0514, 14.5060)),
      'b.jpg': Tirada(DateTime(2025, 12, 3, 10, 5), const Coord(46.0515, 14.5061)),
      'c.jpg': Tirada(DateTime(2025, 12, 3, 11), const Coord(46.0489, 14.5085)),
    });
    final v = Viagem('Eslovénia', DateTime(2025, 12, 3), [Dia([p])..texto = 'Frio bom.', Dia()..texto = 'Dia parado.'], feita: true)
      ..espera = 'Neve'
      ..balanco = 4
      ..melhor = 'O castelo'
      ..pior = 'O trânsito';
    Passeio.de(p)!.passos.first.poe(p.notas, 'Praça cheia');
    // A nota sobrevive a tirar a primeira foto do sítio.
    tirarFoto(p, 'a.jpg');
    expect(Passeio.de(p)!.passos.first.em(p.notas), 'Praça cheia');
    final d = Directory.systemTemp.createTempSync('pin_dia'), e = Directory.systemTemp.createTempSync('pin_dia2');
    final a = Armazem(d), b = Armazem(e);
    await a.abrir();
    await b.abrir();
    a.mudar(v, () {});
    final z = File('${d.path}/c.zip');
    await escreverCopia(z, a, [v]);
    final n = ((await abrirFicheiro(z, b)) as Recuperado).viagens.single;
    expect(n.dias.map((d) => d.texto).join('|'), 'Frio bom.|Dia parado.');
    expect('${n.espera} ${n.balanco} ${n.melhor} ${n.pior}', 'Neve 4 O castelo O trânsito');
    // Aqui as fotos não vieram: a nota do sítio passa para a cidade.
    expect(n.paragens.single.texto, 'Praça cheia');
    expect(Paragem.ler(jsonDecode(jsonEncode(p.paraJson())))!.notas.values.single, 'Praça cheia');
    expect(resumoDoDia(n.dias.last), 'Dia parado.');
    // Sem o outro sítio já não há passeio: a nota passa para a cidade.
    final m = Paragem.ler(jsonDecode(jsonEncode(p.paraJson())))!;
    tirarFoto(m, 'c.jpg');
    expect(m.texto, 'Praça cheia');
    expect(m.notas.length, 0);
    await a.esperar();
  });
}
