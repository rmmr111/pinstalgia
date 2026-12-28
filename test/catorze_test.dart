import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/cabo.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/opcoes_da_foto.dart';
import 'package:pinstalgia/dados/ordem.dart';
import 'package:pinstalgia/dados/pontos.dart';
import 'package:pinstalgia/dados/resumo.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';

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

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  const lisboa = Coord(38.7169, -9.1399), baden = Coord(48.7606, 8.2397), cima = Coord(48.7645, 8.2805), torre = Coord(48.7648, 8.2812);
  const baixo = Coord(48.7643, 8.2655);

  test('viagens antigas já passadas continuam nas memórias, e as novas esperam pela pessoa', () async {
    final hoje = DateTime.now(), antes = DateTime(hoje.year, hoje.month, hoje.day - 10), v = Viagem('Velha', antes, [Dia(), Dia()]);
    final j = v.paraJson()..remove('done');
    final lida = Viagem.ler(jsonDecode(jsonEncode(j)))!;
    expect(lida.antiga, isTrue);
    expect(lida.memoria(), isTrue);
    // Gravada, deixa de depender do dia de hoje.
    expect(Viagem.ler(lida.paraJson())!.antiga, isFalse);
    expect(Viagem.ler(lida.paraJson())!.memoria(), isTrue);
    expect(Viagem.ler(v.paraJson())!.memoria(), isFalse);
    // Um plano antigo por acontecer não passa sozinho mais tarde.
    final futura = Viagem.ler(Viagem('Futura', DateTime(hoje.year + 1), [Dia()]).paraJson()..remove('done'))!;
    expect(futura.memoria(), isFalse);

    final pasta = await Directory.systemTemp.createTemp('catorze');
    Directory('${pasta.path}/viagens').createSync();
    final f = File('${pasta.path}/viagens/${v.id}.json')..writeAsStringSync(jsonEncode(j));
    final a = Armazem(pasta);
    await a.abrir();
    await a.esperar();
    expect((jsonDecode(f.readAsStringSync()) as Map)['done'], true);
    await pasta.delete(recursive: true);
  });

  test('a decorrer, por confirmar e na lista certa', () {
    final v = Viagem('x', DateTime(2026, 6, 9), List.generate(3, (_) => Dia()));
    expect(porConfirmar(v, DateTime(2026, 6, 8)), isFalse);
    expect(porConfirmar(v, DateTime(2026, 6, 9, 8)), isTrue);
    expect(aDecorrer(v, DateTime(2026, 6, 11, 23)), isTrue);
    expect(aDecorrer(v, DateTime(2026, 6, 12)), isFalse);
    expect(porConfirmar(v, DateTime(2026, 9)), isTrue);
    final feita = Viagem('y', DateTime(2025, 1, 1), [Dia()], feita: true);
    final o = Ordem.de([v, feita], DateTime(2026, 9));
    expect(o.destaque!.nome, 'y');
    expect(o.planeadas.single.nome, 'x');
    expect(Ordem.de([v], DateTime(2026, 9)).legenda, 'Já aconteceu?');
  });

  test('o que se junta à viagem grava-se e volta igual', () {
    final v = Viagem('x', DateTime(2026, 6, 9), [
      Dia([Paragem('A', lisboa, fotos: ['a.webp', 'b.webp']), Paragem('B', baden, fotos: ['c.webp'], seguinte: Transporte.funicular)])
    ]);
    aplicarOpcoes(v, {
      'b.webp': OpcoesDaFoto()
        ..sitio = true
        ..viagem = true,
      'c.webp': OpcoesDaFoto()
        ..dia = true
        ..legenda = 'Lá em cima',
    });
    v
      ..favorita = true
      ..dias.first.fechado = true;
    final q = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect(q.favorita, isTrue);
    expect(q.dias.first.fechado, isTrue);
    expect(q.capa, 'b.webp');
    expect(q.paragens.first.rosto, 'b.webp');
    expect(q.dias.first.fotoDoDia, 'c.webp');
    expect(q.legendas['c.webp'], 'Lá em cima');
    expect(q.paragens.last.seguinte, Transporte.funicular);
    // Se a foto escolhida sair, volta-se à primeira.
    q.paragens.first.fotos.remove('b.webp');
    expect(q.paragens.first.rosto, 'a.webp');
    expect(fotosPorOrdem(q).map((x) => x.$1).join(','), 'a.webp,c.webp');
  });

  test('partida e regresso: casa, outro sítio ou nenhum', () {
    final v = Viagem('x', DateTime(2026, 6, 9), [Dia([Paragem('Baden-Baden', baden)]), Dia()]);
    expect(partidaDe(v), isNull);
    expect(regressoDe(v), isNull);
    porPonta(v, Paragem('Lisboa', lisboa)..casa = true, ida: true);
    porPonta(v, Paragem('Porto', const Coord(41.15, -8.61), passagem: true), ida: false);
    marcarCasa(v, ('Lisboa', lisboa), lugares);
    expect(partidaDe(v)!.casa, isTrue);
    expect(partidaDe(v)!.seguinte, Transporte.aviao);
    expect(regressoDe(v)!.nome, 'Porto');
    // Trocar mantém o transporte já escolhido.
    partidaDe(v)!.seguinte = Transporte.comboio;
    porPonta(v, Paragem('Faro', const Coord(37.0194, -7.9304), passagem: true), ida: true);
    expect(partidaDe(v)!.nome, 'Faro');
    expect(partidaDe(v)!.seguinte, Transporte.comboio);
    // Um sítio novo no último dia fica antes do regresso.
    juntarAoDia(v, 1, Paragem('Colónia', const Coord(50.94, 6.96)));
    expect(v.dias[1].paragens.map((p) => p.nome).join(','), 'Colónia,Porto');
    porPonta(v, null, ida: true);
    porPonta(v, null, ida: false);
    expect(v.paragens.map((p) => p.nome).join(','), 'Baden-Baden,Colónia');
  });

  test('funicular: acha a linha, põe as estações e não conta como caminhada', () {
    final cabo = [for (var i = 0; i <= 12; i++) Coord(baixo.lat + (cima.lat - baixo.lat) * i / 12, baixo.lon + (cima.lon - baixo.lon) * i / 12)];
    final r = RuasAPe([...linha(cabo, Coisa.funicular), ...linha(const [Coord(48.70, 8.20), Coord(48.701, 8.21)], Coisa.comboio)], so: Coisa.funicular);
    final l = r.linhaEntre(baden, torre)!;
    expect(km(l.first, baixo) < .02, isTrue);
    expect(km(l.last, cima) < .02, isTrue);
    expect(comprimento(l), closeTo(comprimento(cabo), .05));
    // Ao contrário também, e nunca para um sítio a que não serve.
    expect(km(r.linhaEntre(torre, baden)!.first, cima) < .02, isTrue);
    expect(r.linhaEntre(baden, const Coord(48.80, 8.20)), isNull);

    final v = Viagem('x', DateTime(2026, 12, 12), [Dia([Paragem('Sophienstraße', baden, seguinte: Transporte.funicular), Paragem('Torre do Merkur', torre)])]);
    final (de, para) = porEstacoes(v, v.paragens.first.id, v.paragens.last.id, l)!;
    expect(v.paragens.map((p) => p.nome).join(','), 'Sophienstraße,Estação do funicular,Torre do Merkur');
    expect(v.paragens.map((p) => p.seguinte.codigo).take(2).join(','), 'walk,funicular');
    expect(v.paragens.elementAt(1).passagem, isTrue);
    expect(de, l.first);
    expect(para, torre);
    // Da estação para cima já não há mais nada para partir.
    porEstacoes(v, v.paragens.elementAt(1).id, v.paragens.last.id, l);
    expect(v.paragens.length, 3);
    expect(minutosDe(Transporte.funicular, 1.2).round(), 5);
    // Descarrega-se a zona toda, mesmo fora da cidade.
    final w = Viagem('x', DateTime(2026, 12, 12), [Dia([Paragem('Sophienstraße', baden, seguinte: Transporte.funicular), Paragem('Torre do Merkur', torre)])]);
    final q = {for (final z in Cidades.zonas(w, lugares)) ...z.quadros};
    expect([baden, baixo, cima, torre].every((c) => q.contains(QuadroDaCidade.de(c))), isTrue);
  });

  test('os mapas já guardados continuam a abrir', () {
    final m = MapaDeCidade('a', 'A', linha(const [Coord(48.70, 8.20), Coord(48.701, 8.21)], Coisa.funicular));
    expect(MapaDeCidade.ler(m.escrever()).quadros.first.pecas.first.coisa, Coisa.funicular);
    expect(Coisa.bairro.index, 10);
    expect(Coisa.comboio.index, 8);
  });
}
