import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'especie.dart';
import 'fotos_por_dia.dart';
import 'lar.dart';
import 'modelos.dart';
import 'reconhecer.dart';

/// Quando e onde se esteve, tirado de uma foto que não fica guardada.
class Momento {
  const Momento(this.quando, this.coord);
  final DateTime quando;
  final Coord coord;
}

/// Uma linha da lista a aceitar.
class Passo {
  Passo(this.chave, this.p, this.dia, this.hora, this.fotos, {this.novo = false});

  /// Reconhece o sítio de uma vez para a outra, quando a lista se refaz.
  final String chave;
  final Paragem p;
  final int dia;
  final String hora;
  final int fotos;
  final bool novo;

  /// O que muda num sítio que já lá estava. [deDia] é -1 se não tinha dia.
  int? deDia;
  bool outraOrdem = false, outraHora = false;

  /// Monumentos ao pé de um sítio novo, e se vale a pena perguntar.
  List<Candidato> outros = const [];
  bool duvida = false;
  bool get muda => novo || deDia != null || outraOrdem || outraHora;
}

/// O itinerário corrigido pelas fotos. A viagem verdadeira só muda quando se aceita.
class LinhaDoTempo {
  LinhaDoTempo(this.viagem, this.dias, this.foraDasDatas);
  final Viagem viagem;
  final List<List<Passo>> dias;
  final int foraDasDatas;
  int get mudancas => dias.fold(0, (n, d) => n + d.where((p) => p.muda).length);
}

String _hora(DateTime q) => '${q.hour.toString().padLeft(2, '0')}:${q.minute.toString().padLeft(2, '0')}';
int _minutos(String h) => (int.tryParse(h.split(':').first) ?? 0) * 60 + (int.tryParse(h.split(':').last) ?? 0);

/// Refaz a linha temporal com a hora e o local das fotos. [sem] são os sítios que a pessoa não quer
/// mudar ou juntar, e [nomes] os que ela corrigiu.
LinhaDoTempo linhaDoTempo(Viagem v0, List<Momento> momentos, Lugares l, {Set<String> sem = const {}, Map<String, String> nomes = const {}}) {
  final v = v0.copia(), dias = v.dias, base = DateTime.utc(v.inicio.year, v.inicio.month, v.inicio.day);
  int diaDe(DateTime q) => v.semDatas ? 0 : DateTime.utc(q.year, q.month, q.day).difference(base).inDays;
  final antes = {for (final (i, d) in v0.dias.indexed) for (final (k, p) in d.paragens.indexed) p.id: (i, k, p.hora)};
  final dentro = [for (final m in momentos) if (diaDe(m.quando) >= 0 && diaDe(m.quando) < dias.length) m];
  // Fotos tiradas em casa ou no alojamento não são visitas.
  final lares = [for (final p in v.paragens) if (p.casa) p.coord, if (v.casa case final c?) c.$2];
  final camas = [for (final a in v.alojamentos) if (!a.bordo) a.coord];
  final uteis = [for (final m in dentro) if (!lares.any((c) => km(c, m.coord) < 1) && !camas.any((c) => km(c, m.coord) < .08)) m];

  final plano = planearFotos(v, [for (final (i, m) in uteis.indexed) FotoLida('m$i', m.quando, m.coord)], l);
  // Em cada dia, a primeira foto de cada sítio.
  final vistos = <Paragem, (int, DateTime, int)>{};
  void ve(Paragem p, int dia, DateTime q, [int n = 1]) {
    final x = vistos[p];
    vistos[p] = x == null ? (dia, q, n) : (dia, q.isBefore(x.$2) ? q : x.$2, x.$3 + n);
  }

  for (final (p, f) in plano.ficam) {
    if (!sem.contains(p.id)) ve(p, diaDe(f.quando), f.quando);
  }
  final novas = <Paragem, String>{}, entraram = <Paragem>{};
  final fotografados = {for (final (p, _) in plano.ficam) p};
  for (final s in plano.novos) {
    final c = s.coord;
    // O mesmo sítio pode estar noutro dia, ou à espera sem dia: muda-se, não se repete.
    bool mesmo(String nome, Coord q) => km(q, c) < (l.cidadeEm(c) == null ? 1 : .2) || s.auto == 2 && nome == s.nome && km(q, c) < 1;
    final embarque = dias[s.dia].paragens.where((p) => !p.casa && especieDe(p, l).passagem && km(p.coord, c) < 2.5).firstOrNull;
    if (embarque != null) {
      if (!sem.contains(embarque.id)) ve(embarque, s.dia, s.inicio, s.fotos.length);
      continue;
    }
    final outro = v.semDatas
        ? null
        : [
            for (final (i, d) in dias.indexed)
              if (i != s.dia)
                for (final p in d.paragens)
                  if (!p.casa && !ePonta(p) && p.fotos.isEmpty && !fotografados.contains(p) && !vistos.containsKey(p) && !soACidade(p, l) && mesmo(p.nome, p.coord)) p
          ].firstOrNull;
    if (outro != null) {
      if (sem.contains(outro.id)) continue;
      final de = dias.firstWhere((d) => d.paragens.contains(outro)), k = de.paragens.indexOf(outro);
      de.paragens.removeAt(k);
      ligar(de, k - 1);
      dias[s.dia].paragens.insert(fimDoDia(v, s.dia), outro);
      ve(outro, s.dia, s.inicio, s.fotos.length);
      entraram.add(outro);
      continue;
    }
    final ponto = v.pontos.where((p) => p.id == s.ponto?.id || mesmo(p.nome, p.coord)).firstOrNull;
    final chave = ponto?.id ?? 'novo ${s.dia} ${c.lat.toStringAsFixed(4)} ${c.lon.toStringAsFixed(4)}';
    final Paragem p;
    if (ponto != null) {
      p = paragemDoPonto(ponto, memoria: v.memoria());
      sem.contains(chave) ? _deFora[p] = true : v.pontos.remove(ponto);
    } else {
      p = Paragem(nomes[chave] ?? s.nome, c)..auto = nomes.containsKey(chave) ? 0 : s.auto;
      novas[p] = chave;
      // Fica na lista, por marcar, para se poder voltar atrás.
      if (sem.contains(chave)) _deFora[p] = true;
      if (!nomes.containsKey(chave)) _duvidas[p] = s;
    }
    dias[s.dia].paragens.insert(fimDoDia(v, s.dia), p);
    ve(p, s.dia, s.inicio, s.fotos.length);
    if (ponto != null) _doPonto[p] = chave;
    entraram.add(p);
  }

  // A hora escrita à mão fica, se bater certo com a primeira foto.
  if (!v.semDatas) {
    vistos.forEach((p, x) {
      final h = _hora(x.$2), d = p.hora.isEmpty ? 999 : _minutos(h) - _minutos(p.hora);
      if (d < 0 || d > 90) p.hora = h;
    });
  }
  for (final (i, d) in dias.indexed) {
    _ordena(v, i, d, {for (final e in vistos.entries) if (e.value.$1 == i) e.key: e.value.$2}, entraram);
  }

  final lista = <List<Passo>>[];
  for (final (i, d) in dias.indexed) {
    final passos = <Passo>[], velhos = <(int, Passo)>[];
    for (final p in d.paragens) {
      final x = vistos[p], a = antes[p.id], q = Passo(novas[p] ?? _doPonto[p] ?? p.id, p, i, p.hora, x?.$3 ?? 0, novo: novas.containsKey(p));
      if (_duvidas[p] case final s?) {
        q
          ..outros = s.outros
          ..duvida = s.duvida;
      }
      if (a == null) {
        if (!q.novo) q.deDia = -1;
      } else if (a.$1 != i) {
        q.deDia = a.$1;
      } else {
        velhos.add((a.$2, q));
        q.outraHora = a.$3 != p.hora;
      }
      passos.add(q);
    }
    final certos = _maiorSequencia([for (final e in velhos) e.$1]);
    for (final (k, e) in velhos.indexed) {
      e.$2.outraOrdem = !certos.contains(k);
    }
    lista.add(passos);
    // O que se recusou aparece na lista, mas não entra.
    for (final p in [for (final p in d.paragens) if (_deFora[p] == true) p]) {
      final k = d.paragens.indexOf(p);
      d.paragens.removeAt(k);
      ligar(d, k - 1);
    }
  }
  return LinhaDoTempo(v, lista, momentos.length - dentro.length);
}

final _duvidas = Expando<SitioDasFotos>(), _deFora = Expando<bool>(), _doPonto = Expando<String>();

/// Põe o dia pela hora. Quem não tem hora vai atrás de quem já o antecedia, e as pontas não saem do sítio.
void _ordena(Viagem v, int dia, Dia d, Map<Paragem, DateTime> quando, Set<Paragem> entraram) {
  final l = d.paragens, velhos = {for (var k = 0; k + 1 < l.length; k++) l[k]: (l[k + 1], l[k].seguinte)};
  bool fixo(Paragem p) => p.casa || !quando.containsKey(p) && p.passagem == true;
  var a = 0, b = l.length;
  while (a < b && fixo(l[a])) {
    a++;
  }
  while (b > a && fixo(l[b - 1])) {
    b--;
  }
  final cabeca = <Paragem>[], grupos = <(int, int, List<Paragem>)>[];
  for (final p in l.sublist(a, b)) {
    final q = quando[p], t = q != null ? q.hour * 60 + q.minute : p.hora.isNotEmpty ? _minutos(p.hora) : null;
    if (v.semDatas && q != null) {
      grupos.add((q.millisecondsSinceEpoch ~/ 60000, grupos.length, [p]));
    } else if (t != null && !v.semDatas) {
      grupos.add((t, grupos.length, [p]));
    } else {
      (grupos.isEmpty ? cabeca : grupos.last.$3).add(p);
    }
  }
  grupos.sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2));
  d.paragens = [...l.take(a), ...cabeca, for (final g in grupos) ...g.$3, ...l.skip(b)];
  // Só se volta a escolher o transporte onde os vizinhos mudaram.
  for (var k = 0; k + 1 < d.paragens.length; k++) {
    final p = d.paragens[k], x = velhos[p];
    if (x != null && identical(x.$1, d.paragens[k + 1]) && !entraram.contains(p) && !entraram.contains(x.$1)) {
      p.seguinte = x.$2;
    } else {
      ligar(d, k);
    }
  }
}

/// As posições que já estavam por ordem: as outras é que mudaram de lugar.
Set<int> _maiorSequencia(List<int> l) {
  if (l.isEmpty) return const {};
  final n = List.filled(l.length, 1), de = List.filled(l.length, -1);
  var fim = 0;
  for (var i = 0; i < l.length; i++) {
    for (var j = 0; j < i; j++) {
      if (l[j] < l[i] && n[j] + 1 > n[i]) {
        n[i] = n[j] + 1;
        de[i] = j;
      }
    }
    if (n[i] > n[fim]) fim = i;
  }
  final o = <int>{};
  for (var i = fim; i >= 0; i = de[i]) {
    o.add(i);
  }
  return o;
}

/// Tira de uma viagem as fotos que só serviram para saber onde se esteve.
void esquecerFotos(Viagem v, Set<String> nomes) {
  for (final d in v.dias) {
    d.soltas.removeAll(nomes);
    for (final p in d.paragens) {
      p.fotos.removeWhere(nomes.contains);
      p.tiradas.removeWhere((f, _) => nomes.contains(f));
    }
  }
}
