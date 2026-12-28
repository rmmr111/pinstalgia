import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/palavras.dart';
import 'package:pinstalgia/dados/texto.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/rotas.dart';

Uint8List dados(String n) {
  final z = File('assets/dados/$n.gz');
  return z.existsSync() ? Uint8List.fromList(gzip.decode(z.readAsBytesSync())) : File('assets/dados/$n').readAsBytesSync();
}

const lisboa = Coord(38.7167, -9.1333), porto = Coord(41.1496, -8.611);
const assua = Coord(24.09, 32.9), luxor = Coord(25.697, 32.64), sagres = Coord(37.008, -8.94);

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'));
  final mapa = MapaBase.ler(dados('mundo.txt'), dados('detalhe.txt'), dados('fronteiras.txt'));
  final estradas = Rede.ler(dados('estradas.txt'), Rede.fatoresEstrada);
  final ferrovias = Rede.ler(dados('ferrovias.txt'), Rede.fatoresFerrovia);

  test('texto sem acentos', () {
    expect(simplificar('  Vila Nova de Milfontes! '), 'vila nova de milfontes');
    expect(simplificar('Assuã, Łódź e São João'), 'assua lodz e sao joao');
  });

  test('pesquisa em português, no nome local e por monumento', () {
    expect(lugares.procurar('Assuã').first.nome, 'Assuã');
    expect(lugares.procurar('aswan').first.nome, 'Assuã');
    expect(lugares.procurar('london').first.nome, 'Londres');
    expect(lugares.procurar('torre eif').first.nome, 'Torre Eiffel');
    expect(lugares.procurar('Lisb').first.nome, 'Lisboa');
    expect(lugares.procurar('x'), isEmpty);
  });

  test('moradas e coordenadas', () {
    expect(lugares.terraDaMorada('Rua Augusta 100, 1100-053 Lisboa, Portugal')?.nome, 'Lisboa');
    expect(Lugares.coordenadas('38.72, -9.14'), const Coord(38.72, -9.14));
    expect(Lugares.coordenadas('Lisboa'), isNull);
    expect(lugares.paisDe(assua), 'Egito');
    expect(lugares.nomeDe(const Coord(24.16, 32.01)), contains('Assuã'));
  });

  test('monumentos perto do percurso', () {
    final n = lugares.porPerto(const [luxor]).take(12).map((e) => e.$1.nome).toList();
    expect(n, contains('Templo de Karnak'));
  });

  test('mapa distingue terra e mar', () {
    expect(mapa.emTerra(lisboa), isTrue);
    expect(mapa.emTerra(const Coord(38.5, -9.9)), isFalse);
    expect(mapa.emTerra(assua), isTrue);
    expect(mapa.emTerra(const Coord(35, -40)), isFalse);
  });

  test('rotas de carro e de comboio', () {
    double c(Rede r, Coord a, Coord b, double alcance) => comprimento(r.caminho(a, b, alcance)!);
    expect(c(estradas, lisboa, porto, 90), closeTo(307, 15));
    expect(c(estradas, assua, luxor, 90), closeTo(211, 15));
    expect(c(ferrovias, assua, luxor, 60), closeTo(207, 15));
    expect(ferrovias.caminho(const Coord(37.741, -25.668), const Coord(37.773, -25.31), 60), isNull);
    final p = estradas.caminho(lisboa, porto, 90)!;
    expect(p.first, lisboa);
    expect(p.last, porto);
    final (g, o) = estradas.segmentos(Rede.quadro(-5, 19));
    expect(g.length + o.length, greaterThan(0));
    expect(g.length % 4, 0);
  });

  test('trilho, arco e viagem parcial', () {
    final t = trilho(const Coord(37.85, -8.79), const Coord(37.725, -8.785), mapa.emTerra);
    expect(comprimento(t), closeTo(15, 4));
    expect(arco(lisboa, sagres).first.lat, closeTo(lisboa.lat, 1e-6));
    final m = ateAqui([lisboa, porto], .5);
    expect(km(m.last, lisboa), closeTo(km(lisboa, porto) / 2, 3));
  });

  test('câmara: ida e volta entre ecrã e mapa', () {
    final c = Camara.enquadrar([lisboa, porto], 390, 300, [40, 40, 40, 40]);
    final x = c.px(lisboa.lon, 390), y = c.py(vert(lisboa.lat), 300);
    expect(x, greaterThan(0));
    expect(y, lessThan(300));
    final v = c.coord(x, y, 390, 300);
    expect(v.lat, closeTo(lisboa.lat, 1e-9));
    final z = c.zoom(2, 100, 80, 390, 300);
    expect(z.coord(100, 80, 390, 300).lon, closeTo(c.coord(100, 80, 390, 300).lon, 1e-9));
  });

  test('um plano só passa a memória quando a pessoa o diz', () {
    final v = Viagem('Teste', DateTime(2027, 6, 12), [Dia(), Dia()]);
    expect(v.passou(DateTime(2027, 6, 13, 23)), isFalse);
    expect(v.passou(DateTime(2027, 6, 14)), isTrue);
    expect(v.memoria(), isFalse);
    v.aconteceu = true;
    expect(v.memoria(), isTrue);
    v.aconteceu = false;
    expect(periodo(v), '12 a 13 de junho de 2027');
    expect(nomeDoDia(v, 1), 'Domingo, 13 de junho');
    v.feita = true;
    expect(tituloDoDia(v, v.dias.first), 'Dia sem memórias');
    expect(quilometros(9), '9 km');
    expect(quilometros(2.24), '2,2 km');
    expect(quilometros(1234.4, cerca: true), '≈ 1\u00a0234 km');
  });

  test('mudar a ordem mantém o transporte no troço', () {
    final d = Dia([
      Paragem('A', lisboa, seguinte: Transporte.comboio),
      Paragem('B', porto, seguinte: Transporte.carro),
      Paragem('C', sagres),
    ]);
    d.mover(0, 2);
    expect(d.paragens.map((p) => p.nome).join(), 'BCA');
    expect(d.paragens.first.seguinte, Transporte.comboio);
  });

  test('gravar, reabrir, anular e resistir a ficheiros estragados', () async {
    final pasta = await Directory.systemTemp.createTemp('viagens');
    final a = Armazem(pasta);
    await a.abrir();
    final p = Paragem('Lisboa', lisboa, texto: 'Olá "mundo"\nlinha');
    final q = Paragem('Porto', porto);
    final v = Viagem('Norte', DateTime(2027, 6, 12), [Dia([p, q])], pontos: [Ponto('Farol', sagres, 14, favorito: true)]);
    a.mudar(v, () => v.dias.first.desenhos[Dia.chave(p, q)] = Desenho([lisboa, porto], 280, Transporte.pe));
    final foto = await a.guardarFoto(Uint8List.fromList([1, 2, 3]));
    a.mudar(v, () => p.fotos.add(foto));
    final perdida = await a.guardarFoto(Uint8List.fromList([4]));
    final anular = a.mudar(v, () => v.nome = 'Outro');
    anular();
    await a.esperar();

    final b = Armazem(pasta);
    await b.abrir();
    final w = b.viagens.single;
    expect(w.nome, 'Norte');
    expect(jsonEncode(w.paraJson()), jsonEncode(a.viagens.single.paraJson()));
    expect(w.dias.first.desenhos.length, 1);
    expect(w.pontos.single.favorito, isTrue);
    expect(b.ficheiroDaFoto(foto).existsSync(), isTrue);
    expect(b.ficheiroDaFoto(perdida).existsSync(), isFalse);

    b.apagar(w)();
    await b.esperar();
    File('${pasta.path}/viagens/mau.json').writeAsStringSync('{"id":');
    final c = Armazem(pasta);
    await c.abrir();
    expect(c.viagens.length, 1);
    expect(c.estragados, 1);
    expect(File('${pasta.path}/viagens/mau.json.estragado').existsSync(), isTrue);
    await pasta.delete(recursive: true);
  });
}
