import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

final _tabela = Uint32List.fromList([
  for (var n = 0; n < 256; n++)
    () {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      return c;
    }()
]);

int crc32(List<int> b) {
  var c = 0xFFFFFFFF;
  for (final x in b) {
    c = _tabela[(c ^ x) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// Escreve um ZIP ficheiro a ficheiro, sem o ter todo na memória.
class EscritorZip {
  EscritorZip(File f) : _f = f.openSync(mode: FileMode.write);
  final RandomAccessFile _f;
  final _indice = BytesBuilder();
  int _onde = 0, _quantos = 0;

  Uint8List _cabeca(bool indice, List<int> nome, int crc, int cru, int feito, int modo, int onde) {
    final d = ByteData(indice ? 46 : 30), e = Endian.little, h = DateTime.now();
    d.setUint32(0, indice ? 0x02014b50 : 0x04034b50, e);
    final o = indice ? 6 : 4;
    if (indice) d.setUint16(4, 20, e);
    d
      ..setUint16(o, 20, e)
      ..setUint16(o + 2, 0x800, e)
      ..setUint16(o + 4, modo, e)
      ..setUint16(o + 6, h.hour << 11 | h.minute << 5 | h.second ~/ 2, e)
      ..setUint16(o + 8, h.year - 1980 << 9 | h.month << 5 | h.day, e)
      ..setUint32(o + 10, crc, e)
      ..setUint32(o + 14, feito, e)
      ..setUint32(o + 18, cru, e)
      ..setUint16(o + 22, nome.length, e);
    if (indice) d.setUint32(42, onde, e);
    return d.buffer.asUint8List();
  }

  Future<void> junta(String nome, Uint8List dados, {bool comprimir = false}) async {
    final n = utf8.encode(nome), z = comprimir ? ZLibEncoder(raw: true).convert(dados) : dados, crc = crc32(dados);
    if (_onde + z.length > 0xF0000000 || _quantos >= 65000) throw const FileSystemException('Cópia grande demais');
    final modo = comprimir ? 8 : 0;
    await _f.writeFrom(_cabeca(false, n, crc, dados.length, z.length, modo, 0));
    await _f.writeFrom(n);
    await _f.writeFrom(z);
    _indice
      ..add(_cabeca(true, n, crc, dados.length, z.length, modo, _onde))
      ..add(n);
    _onde += 30 + n.length + z.length;
    _quantos++;
  }

  Future<void> fecha() async {
    final d = ByteData(22), e = Endian.little;
    d
      ..setUint32(0, 0x06054b50, e)
      ..setUint16(8, _quantos, e)
      ..setUint16(10, _quantos, e)
      ..setUint32(12, _indice.length, e)
      ..setUint32(16, _onde, e);
    await _f.writeFrom(_indice.toBytes());
    await _f.writeFrom(d.buffer.asUint8List());
    await _f.close();
  }

  Future<void> desiste() => _f.close();
}

class _Entrada {
  _Entrada(this.onde, this.feito, this.cru, this.modo, this.crc);
  final int onde, feito, cru, modo, crc;
}

/// Lê um ZIP sem o abrir todo de uma vez.
class LeitorZip {
  LeitorZip._(this._f);
  final RandomAccessFile _f;
  final _entradas = <String, _Entrada>{};
  Iterable<String> get nomes => _entradas.keys;

  static Future<LeitorZip> abrir(File ficheiro) async {
    final f = await ficheiro.open(), l = LeitorZip._(f);
    try {
      final tamanho = await f.length(), n = tamanho < 65557 ? tamanho : 65557;
      await f.setPosition(tamanho - n);
      final fim = await f.read(n), d = ByteData.sublistView(fim);
      var p = n - 22;
      while (p >= 0 && d.getUint32(p, Endian.little) != 0x06054b50) {
        p--;
      }
      if (p < 0) throw const FormatException('Não é um ZIP');
      final total = d.getUint32(p + 12, Endian.little);
      if (total > 40000000) throw const FormatException('Índice grande demais');
      await f.setPosition(d.getUint32(p + 16, Endian.little));
      final i = await f.read(total), x = ByteData.sublistView(i);
      for (var o = 0; o + 46 <= i.length && x.getUint32(o, Endian.little) == 0x02014b50;) {
        int u2(int k) => x.getUint16(o + k, Endian.little);
        int u4(int k) => x.getUint32(o + k, Endian.little);
        final nome = utf8.decode(i.sublist(o + 46, o + 46 + u2(28)), allowMalformed: true);
        l._entradas[nome] = _Entrada(u4(42), u4(20), u4(24), u2(10), u4(16));
        o += 46 + u2(28) + u2(30) + u2(32);
      }
      return l;
    } catch (_) {
      await f.close();
      rethrow;
    }
  }

  Future<Uint8List> ler(String nome, {int limite = 80000000}) async {
    final e = _entradas[nome]!;
    if (e.cru > limite || e.feito > limite) throw const FormatException('Ficheiro grande demais');
    await _f.setPosition(e.onde);
    final c = ByteData.sublistView(await _f.read(30));
    await _f.setPosition(e.onde + 30 + c.getUint16(26, Endian.little) + c.getUint16(28, Endian.little));
    final b = await _f.read(e.feito);
    if (e.modo == 0) return _confere(b, e);
    if (e.modo != 8) throw const FormatException('Compressão desconhecida');
    final o = BytesBuilder(copy: false);
    await for (final p in Stream<List<int>>.value(b).transform(ZLibDecoder(raw: true))) {
      o.add(p);
      if (o.length > limite) throw const FormatException('Ficheiro grande demais');
    }
    return _confere(o.takeBytes(), e);
  }

  static Uint8List _confere(Uint8List b, _Entrada e) =>
      crc32(b) == e.crc ? b : throw const FormatException('Ficheiro estragado dentro do ZIP');

  Future<void> fecha() => _f.close();
}
