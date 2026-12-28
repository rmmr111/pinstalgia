import 'dart:math' as math;

/// Um sítio na Terra, em graus.
class Coord {
  const Coord(this.lat, this.lon);
  final double lat, lon;

  bool get valida => lat.isFinite && lon.isFinite && lat.abs() <= 85 && lon.abs() <= 180;
  @override
  bool operator ==(Object other) => other is Coord && other.lat == lat && other.lon == lon;
  @override
  int get hashCode => Object.hash(lat, lon);
}

const _rad = math.pi / 180;

/// Latitude para a vertical do mapa (Mercator, em graus, a crescer para sul).
double vert(double lat) => -math.log(math.tan(math.pi / 4 + lat * math.pi / 360)) / _rad;
double latDe(double y) => (math.atan(math.exp(-y * _rad)) - math.pi / 4) * 360 / math.pi;

double kmEntre(double lat0, double lon0, double lat1, double lon1) {
  final a = math.sin((lat1 - lat0) * _rad / 2), b = math.sin((lon1 - lon0) * _rad / 2);
  final h = a * a + math.cos(lat0 * _rad) * math.cos(lat1 * _rad) * b * b;
  return 12742 * math.asin(math.min(1, math.sqrt(h)));
}

double km(Coord a, Coord b) => kmEntre(a.lat, a.lon, b.lat, b.lon);

double comprimento(List<Coord> p) {
  var n = 0.0;
  for (var i = 1; i < p.length; i++) {
    n += km(p[i - 1], p[i]);
  }
  return n;
}

/// Parte já percorrida de um caminho (u de 0 a 1). O último ponto é a posição atual.
List<Coord> ateAqui(List<Coord> p, double u) {
  if (u >= 1 || p.length < 2) return p;
  final alvo = comprimento(p) * u;
  final o = [p.first];
  var d = 0.0;
  for (var i = 1; i < p.length; i++) {
    final s = km(p[i - 1], p[i]);
    if (d + s >= alvo) {
      final f = s == 0 ? 0.0 : (alvo - d) / s;
      o.add(Coord(p[i - 1].lat + (p[i].lat - p[i - 1].lat) * f, p[i - 1].lon + (p[i].lon - p[i - 1].lon) * f));
      return o;
    }
    o.add(p[i]);
    d += s;
  }
  return o;
}

/// Enquadramento: centro (x = longitude, y = vertical) e escala em píxeis por grau.
/// Um retângulo no mapa, em graus.
class Zona {
  const Zona(this.sul, this.oeste, this.norte, this.este);
  final double sul, oeste, norte, este;
  bool tem(Coord c) => c.lat > sul && c.lat < norte && c.lon > oeste && c.lon < este;
}

class Camara {
  const Camara(this.x, this.y, this.k);
  final double x, y, k;

  static const portugal = Camara(-8.2, -44.0, 70);

  double px(double lon, double largura) => (lon - x) * k + largura / 2;
  double py(double v, double altura) => (v - y) * k + altura / 2;
  Coord coord(double px, double py, double w, double h) =>
      Coord(latDe((py - h / 2) / k + y), (px - w / 2) / k + x);

  Camara zoom(double f, double px, double py, double w, double h) {
    final n = (k * f).clamp(.9, 160000.0);
    final gx = (px - w / 2) / k + x, gy = (py - h / 2) / k + y;
    return Camara(gx - (px - w / 2) / n, gy - (py - h / 2) / n, n);
  }

  /// Mostra todos os pontos, com margens (cima, direita, baixo, esquerda).
  static Camara enquadrar(List<Coord> p, double w, double h, List<double> m, {double? minimo}) {
    if (p.isEmpty) return portugal;
    var x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
    for (final q in p) {
      final v = vert(q.lat);
      x0 = math.min(x0, q.lon);
      x1 = math.max(x1, q.lon);
      y0 = math.min(y0, v);
      y1 = math.max(y1, v);
    }
    final um = x1 - x0 < 1e-9 && y1 - y0 < 1e-9 ? .7 : minimo ?? .03;
    final k = math
        .min(math.max(w - m[1] - m[3], 20) / math.max(x1 - x0, um),
            math.max(h - m[0] - m[2], 20) / math.max(y1 - y0, um))
        .clamp(2.0, minimo == null ? 9000.0 : 60000.0);
    return Camara((x0 + x1) / 2 + (m[1] - m[3]) / 2 / k, (y0 + y1) / 2 + (m[2] - m[0]) / 2 / k, k);
  }
}

/// O caminho da câmara entre duas vistas. Perto, desliza. Longe, afasta-se, atravessa e volta a aproximar-se,
/// sempre ao mesmo ritmo aos olhos de quem vê (van Wijk e Nuij, 2003).
class Voo {
  factory Voo(Camara a, Camara b, double largura, double altura, {(double, double, double) ritmo = (0, 0, 0)}) {
    final lado = math.max(math.min(largura, altura), 1.0), dx = b.x - a.x, dy = b.y - a.y;
    final u = math.sqrt(dx * dx + dy * dy), w0 = lado / a.k, w1 = lado / b.k;
    if (u * math.max(a.k, b.k) < 1) return Voo._(a, b, w0, 0, 0, (math.log(b.k / a.k)).abs() / _curva, lado, ritmo);
    const q = _curva * _curva;
    double r(double w, double s) {
      final x = (w1 * w1 - w0 * w0 + s * q * q * u * u) / (2 * w * q * u);
      // Igual a ln(raiz(x² + 1) - x), sem perder casas quando x é grande.
      return x > 0 ? -math.log(math.sqrt(x * x + 1) + x) : math.log(math.sqrt(x * x + 1) - x);
    }

    final r0 = r(w0, 1), r1 = r(w1, -1);
    return Voo._(a, b, w0, u, r0, (r1 - r0) / _curva, lado, ritmo);
  }

  Voo._(this.a, this.b, this._w0, this._u, this._r0, this.comprido, double lado, (double, double, double) v)
      : ms = (340 + 130 * comprido).clamp(300, 1400).round(),
        _v = (v.$1.clamp(-3 * lado, 3 * lado), v.$2.clamp(-3 * lado, 3 * lado), v.$3.clamp(-5.0, 5.0));

  static const _curva = 1.3;
  final Camara a, b;
  final double _w0, _u, _r0;

  /// Quanto há para ver pelo caminho: menos de 1 é ali ao lado, 8 é outro país.
  final double comprido;
  final int ms;

  /// O embalo que já trazia, em píxeis por segundo, e o da escala.
  final (double, double, double) _v;

  bool get longe => comprido > 1.8;

  /// Arranca e pousa devagar.
  static double _passo(double t) => t < .4 ? 3.125 * t * t : 1 - (1 - t) * (1 - t) * (1 - t) * .5 / .216;

  /// Onde está a câmara, com [t] de 0 a 1.
  Camara em(double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    final e = _passo(t);
    double f, k;
    if (_u == 0) {
      k = a.k * math.pow(b.k / a.k, e);
      f = e;
    } else {
      final s = e * comprido * _curva;
      k = a.k * _cosh(_r0 + s) / _cosh(_r0);
      f = _w0 / (_curva * _curva) * (_cosh(_r0) * _tanh(_r0 + s) - _sinh(_r0)) / _u;
    }
    final resto = ms / 1000 * t * (1 - t) * (1 - t);
    k *= math.exp(_v.$3 * resto);
    return Camara(a.x + (b.x - a.x) * f + _v.$1 * resto / k, a.y + (b.y - a.y) * f + _v.$2 * resto / k, k);
  }

  /// A velocidade a que vai, para o voo seguinte pegar nela sem parar.
  (double, double, double) ritmo(double t) {
    if (t <= 0) return _v;
    if (t >= 1) return (0, 0, 0);
    final p = em(math.max(t - .01, 0)), q = em(math.min(t + .01, 1)), k = em(t).k, s = (math.min(t + .01, 1) - math.max(t - .01, 0)) * ms / 1000;
    return ((q.x - p.x) * k / s, (q.y - p.y) * k / s, math.log(q.k / p.k) / s);
  }

  static double _cosh(double x) => (math.exp(x) + math.exp(-x)) / 2;
  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
  static double _tanh(double x) => _sinh(x) / _cosh(x);

  /// Um mapa desenhado para [d], com [folga] à volta, serve para mostrar [c]?
  static bool serve(Camara d, Camara c, double w, double h, double folga, {double menos = .5, double mais = 1.9}) {
    final f = c.k / d.k;
    return f >= menos && f <= mais && ((d.x - c.x) * c.k).abs() <= w / 2 * (1 + folga) * f - w / 2 && ((d.y - c.y) * c.k).abs() <= h / 2 * (1 + folga) * f - h / 2;
  }

  /// Os mapas a desenhar para o caminho, o menos possível, e a partir de quando se usa cada um. O último é o do destino.
  List<(double, Camara)> degraus(Camara? feito, double w, double h, double folga) {
    // A folga conta por menos, para nunca faltar mapa entre duas contas.
    const n = 400;
    folga -= .12;
    final c = [for (var i = 0; i <= n; i++) em(i / n)], o = <(double, Camara)>[];
    bool da(Camara d, int i) => serve(d, c[i], w, h, folga);
    var d = feito;
    for (var i = 0; i <= n; i++) {
      if (d != null && da(d, i)) continue;
      var j = n;
      while (j > i && !da(c[j], i)) {
        j--;
      }
      o.add((i / n, d = c[j]));
    }
    // Pousa sempre num mapa feito à medida, para as linhas ficarem finas.
    if (d == null || (d.k / b.k - 1).abs() > .02) {
      var i = n;
      while (i > n ~/ 3 && da(b, i - 1)) {
        i--;
      }
      o.add((i / n, b));
    }
    return o;
  }
}

/// Arco de avião entre dois sítios.
List<Coord> arco(Coord a, Coord b) {
  final ay = vert(a.lat), by = vert(b.lat), dx = b.lon - a.lon, dy = by - ay, s = dx < 0 ? -1 : 1;
  final cx = (a.lon + b.lon) / 2 + dy * .16 * s, cy = (ay + by) / 2 - dx.abs() * .16;
  return List.generate(41, (i) {
    final t = i / 40, u = 1 - t;
    return Coord(latDe(u * u * ay + 2 * u * t * cy + t * t * by), u * u * a.lon + 2 * u * t * cx + t * t * b.lon);
  });
}

/// Caminho sinuoso que evita o mar, para onde não há rede conhecida.
List<Coord> trilho(Coord a, Coord b, bool Function(Coord) emTerra) {
  var semente = (math.sin(a.lat * 91.7 + b.lon * 37.3) * 1e4).abs() % 1;
  double acaso() => (semente = (semente * 9301 + .49297) % 1) - .5;
  final c = math.cos(a.lat * _rad);
  List<Coord> meio(Coord p, Coord q, int n) {
    if (n == 0) return const [];
    final dx = (q.lon - p.lon) * c, dy = q.lat - p.lat;
    Coord em(double f) => Coord((p.lat + q.lat) / 2 + dx * f, (p.lon + q.lon) / 2 - dy * f / c);
    var m = em(acaso() * .34);
    if (!emTerra(m)) {
      for (final f in const [.15, -.15, .3, -.3, .5, -.5, .75, -.75]) {
        if (emTerra(em(f))) {
          m = em(f);
          break;
        }
      }
    }
    return [...meio(p, m, n - 1), m, ...meio(m, q, n - 1)];
  }

  final n = (math.log(km(a, b) + 1) / math.ln2).ceil().clamp(2, 5);
  return [a, ...meio(a, b, n), b];
}
