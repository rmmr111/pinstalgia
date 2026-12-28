import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/fotos_por_dia.dart';
import 'package:pinstalgia/dados/linha_do_tempo.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/paises.dart';
import 'package:pinstalgia/dados/reconhecer.dart';
import 'package:pinstalgia/dados/terras.dart';
import 'package:pinstalgia/dados/visitados.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final l = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'), dados('nacoes.txt'));
  Reconhecido em(double a, double b) => reconhecer([Coord(a, b)], l);

  test('um monumento reconhece-se pelo tamanho e pela fama', () {
    expect(em(38.7126, -9.1345).certo?.nome, 'Castelo de São Jorge');
    expect(em(37.9717, 23.7250).certo?.nome, 'Acrópole de Atenas');
    expect(em(41.8893, 12.4940).certo?.nome, 'Coliseu de Roma');
    expect(em(41.9009, 12.4833).certo?.nome, 'Fontana di Trevi');
  });

  test('a lista também tem arquitetura moderna, mercados e teatros', () {
    String? n(double a, double b) => em(a, b).certo?.nome;
    expect(n(50.0755, 14.4142), 'Casa Dançante');
    expect(n(51.9203, 4.4906), 'Casas Cubo');
    expect(l.procurar('dancing house').first.nome, 'Casa Dançante');
    expect(l.procurar('casa dancante').first.nome, 'Casa Dançante');
    for (final x in ['Mercado do Bolhão', 'Casa da Música', 'Elbphilharmonie', 'Hundertwasserhaus', 'Turning Torso', 'Checkpoint Charlie', 'Kurhaus of Baden-Baden']) {
      expect(l.sitios.any((s) => s.nome == x), true);
    }
  });

  test('longe ou com vizinhos, pergunta. Numa rua qualquer, nada', () {
    final pena = em(38.7893, -9.3880), louvre = em(48.8610, 2.3358);
    expect((pena.certo, pena.duvida, pena.outros.first.nome), (null, true, 'Palácio da Pena'));
    expect((louvre.duvida, louvre.outros.any((x) => x.nome == 'Museu do Louvre')), (true, true));
    expect((em(38.7480, -9.1405).certo, em(38.7480, -9.1405).outros.length), (null, 0));
  });

  Viagem lisboa() => Viagem('Lisboa', DateTime(2025, 4, 18), [Dia(), Dia()], feita: true, pontos: [Ponto('A tasca da Ana', const Coord(38.7485, -9.1410), 2, nota: 'Levar dinheiro', favorito: true)]);
  final quando = DateTime(2025, 4, 19, 13);

  test('um ponto que estava sem dia entra no dia das fotos', () {
    final v = lisboa(), plano = planearFotos(v, [FotoLida('a', quando, const Coord(38.7480, -9.1405))], l);
    aplicarFotos(v, plano);
    final p = v.dias[1].paragens.single;
    expect((p.nome, p.hora, p.favorito, p.texto, p.fotos.length, v.pontos.length), ('A tasca da Ana', '13:00', true, 'Levar dinheiro', 1, 0));
    // Sem guardar as fotos, é igual.
    final x = linhaDoTempo(lisboa(), [Momento(quando, const Coord(38.7480, -9.1405))], l).viagem;
    expect((x.dias[1].paragens.single.nome, x.pontos.length), ('A tasca da Ana', 0));
    // Quem o tira da lista fica com ele à espera.
    final w = lisboa(), outro = planearFotos(w, [FotoLida('a', quando, const Coord(38.7480, -9.1405))], l);
    outro.novos.removeWhere((s) => s.ponto != null);
    aplicarFotos(w, outro);
    expect((w.pontos.length, w.dias[1].paragens.length), (1, 0));
  });

  test('nomes de rua já postos podem passar a monumentos', () {
    final v = Viagem('Lisboa', DateTime(2025, 4, 18), [
      Dia([
        Paragem('Rua de Santa Cruz', const Coord(38.7126, -9.1345))..auto = 3,
        Paragem('A minha rua', const Coord(38.7126, -9.1345)),
        Paragem('Rua Frei Amador Arrais', const Coord(38.7480, -9.1405))..auto = 3,
      ])
    ], feita: true, pontos: [Ponto('A tasca da Ana', const Coord(38.7485, -9.1410), 2)]);
    final r = nomesARever(v, l);
    expect(r.map((x) => '${x.p.nome}: ${x.escolha?.nome}').join('; '), 'Rua de Santa Cruz: Castelo de São Jorge; Rua Frei Amador Arrais: A tasca da Ana');
    expect(aplicarNomes(v, r), 2);
    expect((v.dias[0].paragens.map((p) => p.nome).join(', '), v.pontos.length), ('Castelo de São Jorge, A minha rua, A tasca da Ana', 0));
    expect(nomesARever(v, l).length, 0);
  });

  test('o mapa detalhado também dá nomes', () {
    final v = Viagem('x', DateTime(2025, 4, 18), [
      Dia([Paragem('Lisboa', const Coord(38.7480, -9.1405))..auto = 1, Paragem('Lisboa, sítio 2', const Coord(38.7580, -9.1405))..auto = 1])
    ]);
    final l = v.dias[0].paragens;
    darNomes(v, {l[0].id: '${sinalDeMarco}Kurhaus', l[1].id: 'Rua Direita'});
    expect((l[0].nome, l[0].auto, l[1].nome, l[1].auto), ('Kurhaus', 2, 'Rua Direita', 3));
    final pasta = Directory('/tmp/omt/t');
    if (!pasta.existsSync()) return;
    final m = MapaDeCidade('z', 'Zurique', [
      for (final f in pasta.listSync().whereType<File>())
        () {
          final p = f.uri.pathSegments.last.split('.').first.split('_').map(int.parse).toList();
          return QuadroDaCidade.daRede(p[0], p[1], f.readAsBytesSync());
        }()
    ]);
    expect(marcoEm(MapaDeCidade.ler(m.escrever()), const Coord(47.3697, 8.5413)), 'Fraumünster');
  });

  test('as nações do Reino Unido', () {
    String n(double a, double b) => l.nacaoDe(Coord(a, b));
    expect([n(55.9533, -3.1883), n(57.4125, -6.1960), n(51.4816, -3.1791), n(53.2274, -4.1293), n(51.5007, -0.1246), n(54.5973, -5.9301), n(55.7710, -2.0050), n(54.8925, -2.9329), n(54.9966, -7.3086)].join(' '),
        'GB-SCT GB-SCT GB-WLS GB-WLS GB-ENG GB-NIR GB-ENG GB-ENG GB-NIR');
    expect([n(53.3498, -6.2603), n(38.72, -9.14), n(54.1523, -4.4861)].join('|'), '||');
    expect((l.paisDe(const Coord(55.9533, -3.1883)), l.paisDe(const Coord(38.72, -9.14))), ('Escócia', 'Portugal'));
    final v = Viagem('Ilhas', DateTime(2024, 5, 1), [
      Dia([Paragem('Londres', const Coord(51.5007, -0.1246)), Paragem('Edimburgo', const Coord(55.9533, -3.1883)), Paragem('Dublin', const Coord(53.3498, -6.2603))])
    ], feita: true, local: 'Reino Unido');
    String cod(Coord c) => l.maisPerto(c)!.$1.pais;
    final junto = Visitados.de([v], cod, null, l.nacaoDe), separado = Visitados.de([v], cod, null, l.nacaoDe, true);
    expect((junto.paisesPorOrdem.length, junto.pais('GB')!.partes.map((p) => '${p.nome} ${p.sitios.length}').join(', ')), (2, 'Inglaterra 1, Escócia 1'));
    expect((separado.paisesPorOrdem.length, separado.pais('GB-SCT')!.nome, separado.continentes, separado.pais('GB')), (3, 'Escócia', 1, null));
    expect(juntarPaises(['Inglaterra', 'Escócia', 'País de Gales', 'Irlanda']), 'Reino Unido e Irlanda');
    expect(juntarPaises(['Escócia', 'Inglaterra']), 'Escócia e Inglaterra');
    expect(destinoDe(Viagem('x', DateTime(2024), [Dia([v.dias[0].paragens[1]])], local: 'Reino Unido'), l), 'Escócia');
  });

  test('com quem se viajou fica guardado', () {
    final v = lisboa()..com = Companhia.amigos;
    expect((v.copia().com, lisboa().copia().com), (Companhia.amigos, null));
  });
}
