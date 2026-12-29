import '../mapa/geo.dart';
import 'especie.dart';
import 'lar.dart';
import 'modelos.dart';

/// Um lugar no percurso: o dia, a posição e a paragem que fica antes.
class Lugarzinho {
  const Lugarzinho(this.dia, this.onde, this.depoisDe);
  final int dia, onde;
  final Paragem? depoisDe;
}

/// O dia que passa mais perto de um sítio. Nulo se nenhum passar a menos de [ate] quilómetros.
int? diaMaisPerto(Viagem v, Coord c, {double ate = 60}) {
  int? o;
  var m = ate;
  for (final (i, d) in v.dias.indexed) {
    for (final p in d.paragens) {
      if (ePonta(p)) continue;
      final k = km(p.coord, c);
      if (k < m) {
        m = k;
        o = i;
      }
    }
  }
  return o;
}

/// Onde entra um sítio num dia: pela hora, se houver, ou onde obriga a andar menos.
/// Não se mete no meio de um voo, de um comboio, de um barco ou de um funicular.
Lugarzinho melhorLugar(Viagem v, int dia, Coord c, {String hora = ''}) {
  final l = v.dias[dia].paragens, de = dia == 0 && l.isNotEmpty && ePonta(l.first) ? 1 : 0, ate = fimDoDia(v, dia);
  if (ate <= de) return Lugarzinho(dia, ate < de ? de.clamp(0, l.length) : ate, null);
  Lugarzinho em(int i) => Lugarzinho(dia, i, i > de ? l[i - 1] : null);
  bool abre(int i) => i <= 0 || i >= l.length || const {Transporte.pe, Transporte.carro}.contains(l[i - 1].seguinte.via);
  if (hora.isNotEmpty) {
    var i = -1;
    for (var k = de; k < ate; k++) {
      if (l[k].hora.isNotEmpty && l[k].hora.compareTo(hora) <= 0) i = k + 1;
    }
    if (i >= 0) return em(i);
    if (l.skip(de).take(ate - de).any((p) => p.hora.isNotEmpty)) return em(de);
  }
  var melhor = ate, custo = double.infinity;
  for (var i = de; i <= ate; i++) {
    if (!abre(i)) continue;
    final a = i > 0 ? l[i - 1].coord : null, b = i < l.length ? l[i].coord : null;
    final k = a == null
        ? km(c, b!)
        : b == null
            ? km(a, c)
            : km(a, c) + km(c, b) - km(a, b);
    // Em caso de empate, fica para o fim.
    if (k <= custo + 1e-9) {
      custo = k;
      melhor = i;
    }
  }
  return em(melhor);
}

/// Junta uma paragem ao dia que lhe fica mais perto, sem dar voltas.
Lugarzinho juntarAoTrajeto(Viagem v, Paragem p, int dia) {
  final x = melhorLugar(v, dia, p.coord, hora: p.hora);
  juntarAoDia(v, dia, p, onde: x.onde);
  return x;
}

/// Liga um ponto solto ao percurso. Nulo se nenhum dia passar por perto.
Lugarzinho? ligarPonto(Viagem v, Ponto q, {int? dia}) {
  final d = dia ?? diaMaisPerto(v, q.coord) ?? (v.dias.length == 1 ? 0 : null);
  if (d == null) return null;
  v.pontos.removeWhere((x) => x.id == q.id);
  return juntarAoTrajeto(v, paragemDoPonto(q, memoria: v.memoria()), d);
}

/// "no dia 2, depois de La Giralda"
String ondeEntrou(Viagem v, Lugarzinho x) => [
      if (v.dias.length > 1) 'no dia ${x.dia + 1}' else 'no percurso',
      if (x.depoisDe case final p? when !ePonta(p)) 'depois de ${p.nome}',
    ].join(', ');
