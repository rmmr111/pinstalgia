import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/monumentos.dart';
import 'package:pinstalgia/dados/palavras.dart';
import 'package:pinstalgia/dados/sugestoes.dart';
import 'package:pinstalgia/dados/visitados.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/geo.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

void main() {
  final l = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv')), m = Monumentos.de(l);
  const praga = Zona(50.06, 14.36, 50.11, 14.46);

  test('os monumentos à vista, dos mais conhecidos para os menos', () {
    expect(m.todos.toSet().length, m.todos.length);
    expect(m.todos.length > 80000, true);
    final europa = m.em(const Zona(35, -11, 60, 30)).take(40).map((x) => x.nome).toList();
    print(europa.join(', '));
    expect(europa.any((n) => n.contains('Eiffel')), true);
    final p = m.em(praga).toList(), nomes = [for (final x in p) x.nome];
    print(nomes.take(25).join(', '));
    expect(nomes.any((n) => n.contains('Dançante')), true);
    // De longe e de perto a ordem é a mesma.
    final longe = [for (final x in m.todos) if (praga.tem(x.coord)) x];
    expect(longe.length, p.length);
    expect([for (var i = 0; i < p.length; i++) identical(longe[i], p[i])].every((x) => x), true);
  });

  test('cada tipo tem um género', () {
    final todos = {for (final (_, t) in generosDeMonumento) ...t};
    expect({for (final x in m.todos) if (!todos.contains(x.tipo)) x.tipo}.join(','), '');
    final castelos = generosDeMonumento.first.$2;
    expect(m.em(praga, (x) => eDoGenero(x, castelos)).any((x) => x.nome == 'Castelo de Praga'), true);
  });

  test('procura em todos', () {
    for (final q in ['dancing house', 'torre de belem', 'coliseu', 'friedrichsbad']) {
      final r = m.procurar(q);
      print('$q: ${r.take(3).map((x) => x.nome).join(', ')}');
      expect(r.isNotEmpty, true);
    }
    expect(m.procurar('castelo', limite: 5).length, 5);
  });

  test('os visitados saem das viagens e das marcas', () {
    final v = Viagem('Praga', DateTime(2024, 5, 1), [
      Dia([
        Paragem('Dancing House', const Coord(50.0755, 14.4141)),
        Paragem('Praga', const Coord(50.0880, 14.4208)),
        Paragem('Restaurante da esquina', const Coord(50.0865, 14.4114)),
      ])
    ], feita: true);
    final a = m.visitados([v], {}, {});
    expect(a.map((x) => x.nome).join(', ').contains('Dançante'), true);
    expect(a.length, 1);
    final casa = a.first, k = Sugestao.chaveDe(casa), torre = m.procurar('torre eiffel').first;
    expect(m.visitados([v], {k: false}, {}).length, 0);
    expect(m.visitados([v], {Sugestao.chaveDe(torre): true}, {}).contains(torre), true);
    // O nome pode mudar numa lista nova.
    expect(identical(m.daChave(k.replaceFirst(casa.chave, 'outro nome')), casa), true);
    v.feita = false;
    final plano = Viagem('Paris', DateTime(2099, 1, 1), [Dia([Paragem('Torre Eiffel', torre.coord)])]);
    expect(m.visitados([plano], {}, {}).length, 0);
    String cod(Coord c) => l.maisPerto(c)!.$1.pais;
    v.feita = true;
    expect((Visitados.de([v, plano], cod).codigos.join(), Visitados.de([v, plano], cod, null, null, false, true).codigos.join()), ('CZ', 'FR'));
  });

  test('a Torre de Belém faz parte do Património Mundial', () {
    final t = m.procurar('torre de belem').first;
    expect(m.mundialDe(t) != null, true);
    for (final p in l.mundiais) {
      for (final x in l.iguaisAoMundial(p.id)) {
        if (!identical(l.mundialDoSitio(x), p)) throw '${x.nome}';
      }
    }
  });

  test('datas sem o ano', () {
    Viagem v(DateTime a, int n) => Viagem('x', a, [for (var i = 0; i < n; i++) Dia()]);
    expect([periodo(v(DateTime(2024, 6, 12), 5), ano: false), periodo(v(DateTime(2024, 6, 28), 5), ano: false), periodo(v(DateTime(2024, 12, 30), 4), ano: false), periodo(v(DateTime(2024, 6, 3), 1), ano: false)].join('|'),
        '12 a 16 de junho|28 de junho a 2 de julho|30 de dezembro a 2 de janeiro|3 de junho');
  });

  test('as marcas guardam-se', () async {
    final d = Directory.systemTemp.createTempSync('vinte');
    final a = Armazem(d);
    await a.abrir();
    a.marcarMonumentos({'x||1.000|2.000': true});
    // Espera que acabe de gravar, demore o que demorar.
    await a.esperar();
    expect(a.ultimoErro == null, true);
    final b = Armazem(d);
    await b.abrir();
    expect(b.monumentos.toString(), '{x||1.000|2.000: true}');
  });
}
