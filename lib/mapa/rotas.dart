import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'geo.dart';

/// Rede de estradas (com ferries) ou de ferrovias, guardada como grafo.
/// Cada linha do ficheiro: classe, x, y, dx, dy, ... em milésimos de grau.
class Rede {
  Rede._(this.x, this.y, this._a, this._b, this._classe, this._inicio, this._para, this._custo, this._grelha,
      this._quadros, this._minimo)
      : _g = Float64List(x.length),
        _de = Int32List(x.length),
        _visto = Int32List(x.length);

  final Float64List x, y;
  final Int32List _a, _b;
  final Uint8List _classe;
  final Uint32List _inicio, _para;
  final Float32List _custo;
  final Map<int, List<int>> _grelha, _quadros;
  final double _minimo;
  final Float64List _g;
  final Int32List _de, _visto;
  int _volta = 0;

  int get nos => x.length;

  /// Autoestrada, principal, outra, ferry. Quanto mais baixo, mais se prefere.
  static const fatoresEstrada = [.8, 1.0, 1.3, 2.6];
  static const fatoresFerrovia = [1.0];

  factory Rede.ler(Uint8List bytes, List<double> fator) {
    final ids = <int, int>{};
    final xs = <double>[], ys = <double>[], a = <int>[], b = <int>[], c = <int>[];
    int no(int px, int py) => ids.putIfAbsent((px + 200000) * 200000 + py + 95000, () {
          xs.add(px / 1000);
          ys.add(py / 1000);
          return xs.length - 1;
        });
    for (final linha in const LineSplitter().convert(ascii.decode(bytes))) {
      final r = linha.split(',').map(int.parse).toList();
      if (r.length < 5) continue;
      var px = r[1], py = r[2], p = no(px, py);
      for (var i = 3; i + 1 < r.length; i += 2) {
        final n = math.max(1, (math.max(r[i].abs(), r[i + 1].abs()) / 80).ceil());
        for (var j = 1; j <= n; j++) {
          final q = no((px + r[i] * j / n).round(), (py + r[i + 1] * j / n).round());
          if (q != p) {
            a.add(p);
            b.add(q);
            c.add(r[0]);
            p = q;
          }
        }
        px += r[i];
        py += r[i + 1];
      }
    }
    final n = xs.length, m = a.length;
    final inicio = Uint32List(n + 1), para = Uint32List(m * 2), custo = Float32List(m * 2);
    for (var i = 0; i < m; i++) {
      inicio[a[i] + 1]++;
      inicio[b[i] + 1]++;
    }
    for (var i = 0; i < n; i++) {
      inicio[i + 1] += inicio[i];
    }
    final em = Uint32List.fromList(inicio);
    for (var i = 0; i < m; i++) {
      final v = kmEntre(ys[a[i]], xs[a[i]], ys[b[i]], xs[b[i]]) * fator[c[i]];
      para[em[a[i]]] = b[i];
      custo[em[a[i]]++] = v;
      para[em[b[i]]] = a[i];
      custo[em[b[i]]++] = v;
    }
    final grelha = <int, List<int>>{}, quadros = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      (grelha[_celula((xs[i] * 4).floor(), (ys[i] * 4).floor())] ??= []).add(i);
    }
    for (var i = 0; i < m; i++) {
      (quadros[quadro((xs[a[i]] / 2).floor(), (ys[a[i]] / 2).floor())] ??= []).add(i);
    }
    return Rede._(Float64List.fromList(xs), Float64List.fromList(ys), Int32List.fromList(a), Int32List.fromList(b),
        Uint8List.fromList(c), inicio, para, custo, grelha, quadros, fator.reduce(math.min));
  }

  static int _celula(int i, int j) => i * 10000 + j;

  /// Quadro de 2 por 2 graus, para desenhar só as estradas que se veem.
  static int quadro(int i, int j) => i * 1000 + j;

  /// Segmentos de um quadro (x0, y0, x1, y1 já na vertical do mapa): principais e outras.
  (Float32List, Float32List) segmentos(int q) {
    final g = <double>[], p = <double>[];
    for (final i in _quadros[q] ?? const <int>[]) {
      if (_classe[i] == 3) continue;
      (_classe[i] < 2 ? g : p)
        ..add(x[_a[i]])
        ..add(vert(y[_a[i]]))
        ..add(x[_b[i]])
        ..add(vert(y[_b[i]]));
    }
    return (Float32List.fromList(g), Float32List.fromList(p));
  }

  Map<int, double> _perto(Coord c, double alcance) {
    final cx = (c.lon * 4).floor(), cy = (c.lat * 4).floor();
    final o = <(int, double)>[];
    var melhor = double.infinity;
    for (var r = 0; r < 8; r++) {
      for (var i = -r; i <= r; i++) {
        for (var j = -r; j <= r; j++) {
          if (math.max(i.abs(), j.abs()) != r) continue;
          for (final n in _grelha[_celula(cx + i, cy + j)] ?? const <int>[]) {
            final d = kmEntre(c.lat, c.lon, y[n], x[n]);
            if (d <= alcance) {
              o.add((n, d));
              if (d < melhor) melhor = d;
            }
          }
        }
      }
      if (melhor.isFinite && melhor + 20 < r * 18) break;
    }
    final l = o.where((e) => e.$2 <= melhor + 20).toList()..sort((a, b) => a.$2.compareTo(b.$2));
    return {for (final e in l.take(400)) e.$1: e.$2};
  }

  /// Caminho mais plausível entre dois sítios, ou null se a rede não os liga.
  List<Coord>? caminho(Coord a, Coord b, double alcance) {
    final partida = _perto(a, alcance), chegada = _perto(b, alcance);
    if (partida.isEmpty || chegada.isEmpty) return null;
    final volta = ++_volta, fila = Fila();
    double falta(int i) => kmEntre(y[i], x[i], b.lat, b.lon) * _minimo;
    partida.forEach((i, d) {
      _g[i] = d * 2;
      _de[i] = -1;
      _visto[i] = volta;
      fila.meter(_g[i] + falta(i), i);
    });
    var melhor = double.infinity, fim = -1;
    while (fila.temGente) {
      final f = fila.menor;
      if (f >= melhor) break;
      final i = fila.tirar();
      if (f > _g[i] + falta(i) + 1e-6) continue;
      final d = chegada[i];
      if (d != null && _g[i] + d * 2 < melhor) {
        melhor = _g[i] + d * 2;
        fim = i;
      }
      for (var e = _inicio[i]; e < _inicio[i + 1]; e++) {
        final j = _para[e], c = _g[i] + _custo[e];
        if (_visto[j] != volta || c < _g[j]) {
          _visto[j] = volta;
          _g[j] = c;
          _de[j] = i;
          fila.meter(c + falta(j), j);
        }
      }
    }
    if (fim < 0) return null;
    final o = <Coord>[b];
    for (var i = fim; i >= 0; i = _de[i]) {
      o.add(Coord(y[i], x[i]));
    }
    o.add(a);
    return o.reversed.toList();
  }
}

/// Fila que dá sempre o de menor custo.
class Fila {
  final _k = <double>[];
  final _v = <int>[];
  bool get temGente => _k.isNotEmpty;
  double get menor => _k.first;

  void meter(double k, int v) {
    var i = _k.length;
    _k.add(k);
    _v.add(v);
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_k[p] <= k) break;
      _k[i] = _k[p];
      _v[i] = _v[p];
      i = p;
    }
    _k[i] = k;
    _v[i] = v;
  }

  int tirar() {
    final r = _v.first, k = _k.removeLast(), v = _v.removeLast(), n = _k.length;
    if (n > 0) {
      var i = 0;
      while (true) {
        var c = 2 * i + 1;
        if (c >= n) break;
        if (c + 1 < n && _k[c + 1] < _k[c]) c++;
        if (_k[c] >= k) break;
        _k[i] = _k[c];
        _v[i] = _v[c];
        i = c;
      }
      _k[i] = k;
      _v[i] = v;
    }
    return r;
  }
}
