import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/copia_automatica.dart';
import 'package:pinstalgia/dados/encontrar_fotos.dart';
import 'package:pinstalgia/dados/exif.dart';
import 'package:pinstalgia/dados/jpeg.dart';
import 'package:pinstalgia/dados/pasta_no_disco.dart';

/// Uma tabela Exif com a hora e o local 38° 30' N, 9° 15' W, atrás do princípio de um JPEG.
Uint8List _comExif({bool cortada = false}) {
  final d = ByteData(200);
  void par(int p, int x) => d.setUint16(p, x, Endian.little);
  void quatro(int p, int x) => d.setUint32(p, x, Endian.little);
  void entrada(int p, int nome, int tipo, int quantos, int valor) {
    par(p, nome);
    par(p + 2, tipo);
    quatro(p + 4, quantos);
    quatro(p + 8, valor);
  }

  par(0, 0x4949);
  par(2, 42);
  quatro(4, 8);
  par(8, 2);
  entrada(10, 0x8769, 4, 1, 40);
  entrada(22, 0x8825, 4, 1, 80);
  par(40, 1);
  entrada(42, 0x9003, 2, 20, 56);
  d.buffer.asUint8List().setAll(56, '2026:08:19 10:05:33'.codeUnits);
  par(80, 4);
  entrada(82, 1, 2, 2, 0x4E);
  entrada(94, 2, 5, 3, 134);
  entrada(106, 3, 2, 2, 0x57);
  entrada(118, 4, 5, 3, 158);
  for (final (i, x) in [38, 30, 0, 9, 15, 0].indexed) {
    quatro(134 + i * 8, x);
    quatro(138 + i * 8, 1);
  }
  final b = [0xFF, 0xD8, 0xFF, 0xE1, 0, 208, ...'Exif'.codeUnits, 0, 0, ...d.buffer.asUint8List()];
  return Uint8List.fromList(cortada ? b.sublist(0, 100) : b);
}

void main() {
  test('lê a hora e o local de uma foto, e aguenta uma cortada', () {
    expect(lerExif(_comExif()), (quando: '2026:08:19 10:05:33', lat: 38.5, lon: -9.25));
    final c = lerExif(_comExif(cortada: true));
    expect((c.quando, c.lat), ('2026:08:19 10:05:33', null));
    expect(lerExif(Uint8List.fromList(List.filled(300, 0x49))), (quando: null, lat: null, lon: null));
    expect(lerExif(Uint8List(0)).quando, null);
  });

  test('faz um JPEG com as medidas certas e sem bytes soltos', () {
    final rgba = Uint8List.fromList([for (var i = 0; i < 33 * 17; i++) ...[i * 7 & 255, i * 3 & 255, i & 255, 255]]), j = fazerJpeg(rgba, 33, 17);
    expect((j[0], j[1], j[j.length - 2], j.last), (0xFF, 0xD8, 0xFF, 0xD9));
    final p = [for (var i = 0; i < j.length - 1; i++) if (j[i] == 0xFF && j[i + 1] == 0xC0) i].first;
    expect((j[p + 5] << 8 | j[p + 6], j[p + 7] << 8 | j[p + 8]), (17, 33));
  });

  test('a impressão diz para onde sobe a luz', () {
    Uint8List faz(int Function(int x) f) => Uint8List.fromList([for (var y = 0; y < 80; y++) for (var x = 0; x < 90; x++) ...[f(x), f(x), f(x), 255]]);
    expect(retratoDe(faz((x) => x * 2), 90, 80), 'ffffffffffffffff');
    expect(retratoDe(faz((x) => 250 - x * 2), 90, 80), '0000000000000000');
  });

  test('a pasta da cópia no computador', () async {
    final d = Directory.systemTemp.createTempSync('pinstalgia_pasta'), de = File('${d.path}/de.txt')..writeAsStringSync('um');
    final p = PastaNoDisco(d.path);
    expect((await p.lista('')).isEmpty, true);
    await p.escreve('', 'a.json', de);
    de.writeAsStringSync('dois!');
    await p.escreve('', 'a.json', de);
    expect((await p.lista('')).toString(), '{a.json: 5}');
    expect((await p.le('', 'a.json', File('${d.path}/para.txt')), File('${d.path}/para.txt').readAsStringSync()), (true, 'dois!'));
    expect(await p.le('', 'b.json', de), false);
    await p.apaga('', 'a.json');
    expect((await p.lista('')).isEmpty, true);
    d.deleteSync(recursive: true);
    // Sem a pasta não se finge que correu bem.
    var sem = false;
    try {
      await p.escreve('', 'a.json', de);
    } on SemAcesso {
      sem = true;
    }
    expect(sem, true);
    expect((nomeDoCaminho(r'C:\a\b.jpg'), nomeDoCaminho('/a/b.jpg')), ('b.jpg', 'b.jpg'));
    expect(nomeLivre('mapa.png', {'mapa.png', 'mapa (2).png'}.contains), 'mapa (3).png');
  });
}
