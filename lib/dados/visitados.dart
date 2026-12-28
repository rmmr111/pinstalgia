import '../mapa/geo.dart';
import 'continentes.dart';
import 'modelos.dart';
import 'paises.dart';

/// Um sítio de uma viagem já feita.
class Sitio {
  Sitio(this.p, this.v, this.dia, this.pais);
  final Paragem p;
  final Viagem v;
  final int dia;
  final String pais;
}

class PaisVisitado {
  PaisVisitado(this.codigo);
  final String codigo;
  final viagens = <Viagem>[], sitios = <Sitio>[];

  /// As nações do Reino Unido onde se esteve, quando contam juntas.
  final partes = <PaisVisitado>[];
  String get nome => nomeDoPais(codigo) ?? 'Outros';
}

/// O que já se visitou. Um plano só conta depois de se confirmar que aconteceu.
class Visitados {
  Visitados._(this.paisesPorOrdem, this.viagens);

  /// Do mais para o menos visitado.
  final List<PaisVisitado> paisesPorOrdem;

  /// Da mais recente para a mais antiga.
  final List<Viagem> viagens;

  List<Sitio> get sitios => [for (final p in paisesPorOrdem) ...p.sitios];
  Set<String> get codigos => {for (final p in paisesPorOrdem) p.codigo};
  int get continentes => {for (final p in paisesPorOrdem) continenteDe(p.codigo)}.where((c) => c.isNotEmpty).length;
  PaisVisitado? pais(String codigo) => paisesPorOrdem.where((p) => p.codigo == codigo).firstOrNull;

  static Visitados de(Iterable<Viagem> todas, String Function(Coord) codigoDe, [bool Function(Paragem)? conta, String Function(Coord)? nacaoDe, bool separa = false, bool planos = false]) {
    // Com [planos], os países aonde se quer ir em vez dos visitados.
    final l = todas.where((v) => !v.exemplo && v.memoria() != planos).toList()..sort((a, b) => b.data(b.dias.length).compareTo(a.data(a.dias.length)));
    final o = <String, PaisVisitado>{};
    PaisVisitado junta(String c, Viagem v) {
      final p = o[c] ??= PaisVisitado(c);
      if (!p.viagens.contains(v)) p.viagens.add(v);
      return p;
    }

    for (final v in l) {
      for (final (i, d) in v.dias.indexed) {
        for (final p in d.paragens) {
          // Uma escala não é uma visita.
          if (!(conta?.call(p) ?? true)) continue;
          final pais = p.pais.isNotEmpty ? p.pais : codigoDe(p.coord), nacao = pais == 'GB' ? nacaoDe?.call(p.coord) ?? '' : '', c = separa && nacao.isNotEmpty ? nacao : pais;
          if (c.isEmpty) continue;
          final x = junta(c, v);
          // O mesmo sítio em dias ou viagens diferentes conta uma vez.
          if (!x.sitios.any((s) => km(s.p.coord, p.coord) < 1.5)) x.sitios.add(Sitio(p, v, i, c));
          if (nacao.isEmpty || separa) continue;
          var y = x.partes.where((q) => q.codigo == nacao).firstOrNull;
          if (y == null) x.partes.add(y = PaisVisitado(nacao));
          if (!y.viagens.contains(v)) y.viagens.add(v);
          if (!y.sitios.any((s) => km(s.p.coord, p.coord) < 1.5)) y.sitios.add(Sitio(p, v, i, nacao));
        }
      }
      // Memórias sem sítios marcados: vale o lugar indicado ao criar.
      if (v.paragens.isEmpty) {
        final pais = v.centro == null ? '' : codigoDe(v.centro!), nacao = pais == 'GB' && separa ? nacaoDe?.call(v.centro!) ?? '' : '';
        final c = nacao.isNotEmpty ? nacao : pais;
        if (c.isNotEmpty) junta(c, v);
      }
    }
    final ordem = o.values.toList()
      ..sort((a, b) => a.viagens.length != b.viagens.length
          ? b.viagens.length - a.viagens.length
          : a.sitios.length != b.sitios.length
              ? b.sitios.length - a.sitios.length
              : a.nome.compareTo(b.nome));
    return Visitados._(ordem, l);
  }

  /// O sítio mais longe de casa e a distância em km.
  (Sitio, double)? maisLonge(Coord casa) {
    (Sitio, double)? m;
    for (final s in sitios) {
      final d = km(s.p.coord, casa);
      if (m == null || d > m.$2) m = (s, d);
    }
    return m;
  }
}
