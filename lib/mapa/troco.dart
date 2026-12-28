import 'dart:typed_data';

import '../dados/modelos.dart';
import 'geo.dart';

/// Caminho entre duas paragens, já com os quilómetros.
class Troco {
  Troco(this.a, this.b, this.modo, this.pontos, this.km, {this.cerca = false, this.espera = false, this.desenhado = false, this.nota = ''});
  final Paragem a, b;
  final Transporte modo;
  final List<Coord> pontos;
  final double km;

  /// Distância calculada pela app, e não medida.
  final bool cerca;

  /// A rota verdadeira ainda está a ser calculada.
  final bool espera;

  /// Feito à mão pela pessoa.
  final bool desenhado;
  final String nota;
}

/// Estradas de um quadrado do mapa: longitude e vertical, aos pares.
class Quadro {
  Quadro(this.grandes, this.outras);
  final Float32List grandes, outras;
}
