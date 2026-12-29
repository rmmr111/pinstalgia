import '../mapa/atlas.dart';
import '../mapa/troco.dart';
import 'especie.dart';
import 'modelos.dart';
import 'palavras.dart';

const _como = {
  Transporte.pe: 'a pé',
  Transporte.carro: 'de carro',
  Transporte.autocarro: 'de autocarro',
  Transporte.comboio: 'de comboio',
  Transporte.aviao: 'de avião',
  Transporte.barco: 'de barco',
  Transporte.cruzeiro: 'de cruzeiro',
  Transporte.funicular: 'de funicular',
};

/// "6 km a pé, 15 km de carro". Do que mais se andou para o que menos se andou, com o "a pé" à frente.
String percorrido(Iterable<Troco> l) {
  final por = <Transporte, double>{};
  for (final t in l) {
    por[t.modo] = (por[t.modo] ?? 0) + t.km;
  }
  final ordem = por.entries.where((e) => e.value >= .1).toList()
    ..sort((a, b) => a.key == Transporte.pe ? -1 : b.key == Transporte.pe ? 1 : b.value.compareTo(a.value));
  return [for (final e in ordem) '${quilometros(e.value)} ${_como[e.key]}'].join(', ');
}

/// O que se andou de cada maneira: o transporte, os quilómetros e os minutos. A pé vem à frente.
List<(Transporte, double, double)> andadoPorTransporte(Iterable<Troco> l) {
  final km = <Transporte, double>{}, minutos = <Transporte, double>{};
  for (final t in l) {
    km[t.modo] = (km[t.modo] ?? 0) + t.km;
    minutos[t.modo] = (minutos[t.modo] ?? 0) + minutosDe(t.modo, t.km);
  }
  return [for (final e in km.entries) if (e.value >= .1) (e.key, e.value, minutos[e.key]!)]
    ..sort((a, b) => a.$1 == Transporte.pe ? -1 : b.$1 == Transporte.pe ? 1 : b.$2.compareTo(a.$2));
}

/// "das 10:05 às 18:40", pelas horas dos sítios e das fotos. Vazio quando não se sabe.
String horasDoDia(Dia d) {
  final l = <String>[
    for (final p in d.paragens) ...[
      if (p.hora.isNotEmpty) p.hora,
      for (final f in p.fotos)
        if (p.tiradas[f] case final t?) '${t.quando.hour.toString().padLeft(2, '0')}:${t.quando.minute.toString().padLeft(2, '0')}',
    ]
  ]..sort();
  if (l.length < 2 || l.first == l.last) return '';
  return 'das ${l.first} às ${l.last}';
}

/// "3 dias, 9 sítios, 42 km, 14 a pé"
String totalDaViagem(Viagem v, Iterable<Troco> todos, int Function(Dia) sitios) {
  final total = todos.fold(0.0, (n, t) => n + t.km), aPe = todos.where((t) => t.modo == Transporte.pe).fold(0.0, (n, t) => n + t.km);
  final n = v.dias.fold(0, (n, d) => n + sitios(d));
  return [
    if (!v.semDatas) conta(v.dias.length, 'dia', 'dias'),
    if (n > 0) conta(n, 'sítio', 'sítios'),
    if (total >= .1 && total - aPe < .1) '${quilometros(total)} a pé' else if (total >= .1) quilometros(total),
    if (aPe >= .1 && total - aPe >= .1) '${quilometros(aPe)} a pé',
  ].join(', ');
}

/// Quantos sítios se visitaram num dia. A casa, os aeroportos e as estações não contam.
int sitiosDoDia(Dia d, Lugares? lugares) => d.paragens.where((p) => visita(p, lugares)).length;

/// Quanto se demora, mais ou menos, em minutos. Sem trânsito nem esperas.
double minutosDe(Transporte t, double km) => switch (t) {
      Transporte.pe => km / 4.8 * 60,
      // Na cidade anda-se devagar. Quanto maior o caminho, mais estrada rápida leva.
      Transporte.carro => (km < 5 ? km / 24 : km < 30 ? 5 / 24 + (km - 5) / 50 : 5 / 24 + 25 / 50 + (km - 30) / 88) * 60,
      // Com paragens pelo meio.
      Transporte.autocarro => minutosDe(Transporte.carro, km) * 1.25,
      Transporte.comboio => (km < 30 ? km / 45 : 30 / 45 + (km - 30) / 105) * 60,
      Transporte.aviao => km / 780 * 60 + 25,
      Transporte.barco => km / 28 * 60,
      Transporte.cruzeiro => km / 33 * 60,
      Transporte.funicular => km / 14 * 60,
    };

/// "15 min", "1 h 20" ou "2 dias".
String duracao(double minutos) {
  final n = minutos < 12 ? minutos.round().clamp(1, 12) : (minutos / 5).round() * 5;
  if (n < 60) return '$n min';
  if (n >= 2880) return '${(n / 1440).round()} dias';
  final h = n ~/ 60, m = n % 60;
  return h >= 10 || m == 0 ? '${(n / 60).round()} h' : '$h h ${m.toString().padLeft(2, '0')}';
}

/// "1,2 km, 15 min"
String distanciaETempo(Troco t) => '${distancia(t.km)}, ${duracao(minutosDe(t.modo, t.km))}';
