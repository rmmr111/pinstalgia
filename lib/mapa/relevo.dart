import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../dados/cores.dart';
import 'geo.dart';
import 'guarda.dart';
import 'terreno.dart';

/// Sombras dos montes, em quadrados de dez graus que só se abrem quando se veem.
class Relevo extends ChangeNotifier {
  Relevo._();
  static final eu = Relevo._();
  static const _maximo = 28, _margem = 2, _lado = 600;
  final _prontos = <String, ui.Image>{}, _pedidos = <String, Future<ui.Image?>>{};

  /// Quando se usou cada um. O que está à vista nunca se larga: numa janela grande cabem muitos mais do que [_maximo].
  final _usos = <String, DateTime>{};
  Timer? _aviso;

  static String _chave(String n, CoresMapa c, [bool metade = false]) => '$n${metade ? '/m' : ''}/${c.sombra}/${c.luz}/${c.escuro}';

  /// Chegam muitos de seguida: avisa-se de vez em quando, e não a cada um.
  void _avisa() => _aviso ??= Timer(const Duration(milliseconds: 120), () {
        _aviso = null;
        notifyListeners();
      });

  Future<ui.Image?> _abrir(String n, CoresMapa c, [bool metade = false]) => _pedidos[_chave(n, c, metade)] ??= () async {
        final chave = _chave(n, c, metade);
        try {
          final d = await rootBundle.load('assets/relevo/$n.jpg');
          final codec = await ui.instantiateImageCodec(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes),
              targetWidth: metade ? (_lado + 2 * _margem) ~/ 2 : null);
          final cinza = (await codec.getNextFrame()).image, w = cinza.width, h = cinza.height;
          codec.dispose();
          // O cinzento do meio fica transparente. Mais escuro é sombra, mais claro é luz.
          final g = ui.PictureRecorder(), t = ui.Canvas(g);
          double v(int c, int s) => (c >> s & 255).toDouble();
          void passa(int cor, double forca) => t.drawImage(
              cinza,
              ui.Offset.zero,
              ui.Paint()
                ..colorFilter = ui.ColorFilter.matrix([
                  0, 0, 0, 0, v(cor, 16), //
                  0, 0, 0, 0, v(cor, 8), //
                  0, 0, 0, 0, v(cor, 0), //
                  forca, 0, 0, 0, -128 * forca - 3, //
                ]));
          passa(c.sombra, c.escuro ? -1.15 : -.95);
          passa(c.luz, c.escuro ? 1.2 : .5);
          final p = g.endRecording(), feito = await p.toImage(w, h);
          p.dispose();
          cinza.dispose();
          _prontos[chave] = feito;
          final agora = DateTime.now();
          _usos[chave] = agora;
          for (final x in aLargar(_prontos.keys, _usos, agora, _maximo)) {
            _prontos.remove(x);
            _usos.remove(x);
          }
          _avisa();
          return feito;
        } catch (e) {
          debugPrint('[PINSTALGIA_MAPA] relevo $n: $e');
          return null;
        } finally {
          scheduleMicrotask(() => _pedidos.remove(chave));
        }
      }();

  /// Os quadrados que tocam nesta zona (longitudes e verticais).
  static List<String> quadros(Terreno t, double x0, double y0, double x1, double y1, double k) {
    if (k < Terreno.fino) return const ['mundo'];
    if (k > 1600) return const [];
    return [
      for (var i = ((x0 + 180) / 10).floor(); i <= ((x1 + 180) / 10).floor(); i++)
        for (var j = ((90 - latDe(y0)) / 10).floor(); j <= ((90 - latDe(y1)) / 10).floor(); j++)
          if (t.quadros.contains('${i}_$j')) '${i}_$j'
    ];
  }

  /// Espera que todos estejam abertos.
  Future<Map<String, ui.Image>> garantir(List<String> l, CoresMapa c) async {
    final o = <String, ui.Image>{};
    for (final n in l) {
      final i = _prontos[_chave(n, c)] ?? await _abrir(n, c);
      if (i != null) o[n] = i;
    }
    return o;
  }

  ui.Image? _tem(String n, CoresMapa c, [bool metade = false]) {
    final chave = _chave(n, c, metade), i = _prontos.remove(chave);
    if (i == null) {
      _abrir(n, c, metade);
      return null;
    }
    // O usado há menos tempo fica para o fim da fila.
    _usos[chave] = DateTime.now();
    return _prontos[chave] = i;
  }

  /// Desenha o relevo. [px] e [py] passam longitudes e verticais a píxeis.
  void desenha(ui.Canvas c, Terreno t, CoresMapa cores, double x0, double y0, double x1, double y1, double k,
      double Function(double) px, double Function(double) py,
      {Map<String, ui.Image>? com}) {
    final l = quadros(t, x0, y0, x1, y1, k);
    if (l.isEmpty) return;
    // De muito perto fica desfocado: vai desaparecendo.
    final forca = k <= 350 ? 1.0 : (1 - (math.log(k / 350) / math.log(1600 / 350))).clamp(0.0, 1.0);
    if (forca < 1) c.saveLayer(null, ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, forca));
    // De longe chega metade do tamanho: gasta um quarto da memória e não se nota.
    final metade = com == null && k * 10 * (ui.PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ?? 1) <= _lado * .55;
    // Em faixas, porque o mapa estica com a latitude. Sem suavizar, para não se verem juntas.
    final tinta = ui.Paint()
      ..isAntiAlias = false
      ..filterQuality = ui.FilterQuality.medium;
    for (final n in l) {
      var im = com == null ? _tem(n, cores, metade) : com[n], mundo = n == 'mundo';
      final double lon0, lat0, graus;
      if (mundo) {
        (lon0, lat0, graus) = (-180, 90, 180);
      } else {
        final p = n.split('_').map(int.parse).toList();
        (lon0, lat0, graus) = (p[0] * 10.0 - 180, 90 - p[1] * 10.0, 10);
        // Enquanto este não chega, serve o mapa do mundo, mais grosseiro, para não ficar um buraco.
        if (im == null && com == null) {
          im = _tem('mundo', cores);
          mundo = true;
        }
      }
      if (im == null) continue;
      final passo = graus > 10 ? 3.0 : .5, larg = graus > 10 ? 360.0 : 10.0;
      final reduz = mundo ? 1.0 : im.width / (_lado + 2 * _margem);
      final escala = mundo ? im.height / 180 : _lado / 10.0 * reduz, borda = mundo ? 0.0 : _margem * reduz;
      // Onde começa este quadrado dentro da imagem.
      final esq = mundo ? (lon0 + 180) * escala : borda, topo = mundo ? 90.0 : lat0;
      final a = px(lon0), b = px(lon0 + larg);
      for (var i = 0, n = (graus / passo).round(); i < n; i++) {
        final cima = (lat0 - i * passo).clamp(-84.0, 84.0), baixo = (lat0 - (i + 1) * passo).clamp(-84.0, 84.0);
        final va = vert(cima), vb = vert(baixo);
        if (cima == baixo || vb < y0 || va > y1) continue;
        c.drawImageRect(im, ui.Rect.fromLTRB(esq, (topo - cima) * escala + borda, esq + larg * escala, (topo - baixo) * escala + borda),
            ui.Rect.fromLTRB(a, py(va), b, py(vb)), tinta);
      }
    }
    if (forca < 1) c.restore();
  }
}
