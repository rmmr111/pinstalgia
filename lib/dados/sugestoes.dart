import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../ui/tracos.dart' show iconesPontos;
import 'especie.dart';
import 'lar.dart';
import 'modelos.dart';
import 'patrimonio.dart';
import 'plantas.dart' show emMontes;

import 'resumo.dart';
import 'texto.dart';

/// Um sítio sugerido e a que distância fica, em linha reta.
class Sugestao {
  Sugestao(this.lugar, this.km);
  final Lugar lugar;
  final double km;

  String get nome => lugar.parte.isEmpty ? lugar.nome : lugar.parte;

  /// Para se reconhecer outra vez, mesmo depois de guardada a viagem.
  String get chave => chaveDe(lugar);
  static String chaveDe(Lugar l) => '${l.chave}|${l.parte}|${l.coord.lat.toStringAsFixed(3)}|${l.coord.lon.toStringAsFixed(3)}';

  /// O que é: "Castelo ou palácio" ou, na lista da UNESCO, "Ruínas, Património Mundial".
  String get tipo {
    final i = lugar.icone >= 0 && lugar.icone < iconesPontos.length ? iconesPontos[lugar.icone].nome : 'Monumento';
    return lugar.mundial > 0 ? '$i, Património Mundial' : lugar.tipo.isNotEmpty ? lugar.tipo : i;
  }

  /// "Castelo ou palácio, 5 min a pé"
  String get diz {
    return '$tipo, ${tempoAte(km)}';
  }

  static double minutos(double km) => minutosDe(Transporte.carro, km * 1.3);
  static String tempoAte(double km) => km < .1
      ? 'mesmo aqui'
      : km < 3
          ? '${duracao(minutosDe(Transporte.pe, km * 1.25))} a pé'
          : 'cerca de ${duracao(minutos(km))} de carro';
}

/// Uma terra a visitar num dia, com o que lá há para ver.
class TerraFora {
  TerraFora(this.nome, this.coord, this.km, this.sitios);
  final String nome;
  final Coord coord;
  final double km;
  final List<Sugestao> sitios;
  bool get mundial => sitios.any((s) => s.lugar.mundial > 0);
  String get tempo => 'cerca de ${duracao(Sugestao.minutos(km))}';
}

/// O que há para ver à volta de um dia, em três grupos.
class NaZona {
  const NaZona(this.principais, this.outros, this.arredores);
  final List<Sugestao> principais, outros, arredores;
  bool get vazio => principais.isEmpty && outros.isEmpty && arredores.isEmpty;

  /// As que ficam à vista no dia.
  List<Sugestao> get primeiras => [...principais, ...outros, if (principais.isEmpty && outros.isEmpty) ...arredores].take(3).toList();
}

/// O que ficou por ver numa cidade, e os sítios onde lá se esteve.
class PorVer {
  const PorVer(this.cidade, this.onde, this.sitios);
  final String cidade;
  final List<Coord> onde;
  final List<Sugestao> sitios;
}

/// Sugestões para uma viagem por fazer. Só com o que já vem na app: não precisa de internet.
class Sugestoes {
  Sugestoes(this.l, [this.base]);
  final Lugares l;
  final MapaBase? base;

  /// Até esta posição na lista por fama, um sítio é bem conhecido.
  static const _conhecido = 9000;

  static bool pode(Viagem v) => !v.semSugestoes && !v.memoria() && !v.exemplo;

  /// De onde se contam as distâncias num dia: dos sítios dele ou, se ainda estiver vazio, de onde se dorme.
  List<Coord> centros(Viagem v, int dia) {
    final d = [for (final p in v.dias[dia].paragens) if (!ePonta(p) && visita(p, l)) p.coord];
    if (d.isNotEmpty) return d;
    for (final a in [v.dormida(dia), v.dormida(dia - 1)]) {
      if (a != null && !a.bordo) return [a.coord];
    }
    for (final i in [for (var i = dia - 1; i >= 0; i--) i, for (var i = dia + 1; i < v.dias.length; i++) i]) {
      final x = [for (final p in v.dias[i].paragens) if (!ePonta(p) && visita(p, l)) p.coord];
      if (x.isNotEmpty) return [i < dia ? x.last : x.first];
    }
    final p = [for (final p in v.paragens) if (!p.casa) p.coord];
    return p.isNotEmpty ? [p.first] : v.centro != null ? [v.centro!] : const [];
  }

  bool _ja(Viagem v, Lugar x) =>
      v.escondidos.contains(Sugestao.chaveDe(x)) ||
      v.paragens.any((p) => _mesmo(p.nome, p.coord, x)) ||
      v.pontos.any((p) => _mesmo(p.nome, p.coord, x));

  static bool _mesmo(String nome, Coord c, Lugar x) => (c.lat - x.coord.lat).abs() < .1 && (km(c, x.coord) < .08 || (nome == x.nome || nome == x.parte && x.parte.isNotEmpty) && km(c, x.coord) < 5);

  static bool _parecidos(Lugar a, Lugar b) {
    final n = {for (final p in simplificar('${a.nome} ${a.parte}').split(' ')) if (p.length > 3) p};
    return b.chave.split(' ').any(n.contains);
  }

  /// Tudo o que há até [ate] quilómetros, do mais conhecido para o menos. Cada sítio uma só vez.
  List<Sugestao> _aVolta(List<Coord> c, double ate) {
    final o = <Lugar, double>{};
    double perto(Coord q) => c.map((e) => km(e, q)).reduce((a, b) => a < b ? a : b);
    for (final p in l.mundiais) {
      Sugestao? m;
      for (final x in p.locais) {
        if (!c.any((e) => (e.lat - x.coord.lat).abs() < ate / 100)) continue;
        final k = perto(x.coord);
        if (k <= ate && (m == null || k < m.km)) m = Sugestao(x, k);
        // Dentro da cidade, cada parte é um sítio à parte.
        if (ate < 100 && k <= 12 && x.parte.isNotEmpty) o[x] = k;
      }
      // Um nome curto, como "Acrópole de Atenas", diz mais do que as partes. Um que as enumera só as repetia.
      if (m != null && !o.keys.any((x) => x.mundial == p.id)) {
        o[m.lugar] = m.km;
      } else if (m != null && _resume(p)) {
        final k = perto(p.lugar.coord);
        if (k <= ate) o[p.lugar] = k;
      }
    }
    for (final e in c) {
      for (final s in l.sitiosPerto(e, ate)) {
        // Nomes noutro alfabeto não diziam nada a ninguém.
        if (l.eMundial(s) || o.containsKey(s) || s.chave.length < 3) continue;
        final k = perto(s.coord);
        // O mesmo sítio pode vir das duas listas, com nomes diferentes.
        if (k > ate || o.keys.any((x) => x.mundial > 0 && (x.coord.lat - s.coord.lat).abs() < .004 && km(x.coord, s.coord) < (_parecidos(x, s) ? .4 : .1))) continue;
        o[s] = k;
      }
    }
    final r = [for (final e in o.entries) Sugestao(e.key, e.value)]..sort((a, b) => _fama(a.lugar).compareTo(_fama(b.lugar)));
    final nomes = <String, Coord>{};
    return [
      for (final s in r)
        if (nomes[s.nome] case final q when q == null || km(q, s.lugar.coord) > 2)
          () {
            nomes[s.nome] = s.lugar.coord;
            return s;
          }(),
    ];
  }

  static bool _resume(Patrimonio? p) => p != null && p.nome.length < 32 && !p.nome.contains(',');

  /// O Património Mundial vem à frente; as partes dele, a meio dos mais conhecidos. Rios, serras e ilhas ficam para trás:
  /// são grandes de mais para se irem ver a um sítio.
  int _fama(Lugar x) => x.mundial > 0 ? (x.parte.isEmpty ? 60 : _resume(l.mundial(x.mundial)) ? 900 : 100) : l.fama(x) + (vago(x) ? 7000 : 0);
  static bool vago(Lugar x) => const {'Natureza', 'Lugar abandonado', 'Sítio militar', 'Estádio ou pavilhão', 'Estação', 'Compras', 'Café ou restaurante'}.contains(x.tipo);

  NaZona naZona(Viagem v, int dia) {
    final c = centros(v, dia);
    if (c.isEmpty) return const NaZona([], [], []);
    final k = [for (final x in c) '${x.lat.toStringAsFixed(4)} ${x.lon.toStringAsFixed(4)}'].join('|');
    if (_zonas.length > 60) _zonas.clear();
    final tudo = [for (final s in _zonas[k] ??= _aVolta(c, 48)) if (!_ja(v, s.lugar)) s];
    // Numa cidade chegam três quilómetros. Onde há pouco, procura-se mais longe.
    var raio = 3.0;
    while (raio < 10 && tudo.where((s) => s.km <= raio).length < 6) {
      raio += 2;
    }
    final zona = [for (final s in tudo) if (s.km <= raio) s];
    return NaZona([for (final s in zona) if (_fama(s.lugar) < _conhecido) s].take(12).toList(), [for (final s in zona) if (_fama(s.lugar) >= _conhecido) s].take(25).toList(),
        [for (final s in tudo) if (s.km > raio && Sugestao.minutos(s.km) <= 60) s].take(15).toList());
  }

  /// O que ficou por ver ao pé de onde se esteve, cidade a cidade. A primeira é aquela onde se viu mais.
  List<PorVer> porVer(Viagem v) {
    final l0 = [for (final p in v.paragens) if (!ePonta(p) && visita(p, l)) p], o = <PorVer>[];
    for (final g in emMontes(l0, (p) => p.coord, 8)) {
      final c = [for (final p in g) p.coord], k = 'v${c.map((x) => '${x.lat.toStringAsFixed(4)} ${x.lon.toStringAsFixed(4)}').join('|')}';
      if (_zonas.length > 60) _zonas.clear();
      final tudo = [
        for (final s in _zonas[k] ??= _aVolta(c, 10))
          // Uma estação ou um estádio não é o que ficou por visitar.
          if (!const {'Estação', 'Estádio ou pavilhão', 'Compras', 'Café ou restaurante'}.contains(s.lugar.tipo) && !_ja(v, s.lugar)) s
      ];
      var raio = 3.0;
      while (raio < 10 && tudo.where((s) => s.km <= raio).length < 6) {
        raio += 2;
      }
      final perto = [for (final s in tudo) if (s.km <= raio) s].take(20).toList();
      final nome = l.cidadeEm(g.first.coord)?.nome ?? l.maisPerto(g.first.coord)?.$1.nome ?? g.first.nome;
      if (perto.isNotEmpty) o.add(PorVer(nome, c, perto));
    }
    return o..sort((a, b) => b.onde.length.compareTo(a.onde.length));
  }

  final _terras = <String, List<TerraFora>>{};
  final _zonas = <String, List<Sugestao>>{};

  /// Terras a mais de uma hora, que enchem um dia. Contam-se de onde se dorme.
  List<TerraFora> diasFora(Viagem v) {
    final bases = <Coord>[];
    void base(Coord c) {
      if (!bases.any((b) => km(b, c) < 40)) bases.add(c);
    }

    for (final a in v.alojamentos) {
      if (!a.bordo) base(a.coord);
    }
    if (bases.isEmpty) {
      for (var i = 0; i < v.dias.length && bases.length < 3; i++) {
        final c = centros(v, i);
        if (c.isNotEmpty) base(c.first);
      }
    }
    final la = [for (final p in v.paragens) p.coord, for (final a in v.alojamentos) if (!a.bordo) a.coord];
    final o = <TerraFora>[];
    for (final b in bases.take(4)) {
      final k = '${b.lat.toStringAsFixed(2)} ${b.lon.toStringAsFixed(2)}';
      for (final t in _terras[k] ??= _aPartirDe(b)) {
        if (o.any((x) => km(x.coord, t.coord) < 12) || la.any((c) => km(c, t.coord) < 22)) continue;
        final s = [for (final x in t.sitios) if (!_ja(v, x.lugar)) x];
        if (s.isNotEmpty) o.add(TerraFora(t.nome, t.coord, t.km, s));
      }
    }
    return o.take(8).toList();
  }

  List<TerraFora> _aPartirDe(Coord b) {
    final por = <Object, List<Sugestao>>{};
    for (final s in _aVolta([b], 175)) {
      final m = Sugestao.minutos(s.km);
      if (m < 60 || m > 155 || vago(s.lugar) || _fama(s.lugar) > _conhecido * 2) continue;
      final t = l.cidadeEm(s.lugar.coord);
      // Fora das terras só contam os sítios que valem a viagem por si.
      if (t == null && s.lugar.mundial == 0 && l.fama(s.lugar) > 2500) continue;
      (por[t ?? s.lugar] ??= []).add(s);
    }
    double peso(Sugestao s) => 1 - _fama(s.lugar) / (_conhecido * 2.2) + (s.lugar.mundial > 0 ? 1 : 0);
    final o = <(double, TerraFora)>[];
    for (final e in por.entries) {
      final t = e.key as Lugar, s = e.value..sort((a, b) => peso(b).compareTo(peso(a)));
      if (s.length < 3 && !s.any((x) => x.lugar.mundial > 0 || l.fama(x.lugar) < 2500)) continue;
      final k = km(b, t.coord), nota = s.take(5).fold(0.0, (n, x) => n + peso(x)) * (1.25 - Sugestao.minutos(k) / 400);
      o.add((nota, TerraFora(t.parte.isEmpty ? t.nome : t.parte, t.coord, k, s.take(8).toList())));
    }
    o.sort((a, c) => c.$1.compareTo(a.$1));
    return [for (final (_, t) in o.take(24)) if (_porTerra(b, t.coord)) t];
  }

  /// Sem um mar pelo meio: não se sugere atravessar para outra ilha.
  bool _porTerra(Coord a, Coord b) {
    final t = base;
    if (t == null) return true;
    var fora = 0;
    const n = 14;
    for (var i = 1; i < n; i++) {
      if (!t.emTerra(Coord(a.lat + (b.lat - a.lat) * i / n, a.lon + (b.lon - a.lon) * i / n))) fora++;
    }
    return fora < 4;
  }
}
