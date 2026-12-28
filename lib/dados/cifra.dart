import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// SHA-256, para conferir o que chega e para os dois aparelhos se reconhecerem. A app não usa bibliotecas de fora para isto.
Uint8List sha256(List<int> dados) {
  const k = _k;
  final n = dados.length, fim = ((n + 8) ~/ 64 + 1) * 64, m = Uint8List(fim)..setRange(0, n, dados);
  m[n] = 0x80;
  final bits = n * 8;
  ByteData.sublistView(m)
    ..setUint32(fim - 8, bits ~/ 0x100000000)
    ..setUint32(fim - 4, bits & 0xFFFFFFFF);
  final v = ByteData.sublistView(m), w = Uint32List(64);
  final h = Uint32List.fromList(const [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]);
  for (var o = 0; o < fim; o += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = v.getUint32(o + i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final x = w[i - 15], y = w[i - 2];
      final s0 = (x >> 7 | x << 25) ^ (x >> 18 | x << 14) ^ x >> 3, s1 = (y >> 17 | y << 15) ^ (y >> 19 | y << 13) ^ y >> 10;
      w[i] = w[i - 16] + (s0 & 0xFFFFFFFF) + w[i - 7] + (s1 & 0xFFFFFFFF);
    }
    var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], z = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = ((e >> 6 | e << 26) ^ (e >> 11 | e << 21) ^ (e >> 25 | e << 7)) & 0xFFFFFFFF;
      final t1 = z + s1 + ((e & f) ^ (~e & g & 0xFFFFFFFF)) + k[i] + w[i];
      final s0 = ((a >> 2 | a << 30) ^ (a >> 13 | a << 19) ^ (a >> 22 | a << 10)) & 0xFFFFFFFF;
      final t2 = s0 + ((a & b) ^ (a & c) ^ (b & c));
      z = g;
      g = f;
      f = e;
      e = (d + t1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xFFFFFFFF;
    }
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
    h[5] += f;
    h[6] += g;
    h[7] += z;
  }
  final r = ByteData(32);
  for (var i = 0; i < 8; i++) {
    r.setUint32(i * 4, h[i]);
  }
  return r.buffer.asUint8List();
}

Uint8List hmac(List<int> chave, List<int> dados) {
  final c = Uint8List(64)..setAll(0, chave.length > 64 ? sha256(chave) : chave);
  return sha256([...c.map((b) => b ^ 0x5c), ...sha256(Uint8List(64 + dados.length)..setAll(0, c.map((b) => b ^ 0x36))..setRange(64, 64 + dados.length, dados))]);
}

String emHexa(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

/// Uma prova em texto de que quem escreveu [o] conhece a [chave].
String prova(List<int> chave, String o) => emHexa(hmac(chave, utf8.encode(o)));

/// Compara sem parar na primeira diferença.
bool iguais(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return d == 0;
}

/// Dois aparelhos combinam uma chave à vista de toda a rede, sem ninguém a poder ler (Diffie-Hellman, grupo 14 do RFC 3526).
class Combinar {
  Combinar() : _meu = _aoAcaso() {
    publica = BigInt.two.modPow(_meu, _p).toRadixString(16);
  }
  final BigInt _meu;
  late final String publica;

  /// A chave comum, ou nulo se o que veio do outro lado não presta.
  Uint8List? com(String outra) {
    final o = outra.length > 600 ? null : BigInt.tryParse(outra, radix: 16);
    if (o == null || o <= BigInt.one || o >= _p - BigInt.one) return null;
    return sha256(utf8.encode(o.modPow(_meu, _p).toRadixString(16)));
  }

  static BigInt _aoAcaso() => BigInt.parse(emHexa(acaso(32)), radix: 16) + BigInt.two;
  static final _p = BigInt.parse(
      'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437'
      '4FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF05'
      '98DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B'
      'E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AACAA68FFFFFFFFFFFFFFFF',
      radix: 16);
}

final _seguro = Random.secure();
Uint8List acaso(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _seguro.nextInt(256)]);

const _k = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, //
  0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
  0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85,
  0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
  0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
  0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];
