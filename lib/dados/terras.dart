import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/troco.dart';
import 'especie.dart';
import 'modelos.dart';
import 'paises.dart' show nomeDoPais;
import 'palavras.dart';
import 'passeio.dart';
import 'texto.dart';

String semPerto(String s) => s.startsWith('Perto de ') ? s.substring(9) : s;

/// Uma cidade da viagem e as paragens que lá se fizeram.
class Terra {
  Terra(this.nome, this.coord, this.paragens);
  final String nome;
  final Coord coord;
  final List<Paragem> paragens;
}

/// Junta as paragens por cidade, pela ordem em que lá se chegou. Aeroportos, portos e estações ficam de fora.
/// Uma paragem sozinha numa cidade fica com o nome que a pessoa lhe deu.
List<Terra> terrasDe(Iterable<Paragem> todas, Lugares? lugares) {
  final por = <Object, List<Paragem>>{}, cidade = <Object, Lugar>{}, l = [for (final p in todas) if (visita(p, lugares)) p];
  if (l.isEmpty && todas.isNotEmpty) return [for (final p in todas) Terra(nomeDePassagem(p.nome), p.coord, [p])];
  final cidades = {for (final p in l) p: lugares?.cidadeEm(p.coord)};
  // As terras que a pessoa nomeou, como Murano, não se metem dentro da cidade vizinha.
  final ditas = {for (final e in cidades.entries) if (e.value case final c? when simplificar(e.key.nome).contains(c.chave)) c};
  final grandes = cidades.values.nonNulls.toSet();
  for (final p in l) {
    var c = cidades[p];
    if (c != null && !ditas.contains(c)) {
      for (final g in grandes) {
        if (g.pais == c!.pais && g.gente >= c.gente * 4 && km(g.coord, p.coord) < lugares!.alcanceDe(g) * .62) c = g;
      }
    }
    final Object k = c ?? semPerto(p.nome);
    if (c != null) cidade[k] = c;
    (por[k] ??= []).add(p);
  }
  return [
    for (final e in por.entries)
      if (cidade[e.key] == null || {for (final p in e.value) semPerto(p.nome)}.length < 2 && !_soUmSitio(e.value.first, lugares))
        Terra(semPerto(e.value.first.nome), e.value.first.coord, e.value)
      else
        Terra(cidade[e.key]!.nome, cidade[e.key]!.coord, e.value)
  ];
}

/// Um monumento ou um sítio que a app criou: a cidade é que dá o nome à visita.
/// O destino para a capa. As viagens antigas ainda dizem Reino Unido.
String destinoDe(Viagem v, Lugares? l) {
  if (v.local != 'Reino Unido' || l == null) return v.local == 'Destino por definir' ? '' : v.local;
  final n = {for (final p in v.paragens) if (!p.casa) nomeDoPais(l.nacaoDe(p.coord))}.nonNulls.toList();
  return n.isEmpty || n.length > 2 ? v.local : n.join(' e ');
}

bool _soUmSitio(Paragem p, Lugares? l) => p.auto > 0 || especieDe(p, l).icone >= 0 || p.nome.startsWith('Perto de ') || RegExp(r', sítio \d+$').hasMatch(p.nome);

/// "Aeroporto de Faro?" fica "Aeroporto de Faro".
String nomeDePassagem(String s) => semPerto(s).replaceAll('?', '').trim();

/// O nome da cidade de cada paragem de uma viagem.
Map<Paragem, String> nomesDasTerras(Viagem v, Lugares? l) => {
      for (final p in v.paragens) p: nomeDePassagem(p.nome),
      for (final t in terrasDe(v.paragens, l)) for (final p in t.paragens) p: t.nome,
    };

/// "Veneza" quando o dia foi todo lá, "Florença a Veneza" quando se mudou.
String tituloPorTerras(Viagem v, Dia d, Lugares? l) {
  if (d.paragens.isEmpty) return tituloDoDia(v, d);
  final n = nomesDasTerras(v, l), contam = [for (final p in d.paragens) if (visita(p, l)) p], nomes = <String>[];
  // Um dia só de viagem diz de onde a onde.
  for (final p in contam.isEmpty ? d.paragens : contam) {
    final x = n[p] ?? p.nome;
    if (nomes.isEmpty || nomes.last != x) nomes.add(x);
  }
  if (nomes.length == 1) return nomes.first;
  return nomes.first == nomes.last ? '${nomes.first} e ${nomes[nomes.length ~/ 2]}' : '${nomes.first} a ${nomes.last}';
}

/// Uma volta dentro de uma cidade: os sítios por ordem e o caminho entre eles.
class Volta {
  Volta(this.chave, this.cidade, this.sitios, this.aPe, this.km, {this.caminhos = const [], this.dormir});

  /// A paragem ou o dia de onde veio.
  final Object chave;
  final String cidade;
  final List<(String, Coord)> sitios;
  final List<bool> aPe;
  final double km;

  /// Pelas ruas, um por troço. Vazio quando não se conhecem.
  final List<List<Coord>> caminhos;
  final Coord? dormir;

  static Volta? dePasseio(Paragem p, Lugares? l, [List<Troco> Function(Paragem, Passeio)? ruas]) {
    final x = Passeio.de(p);
    if (x == null) return null;
    final n = x.nomes(p, l), t = ruas?.call(p, x) ?? const <Troco>[];
    // Só há caminhos quando todos os troços a pé os têm.
    final caminhos = <List<Coord>>[];
    if (t.isNotEmpty) {
      var k = 0;
      for (final (i, b) in x.bocados.indexed) {
        caminhos.add(b.aPe && k < t.length ? t[k++].pontos : [x.passos[i].coord, x.passos[i + 1].coord]);
      }
    }
    return Volta(p, semPerto(p.nome), [for (final (i, s) in x.passos.indexed) (Passeio.semNome(n[i]) ? '' : n[i], s.coord)],
        [for (final b in x.bocados) b.aPe], t.isEmpty ? x.km : t.fold(0, (n, e) => n + e.km), caminhos: caminhos);
  }

  /// As paragens de um dia passado numa cidade. Nulo se não houve pelo menos duas.
  static Volta? doDia(Viagem v, int i, List<Troco> trocos, Lugares? l) {
    final d = v.dias[i];
    if (l == null || d.paragens.length < 2) return null;
    List<Paragem>? b;
    var a = <Paragem>[];
    Object? antes;
    for (final p in d.paragens) {
      final c = visita(p, l) ? l.cidadeEm(p.coord) : null;
      if (c == null || !identical(c, antes)) a = [];
      antes = c;
      if (c != null) a.add(p);
      if (b == null || a.length > b.length) b = [...a];
    }
    if (b == null || {for (final p in b) p.coord}.length < 2) return null;
    final de = d.paragens.indexOf(b.first), t = [for (var k = de; k + 1 < de + b.length && k < trocos.length; k++) trocos[k]];
    final onde = v.dormida(i) ?? v.dormida(i - 1);
    return Volta(d, l.cidadeEm(b.first.coord)!.nome, [for (final p in b) (p.nome, p.coord)], [for (final x in t) x.modo == Transporte.pe],
        t.fold(0.0, (n, x) => n + (x.modo == Transporte.pe ? x.km : 0)),
        caminhos: [for (final x in t) x.pontos],
        dormir: onde != null && !onde.bordo && identical(l.cidadeEm(onde.coord), l.cidadeEm(b.first.coord)) ? onde.coord : null);
  }

  static Volta? maior(Iterable<Volta?> l) {
    Volta? o;
    for (final x in l.nonNulls) {
      if (o == null || x.sitios.length > o.sitios.length) o = x;
    }
    return o;
  }
}
