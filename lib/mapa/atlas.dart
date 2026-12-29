import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../dados/paises.dart';
import '../dados/patrimonio.dart';
import '../dados/texto.dart';
import 'geo.dart';

/// Terra ou fronteira: um ou mais anéis (x, y alternados, já na vertical do mapa).
class Forma {
  Forma(this.aneis) {
    for (final p = aneis.first; _i < p.length; _i += 2) {
      x0 = math.min(x0, p[_i]);
      x1 = math.max(x1, p[_i]);
      y0 = math.min(y0, p[_i + 1]);
      y1 = math.max(y1, p[_i + 1]);
    }
  }
  final List<Float64List> aneis;
  int _i = 0;
  double x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;

  bool toca(double a, double b, double c, double d) => x0 < c && x1 > a && y0 < d && y1 > b;

  bool contem(double x, double y) {
    if (x < x0 || x > x1 || y < y0 || y > y1) return false;
    var c = false;
    for (final r in aneis) {
      for (var i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
        if ((r[i + 1] > y) != (r[j + 1] > y) && x < (r[j] - r[i]) * (y - r[i + 1]) / (r[j + 1] - r[i + 1]) + r[i]) {
          c = !c;
        }
      }
    }
    return c;
  }
}

/// O mapa-base: mundo, costa portuguesa com mais detalhe e fronteiras.
class MapaBase {
  MapaBase(this.mundo, this.detalhe, this.fronteiras, [this.paises = const {}]);
  final List<Forma> mundo, detalhe, fronteiras;

  /// Contorno de cada país, pelo código de duas letras.
  final Map<String, List<Forma>> paises;

  /// Zona onde se usa a costa detalhada.
  static const cx0 = -10.2, cx1 = -5.8;
  static final cy0 = vert(44.2), cy1 = vert(36.3);

  static Float64List _linha(String s, double q) {
    final r = s.split(','), o = Float64List(r.length);
    var x = 0, y = 0;
    for (var i = 0; i + 1 < r.length; i += 2) {
      x += int.parse(r[i]);
      y += int.parse(r[i + 1]);
      o[i] = x / q;
      o[i + 1] = vert((y / q).clamp(-84.0, 84.0));
    }
    return o;
  }

  static List<Forma> _formas(String s, double q) => [
        for (final p in s.split('\n\n'))
          if (p.isNotEmpty) Forma([for (final l in p.split('\n')) _linha(l, q)])
      ];

  static MapaBase ler(Uint8List mundo, Uint8List detalhe, Uint8List fronteiras, [Uint8List? paises]) => MapaBase(
      _formas(ascii.decode(mundo), 100),
      _formas(ascii.decode(detalhe), 10000),
      [for (final l in ascii.decode(fronteiras).split('\n')) Forma([_linha(l, 100)])],
      paises == null ? const {} : _paises(ascii.decode(paises)));

  static Map<String, List<Forma>> _paises(String s, [double q = 100]) {
    final o = <String, List<Forma>>{};
    for (final b in s.split('\n\n')) {
      final l = b.split('\n');
      if (l.length > 1) (o[l.first] ??= []).add(Forma([for (final a in l.skip(1)) _linha(a, q)]));
    }
    return o;
  }

  /// País neste ponto do mapa, ou vazio se for mar.
  String paisEm(Coord c) {
    final x = c.lon, y = vert(c.lat);
    return paises.entries.where((e) => e.value.any((f) => f.contem(x, y))).firstOrNull?.key ?? '';
  }

  bool emTerra(Coord c) {
    final x = c.lon, y = vert(c.lat);
    final dentro = x > cx0 && x < cx1 && y > cy0 && y < cy1;
    return (dentro ? detalhe : mundo).any((f) => f.contem(x, y));
  }

  /// Lado artificial, criado ao recortar a zona detalhada: não é costa.
  static bool corte(double ax, double ay, double bx, double by) {
    bool ig(double a, double b, double c) => (a - c).abs() < 2e-4 && (b - c).abs() < 2e-4;
    return ig(ax, bx, cx0) || ig(ax, bx, cx1) || ig(ay, by, cy0) || ig(ay, by, cy1);
  }
}

/// O contorno das nações do Reino Unido, para saber em qual se esteve.
class Nacoes {
  Nacoes(this.formas);
  final Map<String, List<Forma>> formas;
  final _ditas = <Coord, String>{};

  static Nacoes ler(Uint8List b) => Nacoes(MapaBase._paises(ascii.decode(b), 1000));

  /// A nação deste ponto ou, no mar e nas ilhas pequenas, a mais próxima.
  String de(Coord c) => _ditas[c] ??= () {
        final x = c.lon, y = vert(c.lat), f = math.cos(c.lat * math.pi / 180);
        var melhor = double.infinity, qual = '';
        for (final e in formas.entries) {
          for (final forma in e.value) {
            if (forma.contem(x, y)) return e.key;
            final r = forma.aneis.first;
            for (var i = 0; i < r.length; i += 2) {
              final dx = r[i] - x, dy = r[i + 1] - y, d = (dx * dx + dy * dy) * f;
              if (d < melhor) {
                melhor = d;
                qual = e.key;
              }
            }
          }
        }
        return qual;
      }();
}

/// Muitos textos seguidos, que só se separam quando alguém os lê.
class Letras {
  Letras(this._tudo, this._fins);
  final String _tudo;
  final Int32List _fins;
  int get length => _fins.length;
  String operator [](int i) {
    final de = i == 0 ? 0 : _fins[i - 1], ate = _fins[i];
    return de == ate ? '' : _tudo.substring(de, ate);
  }
}

/// Uma localidade ou um monumento.
class Lugar {
  Lugar(String nome, this.coord, {this.pais = '', this.gente = 0, this.icone = -1, this.tipo = '', String outros = '', this.mundial = 0, this.parte = ''})
      : _nome = nome,
        _outros = outros,
        _chave = simplificar(nome),
        _de = null,
        _i = 0,
        v = vert(coord.lat);

  /// Da lista guardada: a posição já vem feita, e os nomes ficam por separar até fazerem falta.
  Lugar.pronto(this._de, this._i, this.coord, this.v, {this.pais = '', this.gente = 0, this.icone = -1, this.tipo = ''})
      : mundial = 0,
        parte = '';
  final (Letras, Letras, Letras)? _de;
  final int _i;
  String? _nome, _chave, _outros;
  String get nome => _nome ??= _de!.$1[_i];

  /// O nome sem acentos nem maiúsculas.
  String get chave => _chave ??= _de!.$2[_i];
  String get outros => _outros ??= _de!.$3[_i];
  final String pais, tipo;
  final Coord coord;
  final int gente, icone;
  final double v;
  bool get monumento => icone >= 0;

  /// Número na lista do Património Mundial, ou zero.
  final int mundial;

  /// Nome desta parte, quando o sítio tem várias.
  final String parte;
}

class Lugares {
  Lugares(this.terras, this.sitios, [this.mundiais = const [], this.nacoes]) {
    for (final t in terras) {
      _faixas[(t.coord.lat + 90).floor().clamp(0, 179)].add(t);
    }
  }

  final Nacoes? nacoes;

  /// A nação do Reino Unido em que fica um sítio, ou vazio fora dele.
  String nacaoDe(Coord c) => nacoes != null && maisPerto(c)?.$1.pais == 'GB' ? nacoes!.de(c) : '';

  /// Terras arrumadas por grau de latitude, para achar depressa a mais próxima.
  final _faixas = List.generate(180, (_) => <Lugar>[]);
  late final _faixasDeSitios = () {
    final o = List.generate(180, (_) => <Lugar>[]);
    for (final s in sitios) {
      o[(s.coord.lat + 90).floor().clamp(0, 179)].add(s);
    }
    return o;
  }();
  final _perto = <Coord, Lugar?>{};

  late final _faixasMundiais = () {
    final o = List.generate(180, (_) => <(Patrimonio, Lugar)>[]);
    for (final p in mundiais) {
      for (final x in p.locais) {
        o[(x.coord.lat + 90).floor().clamp(0, 179)].add((p, x));
      }
    }
    return o;
  }();

  /// Património Mundial a poucos quilómetros.
  Iterable<(Patrimonio, Lugar)> mundiaisPerto(Coord c) sync* {
    for (var i = (c.lat - .05 + 90).floor().clamp(0, 179); i <= (c.lat + .05 + 90).floor().clamp(0, 179); i++) {
      for (final e in _faixasMundiais[i]) {
        if ((e.$2.coord.lat - c.lat).abs() < .05) yield e;
      }
    }
  }

  /// Os sítios entre duas latitudes, com alguma folga.
  Iterable<Lugar> sitiosEntre(double sul, double norte) sync* {
    for (var i = (sul + 90).floor().clamp(0, 179); i <= (norte + 90).floor().clamp(0, 179); i++) {
      yield* _faixasDeSitios[i];
    }
  }

  /// Só as terras à volta deste ponto, sem correr a lista toda.
  Iterable<Lugar> terrasPerto(Coord c, double raio) => _aVolta(_faixas, c, raio);
  Iterable<Lugar> sitiosPerto(Coord c, double raio) => _aVolta(_faixasDeSitios, c, raio);

  static Iterable<Lugar> _aVolta(List<List<Lugar>> faixas, Coord c, double raio) sync* {
    final g = raio / 110, o = g / math.max(math.cos(c.lat * math.pi / 180), .02);
    for (var i = (c.lat - g + 90).floor().clamp(0, 179); i <= (c.lat + g + 90).floor().clamp(0, 179); i++) {
      for (final l in faixas[i]) {
        if ((l.coord.lat - c.lat).abs() < g && (l.coord.lon - c.lon).abs() < o) yield l;
      }
    }
  }

  /// Monumento mesmo ao lado deste sítio, se houver.
  Lugar? monumentoPerto(Coord c, {double ate = .6}) => _perto.putIfAbsent(c, () {
        final i = (c.lat + 90).floor().clamp(0, 179);
        Lugar? b;
        var m = ate;
        for (final k in {i, ((c.lat + 90 - .01).floor()).clamp(0, 179), ((c.lat + 90 + .01).floor()).clamp(0, 179)}) {
          for (final s in _faixasDeSitios[k]) {
            if ((s.coord.lat - c.lat).abs() > .01) continue;
            final d = km(s.coord, c);
            if (d < m) {
              m = d;
              b = s;
            }
          }
        }
        return b;
      });

  /// Património Mundial.
  final List<Patrimonio> mundiais;
  late final _porNumero = {for (final p in mundiais) p.id: p};
  Patrimonio? mundial(int id) => _porNumero[id];

  /// Monumentos que também estão na lista do Património Mundial: mostra-se só esse.
  late final Map<Lugar, Patrimonio> _repetidos = _comNome((p) => [for (final n in {p.chave, ...p.outros.split('|')}) (n, p.lugar)]);

  /// Os que são uma das partes de um sítio da lista, como a Torre de Belém.
  late final Map<Lugar, Patrimonio> _partes = _comNome((p) => [for (final x in p.partes) (simplificar(x.parte), x)]);

  Map<Lugar, Patrimonio> _comNome(List<(String, Lugar)> Function(Patrimonio) quais) {
    final nomes = <String, List<(Lugar, Patrimonio)>>{};
    for (final p in mundiais) {
      for (final (n, x) in quais(p)) {
        if (n.isNotEmpty) (nomes[n] ??= []).add((x, p));
      }
    }
    return {
      for (final s in sitios)
        if (nomes[s.chave]?.where((e) => km(e.$1.coord, s.coord) < 5).firstOrNull case final e?) s: e.$2
    };
  }

  /// O sítio do Património Mundial que este monumento é, ou de que é uma parte.
  Patrimonio? mundialDoSitio(Lugar l) => _repetidos[l] ?? _partes[l];

  late final _iguais = () {
    final o = <int, List<Lugar>>{};
    for (final e in _repetidos.entries) {
      (o[e.value.id] ??= []).add(e.key);
    }
    return o;
  }();
  List<Lugar> iguaisAoMundial(int id) => _iguais[id] ?? const [];

  late final _ordem = {for (final (i, s) in sitios.indexed) s: i};

  /// A posição na lista por fama: zero é o mais conhecido.
  int fama(Lugar l) => _ordem[l] ?? sitios.length;

  /// Também está na lista do Património Mundial.
  bool eMundial(Lugar l) => _repetidos.containsKey(l);

  /// Por ordem de população.
  final List<Lugar> terras;

  /// Por ordem de fama; os primeiros têm nome em português.
  final List<Lugar> sitios;

  static Lugares comListas((List<Lugar>, List<Lugar>) l, Uint8List mundiais, Uint8List nacoes) => Lugares(l.$1, l.$2, Patrimonio.ler(mundiais), Nacoes.ler(nacoes));

  static Lugares ler(Uint8List terras, Uint8List sitios, [Uint8List? mundiais, Uint8List? nacoes]) => Lugares([
        for (final l in const LineSplitter().convert(utf8.decode(terras)))
          if (l.split('\t') case final r when r.length >= 5)
            Lugar(r[0], Coord(double.parse(r[2]), double.parse(r[3])),
                pais: r[1], gente: int.parse(r[4]), outros: r.length > 5 ? r[5] : '')
      ], [
        for (final l in const LineSplitter().convert(utf8.decode(sitios)))
          if (l.split('\t') case final r when r.length >= 5)
            Lugar(r[0], Coord(double.parse(r[1]), double.parse(r[2])),
                icone: int.parse(r[3]), tipo: r[4], outros: r.length > 5 ? r[5] : '')
      ], mundiais == null ? const [] : Patrimonio.ler(mundiais), nacoes == null ? null : Nacoes.ler(nacoes));

  (Lugar, double)? maisPerto(Coord c) {
    final f = math.cos(c.lat * math.pi / 180);
    var m = double.infinity;
    Lugar? b;
    final meio = (c.lat + 90).floor().clamp(0, 179);
    for (var passo = 0; passo < 180; passo++) {
      // As faixas que faltam já ficam todas mais longe.
      if (passo > 1 && (passo - 1) * (passo - 1) > m) break;
      for (final i in {meio - passo, meio + passo}) {
        if (i < 0 || i > 179) continue;
        for (final t in _faixas[i]) {
          final y = t.coord.lat - c.lat;
          var x = (t.coord.lon - c.lon).abs();
          if (x > 180) x = 360 - x;
          final d = y * y + x * x * f * f;
          if (d < m) {
            m = d;
            b = t;
          }
        }
      }
    }
    return b == null ? null : (b, km(c, b.coord));
  }

  /// Nome para um sítio marcado no mapa.
  String nomeDe(Coord c) {
    final p = maisPerto(c);
    if (p == null || p.$2 >= 400) return '${c.lat.toStringAsFixed(2)}, ${c.lon.toStringAsFixed(2)}';
    if (p.$2 < 1.2) return p.$1.nome;
    if (p.$2 < 25) return 'Perto de ${p.$1.nome}';
    return 'A ${p.$2.round()} km de ${p.$1.nome}';
  }

  /// Nome da cidade, mesmo um pouco fora do centro.
  String cidadeDe(Coord c) {
    return cidadeEm(c)?.nome ?? nomeDe(c);
  }

  /// Até onde chega uma cidade, em km. A população vem em milhares.
  double alcanceDe(Lugar l) => _alcance(l.gente);

  static double _alcance(int gente) => switch (gente) {
        < 5 => 1.2,
        < 15 => 2,
        < 50 => 4,
        < 100 => 6,
        < 500 => 8,
        < 2000 => 12,
        _ => 18,
      };

  /// Cidade a que este ponto pertence. As maiores chegam mais longe.
  Lugar? cidadeEm(Coord c) {
    if (_cidades.containsKey(c)) return _cidades[c];
    if (_cidades.length > 4000) _cidades.clear();
    return _cidades[c] = _cidadeEm(c);
  }

  final _cidades = <Coord, Lugar?>{};

  Lugar? _cidadeEm(Coord c) {
    final f = math.cos(c.lat * math.pi / 180), meio = (c.lat + 90).floor();
    Lugar? b;
    var m = 1.0;
    for (var i = meio - 1; i <= meio + 1; i++) {
      if (i < 0 || i > 179) continue;
      for (final t in _faixas[i]) {
        final y = (t.coord.lat - c.lat).abs(), x = (t.coord.lon - c.lon).abs() * f;
        if (y > .17 || x > .17) continue;
        final r = km(t.coord, c) / _alcance(t.gente);
        if (r < m) {
          m = r;
          b = t;
        }
      }
    }
    // Um bairro conta como a cidade de que faz parte.
    final perto = b;
    if (perto == null) return null;
    final raiz = perto.chave.split(' ').first;
    for (var i = meio - 1; i <= meio + 1; i++) {
      if (i < 0 || i > 179) continue;
      for (final t in _faixas[i]) {
        if (t.gente < perto.gente * 20 && !(t.gente > perto.gente && raiz.length > 4 && '|${t.chave}|${t.outros}|'.contains('|$raiz|')) || t.pais != perto.pais) continue;
        if (t.gente > b!.gente && km(t.coord, c) < _alcance(t.gente) * .42) b = t;
      }
    }
    return b;
  }

  /// O nome do país. No Reino Unido, o da nação.
  String paisDe(Coord c) {
    final p = maisPerto(c)?.$1.pais;
    return p == 'GB' && nacoes != null ? nomeDoPais(nacoes!.de(c)) ?? '' : paises[p] ?? '';
  }

  static int _nota(String k, String outros, String q) {
    if (k == q) return 0;
    if (outros.isNotEmpty && '|$outros|'.contains('|$q|')) return 0;
    if (k.startsWith(q)) return 1;
    if (outros.isNotEmpty && '|$outros'.contains('|$q')) return 2;
    return ' $k'.contains(' $q') ? 3 : 9;
  }

  /// Procura com ou sem acentos, em português ou no nome local.
  List<Lugar> procurar(String texto, {int limite = 8, bool soTerras = false}) {
    final q = simplificar(texto);
    if (q.length < 2) return const [];
    final o = <(double, int, Lugar)>[];
    if (!soTerras && q.length > 2) {
      const meus = [.1, 1.2, 1.3, 1.3], outros = [.2, 1.5, 2.5, 2.5];
      for (var i = 0; i < sitios.length; i++) {
        final n = _nota(sitios[i].chave, sitios[i].outros, q);
        if (n < 9 && !_repetidos.containsKey(sitios[i])) o.add(((sitios[i].tipo.isEmpty ? meus : outros)[n], -i, sitios[i]));
      }
      for (final p in mundiais) {
        final n = _nota(p.chave, p.outros, q);
        if (n < 9) o.add((meus[n] - .02, 0, p.lugar));
      }
    }
    for (final t in terras) {
      final n = _nota(t.chave, t.outros, q);
      if (n < 9) o.add((n.toDouble(), t.gente, t));
    }
    o.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2));
    return [for (final e in o.take(limite)) e.$3];
  }

  /// "38.72, -9.14" também serve para procurar.
  static Coord? coordenadas(String s) {
    final m = RegExp(r'^(-?\d{1,2}(?:\.\d+)?)\s*[,; ]\s*(-?\d{1,3}(?:\.\d+)?)$').firstMatch(s.trim());
    if (m == null) return null;
    final c = Coord(double.parse(m[1]!), double.parse(m[2]!));
    return c.valida ? c : null;
  }

  /// Localidade de uma morada escrita à mão, a começar pelo fim.
  Lugar? terraDaMorada(String morada) {
    final nomes = {for (final p in paises.values) simplificar(p)};
    for (final parte in morada.split(',').reversed) {
      final q = simplificar(parte.replaceAll(RegExp(r'\b\d{4,5}(-\d{3})?\b'), ''));
      if (q.length < 2 || nomes.contains(q)) continue;
      final r = procurar(q, limite: 1, soTerras: true);
      if (r.isNotEmpty && _nota(r.first.chave, r.first.outros, q) == 0) return r.first;
    }
    return null;
  }

  /// Monumentos mais conhecidos junto a um percurso, com a distância em km.
  List<(Lugar, double)> porPerto(List<Coord> percurso, {double ate = 25, int limite = 300}) {
    if (percurso.isEmpty) return const [];
    final passo = (percurso.length / 80).ceil();
    final p = [for (var i = 0; i < percurso.length; i += passo) percurso[i], percurso.last];
    var a = 90.0, b0 = -90.0, c = 180.0, d = -180.0;
    for (final q in p) {
      a = math.min(a, q.lat);
      b0 = math.max(b0, q.lat);
      c = math.min(c, q.lon);
      d = math.max(d, q.lon);
    }
    final o = <(Lugar, double)>[];
    for (final s in mundiais) {
      Lugar? b;
      var m = ate;
      for (final l in s.locais) {
        final q = l.coord;
        if (q.lat < a - .3 || q.lat > b0 + .3 || q.lon < c - .5 || q.lon > d + .5) continue;
        final k = p.map((e) => km(e, q)).reduce(math.min);
        if (k <= m) {
          m = k;
          b = l;
        }
      }
      if (b != null) o.add((b, m));
    }
    for (final s in sitios) {
      if (_repetidos.containsKey(s)) continue;
      final q = s.coord;
      if (q.lat < a - .3 || q.lat > b0 + .3 || q.lon < c - .5 || q.lon > d + .5) continue;
      final m = p.map((e) => km(e, q)).reduce(math.min);
      if (m <= ate) o.add((s, m));
      if (o.length >= limite) break;
    }
    return o;
  }
}
