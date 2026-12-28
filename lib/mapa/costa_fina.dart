import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'geo.dart';
import 'quadro_costa.dart';

/// Costa, lagos e ribeiros ao pormenor. Só se abre o que está à vista.
class CostaFina extends ChangeNotifier {
  CostaFina._();
  static final eu = CostaFina._();

  /// A partir desta aproximação vale a pena.
  static const desde = 110.0;
  static const _maximo = 6;
  final _prontos = <String, QuadroDeCosta?>{}, _pedidos = <String, Future<QuadroDeCosta?>>{};

  static QuadroDeCosta _ler((Uint8List, int, int) x) => QuadroDeCosta.ler(Uint8List.fromList(gzip.decode(x.$1)), x.$2, x.$3);

  Future<QuadroDeCosta?> _abrir(String n) => _pedidos[n] ??= () async {
        await Future<void>.value(); QuadroDeCosta? q;
        try {
          final d = await rootBundle.load('assets/costa/$n.gz'), p = n.split('_').map(int.parse).toList();
          q = await compute(_ler, (d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes), p[0], p[1]));
        } catch (_) {
          // Em pleno mar não há quadro.
        }
        _prontos[n] = q;
        while (_prontos.length > 20) {
          _prontos.remove(_prontos.keys.first);
        }
        _pedidos.remove(n);
        notifyListeners();
        return q;
      }();

  static List<String> _nomes(double x0, double y0, double x1, double y1) => [
        for (var i = (x0 / 10).floor(); i <= (x1 / 10).floor(); i++)
          for (var j = (latDe(y1) / 10).floor(); j <= (latDe(y0) / 10).floor(); j++) '${i * 10}_${j * 10}'
      ];

  /// Os quadros à vista, ou nulo enquanto algum não estiver aberto.
  List<QuadroDeCosta>? aVista(double x0, double y0, double x1, double y1) {
    final l = _nomes(x0, y0, x1, y1), o = <QuadroDeCosta>[];
    if (l.length > _maximo) return null;
    var faltam = false;
    for (final n in l) {
      if (!_prontos.containsKey(n)) {
        faltam = true;
        _abrir(n);
        continue;
      }
      final q = _prontos.remove(n);
      _prontos[n] = q;
      if (q != null) o.add(q);
    }
    return faltam ? null : o;
  }

  Future<List<QuadroDeCosta>?> garantir(double x0, double y0, double x1, double y1) async {
    final l = _nomes(x0, y0, x1, y1);
    if (l.length > _maximo) return null;
    return [for (final n in l) if ((_prontos.containsKey(n) ? _prontos[n] : await _abrir(n)) case final q?) q];
  }
}
