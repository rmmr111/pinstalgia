import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'geo.dart';
import 'rotas.dart';

/// Leitura dos quadros de mapa em formato vetorial (Mapbox Vector Tile), sem bibliotecas.
class _Bytes {
  _Bytes(this.b, [this.i = 0, int? fim]) : fim = fim ?? b.length;
  final Uint8List b;
  int i;
  final int fim;
  bool get ha => i < fim;

  int num_() {
    var r = 0, s = 0;
    while (true) {
      if (i >= fim) throw const FormatException('quadro cortado');
      final v = b[i++];
      if (s < 63) r |= (v & 127) << s;
      if (v < 128) return r;
      s += 7;
    }
  }

  static int zig(int n) => (n >> 1) ^ -(n & 1);

  _Bytes parte() {
    final n = num_();
    if (n < 0 || i + n > fim) throw const FormatException('quadro cortado');
    final p = _Bytes(b, i, i + n);
    i += n;
    return p;
  }

  String texto() {
    final p = parte();
    return utf8.decode(Uint8List.sublistView(b, p.i, p.fim), allowMalformed: true);
  }

  void salta(int tipo) {
    switch (tipo) {
      case 0:
        num_();
      case 1:
        i += 8;
      case 2:
        parte();
      case 5:
        i += 4;
      default:
        throw const FormatException('campo desconhecido');
    }
  }
}

class _Escrita {
  final b = BytesBuilder(copy: false);
  void n(int v) {
    while (v > 127) {
      b.addByte(v & 127 | 128);
      v >>= 7;
    }
    b.addByte(v);
  }

  void z(int v) => n(v >= 0 ? v * 2 : -v * 2 - 1);
  void t(String s) {
    final x = utf8.encode(s);
    n(x.length);
    b.add(x);
  }
}

/// O que se guarda de um quadro. Só o que se desenha.
enum Coisa {
  agua, verde, areia, ribeiro, //
  rapida, principal, rua, caminho, comboio, //
  nome, bairro, //
  // Entra no fim: os mapas já guardados contam pela posição.
  funicular, //
  marco, //
  ;

  bool get mancha => index <= 2;
  bool get andavel => this == principal || this == rua || this == caminho;
  bool get contorno => this == agua || this == ribeiro;
}

/// Um desenho dentro do quadro, em milésimos de quadro (0 a 4096).
class PecaDoMapa {
  PecaDoMapa(this.coisa, this.linhas, [this.nome = '']);
  final Coisa coisa;
  final List<Int32List> linhas;
  final String nome;
}

/// Um quadrado do mapa da cidade, ao nível 14: uns dois quilómetros de lado.
class QuadroDaCidade {
  QuadroDaCidade(this.x, this.y, this.pecas, {this.z = nivel});
  final int x, y;

  /// O nível do quadro. As cidades guardam-se ao 14. O chão dos países, ao 11, só tem o maior.
  final int z;
  final List<PecaDoMapa> pecas;

  static const nivel = 14, lado = 4096, _n = 1 << nivel;

  /// Um tanque, uma piscina ou um bocado de vala: de longe são só pintas.
  static bool poucaAgua(Int32List l) {
    var a = 1 << 30, b = -a, c = a, d = -a;
    for (var i = 0; i + 1 < l.length; i += 2) {
      a = math.min(a, l[i]);
      b = math.max(b, l[i]);
      c = math.min(c, l[i + 1]);
      d = math.max(d, l[i + 1]);
    }
    // Encostado à beira do quadro pode ser a ponta de um rio que continua ao lado.
    if (a <= 0 || c <= 0 || b >= lado || d >= lado) return math.max(b - a, d - c) < 40;
    return math.max(b - a, d - c) < 420;
  }

  double get x0 => x / (1 << z) * 360 - 180;
  double get x1 => (x + 1) / (1 << z) * 360 - 180;
  double get y0 => (y / (1 << z) - .5) * 360;
  double get y1 => ((y + 1) / (1 << z) - .5) * 360;

  static (int, int) de(Coord c, [int z = nivel]) => em(c.lon, vert(c.lat), z);
  static (int, int) em(double lon, double v, int z) {
    final n = 1 << z;
    return (((lon + 180) / 360 * n).floor().clamp(0, n - 1), ((v / 360 + .5) * n).floor().clamp(0, n - 1));
  }

  /// Posição no mundo inteiro, em unidades do quadro.
  static (double, double) global(Coord c, [int z = nivel]) => ((c.lon + 180) / 360 * (1 << z) * lado, (vert(c.lat) / 360 + .5) * (1 << z) * lado);
  static Coord doGlobal(num x, num y, [int z = nivel]) => Coord(latDe((y / lado / (1 << z) - .5) * 360), x / lado / (1 << z) * 360 - 180);

  /// Lê o quadro que veio da rede e fica só com o que interessa.
  static QuadroDaCidade daRede(int x, int y, Uint8List b, {int z = nivel}) {
    if (b.length > 2 && b[0] == 0x1f && b[1] == 0x8b) b = Uint8List.fromList(gzip.decode(b));
    final o = <PecaDoMapa>[], r = _Bytes(b);
    while (r.ha) {
      final c = r.num_();
      if (c == 26) {
        _camada(r.parte(), o);
      } else {
        r.salta(c & 7);
      }
    }
    return QuadroDaCidade(x, y, o, z: z);
  }

  static Coisa? _que(String camada, Map<String, Object?> p, int tipo) {
    final c = p['class'], s = p['subclass'];
    switch (camada) {
      case 'water':
        return tipo == 3 && p['brunnel'] != 'tunnel' ? Coisa.agua : null;
      case 'waterway':
        return tipo == 2 && p['brunnel'] != 'tunnel' ? Coisa.ribeiro : null;
      case 'landcover':
        if (tipo != 3) return null;
        return c == 'wood' || c == 'grass' || c == 'wetland' ? Coisa.verde : c == 'sand' ? Coisa.areia : null;
      case 'landuse':
        return tipo == 3 && const {'cemetery', 'pitch', 'zoo', 'theme_park'}.contains(c) ? Coisa.verde : null;
      case 'transportation':
        if (tipo != 2) return null;
        return switch (c) {
          'motorway' || 'trunk' || 'motorway_construction' => Coisa.rapida,
          'primary' || 'secondary' || 'tertiary' => Coisa.principal,
          'minor' || 'service' || 'track' || 'busway' => p['service'] == 'parking_aisle' || p['access'] == 'no' ? null : Coisa.rua,
          'path' || 'pier' => s == 'platform' ? null : Coisa.caminho,
          'rail' || 'transit' when s == 'funicular' => Coisa.funicular,
          'cable_car' || 'gondola' || 'chair_lift' => Coisa.funicular,
          'aerialway' => const {'cable_car', 'gondola', 'chair_lift', 'mixed_lift'}.contains(s) ? Coisa.funicular : null,
          'rail' || 'transit' => p['brunnel'] == 'tunnel' || '${p['service'] ?? ''}'.isNotEmpty ? null : Coisa.comboio,
          _ => null,
        };
      case 'transportation_name':
        return tipo == 2 && c != 'motorway' && c != 'ferry' ? Coisa.nome : null;
      case 'place':
        return tipo == 1 && const {'suburb', 'quarter', 'neighbourhood', 'island', 'islet'}.contains(c) ? Coisa.bairro : null;
      case 'poi':
        // O schema junta tipos parecidos na classe. O resto são lojas, cafés e paragens.
        const bons = {'museum', 'castle', 'monument', 'place_of_worship', 'theatre', 'zoo', 'ruins'};
        return tipo == 1 && (bons.contains(c) || bons.contains(s) || s == 'attraction' || s == 'viewpoint') ? Coisa.marco : null;
    }
    return null;
  }

  static void _camada(_Bytes r, List<PecaDoMapa> o) {
    var nome = '', extensao = 4096;
    final chaves = <String>[], valores = <Object?>[], feitios = <_Bytes>[];
    while (r.ha) {
      final c = r.num_();
      switch (c) {
        case 10:
          nome = r.texto();
        case 18:
          feitios.add(r.parte());
        case 26:
          chaves.add(r.texto());
        case 34:
          valores.add(_valor(r.parte()));
        case 40:
          extensao = r.num_();
        default:
          r.salta(c & 7);
      }
    }
    if (!const {'water', 'waterway', 'landcover', 'landuse', 'transportation', 'transportation_name', 'place', 'poi'}.contains(nome)) return;
    for (final f in feitios) {
      var tipo = 0;
      final p = <String, Object?>{};
      _Bytes? g;
      while (f.ha) {
        final c = f.num_();
        switch (c) {
          case 18:
            final t = f.parte();
            while (t.ha) {
              final k = t.num_(), v = t.num_();
              if (k < chaves.length && v < valores.length) p[chaves[k]] = valores[v];
            }
          case 24:
            tipo = f.num_();
          case 34:
            g = f.parte();
          default:
            f.salta(c & 7);
        }
      }
      final que = _que(nome, p, tipo);
      if (que == null || g == null) continue;
      final l = _geometria(g, tipo, extensao);
      if (l.isEmpty) continue;
      if (que == Coisa.nome || que == Coisa.bairro || que == Coisa.marco) {
        final n = '${p['name:latin'] ?? p['name'] ?? ''}'.trim();
        if (n.isNotEmpty && n.length < 60) o.add(PecaDoMapa(que, l, n));
      } else {
        o.add(PecaDoMapa(que, l));
      }
    }
  }

  static Object? _valor(_Bytes r) {
    Object? v;
    while (r.ha) {
      final c = r.num_();
      switch (c) {
        case 10:
          v = r.texto();
        case 32 || 40 || 56:
          v = r.num_();
        case 48:
          v = _Bytes.zig(r.num_());
        default:
          r.salta(c & 7);
          v ??= '';
      }
    }
    return v;
  }

  static List<Int32List> _geometria(_Bytes g, int tipo, int extensao) {
    final o = <Int32List>[];
    var x = 0, y = 0;
    var a = <int>[];
    int e(int v) => extensao == lado ? v : (v * lado / extensao).round();
    void fecha() {
      if (a.length >= (tipo == 1 ? 2 : tipo == 2 ? 4 : 6)) o.add(Int32List.fromList(a));
      a = [];
    }

    while (g.ha) {
      final c = g.num_(), n = c >> 3;
      switch (c & 7) {
        case 1:
          for (var i = 0; i < n; i++) {
            fecha();
            x += _Bytes.zig(g.num_());
            y += _Bytes.zig(g.num_());
            a = [e(x), e(y)];
          }
        case 2:
          for (var i = 0; i < n; i++) {
            x += _Bytes.zig(g.num_());
            y += _Bytes.zig(g.num_());
            a
              ..add(e(x))
              ..add(e(y));
          }
        case 7:
          fecha();
        default:
          throw const FormatException('geometria');
      }
    }
    fecha();
    return o;
  }
}

/// Vem à cabeça do nome quando ele é de um monumento, e não da rua.
const sinalDeMarco = '\u{1}';

/// O monumento que o mapa detalhado marca aqui, ou vazio se não houver nenhum a menos de [ate] km.
String marcoEm(MapaDeCidade m, Coord c, {double ate = .03}) {
  final (qx, qy) = QuadroDaCidade.de(c);
  var melhor = ate, nome = '';
  for (var i = qx - 1; i <= qx + 1; i++) {
    for (var j = qy - 1; j <= qy + 1; j++) {
      for (final p in m.quadro(i, j)?.pecas ?? const <PecaDoMapa>[]) {
        if (p.coisa != Coisa.marco) continue;
        for (final l in p.linhas) {
          final d = km(QuadroDaCidade.doGlobal(i * QuadroDaCidade.lado + l[0], j * QuadroDaCidade.lado + l[1]), c);
          if (d < melhor) {
            melhor = d;
            nome = p.nome;
          }
        }
      }
    }
  }
  return nome;
}

/// O nome da rua mais próxima, ou vazio se não houver nenhuma a menos de [ate] km.
String ruaEm(MapaDeCidade m, Coord c, {double ate = .06}) {
  final (gx, gy) = QuadroDaCidade.global(c);
  // Metros por unidade do quadro, nesta latitude.
  final metro = 40075016 * math.cos(c.lat * math.pi / 180) / (QuadroDaCidade._n * QuadroDaCidade.lado);
  final (qx, qy) = QuadroDaCidade.de(c);
  var melhor = ate * 1000 / metro, nome = '';
  for (var i = qx - 1; i <= qx + 1; i++) {
    for (var j = qy - 1; j <= qy + 1; j++) {
      final q = m.quadro(i, j);
      if (q == null) continue;
      final x = gx - i * QuadroDaCidade.lado, y = gy - j * QuadroDaCidade.lado;
      for (final p in q.pecas) {
        if (p.coisa != Coisa.nome) continue;
        for (final l in p.linhas) {
          for (var k = 0; k + 3 < l.length; k += 2) {
            final ax = l[k].toDouble(), ay = l[k + 1].toDouble(), dx = l[k + 2] - ax, dy = l[k + 3] - ay, n = dx * dx + dy * dy;
            final f = n == 0 ? 0.0 : (((x - ax) * dx + (y - ay) * dy) / n).clamp(0.0, 1.0);
            final ex = x - ax - dx * f, ey = y - ay - dy * f, d = math.sqrt(ex * ex + ey * ey);
            if (d < melhor) {
              melhor = d;
              nome = p.nome;
            }
          }
        }
      }
    }
  }
  return nome;
}

/// O mapa de uma cidade guardado no telemóvel.
class MapaDeCidade {
  MapaDeCidade(this.id, this.nome, this.quadros, {this.leve = false}) {
    for (final q in quadros) {
      _por[(q.x, q.y)] = q;
    }
  }
  final String id, nome;
  final List<QuadroDaCidade> quadros;

  /// Só com os contornos da água, depois de libertar espaço.
  final bool leve;
  final _por = <(int, int), QuadroDaCidade>{};

  QuadroDaCidade? quadro(int x, int y) => _por[(x, y)];
  bool tem(Coord c) => _por.containsKey(QuadroDaCidade.de(c));

  static const _versao = 1;

  Uint8List escrever() {
    final e = _Escrita()
      ..n(_versao)
      ..n(leve ? 1 : 0)
      ..t(id)
      ..t(nome)
      ..n(quadros.length);
    for (final q in quadros) {
      e
        ..n(q.x)
        ..n(q.y)
        ..n(q.pecas.length);
      for (final p in q.pecas) {
        e
          ..n(p.coisa.index)
          ..t(p.nome)
          ..n(p.linhas.length);
        for (final l in p.linhas) {
          e.n(l.length ~/ 2);
          var x = 0, y = 0;
          for (var i = 0; i < l.length; i += 2) {
            e
              ..z(l[i] - x)
              ..z(l[i + 1] - y);
            x = l[i];
            y = l[i + 1];
          }
        }
      }
    }
    return Uint8List.fromList(gzip.encode(e.b.takeBytes()));
  }

  static MapaDeCidade ler(Uint8List b, {int z = QuadroDaCidade.nivel}) {
    final r = _Bytes(Uint8List.fromList(gzip.decode(b)));
    if (r.num_() != _versao) throw const FormatException('versão do mapa');
    final leve = r.num_() == 1, id = r.texto(), nome = r.texto(), q = <QuadroDaCidade>[];
    for (var i = r.num_(); i > 0; i--) {
      final x = r.num_(), y = r.num_(), p = <PecaDoMapa>[];
      for (var j = r.num_(); j > 0; j--) {
        final c = Coisa.values[r.num_()], n = r.texto(), l = <Int32List>[];
        for (var k = r.num_(); k > 0; k--) {
          final o = Int32List(r.num_() * 2);
          var a = 0, d = 0;
          for (var m = 0; m < o.length; m += 2) {
            o[m] = a += _Bytes.zig(r.num_());
            o[m + 1] = d += _Bytes.zig(r.num_());
          }
          l.add(o);
        }
        p.add(PecaDoMapa(c, l, n));
      }
      q.add(QuadroDaCidade(x, y, p, z: z));
    }
    return MapaDeCidade(id, nome, q, leve: leve);
  }

  /// Fica só com a água: costa, rios e lagos certos em muito pouco espaço.
  MapaDeCidade aliviado() => MapaDeCidade(
      id,
      nome,
      [
        for (final q in quadros)
          QuadroDaCidade(q.x, q.y, [
            for (final p in q.pecas)
              if (p.coisa.contorno)
                if ([for (final l in p.linhas) if (!QuadroDaCidade.poucaAgua(l)) _menos(l)] case final l when l.isNotEmpty) PecaDoMapa(p.coisa, l)
          ])
      ],
      leve: true);

  static Int32List _menos(Int32List l) {
    final o = <int>[];
    for (var i = 0; i < l.length; i += 2) {
      final fim = i == 0 || i + 2 >= l.length;
      if (fim || (l[i] - o[o.length - 2]).abs() + (l[i + 1] - o.last).abs() > 8) {
        o
          ..add(l[i])
          ..add(l[i + 1]);
      }
    }
    return Int32List.fromList(o);
  }

  MapaDeCidade juntar(MapaDeCidade outro) => MapaDeCidade(id, nome, [
        ...outro.quadros,
        for (final q in quadros)
          if (outro.quadro(q.x, q.y) == null) q
      ]);
}

/// As ruas por onde se anda, prontas para procurar caminhos.
class RuasAPe {
  /// Com [carro], só por onde passam carros, e de preferência pelas ruas maiores. Com [so], só por aquilo.
  /// Ao nível [z] do chão dos países só há as estradas maiores: pode-se estar mais [longe] delas, em quilómetros.
  RuasAPe(Iterable<QuadroDaCidade> quadros, {bool carro = false, Coisa? so, this.z = QuadroDaCidade.nivel, this.longe = .45}) : _minimo = so == null ? 40 : 2 {
    final segs = <(int, int)>[];
    for (final q in quadros) {
      final dx = q.x * QuadroDaCidade.lado, dy = q.y * QuadroDaCidade.lado;
      for (final p in q.pecas) {
        if (so != null ? p.coisa != so : carro ? !const {Coisa.rapida, Coisa.principal, Coisa.rua}.contains(p.coisa) : !p.coisa.andavel) continue;
        final fator = so != null ? 1.0 : carro ? (p.coisa == Coisa.rapida ? 1.0 : p.coisa == Coisa.principal ? 1.1 : 1.6) : p.coisa == Coisa.principal ? 1.15 : 1.0;
        for (final l in p.linhas) {
          int? antes;
          for (var i = 2; i < l.length; i += 2) {
            final c = _corta(l[i - 2].toDouble(), l[i - 1].toDouble(), l[i].toDouble(), l[i + 1].toDouble());
            if (c == null) {
              antes = null;
              continue;
            }
            final a = antes != null && c.$5 ? antes : _no(c.$1.round() + dx, c.$2.round() + dy);
            final b = _no(c.$3.round() + dx, c.$4.round() + dy);
            antes = b;
            if (a == b) continue;
            _liga(a, b, fator);
            segs.add((a, b));
          }
        }
      }
    }
    _cose(segs);
    _maior();
  }

  /// Bocados soltos com menos nós do que isto não servem para partir nem para chegar.
  final int _minimo;
  final int z;
  final double longe;
  Coord _coord(num x, num y) => QuadroDaCidade.doGlobal(x, y, z);
  final _x = <int>[], _y = <int>[], _de = <List<(int, double)>>[];
  final _ids = <int, int>{}, _celulas = <int, List<int>>{};
  final _grupo = <int>[];
  int get nos => _x.length;

  static const _c = 256;
  static int _celula(int x, int y) => (x ~/ _c) * 1000003 + y ~/ _c;

  /// A parte de um segmento que fica dentro do quadro. O último diz se começa no sítio original.
  static (double, double, double, double, bool)? _corta(double ax, double ay, double bx, double by) {
    const l = QuadroDaCidade.lado;
    var t0 = 0.0, t1 = 1.0;
    final dx = bx - ax, dy = by - ay;
    for (final (p, q) in [(-dx, ax), (dx, l - ax), (-dy, ay), (dy, l - ay)]) {
      if (p == 0) {
        if (q < 0) return null;
      } else {
        final r = q / p;
        if (p < 0) {
          if (r > t0) t0 = r;
        } else if (r < t1) {
          t1 = r;
        }
        if (t0 > t1) return null;
      }
    }
    return (ax + dx * t0, ay + dy * t0, ax + dx * t1, ay + dy * t1, t0 == 0);
  }

  /// Nó num sítio. Nas margens dos quadros aceita um vizinho a uma ou duas unidades, para as ruas continuarem.
  int _no(int x, int y) {
    const l = QuadroDaCidade.lado;
    final k = x * 100000007 + y;
    final ja = _ids[k];
    if (ja != null) return ja;
    if (x % l == 0 || y % l == 0) {
      for (final n in _vizinhos(x, y)) {
        if ((_x[n] - x).abs() <= 3 && (_y[n] - y).abs() <= 3) return _ids[k] = n;
      }
    }
    final n = _x.length;
    _x.add(x);
    _y.add(y);
    _de.add([]);
    (_celulas[_celula(x, y)] ??= []).add(n);
    return _ids[k] = n;
  }

  Iterable<int> _vizinhos(int x, int y) sync* {
    for (var i = -1; i <= 1; i++) {
      for (var j = -1; j <= 1; j++) {
        yield* _celulas[_celula(x + i * _c, y + j * _c)] ?? const <int>[];
      }
    }
  }

  double _km(int a, int b) => km(_coord(_x[a], _y[a]), _coord(_x[b], _y[b]));

  void _liga(int a, int b, double fator) {
    final d = _km(a, b) * fator;
    _de[a].add((b, d));
    _de[b].add((a, d));
  }

  /// Pontas soltas que encostam a outra rua ficam ligadas a ela.
  void _cose(List<(int, int)> segs) {
    final por = <int, List<int>>{};
    for (final (i, (a, b)) in segs.indexed) {
      final x0 = math.min(_x[a], _x[b]) ~/ _c, x1 = math.max(_x[a], _x[b]) ~/ _c;
      final y0 = math.min(_y[a], _y[b]) ~/ _c, y1 = math.max(_y[a], _y[b]) ~/ _c;
      for (var u = x0; u <= x1; u++) {
        for (var v = y0; v <= y1; v++) {
          (por[u * 1000003 + v] ??= []).add(i);
        }
      }
    }
    for (var n = 0; n < _x.length; n++) {
      if (_de[n].length > 1) continue;
      final meu = _de[n].firstOrNull?.$1;
      var melhor = 36.0;
      (int, int)? onde;
      for (final i in por[_celula(_x[n], _y[n])] ?? const <int>[]) {
        final (a, b) = segs[i];
        if (a == n || b == n || a == meu || b == meu) continue;
        final d = _aoSegmento(_x[n].toDouble(), _y[n].toDouble(), a, b).$1;
        if (d < melhor) {
          melhor = d;
          onde = (a, b);
        }
      }
      if (onde != null) {
        _liga(n, onde.$1, 1);
        _liga(n, onde.$2, 1);
      }
    }
  }

  /// Distância ao quadrado até um segmento, e o ponto mais próximo.
  (double, double, double) _aoSegmento(double x, double y, int a, int b) {
    final ax = _x[a].toDouble(), ay = _y[a].toDouble(), dx = _x[b] - ax, dy = _y[b] - ay, n = dx * dx + dy * dy;
    final t = n == 0 ? 0.0 : (((x - ax) * dx + (y - ay) * dy) / n).clamp(0.0, 1.0);
    final px = ax + dx * t, py = ay + dy * t;
    return ((px - x) * (px - x) + (py - y) * (py - y), px, py);
  }

  /// Marca os grupos ligados entre si, para não partir de um pátio sem saída.
  void _maior() {
    _grupo.addAll(List.filled(_x.length, -1));
    var g = 0;
    for (var i = 0; i < _x.length; i++) {
      if (_grupo[i] >= 0) continue;
      final p = [i];
      _grupo[i] = g;
      while (p.isNotEmpty) {
        for (final (b, _) in _de[p.removeLast()]) {
          if (_grupo[b] < 0) {
            _grupo[b] = g;
            p.add(b);
          }
        }
      }
      _tamanhos.add(0);
      g++;
    }
    for (final x in _grupo) {
      _tamanhos[x]++;
    }
  }

  final _tamanhos = <int>[];

  /// As ruas mais próximas de um sítio: nó a que se chega, e quanto falta até ele.
  List<(int, double, Coord)> _perto(Coord c) {
    final (x, y) = QuadroDaCidade.global(c, z);
    final o = <(double, int, int, double, double)>[];
    final vistos = <int>{};
    for (var r = 0; r <= 4; r++) {
      for (var i = -r; i <= r; i++) {
        for (var j = -r; j <= r; j++) {
          if (math.max(i.abs(), j.abs()) != r) continue;
          for (final a in _celulas[_celula(x.round() + i * _c, y.round() + j * _c)] ?? const <int>[]) {
            if (!vistos.add(a) || _tamanhos[_grupo[a]] < _minimo) continue;
            for (final (b, _) in _de[a]) {
              final (d, px, py) = _aoSegmento(x, y, a, b);
              o.add((d, a, b, px, py));
            }
          }
        }
      }
      if (o.isNotEmpty && r > 0) break;
    }
    if (o.isEmpty) return const [];
    o.sort((a, b) => a.$1.compareTo(b.$1));
    final p = _coord(o.first.$4, o.first.$5);
    if (km(p, c) > longe) return const [];
    return [
      for (final n in [o.first.$2, o.first.$3]) (n, km(p, _coord(_x[n], _y[n])), p)
    ];
  }

  /// Caminho a pé pelas ruas, ou nulo se não as houver a ligar os dois sítios.
  List<Coord>? caminho(Coord a, Coord b) {
    final de = _perto(a), para = _perto(b);
    if (de.isEmpty || para.isEmpty) return null;
    final direto = km(a, b);
    // A mesma rua: basta ir por ela.
    final mesma = {de[0].$1, de[1].$1}.containsAll({para[0].$1, para[1].$1});
    if (mesma) return [a, de[0].$3, para[0].$3, b];
    final g = <int, double>{}, vem = <int, int>{}, fila = Fila();
    double falta(int i) => km(_coord(_x[i], _y[i]), b);
    for (final (n, d, _) in de) {
      if (d < (g[n] ?? double.infinity)) {
        g[n] = d;
        fila.meter(d + falta(n), n);
      }
    }
    final chega = {for (final (n, d, _) in para) n: d};
    var melhor = direto * 4 + 1.5, fim = -1;
    while (fila.temGente) {
      final f = fila.menor;
      if (f >= melhor) break;
      final i = fila.tirar(), gi = g[i]!;
      if (f > gi + falta(i) + 1e-9) continue;
      if (chega[i] case final d? when gi + d < melhor) {
        melhor = gi + d;
        fim = i;
      }
      for (final (j, c) in _de[i]) {
        if (gi + c < (g[j] ?? double.infinity)) {
          g[j] = gi + c;
          vem[j] = i;
          fila.meter(gi + c + falta(j), j);
        }
      }
    }
    if (fim < 0) return null;
    final o = <Coord>[b, para.first.$3];
    int? i = fim;
    while (i != null) {
      o.add(_coord(_x[i], _y[i]));
      i = vem[i];
    }
    o
      ..add(de.first.$3)
      ..add(a);
    return o.reversed.toList();
  }

  /// A linha inteira, de uma estação à outra, que melhor serve para ir de [a] a [b]. Nulo se nenhuma ajudar.
  /// Uma foto tirada já em cima da linha conta como quem vai lá dentro.
  List<Coord>? linhaEntre(Coord a, Coord b) {
    final direto = km(a, b), pontas = <int, List<int>>{};
    for (var i = 0; i < _x.length; i++) {
      if (_de[i].length < 2) (pontas[_grupo[i]] ??= []).add(i);
    }
    // O que falta andar fora da linha tem de ser bem menos do que ir direto.
    var melhor = direto * .85 + .25;
    List<Coord>? o;
    for (final l in pontas.values) {
      for (var u = 0; u < l.length; u++) {
        for (var w = u + 1; w < l.length; w++) {
          final ida = _entreNos(l[u], l[w]);
          if (ida == null || comprimento(ida) < .08) continue;
          for (final p in [ida, ida.reversed.toList()]) {
            final x = ondeNaLinha(a, p), y = ondeNaLinha(b, p), da = x.dentro, db = y.dentro;
            if (da && db && x.desde > y.desde) continue;
            final n = (da ? 0.0 : km(a, p.first)) + (db ? 0.0 : km(p.last, b));
            if (n < melhor) {
              melhor = n;
              o = p;
            }
          }
        }
      }
    }
    return o;
  }

  List<Coord>? _entreNos(int de, int para) {
    final g = <int, double>{de: 0}, vem = <int, int>{}, fila = Fila()..meter(0, de);
    while (fila.temGente) {
      final i = fila.tirar();
      if (i == para) break;
      for (final (j, c) in _de[i]) {
        if (g[i]! + c < (g[j] ?? double.infinity)) {
          g[j] = g[i]! + c;
          vem[j] = i;
          fila.meter(g[j]!, j);
        }
      }
    }
    if (!g.containsKey(para)) return null;
    final o = <Coord>[];
    int? i = para;
    while (i != null) {
      o.add(_coord(_x[i], _y[i]));
      i = vem[i];
    }
    return o.reversed.toList();
  }
}

/// Onde fica um sítio em relação a uma linha: a que distância dela e quanto já se andou, em quilómetros.
class NaLinha {
  const NaLinha(this.longe, this.desde, this.total);
  final double longe, desde, total;

  /// Em cima da linha, e não numa das estações.
  bool get dentro => longe < .07 && desde > .1 && total - desde > .1;
}

NaLinha ondeNaLinha(Coord c, List<Coord> l) {
  final f = math.cos(c.lat * math.pi / 180);
  var longe = double.infinity, desde = 0.0, andado = 0.0;
  for (var i = 1; i < l.length; i++) {
    final a = l[i - 1], b = l[i], d = km(a, b), dx = (b.lon - a.lon) * f, dy = b.lat - a.lat, n = dx * dx + dy * dy;
    final t = n == 0 ? 0.0 : (((c.lon - a.lon) * f * dx + (c.lat - a.lat) * dy) / n).clamp(0.0, 1.0);
    final q = km(c, Coord(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t));
    if (q < longe) {
      longe = q;
      desde = andado + d * t;
    }
    andado += d;
  }
  return NaLinha(longe, desde, andado);
}
