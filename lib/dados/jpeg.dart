import 'dart:math' as math;
import 'dart:typed_data';

const _zigue = [0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63];
const _luz = [16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62, 18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99];
const _cor = [17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99];

// As tabelas de códigos do anexo K da norma: quantos há de cada tamanho e os valores.
const _dcL = ([0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
const _dcC = ([0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
const _acL = (
  [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d],
  [0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, 0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa]
);
const _acC = (
  [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77],
  [0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0, 0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa]
);

/// O código e o tamanho de cada valor.
(Int32List, Uint8List) _codigos((List<int>, List<int>) t) {
  final c = Int32List(256), n = Uint8List(256);
  var codigo = 0, k = 0;
  for (var i = 0; i < 16; i++) {
    for (var j = 0; j < t.$1[i]; j++, k++) {
      c[t.$2[k]] = codigo++;
      n[t.$2[k]] = i + 1;
    }
    codigo <<= 1;
  }
  return (c, n);
}

/// Faz um JPEG de uma imagem em vermelho, verde, azul e transparência. O que é transparente fica branco.
Uint8List fazerJpeg(Uint8List rgba, int w, int h, {int qualidade = 88}) {
  final o = BytesBuilder(copy: false), s = qualidade < 50 ? 5000 ~/ qualidade : 200 - qualidade * 2;
  List<int> tabela(List<int> t) => [for (final x in t) ((x * s + 50) ~/ 100).clamp(1, 255)];
  final ql = tabela(_luz), qc = tabela(_cor);
  void par(int x) => o.add([x >> 8, x & 255]);
  void codigos(int id, (List<int>, List<int>) t) => o.add([id, ...t.$1, ...t.$2]);
  o.add(const [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 0xFF, 0xDB, 0, 132, 0]);
  o.add([for (final z in _zigue) ql[z], 1, for (final z in _zigue) qc[z]]);
  o.add(const [0xFF, 0xC0, 0, 17, 8]);
  par(h);
  par(w);
  o.add(const [3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xC4, 0x01, 0xA2]);
  codigos(0x00, _dcL);
  codigos(0x10, _acL);
  codigos(0x01, _dcC);
  codigos(0x11, _acC);
  o.add(const [0xFF, 0xDA, 0, 12, 3, 1, 0, 2, 0x11, 3, 0x11, 0, 63, 0]);

  var saida = Uint8List(w * h ~/ 3 + 4096), n = 0, resto = 0, bits = 0;
  void escreve(int valor, int quantos) {
    resto = (resto << quantos) | valor;
    bits += quantos;
    if (n + 16 > saida.length) saida = Uint8List(saida.length * 2)..setRange(0, n, saida);
    while (bits >= 8) {
      bits -= 8;
      final b = (resto >> bits) & 255;
      saida[n++] = b;
      if (b == 255) saida[n++] = 0;
    }
    resto &= (1 << bits) - 1;
  }

  // A transformada, com os cossenos já feitos.
  final cos = Float64List(64);
  for (var u = 0; u < 8; u++) {
    for (var x = 0; x < 8; x++) {
      cos[u * 8 + x] = math.cos((2 * x + 1) * u * math.pi / 16) * (u == 0 ? math.sqrt1_2 : 1) / 2;
    }
  }
  final entra = Float64List(64), meio = Float64List(64), z = Int32List(64);
  final dcL = _codigos(_dcL), acL = _codigos(_acL), dcC = _codigos(_dcC), acC = _codigos(_acC);

  int bloco(int antes, List<int> q, (Int32List, Uint8List) dc, (Int32List, Uint8List) ac) {
    for (var l = 0; l < 8; l++) {
      for (var u = 0; u < 8; u++) {
        var t = 0.0;
        for (var x = 0; x < 8; x++) {
          t += entra[l * 8 + x] * cos[u * 8 + x];
        }
        meio[l * 8 + u] = t;
      }
    }
    for (var i = 0; i < 64; i++) {
      final onde = _zigue[i], u = onde & 7, v = onde >> 3;
      var t = 0.0;
      for (var y = 0; y < 8; y++) {
        t += meio[y * 8 + u] * cos[v * 8 + y];
      }
      z[i] = (t / q[onde]).round();
    }
    void valor(int x, int nulos, (Int32List, Uint8List) t) {
      final a = x.abs().bitLength, k = nulos << 4 | a;
      escreve(t.$1[k], t.$2[k]);
      if (a > 0) escreve(x < 0 ? x + (1 << a) - 1 : x, a);
    }

    valor(z[0] - antes, 0, dc);
    var fim = 63, nulos = 0;
    while (fim > 0 && z[fim] == 0) {
      fim--;
    }
    for (var i = 1; i <= fim; i++) {
      if (z[i] == 0) {
        nulos++;
        continue;
      }
      while (nulos > 15) {
        escreve(ac.$1[0xF0], ac.$2[0xF0]);
        nulos -= 16;
      }
      valor(z[i], nulos, ac);
      nulos = 0;
    }
    if (fim < 63) escreve(ac.$1[0], ac.$2[0]);
    return z[0];
  }

  final y16 = Float64List(256), cb = Float64List(64), cr = Float64List(64);
  var dy = 0, db = 0, dr = 0;
  for (var by = 0; by < h; by += 16) {
    for (var bx = 0; bx < w; bx += 16) {
      cb.fillRange(0, 64, 0);
      cr.fillRange(0, 64, 0);
      for (var j = 0; j < 16; j++) {
        final int linha = math.min<int>(by + j, h - 1) * w;
        for (var i = 0; i < 16; i++) {
          final int p = (linha + math.min<int>(bx + i, w - 1)) * 4;
          final a = rgba[p + 3];
          var r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
          if (a < 255) {
            // As cores já vêm multiplicadas pela transparência.
            r = math.min(r + 255 - a, 255);
            g = math.min(g + 255 - a, 255);
            b = math.min(b + 255 - a, 255);
          }
          y16[j * 16 + i] = .299 * r + .587 * g + .114 * b - 128;
          final k = (j >> 1) * 8 + (i >> 1);
          cb[k] += (-.168736 * r - .331264 * g + .5 * b) / 4;
          cr[k] += (.5 * r - .418688 * g - .081312 * b) / 4;
        }
      }
      for (var k = 0; k < 4; k++) {
        final ox = (k & 1) * 8, oy = (k >> 1) * 8;
        for (var j = 0; j < 8; j++) {
          for (var i = 0; i < 8; i++) {
            entra[j * 8 + i] = y16[(oy + j) * 16 + ox + i];
          }
        }
        dy = bloco(dy, ql, dcL, acL);
      }
      entra.setAll(0, cb);
      db = bloco(db, qc, dcC, acC);
      entra.setAll(0, cr);
      dr = bloco(dr, qc, dcC, acC);
    }
  }
  if (bits > 0) escreve((1 << (8 - bits)) - 1, 8 - bits);
  o
    ..add(Uint8List.sublistView(saida, 0, n))
    ..add(const [0xFF, 0xD9]);
  return o.takeBytes();
}
