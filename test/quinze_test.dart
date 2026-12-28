import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/cabo.dart';
import 'package:pinstalgia/dados/cores.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/mapa_impresso.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/paginas.dart';
import 'package:pinstalgia/dados/pdf.dart';
import 'package:pinstalgia/dados/plantas.dart';
import 'package:pinstalgia/dados/procura_geral.dart';
import 'package:pinstalgia/dados/serpentina.dart';
import 'package:pinstalgia/dados/trajeto.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';
import 'package:pinstalgia/mapa/troco.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

/// Uma linha partida pelos quadros por onde passa, como vem da internet.
List<QuadroDaCidade> linha(List<Coord> l, Coisa c) {
  final por = <(int, int), List<PecaDoMapa>>{}, q = [for (final p in l) QuadroDaCidade.de(p)];
  for (final k in q.toSet()) {
    por[k] = [
      PecaDoMapa(c, [
        Int32List.fromList([
          for (final p in l)
            if (QuadroDaCidade.global(p) case (final x, final y)) ...[(x - k.$1 * 4096).round(), (y - k.$2 * 4096).round()]
        ])
      ])
    ];
  }
  return [for (final e in por.entries) QuadroDaCidade(e.key.$1, e.key.$2, e.value)];
}

List<List<Troco>> diretos(Viagem v) => [
      for (final d in v.dias)
        [
          for (var i = 0; i + 1 < d.paragens.length; i++)
            Troco(d.paragens[i], d.paragens[i + 1], d.paragens[i].seguinte, [d.paragens[i].coord, d.paragens[i + 1].coord], km(d.paragens[i].coord, d.paragens[i + 1].coord)),
        ]
    ];

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  Fonte f(String n) => Fonte(File('assets/letra/Newsreader-$n.ttf').readAsBytesSync());
  final letras = Letras4({Letra.texto: f('Texto'), Letra.medio: f('Medio'), Letra.italico: f('Italico'), Letra.titulo: f('Titulo')});
  const baixo = Coord(48.7643, 8.2655), cima = Coord(48.7645, 8.2805), praca = Coord(48.7560, 8.2420), torre = Coord(48.7648, 8.2830);
  final cabo = [for (var i = 0; i <= 12; i++) Coord(baixo.lat + (cima.lat - baixo.lat) * i / 12, baixo.lon + (cima.lon - baixo.lon) * i / 12)];

  test('funicular: as fotos tiradas pelo caminho deixam de ser sítios', () {
    final r = RuasAPe(linha(cabo, Coisa.funicular), so: Coisa.funicular);
    final a = Paragem('Perto do Merkur', cabo[8], seguinte: Transporte.pe, hora: '13:01', fotos: ['a.webp'], tiradas: {'a.webp': Tirada(DateTime(2026, 12, 12, 13, 1), cabo[8])})..auto = 1;
    final b = Paragem('Merkurbahn', cabo[6], seguinte: Transporte.funicular, hora: '13:02', fotos: ['b.webp'])..auto = 3;
    final v = Viagem('Natal', DateTime(2026, 12, 12), [Dia([Paragem('Torre', torre), a, b, Paragem('Konrad-Adenauer-Platz', praca)])]);
    // A linha acha-se mesmo partindo de meio dela, e no sentido certo.
    final l = r.linhaEntre(b.coord, praca)!;
    expect(km(l.first, cima) < .02, isTrue);
    expect(km(l.last, baixo) < .02, isTrue);
    expect(porEstacoes(v, b.id, v.paragens.last.id, l), (l.first, l.last));
    expect(v.paragens.map((p) => p.nome).join(','), 'Torre,Estação do funicular,Estação do funicular,Konrad-Adenauer-Platz');
    expect(v.paragens.map((p) => p.seguinte.codigo).take(3).join(','), 'walk,funicular,walk');
    // Nenhuma foto se perde.
    final e = v.paragens.elementAt(1);
    expect(e.fotos.join(','), 'a.webp,b.webp');
    expect(e.tiradas.length, 1);
    expect(e.hora, '13:01');
    expect(eEstacao(e), isTrue);
    expect(nomeNaFoto(e), 'No funicular');

    // Um sítio com nota da pessoa fica, mesmo em cima da linha.
    final c = Paragem('Perto do Merkur', cabo[6], seguinte: Transporte.funicular, texto: 'Que vista!')..auto = 1;
    final w = Viagem('Natal', DateTime(2026, 12, 12), [Dia([c, Paragem('Praça', praca)])]);
    porEstacoes(w, c.id, w.paragens.last.id, l);
    expect(w.paragens.any((p) => p.texto == 'Que vista!'), isTrue);
  });

  test('um ponto novo entra no dia mais perto e sem dar voltas', () {
    Paragem p(String n, double lat, double lon, [Transporte t = Transporte.pe]) => Paragem(n, Coord(lat, lon), seguinte: t);
    final v = Viagem('Sevilha', DateTime(2019, 11, 17), [
      Dia([p('Casa', 37.09, -8.25, Transporte.carro)..casa = true, p('Setas', 37.3932, -5.9917), p('Plaza de España', 37.3772, -5.9869)]),
      Dia([p('Triana', 37.3850, -6.0030), p('Itálica', 37.4440, -6.0470)]),
    ]);
    final giralda = Ponto('La Giralda', const Coord(37.3862, -5.9926), 14), longe = Ponto('Madrid', const Coord(40.4, -3.7), 8);
    v.pontos.addAll([giralda, longe]);
    final x = ligarPonto(v, giralda)!;
    expect(x.dia, 0);
    expect(v.dias.first.paragens.map((p) => p.nome).join(','), 'Casa,Setas,La Giralda,Plaza de España');
    expect(ondeEntrou(v, x), 'no dia 1, depois de Setas');
    expect(v.pontos.single.nome, 'Madrid');
    expect(ligarPonto(v, longe), isNull);
    expect(v.pontos.length, 1);
    // Nunca antes da partida, nem no meio de um voo.
    final voo = Viagem('x', DateTime(2020), [Dia([p('Faro', 37, -7.9, Transporte.aviao), p('Roma', 41.9, 12.5), p('Tivoli', 41.96, 12.8)])]);
    expect(melhorLugar(voo, 0, const Coord(39.5, 2.6)).onde != 1, isTrue);
    // Com hora, vale a hora.
    v.dias[1].paragens[0].hora = '10:00';
    v.dias[1].paragens[1].hora = '16:00';
    expect(melhorLugar(v, 1, const Coord(37.44, -6.04), hora: '12:00').onde, 1);
    expect(melhorLugar(v, 1, const Coord(37.44, -6.04), hora: '09:00').onde, 0);
  });

  test('a cor dos favoritos fica do outro lado da roda e lê-se bem', () {
    for (final (_, c) in paleta) {
      final m = CoresMapa.papelClaro(0xFFFFFF, c);
      final (h, s, _) = paraHsv(c);
      expect(contraste(m.favorito, m.terra) >= 4.4, isTrue);
      if (s < .2) continue;
      final d = ((paraHsv(m.favorito).$1 - h).abs() - 180).abs();
      expect(d < 12, isTrue);
    }
    expect(CoresMapa.papelClaro(0xFFFFFF, 0x4A5054, seCinza: 0x2A64A0).favorito, 0x2A64A0);
  });

  test('o corte de uma foto grava-se', () {
    final v = Viagem('x', DateTime(2026), [Dia()])..cortes['a.webp'] = .4;
    final q = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect(q.corteDe('a.webp'), .4);
    expect(q.corteDe('b.webp'), Viagem.corteNormal);
  });

  test('procurar em tudo, sem acentos', () {
    final v = Viagem('Eslovénia 2026', DateTime(2026, 12, 3), [
      Dia([Paragem('Lago de Bled', const Coord(46.363, 14.094), texto: 'Fatia de creme junto ao lago.', fotos: ['a.webp'])])..texto = 'Nevoeiro de manhã.',
    ])
      ..aconteceu = true
      ..legendas['a.webp'] = 'O barco vermelho';
    final i = Indice([v], lugares, ['SI']);
    expect(i.procurar('eslovenia').keys.map((t) => t.name).take(2).join(','), 'viagem,pais');
    expect(i.procurar('BLED')[Tipo.sitio]!.single.dia, 0);
    expect(i.procurar('nevoeiro')[Tipo.nota]!.length, 1);
    expect(i.procurar('barco verm')[Tipo.foto]!.single.foto, 'a.webp');
    expect(i.procurar('dezembro 2026')[Tipo.viagem]!.single.viagem, v);
    final t = Stopwatch()..start();
    Indice([v], lugares, const []);
    expect(t.elapsedMilliseconds < 600, isTrue);
    // O património vem no fim.
    expect(i.procurar('praga').keys.last, Tipo.patrimonio);
    expect(i.procurar('x').isEmpty, isTrue);
  });

  test('a serpentina decide a curva pelo transporte e as voltas pelo tamanho', () {
    Paragem p(String n, double lat, double lon, [Transporte t = Transporte.pe]) => Paragem(n, Coord(lat, lon), seguinte: t);
    final v = Viagem('Natal', DateTime(2026, 12, 11), [
      Dia([p('Faro', 37.0194, -7.9304, Transporte.aviao), p('Trinkhalle', 48.7620, 8.2370), p('Friedrichsbad', 48.7628, 8.2418)]),
      Dia([p('Mercado de Natal', 48.7606, 8.2397, Transporte.comboio), p('Catedral de Colónia', 50.9413, 6.9583, Transporte.aviao), p('Faro', 37.0194, -7.9304)]),
    ]);
    marcarCasa(v, ('Faro', const Coord(37.0194, -7.9304)), lugares);
    final e = estacoesDe(v, diretos(v), lugares);
    expect(e.length, 4);
    expect(e.map((x) => x.modo?.codigo).take(3).join(','), 'plane,train,plane');
    expect(e[1].dias.join(','), '0,1');
    expect(e[1].aPe > .2, isTrue);
    expect(e.first.casa && e.last.casa, isTrue);
    expect(curvaDe(e), Curva.onda);
    expect(curvaDe([for (var i = 0; i < 4; i++) Estacao('$i')..modo = Transporte.comboio]), Curva.cantos);
    expect(curvaDe([for (var i = 0; i < 4; i++) Estacao('$i')..modo = Transporte.carro]), Curva.redonda);
    // Empate: redonda.
    expect(curvaDe([Estacao('a')..modo = Transporte.aviao, Estacao('b')..modo = Transporte.comboio, Estacao('c')]), Curva.redonda);
  });

  test('exportar pede as ruas que enchem a moldura, e só usa ruas completas', () async {
    final v = Viagem('Zurique', DateTime(2026, 5, 2), [
      Dia([Paragem('Fraumünster', const Coord(47.3697, 8.5413)), Paragem('Ópera', const Coord(47.3652, 8.5466))]),
    ], feita: true);
    final cores = CoresMapa.papelClaro(0xFFFFFF, corDeOrigem), extras = <(int, int), QuadroDaCidade>{};
    MapaImpresso novo() => MapaImpresso(letras, cores, lugares: lugares, extras: extras);
    void folhas(MapaImpresso m) {
      final p = Paginas(v, diretos(v), letras, Escolhas(), m).compor();
      for (final (i, x) in p.indexed) {
        x(FolhaVazia(595, 842), i + 1, p.length);
      }
    }

    final a = novo();
    folhas(a);
    expect(a.emFalta.isNotEmpty, isTrue);
    expect(a.emFalta.values.toSet().single, 'Zurique');
    // Falta uma só: ainda não se desenham ruas.
    final l = a.emFalta.keys.toList();
    for (final (x, y) in l) {
      extras[(x, y)] = QuadroDaCidade(x, y, []);
    }
    final b = novo();
    folhas(b);
    expect(b.emFalta.isEmpty, isTrue);
    final fora = extras.remove(QuadroDaCidade.de(const Coord(47.3697, 8.5413)));
    expect(fora != null, isTrue);
    final c = novo();
    folhas(c);
    expect(c.emFalta.length, 1);

    // O que se traz para exportar não fica gravado.
    final pasta = await Directory.systemTemp.createTemp('quinze');
    var pedidos = 0;
    final cidades = Cidades(pasta, buscar: (u) async {
      if (u.path == '/planet') return Uint8List.fromList(utf8.encode('{"tiles":["https://x.y/{z}/{x}/{y}.pbf"]}'));
      pedidos++;
      return Uint8List(0);
    });
    await cidades.trazer(l);
    expect(cidades.aMao!.length, l.length);
    await cidades.trazer(l);
    expect(pedidos, l.length);
    expect(cidades.guardados.isEmpty, isTrue);
    expect(pasta.listSync().isEmpty, isTrue);
    await pasta.delete(recursive: true);
  });

  test('cada cidade tem o seu mapa, e o que fica longe também', () {
    Paragem p(String n, double lat, double lon) => Paragem(n, Coord(lat, lon));
    final v = Viagem('Sevilha', DateTime(2019, 11, 17), [
      Dia([p('Setas', 37.3932, -5.9917), p('Plaza de España', 37.3772, -5.9869)]),
      Dia([p('La Giralda', 37.3862, -5.9926), p('Conjunto Arqueológico de Itálica', 37.4440, -6.0470)]),
    ]);
    final l = plantasDe(v, diretos(v), lugares);
    expect(l.first.nome, 'Sevilha');
    expect(l.first.sitios.map((s) => s.numero).join(','), '1,2,3');
    expect(l.first.dias.join(','), '0,1');
    // Um sítio só, longe dos outros, vai num círculo por baixo.
    expect(l.length, 1);
    expect(l.first.fora.single.sitios.single.numero, 4);
    expect(quandoSe(v, [0, 1]), '17 e 18 de novembro de 2019');
    expect(quandoSe(v, [1]), '18 de novembro de 2019');
  });
}
