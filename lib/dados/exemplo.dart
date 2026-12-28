import '../mapa/geo.dart';
import 'modelos.dart';

/// Viagem de demonstração, só quando a pessoa a pede.
Viagem viagemDeExemplo() {
  const pe = Transporte.pe, carro = Transporte.carro;
  Paragem p(String n, double a, double o, String h, String plano, [Transporte t = pe]) =>
      Paragem(n, Coord(a, o), hora: h, plano: plano, seguinte: t);
  final h = DateTime.now();
  return Viagem(
    'Costa Vicentina',
    DateTime(h.year + 1, 6, 12),
    [
      Dia([
        p('Setúbal', 38.522, -8.893, '09:30', 'Atravessar o Sado sem pressa.', carro),
        p('Comporta', 38.381, -8.786, '11:00', 'Almoço ao pé dos arrozais.', carro),
        p('Porto Covo', 37.852, -8.79, '16:00', 'Entrada na casa e volta ao largo.'),
      ]),
      Dia([
        p('Porto Covo', 37.852, -8.79, '08:00', 'Pequeno-almoço no largo e saída pela praia.'),
        p('Praia do Malhão', 37.785, -8.8, '11:30', 'Parar uma hora só para olhar para o mar.'),
        p('Vila Nova de Milfontes', 37.725, -8.785, '16:00', 'Ver o pôr do sol no farol.'),
      ]),
      Dia([
        p('Vila Nova de Milfontes', 37.725, -8.785, '08:30', 'Atravessar a foz de barco.'),
        p('Almograve', 37.653, -8.792, '14:00', 'Banho na praia antes do jantar.'),
      ]),
      Dia([
        p('Almograve', 37.653, -8.792, '08:00', 'Sair cedo, é o dia mais longo.'),
        p('Cabo Sardão', 37.598, -8.812, '11:00', 'Ver as cegonhas nas falésias.'),
        p('Zambujeira do Mar', 37.525, -8.785, '16:30', 'Jantar de peixe.'),
      ]),
      Dia([
        p('Zambujeira do Mar', 37.525, -8.785, '10:00', '', carro),
        p('Aljezur', 37.319, -8.803, '11:30', 'Subir ao castelo.', carro),
        p('Sagres', 37.008, -8.94, '18:00', 'Último pôr do sol no cabo.'),
      ]),
    ],
    exemplo: true,
    local: 'Portugal',
    pontos: [
      Ponto('Pôr do sol no farol', const Coord(37.7195, -8.792), 0, favorito: true, nota: 'Chegar meia hora antes.'),
      Ponto('Encher as garrafas', const Coord(37.822, -8.77), 5, nota: 'Não há mais água até à chegada.'),
      Ponto('Castelo de Aljezur', const Coord(37.316, -8.804), 11, favorito: true),
    ],
  );
}
