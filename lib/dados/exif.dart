import 'dart:convert';
import 'dart:typed_data';

/// O que a máquina escreveu numa foto: a hora, como "2026:08:19 10:05:33", e o local.
typedef DaMaquina = ({String? quando, double? lat, double? lon});

/// Lê o Exif de uma foto em JPEG, HEIC, WebP ou PNG. Basta o princípio do ficheiro.
DaMaquina lerExif(Uint8List b) {
  // Depois de "Exif" vêm dois zeros e a tabela. No WebP e em alguns HEIC, a tabela vem logo.
  for (var i = 0; i + 16 < b.length; i++) {
    final c = b[i];
    if (c != 0x49 && c != 0x4D || b[i + 1] != c) continue;
    final pequeno = c == 0x49;
    if (pequeno ? b[i + 2] != 42 || b[i + 3] != 0 : b[i + 2] != 0 || b[i + 3] != 42) continue;
    try {
      final r = _tabela(ByteData.sublistView(b, i), pequeno ? Endian.little : Endian.big);
      if (r != null) return r;
    } on RangeError {
      continue;
    }
  }
  return (quando: null, lat: null, lon: null);
}

DaMaquina? _tabela(ByteData d, Endian e) {
  Map<int, (int, int, int)> entradas(int p) {
    final n = d.getUint16(p, e), o = <int, (int, int, int)>{};
    if (n > 500) throw RangeError('tabela');
    for (var i = 0; i < n; i++) {
      final q = p + 2 + i * 12, tipo = d.getUint16(q + 2, e), quantos = d.getUint32(q + 4, e);
      final cada = const [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8][tipo < 13 ? tipo : 0];
      o[d.getUint16(q, e)] = (tipo, quantos, cada * quantos > 4 ? d.getUint32(q + 8, e) : q + 8);
    }
    return o;
  }

  String? texto((int, int, int)? x) {
    if (x == null || x.$1 != 2 || x.$2 > 64) return null;
    final s = latin1.decode([for (var i = 0; i < x.$2; i++) d.getUint8(x.$3 + i)]).replaceAll('\u0000', '').trim();
    return s.isEmpty ? null : s;
  }

  final raiz = entradas(d.getUint32(4, e));
  if (raiz.isEmpty) return null;
  String? quando;
  double? lat, lon;
  try {
    if (raiz[0x8769] case (_, _, final p)) quando = texto(entradas(d.getUint32(p, e))[0x9003]);
  } on RangeError {
    // Uma tabela cortada não estraga o resto.
  }
  quando ??= texto(raiz[0x0132]);
  try {
    if (raiz[0x8825] case (_, _, final p)) {
      final g = entradas(d.getUint32(p, e));
      double? graus((int, int, int)? x, String? lado, String menos) {
        if (x == null || x.$1 != 5 || x.$2 < 3) return null;
        var v = 0.0;
        for (var i = 0; i < 3; i++) {
          final baixo = d.getUint32(x.$3 + i * 8 + 4, e);
          if (baixo == 0 && i == 0) return null;
          if (baixo != 0) v += d.getUint32(x.$3 + i * 8, e) / baixo / const [1, 60, 3600][i];
        }
        return lado?.toUpperCase() == menos ? -v : v;
      }

      lat = graus(g[2], texto(g[1]), 'S');
      lon = graus(g[4], texto(g[3]), 'W');
    }
  } on RangeError {
    lat = lon = null;
  }
  return quando == null && lat == null ? null : (quando: quando, lat: lat == null || lon == null ? null : lat, lon: lat == null ? null : lon);
}
