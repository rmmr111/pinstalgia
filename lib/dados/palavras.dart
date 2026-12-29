import 'modelos.dart';

const _meses = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro',
  'dezembro', //
];
const _semana = ['Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira', 'Sexta-feira', 'Sábado', 'Domingo'];

String mes(DateTime d) => _meses[d.month - 1];
String diaCurto(DateTime d) => _semana[d.weekday - 1].substring(0, 3);
String conta(int n, String um, String varios) => '$n ${n == 1 ? um : varios}';
/// "25 dez 2026", para caber em campos estreitos.
String dataCurta(DateTime d) => '${d.day} ${mes(d).substring(0, 3)} ${d.year}';
String dataLonga(DateTime d) => '${d.day} de ${mes(d)} de ${d.year}';

/// "12 a 16 de junho de 2027"
///
/// Sem [ano], quando ele já está escrito por cima: "12 a 16 de junho".
String periodo(Viagem v, {bool ano = true}) {
  final a = v.data(0), b = v.data(v.dias.length - 1);
  if (!ano) {
    if (v.semDatas) return mes(a);
    final fim = '${b.day} de ${mes(b)}';
    if (v.dias.length < 2) return fim;
    return '${a.month == b.month && a.year == b.year ? a.day : '${a.day} de ${mes(a)}'} a $fim';
  }
  if (v.semDatas) return '${mes(a)} de ${a.year}';
  if (v.dias.length < 2) return dataLonga(a);
  if (a.year != b.year) return '${dataLonga(a)} a ${dataLonga(b)}';
  return '${a.month == b.month ? a.day : '${a.day} de ${mes(a)}'} a ${dataLonga(b)}';
}

String nomeDoDia(Viagem v, int i) =>
    v.semDatas ? 'Momentos' : '${_semana[v.data(i).weekday - 1]}, ${v.data(i).day} de ${mes(v.data(i))}';

String tituloDoDia(Viagem v, Dia d) => switch (d.paragens.length) {
      0 when noMar(v, v.dias.indexOf(d)) => 'Dia no mar',
      0 when aCaminho(v, v.dias.indexOf(d)) => 'Dia a caminho',
      0 => v.memoria() ? (d.texto.isEmpty ? 'Dia sem memórias' : 'Dia sem sítios') : 'Dia por planear',
      1 => d.paragens.first.nome,
      _ => '${d.paragens.first.nome} a ${d.paragens.last.nome}',
    };

/// Acorda-se ou dorme-se num navio.
bool noMar(Viagem v, int i) => (v.dormida(i)?.meio?.noMar ?? false) || (v.dormida(i - 1)?.meio?.noMar ?? false);

/// Um dia inteiro num comboio, num avião ou num autocarro: acorda-se e volta-se a dormir lá.
bool aCaminho(Viagem v, int i) => !noMar(v, i) && (v.dormida(i)?.bordo ?? false) && (v.dormida(i - 1)?.bordo ?? false);

String quilometros(double km, {bool cerca = false}) {
  final String n;
  if (km < 10 && (km * 10).round() % 10 != 0) {
    n = km.toStringAsFixed(1).replaceAll('.', ',');
  } else {
    n = km.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '\u00a0');
  }
  return '${cerca ? '≈ ' : ''}$n km';
}

/// "350 m" ou "1,2 km".
String distancia(double km) => km < .95 ? '${((km * 20).round() * 50).clamp(50, 950)} m' : quilometros(km);

/// Resumo de um dia de memórias: fotos e começo do texto.
String resumoDoDia(Dia d) {
  final f = d.paragens.fold(0, (n, p) => n + p.fotos.length);
  final t = [d.texto, for (final p in d.paragens) p.texto].firstWhere((t) => t.isNotEmpty, orElse: () => '');
  final curto = t.runes.length > 46 ? '${String.fromCharCodes(t.runes.take(44)).trimRight()}…' : t;
  return [if (f > 0) conta(f, 'foto', 'fotos'), if (curto.isNotEmpty) curto].join('. ');
}
