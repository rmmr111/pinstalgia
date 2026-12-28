import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/troco.dart';
import 'especie.dart';
import 'lar.dart';
import 'mapa_impresso.dart' show Marco;
import 'modelos.dart';
import 'palavras.dart';
import 'passeio.dart';
import 'terras.dart';

/// Uma cidade visitada, pronta a desenhar de perto. Sem [sitios], é uma folha só de círculos.
class Planta {
  Planta(this.nome, this.dias, this.sitios, this.linhas, this.dormir, {this.fora = const []});
  final String nome;

  /// Dias da viagem em que lá se esteve, a contar do zero.
  final List<int> dias;
  final List<Marco> sitios;
  final List<(Transporte, List<Coord>)> linhas;
  final Coord? dormir;

  /// Sítios à parte, um ou dois juntos: vão em círculos por baixo do mapa.
  final List<Planta> fora;

  Coord get onde => sitios.firstOrNull?.coord ?? fora.first.onde;
  int get _primeiro => (dias.firstOrNull ?? 0) * 1000 + (sitios.firstOrNull?.numero ?? fora.firstOrNull?.sitios.first.numero ?? 0);

  Planta com(List<Planta> l) => Planta(nome, dias, sitios, linhas, dormir, fora: l);

  static Planta juntas(List<Planta> l) {
    if (l.length == 1) return l.first;
    l.sort((a, b) => a._primeiro - b._primeiro);
    final s = [for (final p in l) ...p.sitios], m = s.where((x) => x.mundial).firstOrNull;
    return Planta(m?.nome ?? l.first.nome, {for (final p in l) ...p.dias}.toList()..sort(), s, [for (final p in l) ...p.linhas], l.map((p) => p.dormir).nonNulls.firstOrNull);
  }
}

/// Os sítios isolados passam a círculos, por baixo do mapa da cidade mais próxima. Quando são muitos, têm folha própria.
List<Planta> emCirculos(List<Planta> l) {
  if (l.length < 2) return l;
  final poucos = [for (final p in l) if (p.sitios.length < 3) p];
  final juntos = [for (final g in emMontes(poucos, (p) => p.onde, 8)) Planta.juntas(g)];
  final casas = [...l.where((p) => p.sitios.length > 2), ...juntos.where((p) => p.sitios.length > 2)];
  final fora = juntos.where((p) => p.sitios.length < 3).toList()..sort((a, b) => a._primeiro - b._primeiro);
  List<Planta> folhas(String nome, List<Planta> c) => [
        for (var i = 0; i < c.length; i += 6)
          Planta(i == 0 ? nome : '$nome, ${i ~/ 6 + 1}', {for (final p in c.skip(i).take(6)) ...p.dias}.toList()..sort(), const [], const [], null, fora: c.skip(i).take(6).toList()),
      ];
  if (casas.isEmpty) return fora.length == 1 ? fora : folhas('Os sítios', fora);
  final por = {for (final c in casas) c: <Planta>[]};
  final longe = <Planta>[];
  for (final p in fora) {
    final c = casas.reduce((a, b) => km(b.onde, p.onde) < km(a.onde, p.onde) ? b : a);
    // Noutro canto do mundo já não é "ao lado" desta cidade.
    (km(c.onde, p.onde) > 400 ? longe : por[c]!).add(p);
  }
  return [
    if (longe.length == 1) longe.first else ...folhas('Mais longe', longe),
    for (final e in por.entries)
      if (e.value.length < 4) e.key.com(e.value) else ...[e.key, ...folhas('À volta de ${e.key.nome}', e.value)],
  ]..sort((a, b) => a._primeiro - b._primeiro);
}

/// Junta o que fica a menos de [km] uns dos outros, em cadeia.
List<List<T>> emMontes<T>(List<T> l, Coord Function(T) onde, double longe) {
  final o = <List<T>>[];
  for (final x in l) {
    final toca = [for (final g in o) if (g.any((y) => km(onde(x), onde(y)) < longe)) g];
    final novo = [for (final g in toca) ...g, x];
    o
      ..removeWhere(toca.contains)
      ..add(novo);
  }
  return o;
}

/// As cidades da viagem, pela ordem em que lá se chegou. Um sítio longe do centro tem mapa só para ele.
List<Planta> plantasDe(Viagem v, List<List<Troco>> trocos, Lugares? l, {List<Troco> Function(Paragem, Passeio)? ruas}) {
  var n = 0;
  final numeros = {for (final p in v.paragens) if (visita(p, l)) p: ++n};
  final dia = {for (final (i, d) in v.dias.indexed) for (final p in d.paragens) p: i};
  if (numeros.isEmpty) return const [];
  final passagem = soDePassagem(v, l);
  final o = <Planta>[];
  for (final t in terrasDe(v.paragens, l)) {
    final montes = emMontes([for (final p in t.paragens) if (numeros.containsKey(p) && !passagem.contains(p)) p], (p) => p.coord, 3.5);
    if (montes.isEmpty) continue;
    final maior = montes.reduce((a, b) => b.length > a.length ? b : a);
    for (final g in montes) {
      g.sort((a, b) => numeros[a]! - numeros[b]!);
      final dias = {for (final p in g) dia[p]!}.toList()..sort();
      final sozinho = g.length == 1 ? Passeio.de(g.first) : null;
      // Uma estação pelo meio não parte o caminho.
      bool daqui(Paragem p) => g.contains(p) || !numeros.containsKey(p) && !p.casa && g.any((q) => km(p.coord, q.coord) < 2);
      final sitios = sozinho == null
          ? [for (final p in g) Marco(numeros[p]!, p.nome, p.coord, favorito: p.favorito, mundial: especieDe(p, l).mundial > 0)]
          : [for (final (i, s) in sozinho.nomes(g.first, l).indexed) Marco(i + 1, Passeio.semNome(s) ? '' : s, sozinho.passos[i].coord)];
      final cama = [
        for (final i in dias)
          for (final a in [v.dormida(i), v.dormida(i - 1)])
            if (a != null && !a.bordo && g.any((p) => km(p.coord, a.coord) < 3)) a.coord
      ].firstOrNull;
      o.add(Planta(
          identical(g, maior) ? t.nome : semPerto(g.first.nome),
          dias,
          sitios,
          [
            for (final d in trocos)
              for (final x in d)
                if (x.modo != Transporte.aviao && daqui(x.a) && daqui(x.b) && (g.contains(x.a) || g.contains(x.b))) (x.modo, x.pontos),
            for (final p in g)
              if (Passeio.de(p) case final x?)
                if (ruas != null) for (final t in ruas(p, x)) (t.modo, t.pontos) else for (var i = 1; i < x.passos.length; i++) (Transporte.pe, [x.passos[i - 1].coord, x.passos[i].coord]),
          ],
          cama));
    }
  }
  return emCirculos(o..sort((a, b) => a._primeiro - b._primeiro));
}

/// A parte de um dia passada numa cidade, com os números do dia. Nulo se não houve onde andar.
Planta? plantaDoDia(Viagem v, int i, List<Troco> trocos, Lugares? l, {List<Troco> Function(Paragem, Passeio)? ruas}) {
  final d = v.dias[i];
  var n = 0;
  final numeros = {for (final p in d.paragens) if (visita(p, l)) p: ++n};
  List<Paragem> maior(List<List<Paragem>> m) => m.reduce((a, b) => b.length > a.length ? b : a);
  final passagem = soDePassagem(v, l), contam = [for (final p in numeros.keys) if (!passagem.contains(p)) p];
  var montes = emMontes(contam, (p) => p.coord, 3.5);
  if (montes.isEmpty) return null;
  // Dois sítios vizinhos, cada um em sua terra, ainda cabem no mesmo mapa.
  if (montes.length > 1 && maior(montes).length == 1) montes = emMontes(contam, (p) => p.coord, 8);
  final g = maior(montes), so = g.length == 1 ? Passeio.de(g.first) : null;
  // Um dia por várias terras vê-se melhor no mapa da região.
  if (g.length == 1 && (so == null || contam.length > 1)) return null;
  final a = v.dormida(i) ?? v.dormida(i - 1);
  Planta uma(List<Paragem> g, String nome) {
    g.sort((a, b) => numeros[a]! - numeros[b]!);
    bool daqui(Paragem p) => g.contains(p) || !numeros.containsKey(p) && !p.casa && g.any((q) => km(p.coord, q.coord) < 2);
    final so = g.length == 1 && contam.length == 1 ? Passeio.de(g.first) : null;
    return Planta(
        nome,
        [i],
        so == null
            ? [for (final p in g) Marco(numeros[p]!, p.nome, p.coord, favorito: p.favorito, mundial: especieDe(p, l).mundial > 0)]
            : [for (final (k, s) in so.nomes(g.first, l).indexed) Marco(k + 1, Passeio.semNome(s) ? '' : s, so.passos[k].coord)],
        [
          for (final x in trocos)
            if (x.modo != Transporte.aviao && daqui(x.a) && daqui(x.b) && (g.contains(x.a) || g.contains(x.b))) (x.modo, x.pontos),
          for (final p in g)
            if (Passeio.de(p) case final x?)
              if (ruas != null) for (final t in ruas(p, x)) (t.modo, t.pontos) else for (var k = 1; k < x.passos.length; k++) (Transporte.pe, [x.passos[k - 1].coord, x.passos[k].coord]),
        ],
        a != null && !a.bordo && g.any((p) => km(p.coord, a.coord) < 3) ? a.coord : null);
  }

  final p = uma(g, l?.cidadeEm(g.first.coord)?.nome ?? semPerto(g.first.nome));
  final outros = [
    for (final m in montes) if (!identical(m, g)) uma(m, semPerto(m.first.nome)),
  ];
  final fora = [for (final m in emMontes(outros, (p) => p.onde, 8)) Planta.juntas(m)]..sort((a, b) => a._primeiro - b._primeiro);
  return p.com(fora.take(3).toList());
}

/// "15 de novembro", para debaixo de um círculo.
String quandoCurto(Viagem v, List<int> dias) {
  if (v.semDatas || dias.isEmpty) return '';
  final a = v.data(dias.first), b = v.data(dias.last);
  if (dias.length == 1) return '${a.day} de ${mes(a)}';
  return a.month == b.month ? '${a.day}${dias.length == 2 ? ' e ' : ' a '}${b.day} de ${mes(b)}' : '${a.day} de ${mes(a)} a ${b.day} de ${mes(b)}';
}

/// "17 a 19 de novembro de 2019", só com os dias em que lá se esteve.
String quandoSe(Viagem v, List<int> dias) {
  if (v.semDatas || dias.isEmpty) return periodo(v);
  final a = v.data(dias.first), b = v.data(dias.last);
  if (dias.length == 1) return dataLonga(a);
  final seguidos = dias.last - dias.first == dias.length - 1 && dias.length > 2;
  if (a.year == b.year && a.month == b.month) {
    if (seguidos) return '${a.day} a ${dataLonga(b)}';
    return '${[for (final i in dias.take(dias.length - 1)) v.data(i).day].join(', ')} e ${dataLonga(b)}';
  }
  return '${a.year == b.year ? '${a.day} de ${mes(a)}' : dataLonga(a)} ${seguidos ? 'a' : 'e'} ${dataLonga(b)}';
}
