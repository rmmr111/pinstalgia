import 'package:flutter/foundation.dart';

import '../mapa/geo.dart';

enum EstadoGps { desligado, procura, pronto, recusado, semServico }

class Posicao {
  const Posicao(this.coord, this.erro, this.hora);
  final Coord coord;

  /// Margem de erro em metros.
  final double erro;
  final DateTime hora;
}

/// A posição do telemóvel, só enquanto a pessoa a pede e só dentro da app.
class Gps extends ChangeNotifier {
  Gps._();
  static final eu = Gps._();
  EstadoGps estado = EstadoGps.desligado;
  Posicao? posicao;

  void muda(EstadoGps e) {
    estado = e;
    if (e != EstadoGps.pronto && e != EstadoGps.procura) posicao = null;
    notifyListeners();
  }

  /// Fica com a leitura nova se for mais certa, ou se a que tem já for antiga.
  static bool melhor(Posicao? tem, Posicao nova) =>
      tem == null ||
      nova.hora.isAfter(tem.hora.subtract(const Duration(seconds: 1))) &&
          (nova.erro <= tem.erro * 1.5 || nova.hora.difference(tem.hora).inSeconds > 12);

  void recebe(Posicao p) {
    if (estado != EstadoGps.procura && estado != EstadoGps.pronto) return;
    if (!melhor(posicao, p)) return;
    posicao = p;
    estado = EstadoGps.pronto;
    notifyListeners();
  }
}
