import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/esboco.dart';
import 'package:pinstalgia/dados/mapas.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/partilha.dart';
import 'package:pinstalgia/dados/procura_web.dart';
import 'package:pinstalgia/dados/terras.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/mosaico.dart';
import 'package:pinstalgia/mapa/quadro_costa.dart';

Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

// Um mapa de ruas pequenino, no formato em que vem da internet.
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

/// Quadrícula de ruas, de 512 em 512.
Uint8List _quadricula() {
  List<int> linha(int x, int y, int dx, int dy) => _campo(2, [
        ..._campo(2, [0, 0]),
        ..._num(3 << 3), 2,
        ..._campo(4, [..._num(9), ..._num(_zz(x)), ..._num(_zz(y)), ..._num(8 << 3 | 2), for (var i = 0; i < 8; i++) ...[..._num(_zz(dx)), ..._num(_zz(dy))]]),
      ]);
  final camada = [
    ..._campo(1, utf8.encode('transportation')),
    for (var i = 0; i <= 8; i++) ...[...linha(i * 512, 0, 0, 512), ...linha(0, i * 512, 512, 0)],
    ..._campo(3, utf8.encode('class')),
    ..._campo(4, _campo(1, utf8.encode('minor'))),
    ..._num(5 << 3), ..._num(4096),
    ..._num(15 << 3), 2, //
  ];
  return Uint8List.fromList(_campo(3, camada));
}

void main() {
  final lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));

  const csv = 'Nome,Morada,Dia,Notas\n'
      'Torre dos Clérigos,"R. de São Filipe de Nery, 4050-546 Porto, Portugal",Dia 1 - 18/11/2022,\n'
      'Hotel Fictício,"Rua Inventada 5, Porto, Portugal",Dia 1 - 18/11/2022,Hotel\n'
      'Café que não existe,"Rua Nenhuma, Porto, Portugal",Dia 1 - 18/11/2022,\n'
      'Torre de Belém,"Av. Brasília, 1400-038 Lisboa, Portugal",Dia 2 - 19/11/2022,Ir cedo\n';

  test('importar uma tabela só com moradas, com dias, datas e alojamento', () async {
    final e = esbocoDe(MapaLido.ler(csv), 'Portugal')!;
    expect(e.nDias, 2);
    expect(e.inicio, DateTime(2022, 11, 18));
    expect(e.sitios[1].dormir, isTrue);
    // Sem rede fica o que a app já conhece.
    final bem = await e.encontrar(lugares, ProcuraWeb(buscar: (_) async => throw const SocketException('sem rede'), espera: Duration.zero), (_, __) {});
    expect(bem, isFalse);
    expect(e.sitios.first.estado, Estado.certo);
    expect(e.sitios.last.estado, Estado.certo);
    final v = e.criar('Portugal', e.inicio!, feita: true, paisDe: lugares.paisDe);
    expect(v.dias.map((d) => d.paragens.length).toList(), [1, 1]);
    expect(v.porLocalizar.length, 2);
    expect(v.dias[1].paragens.first.plano, 'Ir cedo');
    // O que faltava entra no lugar certo, e o hotel na noite certa.
    localizar(v, v.porLocalizar.firstWhere((x) => !x.dormir), const Coord(41.147, -8.615));
    localizar(v, v.porLocalizar.first, const Coord(41.150, -8.610));
    expect(v.dias.first.paragens.map((p) => p.nome).toList(), ['Torre dos Clérigos', 'Café que não existe']);
    expect(v.dormida(0)!.nome, 'Hotel Fictício');
    expect(v.porLocalizar, isEmpty);
    // Tudo se guarda e volta a ler.
    final w = Viagem.ler(jsonDecode(jsonEncode(v.paraJson())))!;
    expect(w.dormida(0)!.nome, 'Hotel Fictício');
    expect(w.alojamentos.first.noites, {0});
  });

  test('procura na internet: respostas, dúvidas e serviço de reserva', () async {
    final photon = utf8.encode(jsonEncode({
      'features': [
        {
          'geometry': {'coordinates': [-8.61, 41.15]},
          'properties': {'name': 'Hotel Fictício', 'street': 'Rua Inventada', 'housenumber': '5', 'city': 'Porto', 'country': 'Portugal', 'osm_value': 'hotel'},
        }
      ]
    }));
    final l = await ProcuraWeb(buscar: (_) async => (200, Uint8List.fromList(photon))).procurar('hotel ficticio');
    expect(l.single.nome, 'Hotel Fictício');
    expect(l.single.dormir, isTrue);
    expect(l.single.coord, const Coord(41.15, -8.61));
    // O primeiro serviço falha: usa-se o outro. Enquanto se escreve, não.
    final nomes = <String>[];
    final web = ProcuraWeb(
        espera: Duration.zero,
        buscar: (u) async {
          nomes.add(u.host);
          if (u.host.contains('photon')) return (503, Uint8List(0));
          return (200, Uint8List.fromList(utf8.encode('[{"lat":"41.15","lon":"-8.61","name":"Sítio","type":"museum","address":{"city":"Porto"}}]')));
        });
    await expectLater(web.procurar('qualquer coisa', rapida: true), throwsA(isA<SemRede>()));
    expect((await web.procurar('qualquer coisa')).single.nome, 'Sítio');
    expect(nomes.last, contains('nominatim'));
  });

  test('sítios da mesma cidade juntam-se, bairros incluídos', () {
    Paragem p(String n, double a, double b) => Paragem(n, Coord(a, b));
    final v = Viagem('Zurique', DateTime(2026, 5, 2), [
      Dia([p('Estação', 47.3779, 8.5403), p('Fraumünster', 47.3697, 8.5413), p('Ópera', 47.3652, 8.5466)]),
      Dia([p('Murano', 45.4581, 12.3530), p('São Marcos', 45.4341, 12.3388), p('Rialto', 45.4380, 12.3359)]),
    ]);
    expect(terrasDe(v.paragens, lugares).map((t) => t.nome).toList(), ['Zurique', 'Murano', 'Veneza']);
    expect(tituloPorTerras(v, v.dias[0], lugares), 'Zurique');
    expect(tituloPorTerras(v, v.dias[1], lugares), 'Murano a Veneza');
  });

  test('mapa de cidade: descarrega, guarda, segue ruas e liberta espaço', () async {
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_cidades');
    addTearDown(() => pasta.deleteSync(recursive: true));
    var pedidos = 0;
    Future<Uint8List> buscar(Uri u) async {
      if (!u.path.endsWith('.pbf')) return Uint8List.fromList(utf8.encode('{"tiles":["https://exemplo.test/{z}/{x}/{y}.pbf"]}'));
      pedidos++;
      return _quadricula();
    }

    const a = Coord(41.1496, -8.6109), b = Coord(41.1455, -8.6150);
    final v = Viagem('Porto', DateTime(2026), [Dia([Paragem('A', a), Paragem('B', b)])]);
    final c = Cidades(pasta, buscar: buscar);
    await c.abrir();
    final z = Cidades.zonas(v, lugares);
    expect(z.single.nome, 'Porto');
    expect(z.single.quadros.length, lessThan(12));
    await c.descarregar(z.single);
    expect(pedidos, z.single.quadros.length);
    expect(c.emFalta(z), isEmpty);
    final m = c.comRuas(a, b)!, mapa = MapaDeCidade.ler(File(c.caminhoDe(m.id)).readAsBytesSync());
    expect(mapa.quadros.length, z.single.quadros.length);
    final r = RuasAPe(mapa.quadros).caminho(a, b)!;
    // Por uma quadrícula anda-se mais do que a direito, mas nunca o dobro.
    expect(comprimento(r) / km(a, b), inInclusiveRange(1.0, 2.0));
    // Fechar e abrir a app.
    final d = Cidades(pasta, buscar: buscar);
    await d.abrir();
    expect(d.guardados.single.nome, 'Porto');
    final antes = d.ocupado;
    await d.aliviar(m.id, [(Transporte.pe, r)]);
    expect(d.ocupado, lessThan(antes));
    expect(d.guardados.single.leve, isTrue);
    expect(d.rotaGuardada(a, b)!.length, r.length);
    expect(d.rotaGuardada(b, a)!.first.lat, closeTo(r.last.lat, 1e-9));
    // Sem ligação diz-se isso mesmo, e nada se perde.
    final e = Cidades(pasta, buscar: (_) async => throw const SocketException('sem rede'));
    await e.abrir();
    await expectLater(e.descarregar(z.single), throwsA(isA<SemRede>()));
    expect(e.guardados.length, 1);
    expect(e.emCurso, isNull);
    await e.apagarTudo();
    expect(e.guardados, isEmpty);
  });

  test('costa ao pormenor: Malta tem forma', () {
    final q = QuadroDeCosta.ler(Uint8List.fromList(gzip.decode(File('assets/costa/10_30.gz').readAsBytesSync())), 10, 30);
    final malta = q.terra.where((t) {
      final a = t.aneis.first;
      return a.x0 > 14.1 && a.x1 < 14.7 && a.y1 - a.y0 > .1;
    });
    expect(malta, isNotEmpty);
  });

  test('sítio partilhado por outra app', () {
    expect(lerPartilha('Café Central\nRua Um, Porto\nhttps://maps.app.goo.gl/abc'), ('Café Central, Rua Um, Porto', null));
    expect(lerPartilha('Miradouro https://maps.google.com/?q=41.1455,-8.6150').$2, const Coord(41.1455, -8.6150));
    expect(lerPartilha('https://exemplo.test/%E0%A4%A').$2, isNull);
  });
}
