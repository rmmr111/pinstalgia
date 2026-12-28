import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'texto.dart';

typedef Pt = (double, double);
typedef Linha = List<Pt>;

/// As duas últimas são para o grego e o cirílico, que as outras não têm.
enum Letra { texto, medio, italico, titulo, outras, outrasItalico }

enum Lado { esquerda, centro, direita }

/// Lê de uma letra TrueType o que é preciso para medir e escrever texto.
class Fonte {
  Fonte(this.bytes) : _d = ByteData.sublistView(bytes) {
    final n = _d.getUint16(4);
    final t = {
      for (var i = 0; i < n; i++) ascii.decode(bytes.sublist(12 + i * 16, 16 + i * 16)): _d.getUint32(12 + i * 16 + 8)
    };
    final head = t['head']!, hhea = t['hhea']!;
    unidades = _d.getUint16(head + 18);
    caixa = [for (var i = 0; i < 4; i++) _mil(_d.getInt16(head + 36 + i * 2))];
    sobe = _mil(_d.getInt16(hhea + 4));
    desce = _mil(_d.getInt16(hhea + 6));
    inclina = _d.getInt32(t['post']! + 4) / 65536;
    final medidas = _d.getUint16(hhea + 34), hmtx = t['hmtx']!, total = _d.getUint16(t['maxp']! + 4);
    _larguras = [for (var g = 0; g < total; g++) _d.getUint16(hmtx + math.min(g, medidas - 1) * 4) * 1000 / unidades];
    _lerCmap(t['cmap']!);
  }
  final Uint8List bytes;
  final ByteData _d;
  late final int unidades;
  late final List<int> caixa;
  late final int sobe, desce;
  late final double inclina;
  late final List<double> _larguras;
  final _glifos = <int, int>{};

  int _mil(int v) => (v * 1000 / unidades).round();

  void _lerCmap(int c) {
    for (var i = 0; i < _d.getUint16(c + 2); i++) {
      final s = c + _d.getUint32(c + 4 + i * 8 + 4);
      if (_d.getUint16(s) == 4) {
        final n = _d.getUint16(s + 6) ~/ 2;
        for (var k = 0; k < n; k++) {
          final fim = _d.getUint16(s + 14 + k * 2), ini = _d.getUint16(s + 16 + (n + k) * 2);
          final delta = _d.getInt16(s + 16 + (2 * n + k) * 2), lugar = s + 16 + (3 * n + k) * 2, salto = _d.getUint16(lugar);
          for (var u = ini; u <= fim && u < 0xFFFF; u++) {
            var g = u;
            if (salto != 0) {
              g = _d.getUint16(lugar + salto + (u - ini) * 2);
              if (g == 0) continue;
            }
            _glifos.putIfAbsent(u, () => (g + delta) & 0xFFFF);
          }
        }
      }
    }
  }

  static const _iguais = {0x00A0: 0x20, 0x202F: 0x20, 0x2009: 0x20, 0x2011: 0x2D, 0x2212: 0x2D, 9: 0x20, 10: 0x20, 13: 0x20};

  /// Pares (letra, desenho). O que a letra não tem passa à letra simples mais próxima.
  Iterable<(int, int)> escreve(String s) sync* {
    for (final u in s.runes) {
      var g = _glifos[u];
      if (g != null) {
        yield (u, g);
        continue;
      }
      if (u == 0xFE0F || u == 0x200D || u == 0x200B || u >= 0x300 && u < 0x370) continue;
      var outro = _iguais[u];
      if (outro == null) {
        final b = simplificar(String.fromCharCode(u));
        outro = b.isEmpty ? 0x3F : b.codeUnitAt(0);
      }
      g = _glifos[outro];
      if (g != null) yield (outro, g);
    }
  }

  bool tem(int u) => _glifos.containsKey(u);

  double larguraDoDesenho(int g) => g < _larguras.length ? _larguras[g] : 0;
  double largura(String s, double corpo) => escreve(s).fold(0.0, (n, e) => n + larguraDoDesenho(e.$2)) * corpo / 1000;
}

/// As quatro letras da app, com as contas de texto que o PDF e o ecrã partilham.
class Letras4 {
  Letras4(this.fontes);
  final Map<Letra, Fonte> fontes;

  double largura(String s, double corpo, [Letra l = Letra.texto]) => partes(s, l).fold(0.0, (n, e) => n + fontes[e.$1]!.largura(e.$2, corpo));

  /// O texto em bocados, cada um com a letra que o sabe escrever.
  List<(Letra, String)> partes(String s, Letra l) {
    s = compor(s);
    final x = l == Letra.italico ? Letra.outrasItalico : Letra.outras, f = fontes[x];
    if (f == null || !s.codeUnits.any((c) => c >= 0x370 && c < 0x530)) return [(l, s)];
    final o = <(Letra, String)>[];
    for (final u in s.runes) {
      final q = u >= 0x370 && u < 0x530 && f.tem(u) ? x : l, c = String.fromCharCode(u);
      if (o.isNotEmpty && o.last.$1 == q) {
        o.last = (q, o.last.$2 + c);
      } else {
        o.add((q, c));
      }
    }
    return o;
  }

  String corta(String s, double w, double corpo, [Letra l = Letra.texto]) {
    if (largura(s, corpo, l) <= w) return s;
    final r = s.runes.toList();
    while (r.isNotEmpty && largura('${String.fromCharCodes(r)}…', corpo, l) > w) {
      r.removeLast();
    }
    return '${String.fromCharCodes(r).trimRight()}…';
  }

  /// Parte o texto em linhas. As primeiras podem ser mais curtas, por causa da capitular.
  List<String> linhas(String s, double w, double corpo, [Letra l = Letra.texto, int curtas = 0, double menos = 0]) {
    final o = <String>[];
    double cabe() => w - (o.length < curtas ? menos : 0);
    for (final par in s.replaceAll('\r', '').split('\n')) {
      var linha = '';
      for (var palavra in par.split(' ')) {
        final t = linha.isEmpty ? palavra : '$linha $palavra';
        if (linha.isNotEmpty && largura(t, corpo, l) > cabe()) {
          o.add(linha);
          linha = '';
        } else {
          palavra = t;
        }
        // Uma palavra maior do que a folha, como um endereço da net, parte-se.
        while (palavra.length > 1 && largura(palavra, corpo, l) > cabe()) {
          final r = palavra.runes.toList();
          var n = r.length - 1;
          while (n > 1 && largura(String.fromCharCodes(r.take(n)), corpo, l) > cabe()) {
            n--;
          }
          o.add(String.fromCharCodes(r.take(n)));
          palavra = String.fromCharCodes(r.skip(n));
        }
        linha = palavra;
      }
      o.add(linha);
    }
    return o;
  }
}

/// Uma fotografia pronta a entrar numa folha.
class Imagem {
  Imagem(this.nome, this.larguraReal, this.alturaReal, this.dados, {this.jpeg = true, this.cores = 3, this.volta = 1});
  final String nome;
  final int larguraReal, alturaReal, cores;

  /// JPEG tal como está, ou RGB já comprimido.
  final Uint8List dados;
  final bool jpeg;

  /// Orientação guardada pela câmara (1 a 8).
  final int volta;
  int get w => volta > 4 ? alturaReal : larguraReal;
  int get h => volta > 4 ? larguraReal : alturaReal;

  /// Lê as medidas de um JPEG. Devolve nulo se não for um que o PDF aceite.
  static Imagem? deJpeg(String nome, Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
    final d = ByteData.sublistView(b);
    var o = 2, volta = 1;
    while (o + 9 < b.length) {
      if (b[o] != 0xFF) return null;
      final m = b[o + 1];
      if (m == 0xFF) {
        o++;
        continue;
      }
      if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        final c = b[o + 9];
        if (m > 0xC2 || b[o + 4] != 8 || c != 1 && c != 3) return null;
        return Imagem(nome, d.getUint16(o + 7), d.getUint16(o + 5), b, cores: c, volta: volta);
      }
      if (m == 0xE1) volta = _volta(d, o + 4, o + 2 + d.getUint16(o + 2)) ?? volta;
      if (m == 0xDA) return null;
      o += 2 + d.getUint16(o + 2);
    }
    return null;
  }

  static int? _volta(ByteData d, int o, int fim) {
    try {
      if (d.getUint32(o) != 0x45786966) return null;
      final b = o + 6, e = d.getUint16(b) == 0x4949 ? Endian.little : Endian.big, z = b + d.getUint32(b + 4, e);
      for (var i = 0; i < d.getUint16(z, e); i++) {
        final p = z + 2 + i * 12;
        if (p + 12 > fim) return null;
        if (d.getUint16(p, e) == 0x0112) {
          final v = d.getUint16(p + 8, e);
          return v >= 1 && v <= 8 ? v : null;
        }
      }
    } on RangeError {
      return null;
    }
    return null;
  }
}

/// Onde se desenha: o PDF e o ecrã respondem às mesmas ordens. Medidas em pontos, a contar de cima.
abstract class Folha {
  double get w;
  double get h;
  void cheio(List<Linha> aneis, int cor);
  void traco(List<Linha> linhas, int cor, double grossura, [List<double> tracejado = const []]);
  void texto(String s, double x, double y, double corpo,
      [Letra letra = Letra.texto, int cor = 0x17191A, Lado lado = Lado.esquerda]);
  void imagem(Imagem im, double x, double y, double w, double h);
  void recorta(double x, double y, double w, double h);
  void recortaCirculo(double x, double y, double r);

  /// Passa a origem para (x, y), rodada. Desfaz-se com [larga].
  void roda(double x, double y, double angulo);
  void larga();

  /// Contorno de um texto, para se ler por cima do mapa.
  void aura(String s, double x, double y, double corpo, Letra letra, int cor, double grossura, [Lado lado = Lado.esquerda]);
}

/// Não desenha nada. Serve para saber que estradas é preciso carregar.
class FolhaVazia implements Folha {
  FolhaVazia(this.w, this.h);
  @override
  final double w, h;
  @override
  void cheio(List<Linha> aneis, int cor) {}
  @override
  void traco(List<Linha> linhas, int cor, double grossura, [List<double> tracejado = const []]) {}
  @override
  void texto(String s, double x, double y, double corpo,
      [Letra letra = Letra.texto, int cor = 0, Lado lado = Lado.esquerda]) {}
  @override
  void imagem(Imagem im, double x, double y, double w, double h) {}
  @override
  void recorta(double x, double y, double w, double h) {}
  @override
  void recortaCirculo(double x, double y, double r) {}
  @override
  void larga() {}
  @override
  void roda(double x, double y, double angulo) {}
  @override
  void aura(String s, double x, double y, double corpo, Letra letra, int cor, double grossura, [Lado lado = Lado.esquerda]) {}
}

class _FolhaPdf implements Folha {
  _FolhaPdf(this.doc, this.w, this.h);
  final LivroPdf doc;
  @override
  final double w, h;
  final _o = StringBuffer();

  static String _n(double v) => v.toStringAsFixed(2);

  void _caminho(List<Linha> l, bool fecha) {
    for (final r in l) {
      for (final (i, (x, y)) in r.indexed) {
        _o.writeln('${_n(x)} ${_n(h - y)} ${i == 0 ? 'm' : 'l'}');
      }
      if (fecha) _o.writeln('h');
    }
  }

  void _cor(int c, String op) => _o.writeln(
      '${((c >> 16 & 255) / 255).toStringAsFixed(3)} ${((c >> 8 & 255) / 255).toStringAsFixed(3)} ${((c & 255) / 255).toStringAsFixed(3)} $op');

  @override
  void cheio(List<Linha> aneis, int cor) {
    if (aneis.isEmpty) return;
    _cor(cor, 'rg');
    _caminho(aneis, true);
    _o.writeln('f*');
  }

  @override
  void traco(List<Linha> linhas, int cor, double grossura, [List<double> tracejado = const []]) {
    if (linhas.isEmpty) return;
    _cor(cor, 'RG');
    _o.writeln('$grossura w 1 J 1 j [${tracejado.join(' ')}] 0 d');
    _caminho(linhas, false);
    _o.writeln('S');
  }

  @override
  void texto(String s, double x, double y, double corpo,
      [Letra letra = Letra.texto, int cor = 0x17191A, Lado lado = Lado.esquerda]) {
    if (s.isEmpty) return;
    if (lado != Lado.esquerda) {
      final l = doc.letras.largura(s, corpo, letra);
      x -= lado == Lado.direita ? l : l / 2;
    }
    _cor(cor, 'rg');
    for (final (l, t) in doc.letras.partes(s, letra)) {
      final usados = doc._usados[l]!, hex = StringBuffer();
      for (final (u, g) in doc.letras.fontes[l]!.escreve(t)) {
        usados[g] = u;
        hex.write(g.toRadixString(16).padLeft(4, '0'));
      }
      _o.writeln('BT /F${l.index} ${_n(corpo)} Tf ${_n(x)} ${_n(h - y)} Td <$hex> Tj ET');
      x += doc.letras.fontes[l]!.largura(t, corpo);
    }
  }

  @override
  void imagem(Imagem im, double x, double y, double w, double h) {
    var n = doc._imagens.indexOf(im);
    if (n < 0) {
      n = doc._imagens.length;
      doc._imagens.add(im);
    }
    final e = x, f = this.h - y - h;
    final m = switch (im.volta) {
      2 => [-w, 0, 0, h, e + w, f],
      3 => [-w, 0, 0, -h, e + w, f + h],
      4 => [w, 0, 0, -h, e, f + h],
      5 => [0, -h, -w, 0, e + w, f + h],
      6 => [0, -h, w, 0, e, f + h],
      7 => [0, h, w, 0, e, f],
      8 => [0, h, -w, 0, e + w, f],
      _ => [w, 0, 0, h, e, f],
    };
    _o.writeln('q ${m.map((v) => _n(v.toDouble())).join(' ')} cm /I$n Do Q');
  }

  @override
  void recorta(double x, double y, double w, double h) =>
      _o.writeln('q ${_n(x)} ${_n(this.h - y - h)} ${_n(w)} ${_n(h)} re W n');
  @override
  void recortaCirculo(double x, double y, double r) {
    _o.writeln('q');
    _caminho([
      [for (var i = 0; i < 96; i++) (x + r * math.cos(i * math.pi / 48), y + r * math.sin(i * math.pi / 48))]
    ], true);
    _o.writeln('W n');
  }

  @override
  void larga() => _o.writeln('Q');
  @override
  void roda(double x, double y, double a) {
    final c = math.cos(a), s = math.sin(a);
    _o.writeln('q ${c.toStringAsFixed(5)} ${(-s).toStringAsFixed(5)} ${s.toStringAsFixed(5)} ${c.toStringAsFixed(5)} ${_n(x - h * s)} ${_n(h - y - h * c)} cm');
  }

  @override
  void aura(String s, double x, double y, double corpo, Letra letra, int cor, double grossura, [Lado lado = Lado.esquerda]) {
    _cor(cor, 'RG');
    _o.writeln('${_n(grossura)} w 1 J 1 j [] 0 d 1 Tr');
    texto(s, x, y, corpo, letra, cor, lado);
    _o.writeln('0 Tr');
  }
}

/// Junta as folhas num ficheiro PDF, com as letras dentro.
class LivroPdf {
  LivroPdf(this.letras, {this.titulo = ''});
  final Letras4 letras;
  final String titulo;
  final _folhas = <_FolhaPdf>[];
  final _imagens = <Imagem>[];
  final _usados = {for (final l in Letra.values) l: <int, int>{}};

  Folha folha(double w, double h) {
    final f = _FolhaPdf(this, w, h);
    _folhas.add(f);
    return f;
  }

  static const _nomes = ['Newsreader-Regular', 'Newsreader-Medium', 'Newsreader-Italic', 'NewsreaderDisplay-Regular', 'PinstalgiaOutras', 'PinstalgiaOutrasItalico'];

  Uint8List bytes() {
    final o = BytesBuilder(copy: false), onde = <int, int>{};
    void escreve(String s) => o.add(latin1.encode(s));
    void objeto(int n, String s) {
      onde[n] = o.length;
      escreve('$n 0 obj\n$s\nendobj\n');
    }

    void corrente(int n, String dic, List<int> b, {bool comprimir = true}) {
      final z = comprimir ? zlib.encode(b) : b;
      onde[n] = o.length;
      escreve('$n 0 obj\n<<$dic${comprimir ? '/Filter/FlateDecode' : ''}/Length ${z.length}>>stream\n');
      o.add(z);
      escreve('\nendstream\nendobj\n');
    }

    escreve('%PDF-1.5\n%\xE2\xE3\xCF\xD3\n');
    final usadas = Letra.values.where((l) => _usados[l]!.isNotEmpty).toList();
    const fonte0 = 4;
    final img0 = fonte0 + usadas.length * 5, pag0 = img0 + _imagens.length, fim = pag0 + _folhas.length * 2;
    objeto(1, '<</Type/Catalog/Pages 2 0 R/Lang(pt-PT)>>');
    objeto(2,
        '<</Type/Pages/Count ${_folhas.length}/Kids[${[for (var i = 0; i < _folhas.length; i++) '${pag0 + i * 2} 0 R'].join(' ')}]>>');
    final t = StringBuffer('FEFF');
    for (final c in titulo.codeUnits) {
      t.write(c.toRadixString(16).padLeft(4, '0'));
    }
    objeto(3, '<</Title<$t>/Producer(Pinstalgia)>>');
    for (final (i, l) in usadas.indexed) {
      final f = letras.fontes[l]!, n = fonte0 + i * 5, nome = _nomes[l.index], g = _usados[l]!, ordem = g.keys.toList()..sort();
      objeto(n,
          '<</Type/Font/Subtype/Type0/BaseFont/$nome/Encoding/Identity-H/DescendantFonts[${n + 1} 0 R]/ToUnicode ${n + 2} 0 R>>');
      objeto(n + 1,
          '<</Type/Font/Subtype/CIDFontType2/BaseFont/$nome/CIDSystemInfo<</Registry(Adobe)/Ordering(Identity)/Supplement 0>>/CIDToGIDMap/Identity/FontDescriptor ${n + 3} 0 R/DW 500/W[${ordem.map((x) => '$x[${f.larguraDoDesenho(x).round()}]').join(' ')}]>>');
      String h4(int v) => v.toRadixString(16).padLeft(4, '0');
      final mapa = StringBuffer(
          '/CIDInit /ProcSet findresource begin 12 dict begin begincmap /CIDSystemInfo <</Registry (Adobe)/Ordering (UCS)/Supplement 0>> def /CMapName /Adobe-Identity-UCS def /CMapType 2 def 1 begincodespacerange <0000> <FFFF> endcodespacerange\n');
      for (var k = 0; k < ordem.length; k += 100) {
        final p = ordem.skip(k).take(100).toList();
        mapa.writeln('${p.length} beginbfchar');
        for (final x in p) {
          mapa.writeln('<${h4(x)}> <${String.fromCharCode(g[x]!).codeUnits.map(h4).join()}>');
        }
        mapa.writeln('endbfchar');
      }
      mapa.write('endcmap CMapName currentdict /CMap defineresource pop end end');
      corrente(n + 2, '', ascii.encode('$mapa'));
      objeto(n + 3,
          '<</Type/FontDescriptor/FontName/$nome/Flags ${l == Letra.italico || l == Letra.outrasItalico ? 68 : 4}/FontBBox[${f.caixa.join(' ')}]/ItalicAngle ${f.inclina.toStringAsFixed(1)}/Ascent ${f.sobe}/Descent ${f.desce}/CapHeight 660/StemV 80/FontFile2 ${n + 4} 0 R>>');
      corrente(n + 4, '/Length1 ${f.bytes.length}', f.bytes);
    }
    for (final (i, im) in _imagens.indexed) {
      onde[img0 + i] = o.length;
      escreve(
          '${img0 + i} 0 obj\n<</Type/XObject/Subtype/Image/Width ${im.larguraReal}/Height ${im.alturaReal}/ColorSpace/${im.cores == 1 ? 'DeviceGray' : 'DeviceRGB'}/BitsPerComponent 8/Filter/${im.jpeg ? 'DCTDecode' : 'FlateDecode'}/Length ${im.dados.length}>>stream\n');
      o.add(im.dados);
      escreve('\nendstream\nendobj\n');
    }
    final fontes = [for (final (i, l) in usadas.indexed) '/F${l.index} ${fonte0 + i * 5} 0 R'].join();
    final xo = [for (var i = 0; i < _imagens.length; i++) '/I$i ${img0 + i} 0 R'].join();
    for (final (i, f) in _folhas.indexed) {
      final n = pag0 + i * 2;
      objeto(n,
          '<</Type/Page/Parent 2 0 R/MediaBox[0 0 ${f.w} ${f.h}]/Resources<</Font<<$fontes>>/XObject<<$xo>>>>/Contents ${n + 1} 0 R>>');
      corrente(n + 1, '', latin1.encode('${f._o}'));
    }
    final x = o.length;
    escreve('xref\n0 $fim\n0000000000 65535 f \n');
    for (var i = 1; i < fim; i++) {
      escreve('${onde[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    escreve('trailer<</Size $fim/Root 1 0 R/Info 3 0 R>>\nstartxref\n$x\n%%EOF\n');
    return o.takeBytes();
  }
}

/// Desenho de um ícone (sintaxe "d" do SVG) passado a linhas direitas, para o PDF.
List<Linha> linhasDoIcone(String d) => _icones[d] ??= _linhasDoIcone(d);
final _icones = <String, List<Linha>>{};

List<Linha> _linhasDoIcone(String d) {
  final t = RegExp(r'[a-zA-Z]|-?(?:\d*\.\d+|\d+)').allMatches(d).map((m) => m[0]!).toList(), o = <Linha>[];
  var i = 0, cmd = 'M', x = 0.0, y = 0.0, ix = 0.0, iy = 0.0, cx = 0.0, cy = 0.0;
  double n() => double.parse(t[i++]);
  void ate(double a, double b) {
    if (o.isEmpty) o.add([(x, y)]);
    o.last.add((a, b));
  }

  while (i < t.length) {
    if (RegExp('[a-zA-Z]').hasMatch(t[i])) cmd = t[i++];
    final r = cmd == cmd.toLowerCase(), ox = r ? x : 0.0, oy = r ? y : 0.0;
    var curva = false;
    switch (cmd.toUpperCase()) {
      case 'M':
        ix = x = ox + n();
        iy = y = oy + n();
        o.add([(x, y)]);
        cmd = r ? 'l' : 'L';
      case 'L':
        final a = ox + n(), b = oy + n();
        ate(a, b);
        x = a;
        y = b;
      case 'H':
        final a = ox + n();
        ate(a, y);
        x = a;
      case 'V':
        final b = oy + n();
        ate(x, b);
        y = b;
      case 'C':
      case 'S':
        final s = cmd.toUpperCase() == 'S';
        final ax = s ? 2 * x - cx : ox + n(), ay = s ? 2 * y - cy : oy + n();
        cx = ox + n();
        cy = oy + n();
        final fx = ox + n(), fy = oy + n();
        for (var k = 1; k <= 12; k++) {
          final q = k / 12, u = 1 - q;
          ate(u * u * u * x + 3 * u * u * q * ax + 3 * u * q * q * cx + q * q * q * fx,
              u * u * u * y + 3 * u * u * q * ay + 3 * u * q * q * cy + q * q * q * fy);
        }
        x = fx;
        y = fy;
        curva = true;
      case 'A':
        var rx = n(), ry = n();
        n();
        final grande = n() != 0, horario = n() != 0, fx = ox + n(), fy = oy + n();
        final dx = (x - fx) / 2, dy = (y - fy) / 2, l = dx * dx / (rx * rx) + dy * dy / (ry * ry);
        if (l > 1) {
          rx *= math.sqrt(l);
          ry *= math.sqrt(l);
        }
        final a = rx * rx * dy * dy + ry * ry * dx * dx;
        final f = (grande == horario ? -1 : 1) * math.sqrt(math.max(0, (rx * rx * ry * ry - a) / a));
        final mx = f * rx * dy / ry, my = -f * ry * dx / rx, gx = mx + (x + fx) / 2, gy = my + (y + fy) / 2;
        final a0 = math.atan2((dy - my) / ry, (dx - mx) / rx);
        var da = math.atan2((-dy - my) / ry, (-dx - mx) / rx) - a0;
        if (horario && da < 0) da += 2 * math.pi;
        if (!horario && da > 0) da -= 2 * math.pi;
        final passos = (da.abs() / (math.pi / 12)).ceil().clamp(2, 24);
        for (var k = 1; k <= passos; k++) {
          ate(gx + rx * math.cos(a0 + da * k / passos), gy + ry * math.sin(a0 + da * k / passos));
        }
        x = fx;
        y = fy;
      case 'Z':
        ate(ix, iy);
        x = ix;
        y = iy;
    }
    if (!curva) {
      cx = x;
      cy = y;
    }
  }
  return o;
}
