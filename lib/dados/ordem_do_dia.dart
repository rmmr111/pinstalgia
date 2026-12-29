import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'especie.dart';
import 'lar.dart';
import 'modelos.dart';

/// Uma ordem em que se anda menos.
class OrdemMelhor {
  OrdemMelhor(this.paragens, this.poupa);
  final List<Paragem> paragens;

  /// Quilómetros a menos, já com as voltas das ruas.
  final double poupa;
}

/// Para não voltar a propor o que a pessoa recusou, enquanto o dia tiver os mesmos sítios por esta ordem.
String chaveDaOrdem(Dia d) => 'ordem|${[for (final p in d.paragens) p.id].join('|')}';

final _feitas = <String, OrdemMelhor?>{};

/// Num plano, a ordem dos sítios de um dia em que se anda menos. Nulo quando não vale a pena mexer.
/// A casa, os aeroportos e o que tem hora marcada não saem do lugar.
OrdemMelhor? melhorOrdem(Viagem v, int dia, Lugares? l) {
  final d = v.dias[dia], p = d.paragens;
  if (v.memoria() || v.exemplo || p.length < 3 || p.length > 13 || d.desenhos.isNotEmpty || v.escondidos.contains(chaveDaOrdem(d))) return null;
  bool presa(Paragem x) => x.hora.isNotEmpty || ePonta(x) || !visita(x, l);
  final livres = [for (var i = 0; i < p.length; i++) if (!presa(p[i])) i];
  if (livres.length < 2) return null;
  // Com um avião ou um comboio pelo meio, a ordem não é só uma questão de distância.
  for (var i = 0; i + 1 < p.length; i++) {
    if (!presa(p[i]) && !presa(p[i + 1]) && p[i].seguinte != Transporte.pe && p[i].seguinte.via != Transporte.carro) return null;
  }
  Coord? cama(int i) => switch (v.dormida(i)) { final a? when !a.bordo => a.coord, _ => null };
  final de = d.semVolta || presa(p.first) ? null : cama(dia - 1), ate = d.semVolta || presa(p.last) ? null : cama(dia);
  // Com muitos sítios a conta demora: só se refaz quando o dia muda.
  final chave = [for (final x in p) '${x.id} ${identityHashCode(x)} ${x.hora} ${x.coord.lat} ${x.coord.lon}', de?.lat, de?.lon, ate?.lat, ate?.lon].join('|');
  if (_feitas.containsKey(chave)) return _feitas[chave];
  if (_feitas.length > 80) _feitas.clear();
  return _feitas[chave] = _procura(p, livres, de, ate);
}

OrdemMelhor? _procura(List<Paragem> p, List<int> livres, Coord? de, Coord? ate) {
  double custo(List<Paragem> q) {
    var n = (de == null ? 0.0 : km(de, q.first.coord)) + (ate == null ? 0.0 : km(q.last.coord, ate));
    for (var i = 0; i + 1 < q.length; i++) {
      n += km(q[i].coord, q[i + 1].coord);
    }
    return n;
  }

  // De lugar em lugar, guarda-se o mais curto para cada conjunto de sítios já vistos e para o último deles.
  final n = livres.length;
  var agora = <(int, int), (double, List<int>)>{(0, -1): (0, const [])};
  var k = 0;
  Coord? fixo = de;
  for (var i = 0; i < p.length; i++) {
    final novo = <(int, int), (double, List<int>)>{};
    if (k >= n || livres[k] != i) {
      // Este não se mexe: só se soma a distância até ele.
      for (final e in agora.entries) {
        final antes = e.key.$2 < 0 ? fixo : p[livres[e.key.$2]].coord, c = e.value.$1 + (antes == null ? 0 : km(antes, p[i].coord));
        final chave = (e.key.$1, -1), ja = novo[chave];
        if (ja == null || c < ja.$1) novo[chave] = (c, e.value.$2);
      }
      fixo = p[i].coord;
    } else {
      for (final e in agora.entries) {
        final antes = e.key.$2 < 0 ? fixo : p[livres[e.key.$2]].coord;
        for (var x = 0; x < n; x++) {
          if (e.key.$1 & 1 << x != 0) continue;
          final c = e.value.$1 + (antes == null ? 0 : km(antes, p[livres[x]].coord)), chave = (e.key.$1 | 1 << x, x), ja = novo[chave];
          if (ja == null || c < ja.$1) novo[chave] = (c, [...e.value.$2, x]);
        }
      }
      k++;
    }
    agora = novo;
  }
  List<int>? melhor;
  var menos = double.infinity;
  for (final e in agora.entries) {
    final c = e.value.$1 + (ate == null || e.key.$2 < 0 ? 0 : km(p[livres[e.key.$2]].coord, ate));
    if (c < menos) {
      menos = c;
      melhor = e.value.$2;
    }
  }
  if (melhor == null) return null;
  final nova = [...p];
  for (var i = 0; i < n; i++) {
    nova[livres[i]] = p[livres[melhor[i]]];
  }
  final antes = custo(p), poupa = (antes - custo(nova)) * 1.25;
  // Meio quilómetro e um décimo do caminho: menos do que isso não vale a troca.
  return poupa < .5 || poupa < antes * 1.25 * .1 ? null : OrdemMelhor(nova, poupa);
}

/// Põe os sítios por esta ordem. O transporte entre dois que já estavam seguidos fica como estava.
void porOrdem(Viagem v, int dia, List<Paragem> nova) {
  final d = v.dias[dia], antes = d.paragens;
  if (nova.length != antes.length || !nova.every(antes.contains)) return;
  final seguidos = {for (var i = 0; i + 1 < antes.length; i++) (antes[i].id, antes[i + 1].id): antes[i].seguinte};
  final fim = antes.last.seguinte;
  d.paragens = [...nova];
  for (var i = 0; i + 1 < nova.length; i++) {
    final s = seguidos[(nova[i].id, nova[i + 1].id)];
    s == null ? ligar(d, i) : nova[i].seguinte = s;
  }
  nova.last.seguinte = fim;
}
