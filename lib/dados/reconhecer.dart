import 'dart:math' as math;

import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'especie.dart';
import 'modelos.dart';

/// Um monumento que pode ser o sítio onde se esteve.
class Candidato {
  const Candidato(this.nome, this.coord, this.km, this.razao, this.nota, [this.lugar]);
  final String nome;
  final Coord coord;

  /// A distância até ao ponto que o marca no mapa.
  final double km;

  /// Até 1, está ao alcance dele. Um castelo chega mais longe do que uma estátua.
  final double razao;

  /// Junta a distância e a fama. A mais baixa ganha.
  final double nota;
  final Lugar? lugar;
}

/// O que se reconheceu num sítio: o nome certo, se o houver, e os outros que podem ser.
class Reconhecido {
  const Reconhecido(this.certo, this.outros, this.duvida);
  final Candidato? certo;
  final List<Candidato> outros;

  /// Vale a pena perguntar.
  final bool duvida;
}

/// Até onde chega um monumento, em km. No mapa é só um ponto, mas um palácio com jardins ocupa muito mais.
double alcanceDoMonumento(Lugar m, Lugares l, {bool cidade = true}) {
  final base = switch (m.icone) {
    2 || 3 || 19 || 27 || 45 || 46 => .06,
    31 || 47 || 52 || 53 || 38 || 10 || 14 || 25 || 28 || 29 || 30 => .08,
    8 || 9 || 12 || 32 || 49 || 50 => .1,
    15 || 17 || 18 || 51 => .12,
    26 => .13,
    11 || 13 || 34 || 36 => .15,
    16 || 48 => .2,
    // Um monte ou um rio não dá o nome a uma rua da cidade.
    _ => cidade ? .08 : .3,
  };
  final f = l.fama(m);
  return base * (m.tipo.isEmpty || f < 1000 ? 1.6 : f < 5000 ? 1.3 : f < 20000 ? 1.1 : .95);
}

/// Os monumentos à volta de um sítio, do mais provável ao menos. Com várias fotos, conta a do meio.
List<Candidato> candidatos(List<Coord> onde, Lugares l, {double folga = 2}) {
  if (onde.isEmpty) return const [];
  final c = Coord(onde.fold(0.0, (n, x) => n + x.lat) / onde.length, onde.fold(0.0, (n, x) => n + x.lon) / onde.length);
  final cidade = l.cidadeEm(c) != null, o = <Candidato>[], nomes = <String>{};
  for (final m in l.sitiosPerto(c, 1)) {
    final alcance = alcanceDoMonumento(m, l, cidade: cidade);
    var d = km(m.coord, c);
    // Uma estação é de passagem: não dá o nome a uma visita.
    if (m.icone == 42 || d > alcance * folga + .5) continue;
    if (onde.length > 1) {
      final todas = [for (final x in onde) km(m.coord, x)]..sort();
      d = math.min(d, todas[(todas.length - 1) ~/ 2]);
    }
    final r = d / alcance, f = l.fama(m);
    if (r > folga) continue;
    final brilho = m.tipo.isEmpty ? .8 : f < 1000 ? .5 : f < 5000 ? .3 : f < 20000 ? .15 : 0.0;
    o.add(Candidato(m.nome, m.coord, d, r, r - brilho, m));
  }
  o.sort((a, b) => a.nota.compareTo(b.nota));
  return [for (final x in o) if (nomes.add(x.nome)) x];
}

/// Diz que monumento é, se for claro. Se não, devolve os que podem ser. [folga] maior mostra os que estão mais longe.
Reconhecido reconhecer(List<Coord> onde, Lugares l) {
  final todos = candidatos(onde, l), certo = todos.where((x) => x.razao <= 1).firstOrNull;
  if (certo == null) {
    final o = todos.take(3).toList();
    return Reconhecido(null, o, o.isNotEmpty);
  }
  final o = [for (final x in todos) if (!identical(x, certo)) x].take(3).toList();
  // Dois monumentos lado a lado: escolhe-se um, mas pergunta-se.
  return Reconhecido(certo, o, o.any((x) => x.razao <= 1 && x.nota - certo.nota < .4));
}

/// Um sítio com nome de rua ou de cidade que pode ser um monumento.
class NomeARever {
  NomeARever(this.p, this.dia, this.opcoes, this.escolha);
  final Paragem p;
  final int dia;
  final List<Candidato> opcoes;

  /// Nula deixa o nome como está.
  Candidato? escolha;
}

/// Os sítios que a app nomeou pela rua ou pela cidade e que têm um monumento ou um ponto guardado ao lado.
List<NomeARever> nomesARever(Viagem v, Lugares l) {
  final o = <NomeARever>[];
  for (final (i, d) in v.dias.indexed) {
    final ja = {for (final p in d.paragens) p.nome};
    for (final p in d.paragens) {
      if (p.casa || p.auto != 1 && p.auto != 3 || especieDe(p, l).passagem) continue;
      final fotos = [for (final f in p.fotos) if (p.tiradas[f]?.coord case final c?) c], onde = fotos.isEmpty ? [p.coord] : fotos;
      final r = reconhecer(onde, l), nomes = {...ja};
      final pontos = [
        for (final x in v.pontos)
          if (km(x.coord, p.coord) < .25) Candidato(x.nome, x.coord, km(x.coord, p.coord), 0, -1)
      ]..sort((a, b) => a.km.compareTo(b.km));
      final opcoes = [for (final x in [...pontos, if (r.certo != null) r.certo!, ...r.outros]) if (nomes.add(x.nome)) x].take(4).toList();
      if (opcoes.isEmpty) continue;
      final certa = opcoes.first.razao <= 1 && !(r.duvida && pontos.isEmpty) ? opcoes.first : null;
      o.add(NomeARever(p, i, opcoes, certa));
    }
  }
  return o;
}

/// Dá os nomes escolhidos. Um ponto que estava à espera sem dia deixa de estar.
int aplicarNomes(Viagem v, List<NomeARever> l) {
  var n = 0;
  for (final x in l) {
    final e = x.escolha, p = v.paragens.where((p) => p.id == x.p.id).firstOrNull;
    if (e == null || p == null) continue;
    final ponto = v.pontos.where((q) => q.nome == e.nome && km(q.coord, e.coord) < .05).firstOrNull;
    if (ponto != null) {
      v.pontos.remove(ponto);
      if (ponto.favorito) p.favorito = true;
      if (p.morada.isEmpty) p.morada = ponto.morada;
      if (p.icone == null && ponto.icone != 8) p.icone = ponto.icone;
      if (ponto.nota.isNotEmpty) p.texto = [p.texto, ponto.nota].where((s) => s.isNotEmpty).join('\n\n');
    }
    p
      ..nome = e.nome
      ..auto = 2;
    n++;
  }
  return n;
}
