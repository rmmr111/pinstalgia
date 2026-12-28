import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'modelos.dart';
import 'palavras.dart';

/// Um sítio dentro da cidade: fotos tiradas a poucos metros umas das outras.
class Passo {
  Passo(this.fotos, this.coord, this.inicio, this.fim);
  final List<String> fotos;
  final Coord coord;
  final DateTime inicio, fim;

  /// Chave para guardar um nome escolhido pela pessoa.
  String get chave => fotos.first;

  /// O valor guardado para este sítio, mesmo que a primeira foto já tenha saído.
  String? em(Map<String, String> m) => fotos.map((f) => m[f]).nonNulls.firstOrNull;

  /// Escreve ou, vazio, apaga.
  void poe(Map<String, String> m, String valor) {
    fotos.forEach(m.remove);
    if (valor.isNotEmpty) m[chave] = valor;
  }
}

/// Caminho entre dois passos seguidos.
class Bocado {
  Bocado(this.km, this.aPe);
  final double km;

  /// Falso quando a pressa mostra que não se foi a andar.
  final bool aPe;
}

/// O que se andou dentro de uma cidade, contado pelas fotos.
class Passeio {
  Passeio(this.passos) : bocados = [for (var i = 1; i < passos.length; i++) _entre(passos[i - 1], passos[i])];
  final List<Passo> passos;
  final List<Bocado> bocados;

  double get km => bocados.where((b) => b.aPe).fold(0, (n, b) => n + b.km);
  DateTime get inicio => passos.first.inicio;
  DateTime get fim => passos.last.fim;

  static Bocado _entre(Passo a, Passo b) {
    final d = kmReta(a.coord, b.coord), h = b.inicio.difference(a.fim).inSeconds / 3600;
    return Bocado(d * 1.25, d < .4 || h > 0 && d / h <= 6.5);
  }

  static double kmReta(Coord a, Coord b) => kmEntre(a.lat, a.lon, b.lat, b.lon);

  /// Nulo quando não há pelo menos dois sítios diferentes.
  static Passeio? de(Paragem p, {double raio = .15}) {
    final l = [
      for (final f in p.fotos)
        if (p.tiradas[f] case final t?) if (t.coord != null) (f, t.coord!, t.quando)
    ]..sort((a, b) => a.$3.compareTo(b.$3));
    final o = <List<(String, Coord, DateTime)>>[];
    Coord centro(List<(String, Coord, DateTime)> g) => Coord(
        g.fold(0.0, (n, e) => n + e.$2.lat) / g.length, g.fold(0.0, (n, e) => n + e.$2.lon) / g.length);
    for (final f in l) {
      if (o.isNotEmpty && kmReta(centro(o.last), f.$2) < raio) {
        o.last.add(f);
      } else {
        o.add([f]);
      }
    }
    if (o.length < 2) return null;
    return Passeio([for (final g in o) Passo([for (final e in g) e.$1], centro(g), g.first.$3, g.last.$3)]);
  }

  /// Nome de cada passo: o que a pessoa deu, o monumento ao lado ou "Sítio 2".
  List<String> nomes(Paragem p, Lugares? l) {
    final o = <String>[];
    for (final (i, x) in passos.indexed) {
      final m = l?.monumentoPerto(x.coord);
      final meu = x.em(p.nomes), n = meu ?? (m == null ? '' : kmReta(m.coord, x.coord) < .25 ? m.nome : 'Perto de ${m.nome}');
      o.add(n.isEmpty || meu == null && o.contains(n) ? 'Sítio ${i + 1}' : n);
    }
    return o;
  }

  static bool semNome(String n) => RegExp(r'^Sítio \d+$').hasMatch(n);

  /// "10:05 às 13:40, cerca de 3,4 km a pé em 5 sítios"
  String get resumo => [
        '${horas(inicio)} às ${horas(fim)}',
        '${km < .05 ? '' : 'cerca de ${quilometros(km)} a pé em '}${conta(passos.length, 'sítio', 'sítios')}',
      ].join(', ');
}

String horas(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Quilómetros a pé dentro das cidades.
double kmDePasseio(Iterable<Paragem> l) => l.fold(0, (n, p) => n + (Passeio.de(p)?.km ?? 0));

/// Tira uma foto sem perder o que se escreveu sobre o sítio dela.
void tirarFoto(Paragem p, String f) {
  final antes = Passeio.de(p)?.passos ?? const <Passo>[];
  final textos = [for (final x in antes) (x.fotos.where((g) => g != f).firstOrNull, x.em(p.nomes), x.em(p.notas))];
  p.fotos.remove(f);
  if (antes.isEmpty) return;
  p.nomes.clear();
  p.notas.clear();
  for (final (chave, nome, nota) in textos) {
    if (nome != null) p.nomes[chave ?? f] = nome;
    if (nota != null) p.notas[chave ?? f] = nota;
  }
  recolherNotas(p);
}

/// Notas de sítios que deixaram de aparecer passam para o texto da cidade. Nada do que se escreveu se perde.
void recolherNotas(Paragem p) {
  if (p.notas.isEmpty) return;
  final vivas = {for (final x in Passeio.de(p)?.passos ?? const <Passo>[]) ...x.fotos};
  for (final k in [for (final k in p.notas.keys) if (!vivas.contains(k)) k]) {
    final nome = p.nomes[k], nota = p.notas.remove(k)!;
    p.texto = [p.texto, nome == null ? nota : '$nome. $nota'].where((s) => s.isNotEmpty).join('\n\n');
  }
}
