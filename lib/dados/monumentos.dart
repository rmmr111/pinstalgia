import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'especie.dart';
import 'modelos.dart';
import 'passeio.dart';
import 'patrimonio.dart';
import 'procura_web.dart' show parecidos;
import 'sugestoes.dart';
import 'texto.dart';

/// Os géneros por que se pode filtrar, em palavras, com os tipos da lista que entram em cada um.
const generosDeMonumento = [
  ('Castelos', {'Castelo ou palácio'}),
  ('Igrejas', {'Igreja, templo ou mosteiro'}),
  ('Museus', {'Museu'}),
  ('Natureza', {'Natureza', 'Vulcão', 'Cascata', 'Gruta', 'Praia'}),
  ('Sítios antigos', {'Sítio antigo', 'Lugar histórico', 'Centro histórico', 'Lugar abandonado'}),
  ('Torres e pontes', {'Torre ou farol', 'Torre ou arranha-céus', 'Ponte ou viaduto', 'Ponte ou edifício', 'Arco ou porta', 'Barragem ou canal'}),
  ('Praças e edifícios', {'Edifício', 'Praça ou rua', 'Fonte', 'Monumento', 'Memorial ou túmulo', 'Teatro ou sala de concertos', 'Mercado', 'Sítio militar', 'Estação', ''}),
  ('Jardins', {'Jardim', 'Animais'}),
  ('Lazer', {'Lazer', 'Diversões', 'Estádio ou pavilhão', 'Compras', 'Café ou restaurante', 'Termas', 'Casino ou termas'}),
];

/// O género dos que vêm sem tipo escrito, pelo ícone.
const _peloIcone = {
  0: 'Natureza', 1: 'Praia', 10: 'Igreja, templo ou mosteiro', 11: 'Castelo ou palácio', 12: 'Museu', 13: 'Sítio antigo', 14: 'Torre ou farol', //
  15: 'Ponte ou viaduto', 16: 'Jardim', 17: 'Cascata', 18: 'Gruta', 26: 'Castelo ou palácio', 28: 'Igreja, templo ou mosteiro', 29: 'Igreja, templo ou mosteiro',
  45: 'Arco ou porta', 47: 'Memorial ou túmulo', 52: 'Lugar histórico',
};

/// Se um monumento é de algum destes tipos.
bool eDoGenero(Lugar x, Set<String> tipos) => tipos.contains(x.tipo.isEmpty ? _peloIcone[x.icone] ?? '' : x.tipo);

/// Todos os monumentos da app, do que mais gente conhece para o que menos conhece.
class Monumentos {
  Monumentos._(this.l);
  final Lugares l;

  static Monumentos? _feitos;
  static Monumentos de(Lugares l) => identical(_feitos?.l, l) ? _feitos! : _feitos = Monumentos._(l);

  /// Serras, rios, estádios e estações são muito conhecidos, mas ninguém os procura primeiro.
  static const _atraso = 7000;

  /// A lista começa pelos de Portugal, que são bem conhecidos cá mas não passam à frente da Torre Eiffel no mapa do mundo.
  static const _deCa = 84;
  int _ordem(int i, Lugar x) => i < _deCa ? (i < 3 ? i : 150 + i * 14) : i + (Sugestoes.vago(x) ? _atraso : 0);

  int _lugar(int i, Lugar x) => _ordem(i, x) == i ? i * 2 : _ordem(i, x) * 2 + 1;

  late final List<Lugar> todos = () {
    final o = <Lugar>[], atrasados = <(int, Lugar)>[
      for (final (i, x) in l.sitios.indexed)
        if (x.chave.length > 2 && _ordem(i, x) != i) (_ordem(i, x) * 2 + 1, x)
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var j = 0;
    for (final (i, x) in l.sitios.indexed) {
      while (j < atrasados.length && atrasados[j].$1 < i * 2) {
        o.add(atrasados[j++].$2);
      }
      // Nomes noutro alfabeto não diziam nada a ninguém.
      if (x.chave.length > 2 && _ordem(i, x) == i) o.add(x);
    }
    return o..addAll([for (final a in atrasados.skip(j)) a.$2]);
  }();

  /// Os que ficam dentro desta zona, dos mais para os menos conhecidos.
  Iterable<Lugar> em(Zona z, [bool Function(Lugar)? so]) {
    bool serve(Lugar x) => z.tem(x.coord) && (so == null || so(x));
    if (z.norte - z.sul > 3) return todos.where(serve);
    return [
      for (final x in l.sitiosEntre(z.sul, z.norte))
        if (x.chave.length > 2 && serve(x)) (_lugar(l.fama(x), x), x)
    ].ordenados();
  }

  /// Procura em todos, por qualquer nome que se conheça: primeiro os iguais, depois os que começam assim.
  List<Lugar> procurar(String texto, {int limite = 60, bool Function(Lugar)? so}) {
    final q = simplificar(texto);
    if (q.length < 2) return const [];
    final o = [<Lugar>[], <Lugar>[], <Lugar>[]];
    for (final x in todos) {
      final n = x.chave == q || '|${x.outros}|'.contains('|$q|')
          ? 0
          : x.chave.startsWith(q) || x.outros.isNotEmpty && '|${x.outros}'.contains('|$q')
              ? 1
              : ' ${x.chave}'.contains(' $q')
                  ? 2
                  : 9;
      if (n < 9 && o[n].length < limite && (so == null || so(x))) o[n].add(x);
    }
    return [...o[0], ...o[1], ...o[2]].take(limite).toList();
  }

  final _doSitio = <(String, Coord), Lugar?>{};

  /// O monumento que uma paragem é, pelo nome. Estar ao lado não chega.
  Lugar? doSitio(String nome, Coord c) => _doSitio.putIfAbsent((nome, c), () {
        final chave = simplificar(nome), cidade = {...?l.cidadeEm(c)?.chave.split(' ')};
        if (chave.length < 3) return null;
        Lugar? b;
        var m = .74;
        for (final x in l.sitiosPerto(c, 3)) {
          final d = km(x.coord, c);
          if (d > 3) continue;
          var n = x.chave == chave || '|${x.outros}|'.contains('|$chave|') ? 2 - d / 10 : 0.0;
          if (n == 0 && d < .6) {
            for (final o in [x.nome, ...x.outros.split('|')]) {
              final k = o.isEmpty ? 0.0 : parecidos(nome, o, cidade);
              if (k > n) n = k;
            }
          }
          if (n > m) {
            m = n;
            b = x;
          }
        }
        return b;
      });

  /// Volta a achar um monumento marcado à mão, mesmo que o nome tenha mudado na lista.
  Lugar? daChave(String chave) {
    final p = chave.split('|');
    if (p.length < 4) return null;
    final a = double.tryParse(p[p.length - 2]), b = double.tryParse(p.last);
    if (a == null || b == null) return null;
    final c = Coord(a, b);
    Lugar? perto;
    var m = .12;
    for (final x in l.sitiosPerto(c, .5)) {
      if (Sugestao.chaveDe(x) == chave) return x;
      final d = '${x.coord.lat.toStringAsFixed(3)} ${x.coord.lon.toStringAsFixed(3)}' == '${p[p.length - 2]} ${p.last}' ? 0.0 : km(x.coord, c);
      if (d < m) {
        m = d;
        perto = x;
      }
    }
    return perto;
  }

  /// Os que estão nas viagens já feitas e os que a pessoa marcou. Um "não" dela vale mais.
  Set<Lugar> visitados(Iterable<Viagem> viagens, Map<String, bool> marcas, Set<int> patrimonio) {
    final o = <Lugar>{};
    for (final v in viagens) {
      if (v.exemplo || !v.memoria()) continue;
      for (final p in v.paragens) {
        if (p.casa) continue;
        final e = especieDe(p, l);
        if (!e.passagem && !e.terra) {
          if (doSitio(p.nome, p.coord) case final x?) o.add(x);
        }
        if (Passeio.de(p) case final x?) {
          for (final (i, n) in x.nomes(p, l).indexed) {
            if (doSitio(n, x.passos[i].coord) case final y?) o.add(y);
          }
        }
      }
    }
    for (final id in patrimonio) {
      o.addAll(l.iguaisAoMundial(id));
    }
    for (final e in marcas.entries) {
      final x = daChave(e.key);
      if (x != null) e.value ? o.add(x) : o.remove(x);
    }
    return o;
  }

  /// O sítio do Património Mundial que este monumento é, ou de que faz parte.
  Patrimonio? mundialDe(Lugar x) => x.mundial > 0 ? l.mundial(x.mundial) : l.mundialDoSitio(x);
}

extension on List<(int, Lugar)> {
  List<Lugar> ordenados() {
    sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final e in this) e.$2];
  }
}
