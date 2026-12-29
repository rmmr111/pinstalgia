import 'dart:math' as math;
import 'dart:typed_data';

import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/mosaico.dart';
import '../mapa/quadro_costa.dart';
import '../mapa/terreno.dart';
import '../mapa/troco.dart';
import 'cores.dart';
import 'desenho.dart';
import 'especie.dart';
import 'modelos.dart';
import 'palavras.dart';
import 'plantas.dart' show Planta;
import 'paises.dart';
import 'pdf.dart';
import 'terras.dart';

/// Um fundo com relevo que é preciso pintar antes: só o ecrã o sabe fazer.
class Zona {
  const Zona(this.chave, this.c, this.w, this.h);
  final String chave;
  final Camara c;
  final double w, h;
}

/// O país de um sítio. À beira-mar, o do lado.
String paisPerto(MapaBase? b, Coord c) {
  if (b == null) return '';
  final p = b.paisEm(c);
  if (p.isNotEmpty) return p;
  for (final d in const [.02, .06, .15, .4]) {
    for (var i = 0; i < 8; i++) {
      final q = b.paisEm(Coord(c.lat + d * math.sin(i * math.pi / 4), c.lon + d * math.cos(i * math.pi / 4)));
      if (q.isNotEmpty) return q;
    }
  }
  return '';
}

/// Um sítio numerado na planta de uma cidade.
class Marco {
  const Marco(this.numero, this.nome, this.coord, {this.favorito = false, this.mundial = false});
  final int numero;
  final String nome;
  final Coord coord;
  final bool favorito, mundial;
}

/// O mapa das folhas e das imagens: região, relevo, rios, cidades e o percurso.
class MapaImpresso {
  MapaImpresso(this.letras, this.cores, {this.base, this.terreno, this.lugares, this.fundos = const {}, this.relevo = true, this.aoPedir, this.costa, this.cidades = const [], this.extras = const {}});
  final Letras4 letras;
  final CoresMapa cores;
  final MapaBase? base;
  final Terreno? terreno;
  final Lugares? lugares;
  final Map<String, Imagem> fundos;

  /// Sem relevo gasta-se menos tinta.
  final bool relevo;
  final void Function(Zona)? aoPedir;

  /// A costa ao pormenor de uma zona, se já estiver aberta.
  final List<QuadroDeCosta>? Function(double, double, double, double)? costa;

  /// Mapas de ruas para os quadros das cidades.
  final List<MapaDeCidade> cidades;

  /// Quadros trazidos só para exportar.
  final Map<(int, int), QuadroDaCidade> extras;
  late final _meus = {for (final c in cidades) if (!c.leve) for (final q in c.quadros) (q.x, q.y): q};

  /// Os quadros de ruas que faltam para encher as molduras, e a cidade a que pertencem.
  final emFalta = <(int, int), String>{};

  /// Acima disto a moldura é tão larga que as ruas só faziam mancha.
  static const _demais = 90;

  /// As ruas que enchem uma moldura de ponta a ponta. Nulo se faltar alguma: mais vale nenhuma do que um quadrado em branco.
  List<QuadroDaCidade>? _quadros(Camara c, double w, double h, String nome) {
    const n = 1 << QuadroDaCidade.nivel;
    int qx(double v) => ((v + 180) / 360 * n).floor().clamp(0, n - 1);
    int qy(double v) => ((v / 360 + .5) * n).floor().clamp(0, n - 1);
    List<(int, int)> em(double a, double b) => [
          for (var i = qx(c.x - a); i <= qx(c.x + a); i++)
            for (var j = qy(c.y - b); j <= qy(c.y + b); j++) (i, j)
        ];
    final a = w / 2 / c.k, b = h / 2 / c.k;
    if ((qx(c.x + a) - qx(c.x - a) + 1) * (qy(c.y + b) - qy(c.y - b) + 1) > _demais) return null;
    final l = em(a, b);
    if (l.every((q) => extras.containsKey(q) || _meus.containsKey(q))) return [for (final q in l) extras[q] ?? _meus[q]!];
    // Um pouco à volta, para mudar de tamanho sem voltar à internet.
    for (final q in em(a * 1.06, b * 1.06)) {
      if (!extras.containsKey(q) && !_meus.containsKey(q)) emFalta[q] = nome;
    }
    return null;
  }

  /// A linha de um percurso, conforme o transporte.
  void _risca(Folha p, Transporte modo, List<Pt> l, double esc, [double forca = 1]) {
    final o = _ralo(l);
    if (o.length < 2) return;
    final (gr, tr) = switch (modo) {
      Transporte.comboio || Transporte.funicular => (2.2, const <double>[]),
      Transporte.pe => (2.0, const [.1, 3.8]),
      Transporte.aviao => (1.1, const [4.0, 3.4]),
      Transporte.carro || Transporte.autocarro => (1.8, const <double>[]),
      Transporte.barco || Transporte.cruzeiro => (1.4, const [7.0, 2.6, 1.0, 2.6]),
    };
    if (tr.isEmpty || forca > 1) p.traco([o], cores.terra, (gr * forca + 1.8) * esc);
    p.traco([o], cores.destaque, gr * forca * esc, [for (final v in tr) v * esc * forca]);
    if (modo == Transporte.comboio || modo == Transporte.funicular) p.traco([o], cores.papel, 1 * esc, [3 * esc, 4 * esc]);
  }

  /// Uma cidade de perto, com os sítios numerados. Sem as ruas todas, fica só o percurso.
  void planta(Folha p, double x, double y, double w, double h, List<Marco> sitios,
      {List<(Transporte, List<Coord>)> linhas = const [], Coord? dormir, String nome = '', double esc = 1, bool moldura = true, double folga = 0, bool nomes = true, double baixo = 0, List<List<double>> tapado = const []}) {
    if (sitios.isEmpty) return;
    final m = cores, r = (sitios.length > 14 ? 6.0 : 7.0) * esc, f = folga;
    var c = Camara.enquadrar([
      for (final s in sitios) s.coord, for (final l in linhas) ...l.$2, if (dormir != null) dormir, //
    ], w, h, [20 * esc + f, 24 * esc + f, 20 * esc + f + baixo, 24 * esc + f], minimo: .011);
    final ruas = _quadros(c, w, h, nome);
    Pt g(Coord a) => ((a.lon - c.x) * c.k + x + w / 2, (vert(a.lat) - c.y) * c.k + y + h / 2);
    p.recorta(x, y, w, h);
    late final List<Pt> q;
    final usado = <List<double>>[...tapado];
    if (ruas == null && sitios.length < 3) {
      // Um ou dois sítios sem ruas: a terra à volta, para se saber onde é.
      c = _aoLonge(p, c, x, y, w, h, esc, 1.3);
      q = afasta([for (final s in sitios) g(s.coord)], x + r + 2, y + r + 2, w - 2 * r - 4, h - 2 * r - 4, r * 2.15);
      _terrasA(p, c, x, y, w, h, esc * 1.1, usado..addAll([for (final (a, b) in q) [a - r * 8, b - r - 2, a + r * 8, b + r + 2]]), 12,
          (b) => b[0] > x + f + 2 && b[2] < x + w - f - 2 && b[1] > y + f + 2 && b[3] < y + h - f - 2);
      usado.removeRange(tapado.length, tapado.length + q.length);
    } else if (ruas == null) {
      p.cheio([caixa(x, y, w, h)], m.terra);
      q = arruma([for (final s in sitios) s.coord], x + 26 * esc + f, y + 22 * esc + f, w - 52 * esc - 2 * f, h - 44 * esc - 2 * f - baixo, r * 2.6);
      for (var i = 1; i < q.length; i++) {
        final a = q[i - 1], b = q[i], dx = b.$1 - a.$1, dy = b.$2 - a.$2;
        _risca(p, i - 1 < linhas.length ? linhas[i - 1].$1 : Transporte.pe,
            curva(a, (a.$1 + dx * .3 - dy * .1, a.$2 + dy * .3 + dx * .1), (a.$1 + dx * .7 - dy * .1, a.$2 + dy * .7 + dx * .1), b), esc);
      }
    } else {
      _ruas(p, ruas, c, x, y, w, h, esc);
      for (final (modo, l) in linhas) {
        _risca(p, modo, [for (final a in l) g(a)], esc, 1.15);
      }
      final certos = [for (final s in sitios) g(s.coord)];
      q = afasta(certos, x + r + 2, y + r + 2, w - 2 * r - 4, h - 2 * r - 4 - baixo, r * 2.15);
      for (final (i, a) in certos.indexed) {
        final d = math.sqrt(math.pow(a.$1 - q[i].$1, 2) + math.pow(a.$2 - q[i].$2, 2));
        if (d < r * .6) continue;
        // Um fio até ao sítio certo, quando foi preciso afastar o número.
        p
          ..traco([[a, q[i]]], m.tinta, .5 * esc)
          ..cheio([circulo(a.$1, a.$2, 1.4 * esc, 16)], m.tinta);
      }
      const credito = '© OpenStreetMap';
      final z = 5.2 * esc, fim = x + w - 4 * esc - f, pe = baixo > 0 ? y + 8 * esc + f : y + h - 4 * esc - f;
      usado.add([fim - letras.largura(credito, z) - 2, pe - z, x + w, pe + 4 * esc]);
      p
        ..aura(credito, fim, pe, z, Letra.texto, m.terra, 1.6 * esc, Lado.direita)
        ..texto(credito, fim, pe, z, Letra.texto, m.suave, Lado.direita);
      if (dormir != null) {
        final (a, b) = g(dormir);
        final z = 6.4 * esc;
        usado.add([a - z, b - z, a + z, b + z]);
        cama(p, a, b, z, m.tinta, m.papel);
      }
    }
    usado.addAll([for (final (a, b) in q) [a - r - 1, b - r - 1, a + r + 1, b + r + 1]]);
    for (final (i, (a, b)) in q.indexed) {
      _marco(p, sitios[i], a, b, r, esc);
    }
    for (final (i, (a, b)) in nomes ? q.indexed : const Iterable<(int, Pt)>.empty()) {
      final s = sitios[i], z = 8.2 * esc, n = letras.corta(s.nome, w * (q.length > 14 ? .3 : .45), z), l = letras.largura(n, z), d = r + 3.5 * esc;
      if (n.isEmpty) continue;
      for (final (cx, lado, bx, by) in [
        ([a + d, b - z * .7, a + d + l, b + z * .5], Lado.esquerda, a + d, b + z * .3),
        ([a - d - l, b - z * .7, a - d, b + z * .5], Lado.direita, a - d, b + z * .3),
        ([a - l / 2, b + d - 1, a + l / 2, b + d + z], Lado.centro, a, b + d + z * .72),
        ([a - l / 2, b - d - z * .9, a + l / 2, b - d + 1], Lado.centro, a, b - d),
      ]) {
        if (cx[0] < x + 3 + f || cx[2] > x + w - 3 - f || cx[1] < y + 2 + f || cx[3] > y + h - 2 - f) continue;
        if (usado.any((u) => u[0] < cx[2] && u[2] > cx[0] && u[1] < cx[3] && u[3] > cx[1])) continue;
        usado.add(cx);
        p
          ..aura(n, bx, by, z, Letra.texto, m.terra, 2.4 * esc, lado)
          ..texto(n, bx, by, z, Letra.texto, m.tinta, lado);
        break;
      }
    }
    p.larga();
    if (moldura) p.traco([caixa(x, y, w, h)], m.tinta, .6 * esc);
  }

  List<QuadroDeCosta>? _fina((double, double, double, double) z, double k) => k < 50 ? null : costa?.call(z.$1, z.$2, z.$3, z.$4);

  /// O que ainda falta pintar.
  final pedidos = <String, Zona>{};

  /// Mostra sempre pelo menos uns quinhentos quilómetros de lado a lado.
  static double maisPerto(double w, double h) => math.max(w, h) / 4.9;

  /// Uma ilha pequena pode encher o mapa. Um só sítio mostra a região à volta.
  static double _limite(List<Coord> l, double w, double h) {
    var a = 999.0, b = -999.0, c = 999.0, d = -999.0;
    for (final p in l) {
      a = math.min(a, p.lon);
      b = math.max(b, p.lon);
      c = math.min(c, vert(p.lat));
      d = math.max(d, vert(p.lat));
    }
    final vao = math.max(b - a, d - c);
    return vao < .16 ? maisPerto(w, h) : math.max(maisPerto(w, h), math.min(math.max(w, h) / .75, math.max(w, h) / vao));
  }

  static Camara camara(List<Coord> l, double w, double h) {
    final mx = math.min(64.0, w * .15), my = math.min(40.0, h * .14);
    final c = Camara.enquadrar(l, w, h, [my, mx, my, mx], minimo: .02), k = _limite(l, w, h);
    return c.k <= k ? c : Camara(c.x, c.y, k);
  }

  static List<Pt> _corta(List<Pt> p, double x0, double y0, double x1, double y1) {
    for (final (eixo, limite, s) in [(0, x0, 1), (0, x1, -1), (1, y0, 1), (1, y1, -1)]) {
      double e(Pt q) => eixo == 0 ? q.$1 : q.$2;
      final o = <Pt>[];
      for (var i = 0; i < p.length; i++) {
        final a = p[i], b = p[(i + 1) % p.length], da = (e(a) - limite) * s >= 0, db = (e(b) - limite) * s >= 0;
        if (da) o.add(a);
        if (da != db) {
          final f = (limite - e(a)) / (e(b) - e(a));
          o.add((a.$1 + f * (b.$1 - a.$1), a.$2 + f * (b.$2 - a.$2)));
        }
      }
      p = o;
      if (p.isEmpty) break;
    }
    return p;
  }

  static List<Pt> _pts(Float32List r, double Function(double) px, double Function(double) py) {
    final o = <Pt>[];
    var ux = double.infinity, uy = double.infinity;
    for (var i = 0; i < r.length; i += 2) {
      final a = px(r[i]), b = py(r[i + 1]);
      if ((a - ux).abs() + (b - uy).abs() < .3 && i + 2 < r.length) continue;
      o.add((a, b));
      ux = a;
      uy = b;
    }
    return o;
  }

  static void _manchas(Folha p, Iterable<List<Risco>> l, int cor, double Function(double) px, double Function(double) py,
      (double, double, double, double) z, (double, double, double, double) f) {
    final (x, y, w, h) = f;
    for (final a in l) {
      if (!a.first.toca(z.$1, z.$2, z.$3, z.$4)) continue;
      final o = [for (final r in a) _corta(_pts(r.p, px, py), x - 2, y - 2, x + w + 2, y + h + 2)].where((r) => r.length > 2).toList();
      if (o.isNotEmpty) p.cheio(o, cor);
    }
  }

  /// Mar, terra e zonas construídas: o que fica por baixo do relevo.
  void chao(Folha p, Camara c, double x, double y, double w, double h) {
    final t = terreno, m = cores;
    double px(double a) => (a - c.x) * c.k + x + w / 2;
    double py(double b) => (b - c.y) * c.k + y + h / 2;
    final z = (c.x - w / 2 / c.k, c.y - h / 2 / c.k, c.x + w / 2 / c.k, c.y + h / 2 / c.k);
    p.cheio([caixa(x, y, w, h)], m.mar);
    if (_fina(z, c.k) case final l?) {
      _manchas(p, l.expand((q) => q.terra).map((a) => a.aneis), m.terra, px, py, z, (x, y, w, h));
    } else if (t != null && c.k >= 8) {
      _manchas(p, t.terra.map((a) => a.aneis), m.terra, px, py, z, (x, y, w, h));
    } else {
      for (final f in base?.mundo ?? const <Forma>[]) {
        if (!f.toca(z.$1, z.$2, z.$3, z.$4)) continue;
        final o = [
          for (final r in f.aneis)
            _corta([for (var i = 0; i < r.length; i += 2) (px(r[i]), py(r[i + 1]))], x - 2, y - 2, x + w + 2, y + h + 2)
        ].where((r) => r.length > 2).toList();
        if (o.isNotEmpty) p.cheio(o, m.terra);
      }
    }
    if (t != null && c.k >= 18) {
      _manchas(p, t.cidades.where((r) => (r.x1 - r.x0) * c.k > (c.k > 60 ? 3.5 : 5)).map((r) => [r]), m.urbano, px, py, z, (x, y, w, h));
    }
  }

  /// Rios, lagos, costa e fronteiras.
  void _aguas(Folha p, Camara c, double x, double y, double w, double h, double esc) {
    final m = cores, t = terreno;
    double px(double a) => (a - c.x) * c.k + x + w / 2;
    double py(double b) => (b - c.y) * c.k + y + h / 2;
    final x0 = c.x - w / 2 / c.k, y0 = c.y - h / 2 / c.k, x1 = c.x + w / 2 / c.k, y1 = c.y + h / 2 / c.k;

    List<Pt> pts(Float32List r) => _pts(r, px, py);

    void riscos(Iterable<Risco> l, int cor, double grossura, [List<double> t = const []]) {
      final o = <Linha>[];
      for (final r in l) {
        if (!r.toca(x0, y0, x1, y1)) continue;
        Linha? s;
        final q = pts(r.p);
        for (var i = 1; i < q.length; i++) {
          final a = q[i - 1], b = q[i];
          final dentro = math.min(a.$1, b.$1) < x + w && math.max(a.$1, b.$1) > x && math.min(a.$2, b.$2) < y + h && math.max(a.$2, b.$2) > y;
          if (!dentro) {
            s = null;
          } else if (s == null) {
            o.add(s = [a, b]);
          } else {
            s.add(b);
          }
        }
      }
      p.traco(o, cor, grossura, t);
    }

    void manchas(Iterable<List<Risco>> l, int cor) => _manchas(p, l, cor, px, py, (x0, y0, x1, y1), (x, y, w, h));

    if (t != null) {
      for (final (i, r) in t.rios.indexed) {
        if (c.k >= const [5, 10, 28][i]) riscos(r, m.rio, const [1.25, .85, .6][i] * esc);
      }
      final fina = _fina((x0, y0, x1, y1), c.k);
      var lagos = t.lagos.where((l) => (l.aneis.first.x1 - l.aneis.first.x0) * c.k > 1.6);
      if (fina != null) {
        final finos = [for (final q in fina) ...q.lagos];
        lagos = lagos.where((l) {
          final a = l.aneis.first, u = (a.x0 + a.x1) / 2, v = (a.y0 + a.y1) / 2;
          return !finos.any((f) => f.aneis.first.x0 < u && f.aneis.first.x1 > u && f.aneis.first.y0 < v && f.aneis.first.y1 > v);
        });
        riscos(fina.expand((q) => q.ribeiros), m.rio, .5 * esc);
        manchas(finos.map((l) => l.aneis), m.agua);
        manchas(fina.expand((q) => q.ilhas).map((l) => l.aneis), m.terra);
        riscos(fina.expand((q) => q.margens), m.rio, .4 * esc);
      }
      manchas(lagos.map((l) => l.aneis), m.agua);
      riscos(lagos.where((l) => (l.aneis.first.x1 - l.aneis.first.x0) * c.k > 6).expand((l) => l.aneis), m.rio, .4 * esc);
      riscos(fina?.expand((q) => q.costa) ?? t.costa, m.costa, .6 * esc);
      riscos(t.fronteiras, m.fronteira, .8 * esc, [4 * esc, 3 * esc]);
    }
  }

  /// A terra à volta de um sítio, vista de longe: para quando não há ruas.
  Camara _aoLonge(Folha p, Camara c, double x, double y, double w, double h, double esc, double graus) {
    final d = Camara(c.x, c.y, math.min(w, h) / graus);
    chao(p, d, x, y, w, h);
    _aguas(p, d, x, y, w, h, esc);
    return d;
  }

  /// As maiores terras à vista, sem tapar o que já lá está.
  void _terrasA(Folha p, Camara c, double x, double y, double w, double h, double esc, List<List<double>> usado, int quantas, bool Function(List<double>) cabe) {
    var n = 0;
    for (final q in lugares?.terras ?? const <Lugar>[]) {
      if (n >= quantas) break;
      final a = (q.coord.lon - c.x) * c.k + x + w / 2, b = (q.v - c.y) * c.k + y + h / 2;
      if (a < x || a > x + w || b < y || b > y + h) continue;
      final z = 7.6 * esc, l = letras.largura(q.nome, z), cx = [a - 4 * esc, b - z * .8, a + l + 6 * esc, b + z * .5];
      if (!cabe(cx) || usado.any((u) => u[0] < cx[2] && u[2] > cx[0] && u[1] < cx[3] && u[3] > cx[1])) continue;
      usado.add(cx);
      n++;
      p
        ..cheio([circulo(a, b, 1.4 * esc, 16)], cores.localidade)
        ..aura(q.nome, a + 4 * esc, b + z * .3, z, Letra.texto, cores.terra, 2 * esc)
        ..texto(q.nome, a + 4 * esc, b + z * .3, z, Letra.texto, cores.localidade);
    }
  }

  /// Um ou dois sítios num círculo, com as ruas à volta. Sem ruas, com a costa, os rios e as terras.
  /// Devolve se levou ruas.
  bool lupa(Folha p, double cx, double cy, double raio, Planta q, {double esc = 1}) {
    final m = cores, x = cx - raio, y = cy - raio, d = 2 * raio, r = 6.4 * esc;
    var c = Camara.enquadrar([for (final s in q.sitios) s.coord], d, d, List.filled(4, raio * .42), minimo: .014);
    final ruas = _quadros(c, d, d, q.nome);
    p.recortaCirculo(cx, cy, raio);
    if (ruas == null) {
      c = _aoLonge(p, c, x, y, d, d, esc * .8, .7);
    } else {
      _ruas(p, ruas, c, x, y, d, d, esc);
    }
    Pt g(Coord a) => ((a.lon - c.x) * c.k + cx, (vert(a.lat) - c.y) * c.k + cy);
    for (final (modo, l) in q.linhas) {
      _risca(p, modo, [for (final a in l) g(a)], esc);
    }
    final o = afasta([for (final s in q.sitios) g(s.coord)], cx - raio * .7, cy - raio * .7, raio * 1.4, raio * 1.4, r * 2.15);
    if (ruas == null) {
      bool cabe(List<double> b) => [(b[0], b[1]), (b[2], b[1]), (b[0], b[3]), (b[2], b[3])].every((e) => math.pow(e.$1 - cx, 2) + math.pow(e.$2 - cy, 2) < math.pow(raio - 2 * esc, 2));
      _terrasA(p, c, x, y, d, d, esc * .9, [for (final (a, b) in o) [a - r - 2, b - r - 2, a + r + 2, b + r + 2]], 2, cabe);
    }
    for (final (i, (a, b)) in o.indexed) {
      _marco(p, q.sitios[i], a, b, r, esc);
    }
    p
      ..larga()
      ..traco([circulo(cx, cy, raio + 1.6 * esc)], m.papel, 3.2 * esc)
      ..traco([circulo(cx, cy, raio)], m.tinta, .7 * esc);
    return ruas != null;
  }

  void _marco(Folha p, Marco s, double a, double b, double r, double esc) {
    final m = cores, cor = s.favorito ? m.favorito : m.destaque;
    p
      ..cheio([circulo(a, b, r + .9 * esc)], m.papel);
    if (s.mundial) contornoDuplo(p, a, b, r + .2 * esc, cor, m.papel, esc);
    p
      ..traco([circulo(a, b, r - .3 * esc)], cor, (s.favorito ? 1.5 : 1.1) * esc)
      ..texto('${s.numero}', a, b + r * .42, r * (s.numero > 99 ? .95 : s.numero > 9 ? 1.12 : 1.25), Letra.medio, cor, Lado.centro);
  }

  /// O que se escreve por baixo de um círculo.
  void _legenda(Folha p, double cx, double y, double w, Planta q, String quando, double esc, {bool aura = false}) {
    final a = letras.corta(q.nome, w, 10 * esc), b = letras.corta(quando, w, 8.4 * esc, Letra.italico);
    if (aura) {
      p
        ..aura(a, cx, y + 10 * esc, 10 * esc, Letra.texto, cores.terra, 2.6 * esc, Lado.centro)
        ..aura(b, cx, y + 20 * esc, 8.4 * esc, Letra.italico, cores.terra, 2.4 * esc, Lado.centro);
    }
    p
      ..texto(a, cx, y + 10 * esc, 10 * esc, Letra.texto, cores.tinta, Lado.centro)
      ..texto(b, cx, y + 20 * esc, 8.4 * esc, Letra.italico, aura ? cores.tinta : cores.suave, Lado.centro);
  }

  /// A planta de uma cidade com os sítios de fora em círculos, ou uma folha só de círculos.
  void comCirculos(Folha p, double x, double y, double w, double h, Planta q, {double esc = 1, bool moldura = true, double folga = 0, bool nomes = true, String Function(Planta)? quando}) {
    final l = q.fora, n = l.length, escrito = 25 * esc;
    String diz(Planta e) => quando?.call(e) ?? '';
    if (q.sitios.isEmpty) {
      final colunas = w > h ? math.min(n, 3) : n < 3 ? 1 : 2, filas = (n / colunas).ceil();
      final cw = (w - 2 * folga) / colunas, ch = (h - 2 * folga) / filas, r = math.min(cw * .44, (ch - escrito - 14 * esc) / 2);
      var comRuas = false;
      for (final (i, e) in l.indexed) {
        final fila = i ~/ colunas, nesta = math.min(colunas, n - fila * colunas);
        final cx = x + folga + (w - 2 * folga - nesta * cw) / 2 + (i % colunas + .5) * cw, cy = y + folga + fila * ch + (ch - escrito) / 2;
        comRuas = lupa(p, cx, cy, r, e, esc: esc * 1.1) || comRuas;
        _legenda(p, cx, cy + r + 4 * esc, cw - 8 * esc, e, diz(e), esc * 1.1);
      }
      if (comRuas) _creditoEm(p, x + w - folga - 4 * esc, y + h - folga - 2 * esc, esc);
      return;
    }
    if (n == 0) return planta(p, x, y, w, h, q.sitios, linhas: q.linhas, dormir: q.dormir, nome: q.nome, esc: esc, moldura: moldura, folga: folga, nomes: nomes);
    final r = math.min(w * (n < 3 ? .17 : .148), h * .17), cheio = folga > 0;
    final alto = cheio ? h : h - r - escrito - 4 * esc, cy = cheio ? y + h - folga - escrito - r - 8 * esc : y + alto;
    final largo = w - 2 * folga, xs = [for (var i = 0; i < n; i++) n == 1 ? x + w - folga - r - 16 * esc : x + folga + largo * (i + .5) / n];
    planta(p, x, y, w, alto, q.sitios,
        linhas: q.linhas, dormir: q.dormir, nome: q.nome, esc: esc, moldura: moldura, folga: folga, nomes: nomes, //
        baixo: y + alto - cy + r + 3 * esc - folga, tapado: [for (final a in xs) [a - r - 4, cy - r - 4, a + r + 4, y + h]]);
    for (final (i, e) in l.indexed) {
      lupa(p, xs[i], cy, r, e, esc: esc);
      _legenda(p, xs[i], cy + r + 4 * esc, n == 1 ? 2 * r + 24 * esc : largo / n - 6 * esc, e, diz(e), esc, aura: cheio);
    }
  }

  void _creditoEm(Folha p, double fim, double baixo, double esc) {
    const credito = '© OpenStreetMap';
    p
      ..aura(credito, fim, baixo, 5.2 * esc, Letra.texto, cores.papel, 1.6 * esc, Lado.direita)
      ..texto(credito, fim, baixo, 5.2 * esc, Letra.texto, cores.suave, Lado.direita);
  }

  void desenha(Folha p, double x, double y, double w, double h,
      {required List<Coord> enquadra,
      List<Troco> linhas = const [],
      List<Paragem> paragens = const [],
      List<Ponto> pontos = const [],
      Volta? passeio,
      double esc = 1,
      bool moldura = true,
      double folga = 0,
      List<(String, List<Coord>)> fora = const []}) {
    final c = camara(enquadra, w, h), m = cores;
    double px(double a) => (a - c.x) * c.k + x + w / 2;
    double py(double b) => (b - c.y) * c.k + y + h / 2;
    Pt g(Coord q) => (px(q.lon), py(vert(q.lat)));
    final x0 = c.x - w / 2 / c.k, y0 = c.y - h / 2 / c.k, x1 = c.x + w / 2 / c.k, y1 = c.y + h / 2 / c.k;
    final t = terreno;
    final chave = 'fundo ${c.x.toStringAsFixed(3)} ${c.y.toStringAsFixed(3)} ${c.k.toStringAsFixed(2)} ${w.round()} ${h.round()} ${m.terra} ${m.mar} ${m.escuro}';
    p.recorta(x, y, w, h);
    if (fundos[chave] case final f?) {
      p.imagem(f, x, y, w, h);
    } else {
      if (t != null && relevo) {
        final f = pedidos[chave] = Zona(chave, c, w, h);
        aoPedir?.call(f);
      }
      chao(p, c, x, y, w, h);
    }
    _aguas(p, c, x, y, w, h, esc);

    // Ida e volta pelo mesmo ar são uma só linha: duas tapavam o tracejado.
    final voos = <(Coord, Coord)>[];
    for (final l in linhas) {
      if (l.modo == Transporte.aviao) {
        if (voos.any((v) => km(v.$1, l.a.coord) < 30 && km(v.$2, l.b.coord) < 30 || km(v.$2, l.a.coord) < 30 && km(v.$1, l.b.coord) < 30)) continue;
        voos.add((l.a.coord, l.b.coord));
      }
      final o = <Pt>[];
      for (final q in l.pontos) {
        final a = g(q);
        if (o.isEmpty || (a.$1 - o.last.$1).abs() + (a.$2 - o.last.$2).abs() > .3) o.add(a);
      }
      if (o.length < 2) continue;
      _risca(p, l.modo, o, esc);
    }

    // ---------- marcas e nomes ----------
    final usado = <List<double>>[];
    bool livre(List<double> b) =>
        b[0] >= x + folga + 2 && b[1] >= y + 2 && b[2] <= x + w - folga - 2 && b[3] <= y + h - folga - 2 &&
        !usado.any((u) => u[0] < b[2] && u[2] > b[0] && u[1] < b[3] && u[3] > b[1]);
    final sitios = <(String, Pt)>[];
    for (final s in terrasDe(paragens, lugares)) {
      sitios.add((s.nome, g(s.coord)));
    }
    final r = (sitios.length == 1 ? 6.6 : 4.4) * esc;
    for (final (_, (a, b)) in sitios) {
      usado.add([a - r - 2, b - r - 2, a + r + 2, b + r + 2]);
    }

    // Quadro do passeio: no canto com menos coisas.
    List<double>? quadro;
    if (passeio != null && w > 270 * esc && h > 210 * esc) {
      final qw = 158 * esc, qh = 138 * esc, f = 8 * esc + folga;
      final cantos = [(x + w - qw - f, y + h - qh - f), (x + f, y + h - qh - f), (x + w - qw - f, y + f), (x + f, y + f)];
      int peso((double, double) q) {
        bool ha(Pt z) => z.$1 > q.$1 - 70 && z.$1 < q.$1 + qw + 6 && z.$2 > q.$2 - 10 && z.$2 < q.$2 + qh + 10;
        return sitios.where((s) => ha(s.$2)).length * 50 + linhas.expand((l) => l.pontos).where((z) => ha(g(z))).length;
      }

      final o = cantos.reduce((a, b) => peso(b) < peso(a) ? b : a);
      quadro = [o.$1, o.$2, o.$1 + qw, o.$2 + qh];
      usado.add([quadro[0] - 3, quadro[1] - 3, quadro[2] + 3, quadro[3] + 3]);
    }
    final escalaX = x + 12 * esc + folga, escalaY = y + h - 10 * esc - folga, porEsquerda = quadro == null || quadro[0] > x + w / 2 || quadro[1] < y + h / 2;
    if (porEsquerda) usado.add([x, y + h - 28 * esc - folga, x + 110 * esc + folga, y + h]);

    final pinos = <(Ponto, Pt)>[];
    for (final q in pontos) {
      final (a, b) = g(q.coord);
      if (a < x || a > x + w || b < y || b > y + h) continue;
      // De pé, se houver espaço. Senão, ao lado, com um fio até ao sítio.
      final z = 7.2 * esc;
      for (final (dx, dy) in const [(0.0, -1.7), (-2.2, -1.4), (2.2, -1.4), (-3.4, 0.0), (3.4, 0.0), (0.0, -3.4), (-5.0, -1.0), (5.0, -1.0), (0.0, 2.4)]) {
        final s = a + dx * z, t = b + dy * z, cx = [s - z * 1.1, t - z * 1.2, s + z * 1.2, t + z * 1.1];
        if (!livre(cx)) continue;
        usado.add(cx);
        pinos.add((q, (s, t)));
        break;
      }
    }

    void escrito(String s, double a, double b, double corpo, Letra l, int cor, [Lado lado = Lado.esquerda]) {
      p
        ..aura(s, a, b, corpo, l, m.terra, 2.4 * esc, lado)
        ..texto(s, a, b, corpo, l, cor, lado);
    }

    final corpoSitio = (sitios.length == 1 ? 11.5 : sitios.length < 9 ? 10.2 : 8.8) * esc;
    for (final (n, (a, b)) in sitios) {
      final l = letras.largura(n, corpoSitio, Letra.medio), z = r + 4 * esc, a1 = corpoSitio * .8, a2 = corpoSitio * .3;
      for (final (cx, lado, bx, by) in [
        ([a + z, b - a1 + a2, a + z + l, b + a1 - a2], Lado.esquerda, a + z, b + a2),
        ([a - z - l, b - a1 + a2, a - z, b + a1 - a2], Lado.direita, a - z, b + a2),
        ([a - l / 2, b - z - a1, a + l / 2, b - z + 2], Lado.centro, a, b - z),
        ([a - l / 2, b + z - 2, a + l / 2, b + z + a1], Lado.centro, a, b + z + a1 - 1),
      ]) {
        if (!livre(cx)) continue;
        usado.add(cx);
        escrito(n, bx, by, corpoSitio, Letra.medio, m.tinta, lado);
        break;
      }
    }

    // De onde se veio, à beira do mapa, no sítio por onde a linha sai.
    for (final (nome, l) in fora) {
      final q = [for (final a in l) g(a)], z = 9.4 * esc, lg = letras.largura(nome, z, Letra.italico), f = folga + 4 * esc + 3;
      bool dentro(Pt a) => a.$1 > x && a.$1 < x + w && a.$2 > y && a.$2 < y + h;
      for (var i = 1; i < q.length; i++) {
        if (dentro(q[i - 1]) == dentro(q[i])) continue;
        final e = _segmento(q[i - 1], q[i], x, y, x + w, y + h);
        if (e == null) break;
        final (a, b) = dentro(q[i]) ? e.$1 : e.$2;
        final lx = (a - (a < x + w / 2 ? 0 : lg)).clamp(x + f, x + w - f - lg);
        for (final dy in [-6.0, 13.0, -18.0, 25.0, -32.0, 38.0]) {
          final by = (b + dy * esc).clamp(y + f + z, y + h - f), cx = [lx - 2, by - z * .8, lx + lg + 2, by + z * .3];
          if (!livre(cx)) continue;
          usado.add(cx);
          escrito(nome, lx, by, z, Letra.italico, m.destaque);
          break;
        }
        break;
      }
    }
    _paises(p, c, x, y, w, h, esc, usado, livre);
    final ja = <String, List<Pt>>{};
    var quantos = 0;
    final corDe = {'r': m.nomeAgua, 'm': m.nomeAgua, 'l': m.nomeAgua, 's': m.nomeSerra, 'i': m.nomeSerra};
    for (final tipo in const ['m', 's', 'r', 'l', 'i']) {
      for (final n in t?.nomes ?? const <NomeNoMapa>[]) {
        if (n.tipo != tipo || c.k < n.de * .8 || c.k > n.ate || quantos > w * h / 9000) continue;
        var a = px(n.x), b = py(n.y);
        if (a < x || a > x + w || b < y || b > y + h) continue;
        if (tipo == 'r') {
          a += math.sin(n.angulo) * 5.5 * esc;
          b -= math.cos(n.angulo) * 5.5 * esc;
        }
        if (ja[n.nome]?.any((q) => (q.$1 - a).abs() + (q.$2 - b).abs() < 170 * esc) ?? false) continue;
        final z = (tipo == 's' || tipo == 'm' ? 9.2 : 8.0) * esc, l = letras.largura(n.nome, z, Letra.italico) / 2 + 2, q = z * .55;
        final cs = math.cos(n.angulo).abs(), sn = math.sin(n.angulo).abs(), dx = cs * l + sn * q, dy = sn * l + cs * q;
        final cx = [a - dx, b - dy, a + dx, b + dy];
        if (!livre(cx)) continue;
        usado.add(cx);
        (ja[n.nome] ??= []).add((a, b));
        quantos++;
        p.roda(a, b, n.angulo);
        escrito(n.nome, 0, z * .3, z, Letra.italico, corDe[tipo]!, Lado.centro);
        p.larga();
      }
    }

    var n = 0;
    final cabem = w * h / 5600 / esc / esc;
    for (final q in lugares?.terras ?? const <Lugar>[]) {
      if (n > cabem) break;
      if (q.coord.lon < x0 || q.coord.lon > x1 || q.v < y0 || q.v > y1) continue;
      if (sitios.any((s) => s.$1 == q.nome)) continue;
      final a = px(q.coord.lon), b = py(q.v), z = (q.gente > 400 ? 9.0 : q.gente > 120 ? 8.0 : 7.3) * esc;
      final l = letras.largura(q.nome, z), cx = [a - 4 * esc, b - z * .8, a + l + 7 * esc, b + z * .55];
      if (!livre([cx[0] - 2, cx[1] - 2, cx[2] + 2, cx[3] + 2])) continue;
      usado.add(cx);
      n++;
      p
        ..cheio([circulo(a, b, (q.gente > 400 ? 1.9 : 1.4) * esc, 20)], m.papel)
        ..traco([circulo(a, b, (q.gente > 400 ? 1.9 : 1.4) * esc, 20)], m.localidade, .7 * esc);
      escrito(q.nome, a + 4 * esc, b + z * .3, z, Letra.texto, m.localidade);
    }

    for (final (q, (s, t)) in pinos) {
      final (a, b) = g(q.coord);
      final fio = [
        [(s, t), (a, b)]
      ];
      p
        ..traco(fio, m.papel, 1.8 * esc)
        ..traco(fio, q.favorito ? m.favorito : m.tinta, .6 * esc)
        ..cheio([circulo(a, b, 1.2 * esc, 16)], q.favorito ? m.favorito : m.tinta)
        ..cheio([circulo(s, t, 7.2 * esc)], m.papel);
      final mundial = especieDoPonto(q, lugares).mundial > 0, cor = q.favorito ? m.favorito : mundial ? m.destaque : m.tinta;
      if (mundial) contornoDuplo(p, s, t, 7.2 * esc, cor, m.papel, esc);
      selo(p, q, s, t, 7.2 * esc, cor, m.papel);
    }
    for (final (_, (a, b)) in sitios) {
      p
        ..cheio([circulo(a, b, r + 1.4 * esc)], m.papel)
        ..cheio([circulo(a, b, r)], m.destaque);
      if (sitios.length > 1) p.cheio([circulo(a, b, r * .4)], m.papel);
    }

    if (porEsquerda) {
      final por = 111.32 * math.cos(latDe(c.y) * math.pi / 180) / c.k;
      final quilometros = const [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000].lastWhere((q) => q / por < 84 * esc, orElse: () => 1), l = quilometros / por;
      p.traco([
        [(escalaX, escalaY), (escalaX + l, escalaY)]
      ], m.tinta, .9 * esc);
      escrito('$quilometros km', escalaX + l / 2, escalaY - 4 * esc, 8 * esc, Letra.italico, m.tinta, Lado.centro);
    }
    p.larga();
    if (moldura) p.traco([caixa(x, y, w, h)], m.tinta, .7 * esc);
    if (quadro != null) quadroDoPasseio(p, quadro[0], quadro[1], quadro[2] - quadro[0], quadro[3] - quadro[1], passeio!, esc);
  }

  void _paises(Folha p, Camara c, double x, double y, double w, double h, double esc, List<List<double>> usado, bool Function(List<double>) livre) {
    final b = base;
    if (b == null) return;
    final por = <String, List<Pt>>{};
    for (var i = 1; i < 14; i++) {
      for (var j = 1; j < 11; j++) {
        final a = x + w * i / 14, d = y + h * j / 11;
        final n = b.paisEm(Coord(latDe((d - y - h / 2) / c.k + c.y), (a - x - w / 2) / c.k + c.x));
        if (n.isNotEmpty) (por[n] ??= []).add((a, d));
      }
    }
    for (final e in por.entries) {
      if (e.value.length < 5) continue;
      final nome = paises[e.key]?.toUpperCase() ?? '', z = 10.0 * esc, l = larguraEspacada(letras, nome, z, 3.2 * esc, Letra.texto) / 2 + 3;
      if (nome.isEmpty) continue;
      final cx = e.value.fold(0.0, (n, q) => n + q.$1) / e.value.length, cy = e.value.fold(0.0, (n, q) => n + q.$2) / e.value.length;
      final ordem = [...e.value]..sort((a, b) =>
          (math.pow(a.$1 - cx, 2) + math.pow(a.$2 - cy, 2)).compareTo(math.pow(b.$1 - cx, 2) + math.pow(b.$2 - cy, 2)));
      for (final (a, d) in ordem) {
        final q = [a - l, d - z * .8, a + l, d + z * .4];
        if (!livre(q)) continue;
        usado.add(q);
        espacado(p, letras, nome, a, d + z * .3, z, 3.2 * esc, Letra.texto, cores.nomePais, aura: (cores.terra, 2.2 * esc));
        break;
      }
    }
  }

  /// A volta dentro da cidade. Com o mapa guardado, sobre as ruas; sem ele, só a forma do percurso.
  void quadroDoPasseio(Folha p, double x, double y, double w, double h, Volta qual, double esc) {
    final m = cores, l = qual.sitios, topo = 22 * esc;
    final alto = h - topo, c = Camara.enquadrar([
      for (final a in l) a.$2, for (final t in qual.caminhos) ...t, if (qual.dormir != null) qual.dormir!, //
    ], w, alto, [14 * esc, 26 * esc, 14 * esc, 20 * esc], minimo: .006);
    final ruas = _quadros(c, w, alto, qual.cidade);
    p.cheio([caixa(x, y, w, h)], m.papel);
    final r = (l.length > 14 ? 4.4 : 5.4) * esc;
    final List<Pt> q;
    Pt Function(Coord)? onde;
    if (ruas == null) {
      q = arruma([for (final a in l) a.$2], x + 16 * esc, y + 32 * esc, w - 32 * esc, h - 46 * esc, r * 2.3);
    } else {
      Pt g(Coord a) => ((a.lon - c.x) * c.k + x + w / 2, (vert(a.lat) - c.y) * c.k + y + topo + alto / 2);
      onde = g;
      p.recorta(x, y + topo, w, alto);
      _ruas(p, ruas, c, x, y + topo, w, alto, esc);
      p.larga();
      q = afasta([for (final a in l) g(a.$2)], x + r + 2, y + topo + r + 2, w - 2 * r - 4, alto - 2 * r - 4, r * 2.1);
    }
    p
      ..traco([caixa(x, y, w, h)], m.tinta, .6 * esc)
      ..texto(letras.corta(qual.cidade.isEmpty ? 'Na cidade' : qual.cidade, w * .5, 10 * esc, Letra.italico), x + 9 * esc, y + 15 * esc, 10 * esc,
          Letra.italico, m.tinta);
    if (qual.km >= .05) {
      final longo = 'cerca de ${quilometros(qual.km)} a pé';
      p.texto(letras.largura(longo, 9 * esc, Letra.italico) < w * .5 ? longo : quilometros(qual.km), x + w - 9 * esc, y + 15 * esc, 9 * esc,
          Letra.italico, m.suave, Lado.direita);
    }
    p.recorta(x, y, w, h);
    for (var i = 1; i < q.length; i++) {
      final a = q[i - 1], b = q[i], dx = b.$1 - a.$1, dy = b.$2 - a.$2;
      final foi = i - 1 < qual.aPe.length ? qual.aPe[i - 1] : true;
      final c = onde != null && i - 1 < qual.caminhos.length
          ? [for (final s in qual.caminhos[i - 1]) onde(s)]
          : curva(a, (a.$1 + dx * .3 - dy * .1, a.$2 + dy * .3 + dx * .1), (a.$1 + dx * .7 - dy * .1, a.$2 + dy * .7 + dx * .1), b);
      if (onde != null) p.traco([c], m.papel, 3.4 * esc);
      p.traco([c], foi ? m.destaque : m.suave, (foi ? 1.9 : .8) * esc, foi ? [.1 * esc, 3.8 * esc] : [3 * esc, 3 * esc]);
    }
    final usado = [for (final (a, b) in q) [a - r - 1, b - r - 1, a + r + 1, b + r + 1]];
    if (qual.dormir case final d? when onde != null) {
      final (a, b) = onde(d);
      final z = 5.6 * esc;
      usado.add([a - z, b - z, a + z, b + z]);
      cama(p, a, b, z, m.tinta, m.papel);
    }
    for (final (i, (a, b)) in q.indexed) {
      p
        ..cheio([circulo(a, b, r + .9 * esc)], m.papel)
        ..cheio([circulo(a, b, r)], m.destaque);
      p.texto('${i + 1}', a, b + r * .42, r * (i > 8 ? 1.12 : 1.3), Letra.medio, m.papel, Lado.centro);
      final nome = l[i].$1;
      if (nome.isEmpty) continue;
      final z = 7.6 * esc, n = letras.corta(nome, w * (l.length > 14 ? .32 : .62), z), c = letras.largura(n, z);
      for (final (cx, lado, bx, by) in [
        ([a + r + 3, b - z * .7, a + r + 3 + c, b + z * .5], Lado.esquerda, a + r + 3, b + z * .3),
        ([a - r - 3 - c, b - z * .7, a - r - 3, b + z * .5], Lado.direita, a - r - 3, b + z * .3),
        ([a - c / 2, b + r + 1, a + c / 2, b + r + 2 + z], Lado.centro, a, b + r + z),
        ([a - c / 2, b - r - 2 - z, a + c / 2, b - r - 1], Lado.centro, a, b - r - 3),
      ]) {
        if (cx[0] < x + 3 || cx[2] > x + w - 3 || cx[1] < y + topo || cx[3] > y + h - 2) continue;
        if (usado.any((u) => u[0] < cx[2] && u[2] > cx[0] && u[1] < cx[3] && u[3] > cx[1])) continue;
        usado.add(cx);
        p
          ..aura(n, bx, by, z, Letra.texto, onde == null ? m.papel : m.terra, 2.2 * esc, lado)
          ..texto(n, bx, by, z, Letra.texto, m.tinta, lado);
        break;
      }
    }
    if (onde != null) {
      p
        ..aura('© OpenStreetMap', x + w - 4 * esc, y + h - 4 * esc, 5 * esc, Letra.texto, m.terra, 1.6 * esc, Lado.direita)
        ..texto('© OpenStreetMap', x + w - 4 * esc, y + h - 4 * esc, 5 * esc, Letra.texto, m.suave, Lado.direita);
    }
    p.larga();
  }

  /// Água, parques e ruas de uma cidade.
  void _ruas(Folha p, List<QuadroDaCidade> vistos, Camara c, double x, double y, double w, double h, double esc) {
    final m = cores;
    const lado = QuadroDaCidade.lado;
    p.cheio([caixa(x, y, w, h)], m.terra);
    void cada(void Function(QuadroDaCidade, Pt Function(num, num), double, double, double, double) f) {
      for (final q in vistos) {
        final a = (q.x0 - c.x) * c.k + x + w / 2, b = (q.y0 - c.y) * c.k + y + h / 2, s = (q.x1 - q.x0) * c.k / lado;
        f(q, (u, v) => (a + u * s, b + v * s), math.max(a, x), math.max(b, y), math.min(a + lado * s, x + w), math.min(b + lado * s, y + h));
      }
    }

    void mancha(QuadroDaCidade q, Pt Function(num, num) g, List<double> r, Coisa que, int cor) {
      for (final e in q.pecas) {
        if (e.coisa != que) continue;
        final o = [
          for (final l in e.linhas)
            _corta(_ralo([for (var i = 0; i < l.length; i += 2) g(l[i], l[i + 1])]), r[0], r[1], r[2], r[3])
        ].where((l) => l.length > 2).toList();
        if (o.isNotEmpty) p.cheio(o, cor);
      }
    }

    cada((q, g, a, b, d, e) {
      final r = [a, b, d, e];
      p.cheio([caixa(a, b, d - a, e - b)], m.terra);
      mancha(q, g, r, Coisa.verde, m.verde);
      mancha(q, g, r, Coisa.areia, m.areia);
      mancha(q, g, r, Coisa.agua, m.mar);
    });
    final metro = c.k / 111320 / math.cos(latDe(c.y) * math.pi / 180);
    for (final (que, cor, grossura) in [
      if (metro > .05) (Coisa.caminho, m.rua, .35 * esc),
      (Coisa.ribeiro, m.rio, .5 * esc),
      (Coisa.rua, m.rua, math.max(.45 * esc, metro * 6)),
      (Coisa.principal, m.ruaGrande, math.max(.9 * esc, metro * 10)),
      (Coisa.rapida, m.ruaGrande, math.max(1.1 * esc, metro * 12)),
    ]) {
      final o = <Linha>[];
      cada((q, g, a, b, d, e) {
        for (final x in q.pecas) {
          if (x.coisa != que) continue;
          for (final l in x.linhas) {
            Linha? s;
            for (var i = 2; i < l.length; i += 2) {
              final k = _segmento(g(l[i - 2], l[i - 1]), g(l[i], l[i + 1]), a, b, d, e);
              if (k == null) {
                s = null;
              } else if (s != null && s.last == k.$1) {
                s.add(k.$2);
              } else {
                o.add(s = [k.$1, k.$2]);
              }
            }
          }
        }
      });
      if (o.isNotEmpty) p.traco([for (final l in o) _ralo(l)], cor, grossura);
    }
  }

  static List<Pt> _ralo(List<Pt> l) {
    final o = <Pt>[];
    for (final (i, a) in l.indexed) {
      if (o.isEmpty || i == l.length - 1 || (a.$1 - o.last.$1).abs() + (a.$2 - o.last.$2).abs() > .4) o.add(a);
    }
    return o;
  }

  static (Pt, Pt)? _segmento(Pt a, Pt b, double x0, double y0, double x1, double y1) {
    var t0 = 0.0, t1 = 1.0;
    final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
    for (final (p, q) in [(-dx, a.$1 - x0), (dx, x1 - a.$1), (-dy, a.$2 - y0), (dy, y1 - a.$2)]) {
      if (p == 0) {
        if (q < 0) return null;
      } else if (p < 0) {
        t0 = math.max(t0, q / p);
      } else {
        t1 = math.min(t1, q / p);
      }
      if (t0 > t1) return null;
    }
    return (t0 == 0 ? a : (a.$1 + dx * t0, a.$2 + dy * t0), t1 == 1 ? b : (a.$1 + dx * t1, a.$2 + dy * t1));
  }

  /// Põe sítios numa caixa sem mudar a forma, e afasta os que ficariam colados.
  static List<Pt> arruma(List<Coord> l, double x, double y, double w, double h, double minimo) {
    final v = [for (final c in l) (c.lon, vert(c.lat))];
    var a0 = double.infinity, a1 = -double.infinity, b0 = double.infinity, b1 = -double.infinity;
    for (final (a, b) in v) {
      a0 = math.min(a0, a);
      a1 = math.max(a1, a);
      b0 = math.min(b0, b);
      b1 = math.max(b1, b);
    }
    final k = math.min(w / math.max(a1 - a0, 1e-6), h / math.max(b1 - b0, 1e-6));
    return afasta([for (final (a, b) in v) (x + w / 2 + (a - (a0 + a1) / 2) * k, y + h / 2 + (b - (b0 + b1) / 2) * k)], x, y, w, h, minimo);
  }

  /// Afasta o que ficaria sobreposto, sem sair da caixa.
  static List<Pt> afasta(List<Pt> l, double x, double y, double w, double h, double minimo) {
    final o = [for (final (a, b) in l) [a, b]];
    for (var volta = 0; volta < 60; volta++) {
      var mexeu = false;
      for (var i = 0; i < o.length; i++) {
        for (var j = i + 1; j < o.length; j++) {
          var dx = o[j][0] - o[i][0], dy = o[j][1] - o[i][1], d = math.sqrt(dx * dx + dy * dy);
          if (d >= minimo) continue;
          if (d < 1e-3) (dx, dy, d) = (math.cos(i * 2.4 + j), math.sin(i * 2.4 + j), 1);
          final f = (minimo - d).clamp(0, minimo) / 2 + .05;
          o[i][0] -= dx / d * f;
          o[i][1] -= dy / d * f;
          o[j][0] += dx / d * f;
          o[j][1] += dy / d * f;
          mexeu = true;
        }
      }
      for (final q in o) {
        q[0] = q[0].clamp(x, x + w);
        q[1] = q[1].clamp(y, y + h);
      }
      if (!mexeu) break;
    }
    return [for (final q in o) (q[0], q[1])];
  }
}
