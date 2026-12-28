import 'dart:math' as math;
import 'dart:typed_data';

import 'geo.dart';
import 'rotas.dart' show Fila;

/// Pedido para procurar um caminho pela água, com a terra que há à volta.
class PedidoDeMar {
  PedidoDeMar(this.a, this.b, this.x0, this.y0, this.x1, this.y1, this.terra);
  final Coord a, b;

  /// Zona a procurar: longitude e vertical do mapa.
  final double x0, y0, x1, y1;

  /// Manchas de terra: anéis com longitude e vertical alternadas. O primeiro é o de fora.
  final List<List<Float32List>> terra;

  /// Zonas cada vez maiores à volta dos dois sítios.
  static List<(double, double, double, double)> zonas(Coord a, Coord b) {
    final ay = vert(a.lat), by = vert(b.lat), vao = math.max(math.max((a.lon - b.lon).abs(), (ay - by).abs()), .06);
    final x = (a.lon + b.lon) / 2, y = (ay + by) / 2;
    return [
      for (final f in const [.8, 1.6, 4.0])
        if (vao * f < 170) (math.max(x - vao * f, -180), math.max(y - vao * f, vert(82)), math.min(x + vao * f, 180), math.min(y + vao * f, vert(-70))),
      (-180, vert(78), 180, vert(-62)),
    ];
  }
}

/// Estreitos e canais que uma grelha larga fecharia.
const _passagens = [
  [36.0, -7.0, 35.95, -5.6, 36.0, -4.5],
  [40.0, 25.8, 40.15, 26.4, 40.45, 27.0, 40.75, 28.5, 41.0, 29.0, 41.3, 29.15],
  [31.6, 32.4, 31.2, 32.32, 30.4, 32.35, 29.9, 32.57, 29.0, 32.8, 27.6, 34.0],
  [13.6, 42.8, 12.6, 43.3, 12.0, 44.2],
  [9.5, -79.9, 9.1, -79.75, 8.7, -79.5],
  [57.6, 10.9, 56.2, 11.3, 55.3, 11.0, 54.6, 10.9, 54.4, 11.9],
  [56.3, 12.2, 55.9, 12.7, 55.4, 12.7, 55.0, 12.9],
  [38.4, 15.8, 38.2, 15.62, 37.7, 15.5],
  [41.3, 8.8, 41.3, 9.3, 41.25, 9.8],
  [5.8, 97.5, 3.0, 100.7, 1.2, 103.5, 1.2, 104.4],
  [51.4, 2.3, 50.9, 1.4, 50.3, 0.0],
  [59.9, 24.0, 59.6, 21.5],
];

/// Caminho plausível pela água, sem atravessar terra. Nulo se não o houver nesta zona.
List<Coord>? caminhoNoMar(PedidoDeMar p) {
  const maior = 250;
  final w = p.x1 - p.x0, h = p.y1 - p.y0, passo = math.max(w, h) / maior;
  final nx = math.max(8, (w / passo).ceil()), ny = math.max(8, (h / passo).ceil()), terra = Uint8List(nx * ny);
  double cx(int i) => p.x0 + (i + .5) * passo;
  double cy(int j) => p.y0 + (j + .5) * passo;

  // Pinta a terra linha a linha.
  for (final m in p.terra) {
    final cortes = <int, List<double>>{};
    for (final r in m) {
      for (var i = 0; i + 1 < r.length; i += 2) {
        final k = (i + 2) % r.length, ay = r[i + 1], by = r[k + 1];
        if (ay == by) continue;
        final de = math.max(0, ((math.min(ay, by) - p.y0) / passo - .5).ceil()), ate = math.min(ny - 1, ((math.max(ay, by) - p.y0) / passo - .5).ceil() - 1);
        for (var j = de; j <= ate; j++) {
          (cortes[j] ??= []).add(r[i] + (r[k] - r[i]) * (cy(j) - ay) / (by - ay));
        }
      }
    }
    cortes.forEach((j, l) {
      l.sort();
      for (var i = 0; i + 1 < l.length; i += 2) {
        final de = math.max(0, ((l[i] - p.x0) / passo - .5).ceil()), ate = math.min(nx - 1, ((l[i + 1] - p.x0) / passo - .5).floor());
        for (var k = de; k <= ate; k++) {
          terra[j * nx + k] = 1;
        }
      }
    });
  }
  if (passo > .02) {
    for (final q in _passagens) {
      for (var i = 2; i + 1 < q.length; i += 2) {
        final ax = q[i - 1], ay = vert(q[i - 2]), bx = q[i + 1], by = vert(q[i]);
        final n = (math.max((bx - ax).abs(), (by - ay).abs()) / passo * 2).ceil() + 1;
        for (var k = 0; k <= n; k++) {
          final x = ((ax + (bx - ax) * k / n - p.x0) / passo).floor(), y = ((ay + (by - ay) * k / n - p.y0) / passo).floor();
          if (x >= 0 && y >= 0 && x < nx && y < ny) terra[y * nx + x] = 2;
        }
      }
    }
  }
  bool agua(int i, int j) => i >= 0 && j >= 0 && i < nx && j < ny && terra[j * nx + i] != 1;

  // Águas ligadas entre si: um lago não serve para sair para o mar.
  final grupo = Int32List(nx * ny);
  var g = 0;
  for (var s = 0; s < grupo.length; s++) {
    if (grupo[s] != 0 || terra[s] == 1) continue;
    g++;
    final pilha = [s];
    grupo[s] = g;
    while (pilha.isNotEmpty) {
      final c = pilha.removeLast(), i = c % nx, j = c ~/ nx;
      for (var a = -1; a <= 1; a++) {
        for (var b = -1; b <= 1; b++) {
          if (!agua(i + a, j + b)) continue;
          final n = (j + b) * nx + i + a;
          if (grupo[n] == 0) {
            grupo[n] = g;
            pilha.add(n);
          }
        }
      }
    }
  }

  /// A água mais próxima em cada grupo.
  Map<int, (int, double)> margem(Coord c) {
    final x = (c.lon - p.x0) / passo - .5, y = (vert(c.lat) - p.y0) / passo - .5, o = <int, (int, double)>{};
    const r = 14;
    for (var i = x.round() - r; i <= x.round() + r; i++) {
      for (var j = y.round() - r; j <= y.round() + r; j++) {
        if (!agua(i, j)) continue;
        final d = math.sqrt((i - x) * (i - x) + (j - y) * (j - y)), k = grupo[j * nx + i];
        if (d < (o[k]?.$2 ?? double.infinity)) o[k] = (j * nx + i, d);
      }
    }
    return o;
  }

  final de = margem(p.a), para = margem(p.b);
  int? qual;
  var perto = double.infinity;
  for (final k in de.keys) {
    if (para[k] == null) continue;
    final d = de[k]!.$2 + para[k]!.$2;
    if (d < perto) {
      perto = d;
      qual = k;
    }
  }
  if (qual == null) return null;
  final ini = de[qual]!.$1, fim = para[qual]!.$1;
  if (ini == fim) return [p.a, p.b];

  // Junto à costa custa mais, para o barco se afastar dela.
  double custo(int i, int j) {
    var n = 0;
    for (var a = -1; a <= 1; a++) {
      for (var b = -1; b <= 1; b++) {
        if (!agua(i + a, j + b)) n++;
      }
    }
    return n == 0 ? 1 : 1.7;
  }

  final cosseno = [for (var j = 0; j < ny; j++) math.cos(latDe(cy(j)) * math.pi / 180)];
  final menor = cosseno.reduce(math.min), gasto = Float64List(nx * ny)..fillRange(0, nx * ny, double.infinity), vem = Int32List(nx * ny)..fillRange(0, nx * ny, -1);
  final fila = Fila(), fx = fim % nx, fy = fim ~/ nx;
  double falta(int c) => math.sqrt(math.pow(c % nx - fx, 2) + math.pow(c ~/ nx - fy, 2)) * menor;
  gasto[ini] = 0;
  fila.meter(falta(ini), ini);
  while (fila.temGente) {
    final f = fila.menor, c = fila.tirar();
    if (c == fim) break;
    if (f > gasto[c] + falta(c) + 1e-9) continue;
    final i = c % nx, j = c ~/ nx;
    for (var a = -1; a <= 1; a++) {
      for (var b = -1; b <= 1; b++) {
        if (a == 0 && b == 0 || !agua(i + a, j + b)) continue;
        final n = (j + b) * nx + i + a, q = gasto[c] + (a != 0 && b != 0 ? 1.4142 : 1) * cosseno[j] * custo(i + a, j + b);
        if (q < gasto[n]) {
          gasto[n] = q;
          vem[n] = c;
          fila.meter(q + falta(n), n);
        }
      }
    }
  }
  if (gasto[fim].isInfinite) return null;
  final celulas = <int>[];
  for (var c = fim; c >= 0; c = vem[c]) {
    celulas.add(c);
  }
  final l = celulas.reversed.toList();

  // Tira os degraus: segue a direito enquanto houver só água pelo meio.
  bool livre(int a, int b) {
    final ax = a % nx, ay = a ~/ nx, dx = b % nx - ax, dy = b ~/ nx - ay, n = math.max(dx.abs(), dy.abs()) * 2;
    for (var k = 1; k < n; k++) {
      final i = (ax + dx * k / n).round(), j = (ay + dy * k / n).round();
      if (!agua(i, j) || custo(i, j) > 1 && k > 4 && k < n - 4) return false;
    }
    return true;
  }

  final q = [l.first];
  for (var i = 0; i < l.length - 1;) {
    var k = math.min(l.length - 1, i + 90);
    while (k > i + 1 && !livre(l[i], l[k])) {
      k--;
    }
    q.add(l[k]);
    i = k;
  }
  var pontos = [for (final c in q) (cx(c % nx), cy(c ~/ nx))];
  for (var volta = 0; volta < 2; volta++) {
    pontos = [
      pontos.first,
      for (var i = 0; i + 1 < pontos.length; i++) ...[
        (pontos[i].$1 * .75 + pontos[i + 1].$1 * .25, pontos[i].$2 * .75 + pontos[i + 1].$2 * .25),
        (pontos[i].$1 * .25 + pontos[i + 1].$1 * .75, pontos[i].$2 * .25 + pontos[i + 1].$2 * .75),
      ],
      pontos.last,
    ];
  }
  return [p.a, for (final (x, y) in pontos) Coord(latDe(y), x), p.b];
}
