import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/chao.dart';
import 'package:pinstalgia/mapa/cidades.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/mapa/guarda.dart';
import 'package:pinstalgia/mapa/mosaico.dart';

Uint8List _abre(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));

// Um quadro com estradas principais de 512 em 512, no formato em que vem da internet.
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
Uint8List quadro([String classe = 'primary']) {
  List<int> linha(int x, int y, int dx, int dy) => _campo(2, [
        ..._campo(2, [0, 0]),
        ..._num(3 << 3), 2,
        ..._campo(4, [..._num(9), ..._num(_zz(x)), ..._num(_zz(y)), ..._num(8 << 3 | 2), for (var i = 0; i < 8; i++) ...[..._num(_zz(dx)), ..._num(_zz(dy))]]),
      ]);
  return Uint8List.fromList(_campo(3, [
    ..._campo(1, utf8.encode('transportation')),
    for (var i = 0; i <= 8; i++) ...[...linha(i * 512, 0, 0, 512), ...linha(0, i * 512, 512, 0)],
    ..._campo(3, utf8.encode('class')),
    ..._campo(4, _campo(1, utf8.encode(classe))),
    ..._num(5 << 3), ..._num(4096),
    ..._num(15 << 3), 2, //
  ]));
}

void main() {
  late Directory pasta;
  var rede = true, permitido = true;
  final pedidos = <String>[];
  int? caiAos;
  Future<Uint8List> buscar(Uri u) async {
    if (!rede) throw const SocketException('sem rede');
    if (u.path.endsWith('planet')) return Uint8List.fromList(utf8.encode('{"tiles":["https://x/{z}/{x}/{y}.pbf"]}'));
    pedidos.add(u.path);
    if (pedidos.length == caiAos) {
      caiAos = null;
      rede = false;
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
    return quadro();
  }

  Chao novo({int limite = 300000000}) =>
      Chao(Directory('${pasta.path}/chao'), Directory('${pasta.path}/visto'), Cidades(Directory('${pasta.path}/mapas'), buscar: buscar), pode: () async => permitido, limite: limite);
  Future<void> espera(bool Function() b) async {
    for (var i = 0; i < 400 && !b(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(b(), true);
  }

  // Beja.
  const a = Coord(38.015, -7.865), b = Coord(38.57, -7.91);
  final x = a.lon, y = vert(a.lat);

  test('o que se vê nunca se larga, por mais que seja', () {
    final agora = DateTime(2026, 12, 28, 12), l = [for (var i = 0; i < 120; i++) i];
    expect(aLargar(l, {for (final i in l) i: agora}, agora, 28), isEmpty);
    final u = {for (final i in l) i: i < 50 ? agora.subtract(const Duration(minutes: 1)) : agora};
    expect(aLargar(l, u, agora, 28), [for (var i = 0; i < 50; i++) i]);
    expect(aLargar(l, u, agora, 100).length, 20);
  });

  test('ruas com internet: só o que se vê, e fica para depois', () async {
    pasta = await Directory.systemTemp.createTemp('chao');
    pedidos.clear();
    var c = novo();
    await c.abrir();
    void ve(Chao c, double k) => c.pedir(x - 400 / k, y - 400 / k, x + 400 / k, y + 400 / k, k);
    int nivel(Chao c, double k, String z) => c.aVista(x - 400 / k, y - 400 / k, x + 400 / k, y + 400 / k, k).where((m) => m.id == z).fold(0, (n, m) => n + m.quadros.length);

    // De longe não se pede nada. Sem licença também não.
    ve(c, 900);
    permitido = false;
    ve(c, 2000);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(pedidos, isEmpty);
    permitido = true;
    ve(c, 2000);
    await espera(() => nivel(c, 2000, '11') >= 9);
    expect(pedidos.every((p) => p.startsWith('/11/')), true);
    ve(c, 20000);
    await espera(() => nivel(c, 20000, '14') >= 4);
    expect((c.visto > 0, c.temRuas(a), c.temPais(a)), (true, true, false));
    // Nada se pede duas vezes.
    await espera(() => !c.ocupadoAgora);
    expect(pedidos.toSet().length, pedidos.length);
    c.dispose();

    // Fechar e abrir, já sem rede: continua lá.
    rede = false;
    final n = pedidos.length;
    c = novo();
    await c.abrir();
    ve(c, 20000);
    await espera(() => nivel(c, 20000, '14') >= 4);
    expect(pedidos.length, n);
    // Dentro de uma cidade com ruas guardadas não se pinta por cima.
    final todas = {for (var i = -20; i < 20; i++) for (var j = -20; j < 20; j++) (QuadroDaCidade.de(a).$1 + i, QuadroDaCidade.de(a).$2 + j)};
    expect(c.aVista(x - .01, y - .01, x + .01, y + .01, 20000, ruas: todas).where((m) => m.id == '14'), isEmpty);
    rede = true;
    c.dispose();

    // Com pouco espaço, sai o mais antigo.
    c = novo(limite: 4000);
    await c.abrir();
    for (var i = 0; i < 5; i++) {
      c.pedir(x + i, y - .1, x + i + .2, y + .1, 2000);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    await espera(() => !c.ocupadoAgora);
    expect(c.visto <= 4000, true);
    await c.apagarVisto();
    expect((c.visto, Directory('${pasta.path}/visto').listSync().length), (0, 0));
    c.dispose();
  });

  test('um país: descarregar, falhar a meio, continuar, apagar', () async {
    pasta = await Directory.systemTemp.createTemp('chao');
    pedidos.clear();
    var c = novo();
    await c.abrir();
    final zona = Chao.quadrosDaZona([
      [a, b]
    ]);
    expect(zona.length > 30 && zona.length < 90, true);
    expect(await c.medir(zona), quadro().length * zona.length);
    pedidos.clear();
    // A rede cai a meio.
    caiAos = 15;
    await expectLater(c.descarregar(PaisGuardado('PT', 'Portugal', zona, zona: true)), throwsA(isA<SemRede>()));
    expect((c.paises.single.feito, c.paises.single.bytes > 0, c.emCurso), (false, true, null));
    final jaVieram = pedidos.length;
    c.dispose();

    // Outro dia, continua daí.
    rede = true;
    c = novo();
    await c.abrir();
    expect(c.paises.single.feito, false);
    expect(await c.descarregar(PaisGuardado('PT', 'Portugal', zona, zona: true)), true);
    expect((c.paises.single.feito, pedidos.length <= zona.length + 4, jaVieram < zona.length), (true, true, true));
    expect((c.temPais(a), c.temPais(const Coord(41.1, -8.6))), (true, false));

    // As estradas do país dão um percurso, e não uma linha direita.
    final f = c.entre(a, b)!;
    final p = (await OficinaDeRuas().pelasEstradas(f, a, b))!;
    expect(p.length > 10 && comprimento(p) > km(a, b) && comprimento(p) < km(a, b) * 2, true);
    expect(c.entre(a, const Coord(41.1, -8.6)), null);
    c.guardarPercurso(a, b, p);
    await c.gravarPercursos();
    final d = novo();
    await d.abrir();
    expect((d.percurso(a, b)!.length, d.percurso(b, a)!.first), (p.length, d.percurso(a, b)!.last));
    d.dispose();

    // Sem internet, vê-se.
    rede = false;
    c.pedir(x - .2, y - .2, x + .2, y + .2, 2000);
    await espera(() => c.aVista(x - .2, y - .2, x + .2, y + .2, 2000).isNotEmpty);
    rede = true;

    // Apagar um país não estraga o do lado, que partilha a fronteira.
    final meio = zona.take(zona.length ~/ 2).toSet();
    await c.descarregar(PaisGuardado('ES', 'Espanha', meio, zona: true));
    await c.apagarPais('PT');
    expect((c.paises.single.id, Directory('${pasta.path}/chao/pais').listSync().length), ('ES', meio.length));
    await c.apagarTudo();
    expect((c.paises.length, Directory('${pasta.path}/chao/pais').listSync().length), (0, 0));
    c.dispose();
  });

  test('os quadros de cada país', () {
    final base = MapaBase.ler(File('assets/dados/mundo.txt').readAsBytesSync(), File('assets/dados/detalhe.txt').readAsBytesSync(), File('assets/dados/fronteiras.txt').readAsBytesSync(), _abre('paises.txt'));
    final n = <String, int>{};
    for (final (p, l) in [('PT', const [a]), ('ES', const [Coord(37.39, -5.99)]), ('CZ', const [Coord(50.08, 14.43)]), ('IT', const [Coord(43.77, 11.25)]), ('FR', const [Coord(48.85, 2.35)])]) {
      final q = Chao.quadrosDoPais(base.paises[p]!, l);
      n[p] = q.length;
      expect(q.contains(QuadroDaCidade.de(l.first, Chao.doPais)), true);
    }
    print(n);
    expect(n['PT']! > 350 && n['PT']! < 650, true);
    // Zambujeira do Mar, na costa. Os Açores não entram, a não ser para quem lá foi.
    final pt = Chao.quadrosDoPais(base.paises['PT']!, const [a]), ilha = const Coord(37.74, -25.67);
    expect((pt.contains(QuadroDaCidade.de(const Coord(37.524, -8.787), 11)), pt.contains(QuadroDaCidade.de(ilha, 11))), (true, false));
    expect(Chao.quadrosDoPais(base.paises['PT']!, [a, ilha]).contains(QuadroDaCidade.de(ilha, 11)), true);
  });
}
