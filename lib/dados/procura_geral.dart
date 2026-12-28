import '../mapa/atlas.dart';
import 'especie.dart';
import 'modelos.dart';
import 'paises.dart';
import 'palavras.dart';
import 'patrimonio.dart';
import 'terras.dart';
import 'texto.dart';

/// O tipo de resultado, pela ordem em que aparecem.
enum Tipo {
  viagem('Viagens'),
  pais('Países'),
  cidade('Cidades'),
  sitio('Sítios'),
  nota('Notas'),
  foto('Fotografias'),
  patrimonio('Património');

  const Tipo(this.nome);
  final String nome;
}

/// Uma coisa que se pode encontrar e aonde ela leva.
class Ficha {
  Ficha(this.tipo, this.titulo, this.nota, String extra, {this.viagem, this.dia, this.foto, this.pais = '', this.patrimonio, this.icone = -1})
      : _onde = ' ${simplificar('$titulo $extra')} ';
  final Tipo tipo;
  final String titulo, nota;
  final Viagem? viagem;
  final int? dia;
  final String? foto;
  final String pais;
  final Patrimonio? patrimonio;
  final int icone;
  final String _onde;
}

/// Tudo o que há para procurar. Faz-se uma vez, ao abrir a procura. Não sai do telemóvel.
class Indice {
  Indice(Iterable<Viagem> viagens, Lugares? lugares, Iterable<String> visitados) {
    final l = viagens.toList()..sort((a, b) => b.inicio.compareTo(a.inicio));
    for (final v in l) {
      final quando = periodo(v), nome = v.nome;
      String em(int i) => v.semDatas || v.dias.length < 2 ? nome : '$nome, dia ${i + 1}';
      _f.add(Ficha(Tipo.viagem, nome, quando, '$quando ${v.local} ${v.com?.frase ?? ''}', viagem: v));
      void nota(String s, String onde, [int? dia]) {
        if (s.isNotEmpty) _f.add(Ficha(Tipo.nota, s.replaceAll('\n', ' '), onde, '', viagem: v, dia: dia));
      }

      final dias = {for (final (i, d) in v.dias.indexed) for (final p in d.paragens) p: i};
      for (final t in terrasDe(v.paragens, lugares)) {
        // Uma paragem sozinha já aparece nos sítios.
        if (t.paragens.any((p) => simplificar(p.nome) == simplificar(t.nome))) continue;
        _f.add(Ficha(Tipo.cidade, t.nome, em(dias[t.paragens.first] ?? 0), '', viagem: v, dia: dias[t.paragens.first]));
      }
      for (final (i, d) in v.dias.indexed) {
        nota(d.texto, em(i), i);
        for (final p in d.paragens) {
          final e = especieDe(p, lugares);
          if (!e.passagem) _f.add(Ficha(Tipo.sitio, p.nome, em(i), p.morada, viagem: v, dia: i, icone: e.icone));
          for (final s in {p.texto, p.plano, ...p.notas.values}) {
            nota(s, '${p.nome}, ${em(i)}', i);
          }
          for (final f in p.fotos) {
            if (v.legendas[f] case final s?) _f.add(Ficha(Tipo.foto, s, '${p.nome}, ${em(i)}', '', viagem: v, dia: i, foto: f));
          }
        }
      }
      for (final p in v.pontos) {
        _f.add(Ficha(Tipo.sitio, p.nome, '$nome, sem dia marcado', p.morada, viagem: v, icone: p.icone));
        nota(p.nota, '${p.nome}, $nome');
      }
      nota(v.espera, '$nome, o que esperavas');
      nota(v.melhor, '$nome, o melhor');
      nota(v.pior, '$nome, o pior');
    }
    for (final c in visitados) {
      if (nomeDoPais(c) case final n?) _f.add(Ficha(Tipo.pais, n, 'Já lá estiveste', '', pais: c));
    }
    for (final p in lugares?.mundiais ?? const <Patrimonio>[]) {
      // Alguns só têm nome em inglês: a cidade em português também os encontra.
      final onde = [for (final k in p.paises) paises[k] ?? '', p.cidades].join(' ');
      _f.add(Ficha(Tipo.patrimonio, p.nome, [for (final k in p.paises.take(2)) paises[k] ?? k].join(', '), '${p.outros} $onde', patrimonio: p, icone: p.lugar.icone));
    }
  }

  final _f = <Ficha>[];

  /// Todas as palavras têm de aparecer, sem ligar a acentos. Primeiro o que começa pelo que se escreveu.
  Map<Tipo, List<Ficha>> procurar(String texto, {int cada = 12}) {
    final q = simplificar(texto), palavras = q.split(' ').where((s) => s.isNotEmpty).toList();
    if (q.length < 2) return const {};
    final o = <Tipo, List<Ficha>>{};
    for (final f in _f) {
      if (palavras.every(f._onde.contains)) (o[f.tipo] ??= []).add(f);
    }
    int ordem(Ficha f) => f._onde.startsWith(' $q') ? 0 : f._onde.contains(' $q') ? 1 : 2;
    return {
      for (final t in Tipo.values)
        if (o[t] case final l?)
          t: ([for (final (i, f) in l.indexed) (ordem(f), i, f)]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2)).take(cada).map((x) => x.$3).toList(),
    };
  }
}
