import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/especie.dart';
import 'package:pinstalgia/dados/fotos_por_dia.dart';
import 'package:pinstalgia/dados/lar.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/resumo.dart';
import 'package:pinstalgia/dados/terras.dart';
import 'package:pinstalgia/dados/visitados.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/troco.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
  Paragem p(String n, double a, double b) => Paragem(n, Coord(a, b));
  const Lar lisboa = ('Lisboa', Coord(38.7169, -9.1399));

  test('casa: partir e voltar não conta, passear na própria cidade conta', () {
    final v = Viagem('Andaluzia', DateTime(2024, 5, 1), [
      Dia([p('Lisboa', 38.7169, -9.1399), p('Faro', 37.0179, -7.9307)]),
      Dia([p('Sevilha', 37.3886, -5.9953), p('Aeroporto de Lisboa', 38.774, -9.134)]),
    ], feita: true);
    marcarCasa(v, lisboa, lugares);
    expect(v.paragens.map((p) => p.casa).join(','), 'true,false,false,true');
    expect(terrasDe(v.paragens, lugares).map((t) => t.nome).join(','), 'Faro,Sevilha');
    expect(papelDaCasa(v, v.paragens.first), 'Partida de casa');
    expect(papelDaCasa(v, v.paragens.last), 'Regresso a casa');
    expect(tituloPorTerras(v, v.dias[0], lugares), 'Faro');
    String pais(Coord c) => lugares.maisPerto(c)!.$1.pais;
    expect(Visitados.de([v], pais, (p) => visita(p, lugares)).sitios.length, 2);
    // Só sair de casa não faz de Portugal um país visitado.
    final w = Viagem('Sevilha', DateTime(2024, 5, 1), [Dia([p('Lisboa', 38.7169, -9.1399), p('Sevilha', 37.3886, -5.9953)])], feita: true);
    marcarCasa(w, lisboa, lugares);
    expect(Visitados.de([w], pais, (p) => visita(p, lugares)).codigos.join(), 'ES');
    // Um sítio com nome conta, mesmo a abrir o dia. E a pessoa manda sempre.
    final x = Viagem('Passeio', DateTime(2024, 5, 1), [Dia([p('Torre de Belém', 38.6916, -9.2160), p('Lisboa', 38.7169, -9.1399)..passagem = false])], feita: true);
    marcarCasa(x, lisboa, lugares);
    expect(x.paragens.any((p) => p.casa), false);
    // Uma viagem de quando se vivia no Porto.
    v.casa = ('Porto', const Coord(41.1496, -8.6110));
    marcarCasa(v, lisboa, lugares);
    expect(v.paragens.any((p) => p.casa), false);
    final q = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect((q.casa!.$1, q.semCasa), ('Porto', false));
  });

  test('casa no princípio e no fim, e os sítios novos ficam no meio', () {
    final v = Viagem('Roma', DateTime(2027, 5, 1), [Dia(), Dia(), Dia()]);
    v.dias.first.paragens.add(p('Roma', 41.8928, 12.4837));
    partirDeCasa(v, lisboa);
    marcarCasa(v, lisboa, lugares);
    expect(v.dias.map((d) => d.paragens.map((p) => p.nome).join('+')).join('|'), 'Lisboa+Roma||Lisboa');
    expect(v.paragens.first.seguinte, Transporte.aviao);
    juntarAoDia(v, 2, p('Vaticano', 41.9022, 12.4539));
    expect(v.dias.last.paragens.map((p) => p.nome).join('+'), 'Vaticano+Lisboa');
    partirDeCasa(v, lisboa);
    expect(v.paragens.where((p) => p.casa).length, 2);
  });

  FotoLida foto(String n, int h, double? a, double? b, [int m = 0]) => FotoLida(n, DateTime(2022, 11, 21, h, m), a == null ? null : Coord(a, b!));

  test('cada foto vai para o sítio mais próximo, e as de longe fazem sítios novos', () {
    final v = Viagem('Florença', DateTime(2022, 11, 21), [
      Dia([p('Duomo', 43.7731, 11.2560), p('Ponte Vecchio', 43.7680, 11.2531), p('Palazzo Pitti', 43.7652, 11.2500)])
    ], feita: true);
    final o = planearFotos(v, [
      foto('duomo', 10, 43.7731, 11.2560), foto('ponte', 11, 43.7680, 11.2531), foto('pitti', 12, 43.7652, 11.2500),
      foto('miradouro', 13, 43.7629, 11.2650), foto('miradouro2', 13, 43.7630, 11.2652, 5), foto('sem', 13, null, null, 10), //
    ], lugares);
    // Planear não mexe em nada.
    expect(v.fotos.length, 0);
    expect(o.novos.length, 1);
    final novas = aplicarFotos(v, o);
    expect(v.dias.first.paragens.map((p) => p.fotos.join('+')).join('|'), 'duomo|ponte|pitti|miradouro+miradouro2+sem');
    expect(novas.single.nome.isNotEmpty, true);
    expect(v.dias.first.porArrumar.length, 0);
    // Tirar um sítio novo manda as fotos para o mais próximo.
    final w = Viagem('Florença', DateTime(2022, 11, 21), [Dia([p('Palazzo Pitti', 43.7652, 11.2500)])], feita: true);
    final q = planearFotos(w, [foto('a', 13, 43.7629, 11.2650)], lugares);
    q.novos.single.usar = false;
    aplicarFotos(w, q);
    expect(w.paragens.single.fotos.join(), 'a');
  });

  test('os sítios novos entram pela hora e antes de voltar a casa', () {
    final v = Viagem('Roma', DateTime(2022, 11, 21), [
      Dia([p('Lisboa', 38.7169, -9.1399), p('Coliseu', 41.8902, 12.4922)..hora = '10:00', p('Panteão', 41.8986, 12.4769)..hora = '16:00', p('Lisboa', 38.7169, -9.1399)])
    ], feita: true);
    marcarCasa(v, lisboa, lugares);
    distribuirFotos(v, [foto('a', 13, 41.9009, 12.4833), foto('b', 18, 41.9022, 12.4539)], lugares);
    final n = v.dias.first.paragens.map((p) => p.fotos.isEmpty ? p.nome : p.fotos.join()).join(',');
    expect(n, 'Lisboa,Coliseu,a,Panteão,b,Lisboa');
  });

  test('fotos sem local e sem hora que ajude ficam por arrumar', () {
    final v = Viagem('Florença', DateTime(2022, 11, 21), [Dia([p('Duomo', 43.7731, 11.2560), p('Palazzo Pitti', 43.7652, 11.2500)])], feita: true);
    distribuirFotos(v, [foto('x', 12, null, null)], lugares);
    expect(v.dias.first.porArrumar.join(), 'x');
    final q = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect(q.dias.first.porArrumar.join(), 'x');
    moverFoto(q, 'x', q.paragens.first);
    expect((q.paragens.first.fotos.join(), q.paragens.last.fotos.length, q.dias.first.porArrumar.length), ('x', 0, 0));
    expect(q.paragens.first.tiradas.containsKey('x'), true);
  });

  Viagem natal() {
    final l = [foto('a', 10, 48.7606, 8.2397), foto('b', 11, 48.7580, 8.2560), foto('c', 11, 48.7581, 8.2561, 4), foto('d', 15, 48.7663, 8.2790), foto('s', 20, null, null)];
    final x = Paragem('Baden-Baden', const Coord(48.7606, 8.2397), fotos: [for (final f in l) f.nome], tiradas: {for (final f in l) f.nome: Tirada(f.quando, f.coord)}, nomes: {'d': 'Miradouro do Merkur'}, notas: {'d': 'Vento.'});
    return Viagem('Kinsale, Cork e Perto de Castleisland', DateTime(2022, 11, 21), [Dia([x])], feita: true)
      ..balanco = 4
      ..melhor = 'Mercados'
      ..capa = 'c';
  }

  test('recalibrar: nada se perde e a segunda vez não muda nada', () {
    final v = natal(), antes = jsonEncode(v.paraJson()), a = arrumarViagem(v, lugares)!;
    // A original fica como estava.
    expect(jsonEncode(v.paraJson()), antes);
    final w = a.viagem;
    expect((w.fotos..sort()).join(), 'abcds');
    expect(w.paragens.length > 2, true);
    final m = w.paragens.where((p) => p.fotos.contains('d')).single;
    expect((m.nome, m.texto), ('Miradouro do Merkur', 'Vento.'));
    expect(w.paragens.where((p) => p.fotos.contains('b')).single.fotos.contains('c'), true);
    expect((w.balanco, w.melhor, w.capa, w.nome), (4, 'Mercados', 'c', 'Kinsale, Cork e Castleisland'));
    expect(terrasDe(w.paragens, lugares).map((t) => t.nome).join(), 'Baden-Baden');
    expect(arrumarViagem(w, lugares), null);
    // O que a pessoa pôs perto do sítio certo não se mexe.
    final certo = Viagem('x', DateTime(2022, 11, 21), [
      Dia([Paragem('Duomo', const Coord(43.7731, 11.2560), fotos: ['a'], tiradas: {'a': Tirada(DateTime(2022, 11, 21, 10), const Coord(43.7740, 11.2570))})])
    ], feita: true);
    expect(arrumarViagem(certo, lugares), null);
  });

  test('recalibrar guarda a versão anterior e deixa voltar atrás', () async {
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_doze'), v = natal();
    Directory('${pasta.path}/viagens').createSync();
    Directory('${pasta.path}/fotos').createSync();
    File('${pasta.path}/viagens/${v.id}.json').writeAsStringSync(jsonEncode(v.paraJson()));
    for (final f in v.fotos) {
      File('${pasta.path}/fotos/$f').writeAsStringSync(f);
    }
    final a = Armazem(pasta);
    await a.abrir();
    expect(a.arrumou, false);
    await a.arrumar(arrumarViagem(a.viagens.single, lugares)!.viagem);
    await a.fecharArrumacao();
    expect(a.viagens.single.paragens.length > 2, true);
    await a.esperar();
    // Depois de fechar e abrir a app ainda se pode voltar atrás.
    final b = Armazem(pasta);
    await b.abrir();
    expect((b.arrumou, b.arrumadas.join()), (true, v.id));
    expect(b.viagens.single.paragens.length > 2, true);
    await b.voltarAtras(v.id);
    expect(jsonEncode(b.viagens.single.paraJson()), jsonEncode(v.paraJson()));
    expect(b.arrumadas.length, 0);
    expect(File('${pasta.path}/fotos/s').existsSync(), true);
    // Uma instalação nova não tem nada para arrumar.
    final nova = Directory.systemTemp.createTempSync('pinstalgia_doze_nova'), c = Armazem(nova);
    await c.abrir();
    expect(c.arrumou, true);
    pasta.deleteSync(recursive: true);
    nova.deleteSync(recursive: true);
  });

  test('resumos do dia e da viagem', () {
    final a = p('A', 41, -8), b = p('B', 41.1, -8);
    Troco t(Transporte m, double k) => Troco(a, b, m, [a.coord, b.coord], k);
    expect(percorrido([t(Transporte.carro, 15), t(Transporte.pe, 2), t(Transporte.pe, 4)]), '6 km a pé, 15 km de carro');
    final d = Dia([p('A', 41, -8)..hora = '10:05', p('B', 41, -8)..hora = '18:40']);
    expect(horasDoDia(d), 'das 10:05 às 18:40');
    expect(horasDoDia(Dia([p('A', 41, -8)])), '');
    final v = Viagem('x', DateTime(2024), [d, Dia(), Dia()], feita: true);
    expect(totalDaViagem(v, [t(Transporte.carro, 28), t(Transporte.pe, 14)], (d) => d.paragens.length), '3 dias, 2 sítios, 42 km, 14 km a pé');
  });
}
