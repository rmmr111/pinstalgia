import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'geo.dart';
import 'terreno.dart';

/// As terras e o relevo já arrumados, para a app não os ter de decifrar cada vez que abre.
/// Fazem-se na primeira vez e servem enquanto os dados da app forem os mesmos. São só um atalho: se faltarem ou estiverem estragados, fazem-se de novo.
const _versao = 1, _marca = 0x50494e53;

/// O que identifica os dados: cada ficheiro gzip acaba com a soma de controlo e o tamanho do que traz.
String assinatura(List<Uint8List> gz) =>
    [_versao, for (final b in gz) for (final x in b.sublist(math.max(0, b.length - 8))) x.toRadixString(16).padLeft(2, '0')].join();

class _Escritor {
  final _o = BytesBuilder(copy: false);
  int _n = 0;
  void junta(TypedData d) {
    final b = Uint8List.fromList(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
    // Cada bloco começa num múltiplo de oito, para se ler sem copiar.
    final cabeca = Int32List(2)..[0] = b.length;
    _o
      ..add(cabeca.buffer.asUint8List())
      ..add(b);
    final folga = -b.length & 7;
    if (folga > 0) _o.add(Uint8List(folga));
    _n += 8 + b.length + folga;
  }

  void textos(List<String> l) => junta(utf8.encode(jsonEncode(l)));

  /// Muitos textos seguidos: onde acaba cada um e as letras todas.
  void letras(List<String> l) {
    final fins = Int32List(l.length), s = StringBuffer();
    var n = 0;
    for (final (i, x) in l.indexed) {
      s.write(x);
      fins[i] = n += x.length;
    }
    final u = s.toString().codeUnits, curtas = u.every((c) => c < 256);
    junta(fins);
    junta(Int32List(1)..[0] = curtas ? 1 : 2);
    junta(curtas ? Uint8List.fromList(u) : Uint16List.fromList(u));
  }

  /// Escreve ao lado e só depois dá o nome certo, para nunca ficar um a meio.
  void grava(File f) {
    final novo = File('${f.path}.$pid.novo');
    f.parent.createSync(recursive: true);
    // O que era de outra versão da app já não serve.
    final nome = f.uri.pathSegments.last, tipo = nome.split('_').first;
    for (final x in f.parent.listSync()) {
      if (x is File && x.uri.pathSegments.last.startsWith('${tipo}_')) {
        try {
          x.deleteSync();
        } catch (_) {}
      }
    }
    final h = Int32List(4)
      ..[0] = _marca
      ..[1] = _versao
      ..[2] = _n + 16;
    final r = novo.openSync(mode: FileMode.write);
    try {
      r
        ..writeFromSync(h.buffer.asUint8List())
        ..writeFromSync(_o.takeBytes())
        ..flushSync();
    } finally {
      r.closeSync();
    }
    novo.renameSync(f.path);
  }
}

class _Leitor {
  _Leitor(File f) : _b = f.readAsBytesSync() {
    final h = _b.buffer.asInt32List(0, 4);
    if (h[0] != _marca || h[1] != _versao || h[2] != _b.length) throw const FormatException('Lista incompleta');
  }
  final Uint8List _b;
  int _p = 16;

  (int, int) _bloco() {
    final n = _b.buffer.asInt32List(_p, 1)[0], de = _p + 8;
    _p = de + n + (-n & 7);
    return (de, n);
  }

  Int32List inteiros() {
    final (p, n) = _bloco();
    return _b.buffer.asInt32List(p, n ~/ 4);
  }

  Float64List numeros() {
    final (p, n) = _bloco();
    return _b.buffer.asFloat64List(p, n ~/ 8);
  }

  Float32List pontos() {
    final (p, n) = _bloco();
    return _b.buffer.asFloat32List(p, n ~/ 4);
  }

  List<String> textos() {
    final (p, n) = _bloco();
    return (jsonDecode(utf8.decode(_b.buffer.asUint8List(p, n))) as List).cast<String>();
  }

  Letras letras() {
    final fins = inteiros(), curtas = inteiros()[0] == 1;
    final (p, n) = _bloco();
    final s = curtas ? latin1.decode(_b.buffer.asUint8List(p, n)) : String.fromCharCodes(_b.buffer.asUint16List(p, n ~/ 2));
    if (fins.isNotEmpty && fins.last != s.length) throw const FormatException('Lista incompleta');
    return Letras(s, fins);
  }
}

// ---------- terras e monumentos ----------

void gravarLugares(File f, List<Lugar> terras, List<Lugar> sitios) {
  final l = [...terras, ...sitios], ditos = <String, int>{}, n = l.length;
  int qual(String s) => ditos.putIfAbsent(s, () => ditos.length);
  final num = Float64List(n * 3), int32 = Int32List(n * 4);
  for (final (i, x) in l.indexed) {
    num[i * 3] = x.coord.lat;
    num[i * 3 + 1] = x.coord.lon;
    num[i * 3 + 2] = x.v;
    int32[i * 4] = x.gente;
    int32[i * 4 + 1] = x.icone;
    int32[i * 4 + 2] = qual(x.pais);
    int32[i * 4 + 3] = qual(x.tipo);
  }
  (_Escritor()
        ..junta(Int32List(2)
          ..[0] = terras.length
          ..[1] = sitios.length)
        ..junta(num)
        ..junta(int32)
        ..textos([...ditos.keys])
        ..letras([for (final x in l) x.nome])
        ..letras([for (final x in l) x.chave])
        ..letras([for (final x in l) x.outros]))
      .grava(f);
}

(List<Lugar>, List<Lugar>) lerLugares(File f) {
  final r = _Leitor(f), q = r.inteiros(), num = r.numeros(), i32 = r.inteiros(), ditos = r.textos();
  final letras = (r.letras(), r.letras(), r.letras());
  if ([letras.$1, letras.$2, letras.$3].any((l) => l.length != q[0] + q[1])) throw const FormatException('Lista incompleta');
  Lugar faz(int i) => Lugar.pronto(letras, i, Coord(num[i * 3], num[i * 3 + 1]), num[i * 3 + 2],
      gente: i32[i * 4], icone: i32[i * 4 + 1], pais: ditos[i32[i * 4 + 2]], tipo: ditos[i32[i * 4 + 3]]);
  return (List.generate(q[0], faz), List.generate(q[1], (i) => faz(q[0] + i)));
}

// ---------- relevo ----------

void gravarTerreno(File f, Terreno t) {
  final tamanhos = <int>[], pontos = <Float32List>[];
  void riscos(List<Risco> l) {
    tamanhos.add(l.length);
    for (final x in l) {
      tamanhos.add(x.p.length);
      pontos.add(x.p);
    }
  }

  for (final l in [t.terra, t.lagos]) {
    tamanhos.add(l.length);
    for (final m in l) {
      riscos(m.aneis);
    }
  }
  [t.cidades, t.costa, t.fronteiras, ...t.rios].forEach(riscos);
  final todos = Float32List(pontos.fold(0, (n, p) => n + p.length));
  var o = 0;
  for (final p in pontos) {
    todos.setAll(o, p);
    o += p.length;
  }
  final n = t.nomes, num = Float64List(n.length * 5);
  for (final (i, x) in n.indexed) {
    num.setAll(i * 5, [x.x, x.y, x.angulo, x.de, x.ate]);
  }
  (_Escritor()
        ..junta(Int32List.fromList(tamanhos))
        ..junta(todos)
        ..junta(num)
        ..textos([for (final x in n) ...[x.tipo, x.nome]])
        ..textos([...t.quadros]))
      .grava(f);
}

Terreno lerTerreno(File f) {
  final r = _Leitor(f), q = r.inteiros(), p = r.pontos(), num = r.numeros(), nomes = r.textos(), t = Terreno();
  var i = 0, o = 0;
  List<Risco> riscos() => [for (var n = q[i++]; n > 0; n--) Risco(Float32List.sublistView(p, o, o += q[i++]))];
  for (final l in [t.terra, t.lagos]) {
    for (var n = q[i++]; n > 0; n--) {
      l.add(Mancha(riscos()));
    }
  }
  for (final l in [t.cidades, t.costa, t.fronteiras, ...t.rios]) {
    l.addAll(riscos());
  }
  if (i != q.length || o != p.length) throw const FormatException('Relevo incompleto');
  for (var k = 0; k < nomes.length ~/ 2; k++) {
    t.nomes.add(NomeNoMapa.pronto(nomes[k * 2], nomes[k * 2 + 1], num[k * 5], num[k * 5 + 1], num[k * 5 + 2], num[k * 5 + 3], num[k * 5 + 4]));
  }
  t.quadros.addAll(r.textos());
  return t;
}
