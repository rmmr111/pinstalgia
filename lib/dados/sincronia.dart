import 'dart:convert';
import 'dart:math' as math;

import 'cifra.dart';
import 'modelos.dart';
import 'palavras.dart';

/// Muda sempre que uma viagem passa a guardar alguma coisa que as versões anteriores da app não conhecem.
const versaoDosDados = 3;

typedef Json = Map<String, Object?>;

/// O mesmo conteúdo dá sempre o mesmo texto, venha de que aparelho vier.
String canonico(Object? j) {
  final b = StringBuffer();
  void escreve(Object? x) {
    if (x is Map) {
      b.write('{');
      for (final k in [for (final k in x.keys) '$k']..sort()) {
        b.write('${jsonEncode(k)}:');
        escreve(x[k]);
        b.write(',');
      }
      b.write('}');
    } else if (x is List) {
      b.write('[');
      for (final y in x) {
        escreve(y);
        b.write(',');
      }
      b.write(']');
    } else if (x is double && x.isFinite && x == x.roundToDouble() && x.abs() < 1e15) {
      b.write(x.toInt());
    } else {
      b.write(jsonEncode(x));
    }
  }

  escreve(j);
  return b.toString();
}

String marcaDe(Object? j) => emHexa(sha256(utf8.encode(canonico(j))));
bool _igual(Object? a, Object? b) => identical(a, b) || canonico(a) == canonico(b);

/// A viagem como esta versão da app a escreve, ou nulo se não a entende por inteiro.
Json? viagemInteira(Object? j) {
  if (j is! Map || !idBom.hasMatch('${j['id']}')) return null;
  final v = Viagem.ler(j);
  if (v == null) return null;
  final n = v.paraJson();
  return _igual(n, j) ? n : null;
}

/// Os códigos e os nomes que vêm de fora passam a nomes de ficheiros: só com estas letras.
final idBom = RegExp(r'^[A-Za-z0-9_-]{1,60}$');
final fotoBoa = RegExp(r'^[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)$');

List<Json> _mapas(Object? l) => l is List ? [for (final x in l) if (x is Map) x.cast<String, Object?>()] : const [];
Json _mapa(Object? m) => m is Map ? m.cast<String, Object?>() : const {};
Set<String> fotosDe(Json v) => {
      for (final d in _mapas(v['days']))
        for (final p in _mapas(d['stops']))
          if (p['photos'] case final List l) ...l.whereType<String>()
    };

/// Tudo o que um aparelho tem para comparar.
class Estado {
  Estado({required this.id, required this.nome, required this.viagens, this.quando = const {}, this.patrimonio = const {}, this.monumentos = const {}, this.lar, this.fotos = const {}, this.chegadas = const {}, this.desfeita = ''});
  final String id, nome;
  final Map<String, Json> viagens;

  /// Quando cada viagem foi gravada pela última vez, só para o mostrar e para desempatar.
  final Map<String, DateTime> quando;
  final Map<String, bool> patrimonio, monumentos;
  final Json? lar;

  /// As fotos que tem, com o tamanho. As [chegadas] são de uma transferência que ficou a meio.
  final Map<String, int> fotos, chegadas;

  /// A última sincronização que a pessoa desfez aqui.
  final String desfeita;

  late final String marca = marcaDe([viagens, patrimonio, monumentos, lar]);

  Json paraJson() => {
        'id': id, 'nome': nome, 'viagens': viagens, 'quando': {for (final e in quando.entries) e.key: e.value.toUtc().toIso8601String()}, 'patrimonio': patrimonio,
        'monumentos': monumentos, 'lar': lar, 'fotos': fotos, 'chegadas': chegadas, 'desfeita': desfeita, //
      };

  static Map<String, bool> _sins(Object? j) => {for (final e in _mapa(j).entries) if (e.value is bool) e.key: e.value as bool};
  static Map<String, int> _numeros(Object? j) => {for (final e in _mapa(j).entries) if (e.value is int && fotoBoa.hasMatch(e.key)) e.key: e.value as int};

  /// Lança uma [FormatException] se alguma viagem não se entende: antes parar do que perder o que ela traz.
  static Estado ler(Object? j) {
    if (j is! Map || !idBom.hasMatch('${j['id']}')) throw const FormatException('estado');
    final v = <String, Json>{};
    for (final e in _mapa(j['viagens']).entries) {
      final x = viagemInteira(e.value);
      if (x == null || x['id'] != e.key) throw FormatException('viagem ${e.key}');
      v[e.key] = x;
    }
    return Estado(
        id: '${j['id']}',
        nome: '${j['nome']}',
        viagens: v,
        quando: {for (final e in _mapa(j['quando']).entries) if (DateTime.tryParse('${e.value}') case final d?) e.key: d.toLocal()},
        patrimonio: _sins(j['patrimonio']),
        monumentos: _sins(j['monumentos']),
        lar: j['lar'] is Map ? _mapa(j['lar']) : null,
        fotos: _numeros(j['fotos']),
        chegadas: _numeros(j['chegadas']),
        desfeita: '${j['desfeita'] ?? ''}');
  }
}

/// Como tudo ficou na última sincronização. É por aqui que se sabe o que mudou e o que foi apagado.
class Base {
  Base({this.viagens = const {}, this.patrimonio = const {}, this.monumentos = const {}, this.sozinhas = const {}, this.quando});
  final Map<String, Json> viagens;
  final Map<String, bool> patrimonio, monumentos;

  /// Apagadas num lado e que a pessoa quis manter no outro. Não se volta a perguntar.
  final Set<String> sozinhas;
  final DateTime? quando;

  Json paraJson() => {'viagens': viagens, 'patrimonio': patrimonio, 'monumentos': monumentos, 'sozinhas': [...sozinhas], 'quando': quando?.toIso8601String()};

  static Base ler(Object? j) => Base(
      viagens: {for (final e in _mapa(_mapa(j)['viagens']).entries) if (e.value is Map) e.key: _mapa(e.value)},
      patrimonio: Estado._sins(_mapa(j)['patrimonio']),
      monumentos: Estado._sins(_mapa(j)['monumentos']),
      sozinhas: {if (_mapa(j)['sozinhas'] case final List l) ...l.whereType<String>()},
      quando: DateTime.tryParse('${_mapa(j)['quando'] ?? ''}'));
}

enum Fica { doPc, doTelemovel, ambos }

/// Uma coisa que se mudou de maneira diferente nos dois lados, e que só a pessoa sabe resolver.
class Duvida {
  Duvida(this.viagem, this.caminho, this.onde, this.doPc, this.doTelemovel, {this.nome = false, this.inteira = false});
  final String viagem, caminho, onde;
  final String doPc, doTelemovel;

  /// É um nome: ficar com os dois não faz sentido.
  final bool nome;

  /// Os dias já não batem certo: escolhe-se a viagem inteira.
  final bool inteira;
  String get chave => '$viagem/$caminho';
}

class _SemConserto implements Exception {
  const _SemConserto();
}

/// Junta duas versões da mesma viagem. O que só mudou num lado passa para o outro. A [base] é a versão de onde ambas partiram.
class _Juncao {
  _Juncao(this.id, this.base, this.escolhas, this.pcMaisNovo);
  final String id;
  final Json? base;
  final Map<String, Fica> escolhas;
  final bool pcMaisNovo;
  final duvidas = <Duvida>[];

  static const _textos = {'name', 'place', 'hope', 'best', 'worst', 'plan', 'text', 'addr', 'note', 'captions', 'names', 'notes', 'who'};
  static const _nomes = {'name', 'place', 'addr', 'who'};
  static const _inteiros = {'at', 'home', 'paths', 'shots'};
  static const _dizer = {
    'place': 'local', 'hope': 'o que esperavas', 'best': 'o melhor', 'worst': 'o pior', 'plan': 'plano', 'addr': 'morada', //
    'note': 'nota', 'captions': 'legenda de uma foto', 'names': 'nome numa foto', 'who': 'quem viajou', 'notes': 'nota numa foto',
  };

  Json junta(Json a, Json b) {
    final r = <String, Object?>{};
    for (final k in {...a.keys, ...b.keys}) {
      final x = k == 'days' ? _dias(a, b) : _valor(k, k, '', base?[k], a[k], b[k]);
      if (x != null) r[k] = x;
    }
    return r;
  }

  /// [o] é o caminho, [k] o campo e [onde] como se diz à pessoa.
  Object? _valor(String o, String k, String onde, Object? base, Object? a, Object? b, {bool inteiro = false}) {
    if (_igual(a, b)) return a;
    if (_igual(a, base)) return b;
    if (_igual(b, base)) return a;
    // Mudar ganha a apagar.
    if (a == null || a == '') return b;
    if (b == null || b == '') return a;
    if (a is String && b is String && _textos.contains(k)) {
      final d = Duvida(id, o, [if (onde.isNotEmpty) onde, if (_dizer[k] case final s?) s else if (k == 'name' && onde.isNotEmpty) 'nome'].join(', '), a, b, nome: _nomes.contains(k));
      duvidas.add(d);
      return switch (escolhas[d.chave] ?? (pcMaisNovo ? Fica.doPc : Fica.doTelemovel)) {
        Fica.doPc => a,
        Fica.doTelemovel => b,
        Fica.ambos => '$b\n\n$a',
      };
    }
    if (!inteiro && a is Map && b is Map) return _campos(o, k, onde, _mapa(base), a.cast(), b.cast());
    if (!inteiro && a is List && b is List) {
      if (_mapas(a).length == a.length && _mapas(b).length == b.length && [...a, ...b].every((x) => (x as Map)['id'] is String)) {
        return _comCodigo(o, _mapas(base), _mapas(a), _mapas(b));
      }
      final p = base is List ? base : const [];
      return _ordem(p, a, b, [for (final x in {...a, ...b}) if (a.contains(x) && b.contains(x) || !p.contains(x)) x]);
    }
    return pcMaisNovo ? a : b;
  }

  Map<String, Object?> _campos(String o, String k, String onde, Json base, Json a, Json b, {Set<String> sem = const {}}) => {
        for (final c in {...a.keys, ...b.keys})
          if (!sem.contains(c))
            // Dentro das legendas e das notas, o campo é o nome da foto.
            if (_valor('$o/$c', _textos.contains(k) ? k : c, onde, base[c], a[c], b[c], inteiro: _inteiros.contains(k) || _inteiros.contains(c) && c != 'paths' && c != 'shots') case final x?) c: x,
      };

  List<Json> _comCodigo(String o, List<Json> base, List<Json> a, List<Json> b) {
    Map<String, Json> por(List<Json> l) => {for (final x in l) '${x['id']}': x};
    final p = por(base), x = por(a), y = por(b), r = <String, Json>{};
    for (final i in {...x.keys, ...y.keys}) {
      if (_um('$o/$i', p[i], x[i], y[i]) case final m?) r[i] = m;
    }
    return [for (final i in _ordem([...p.keys], [...x.keys], [...y.keys], [...r.keys])) r[i]!];
  }

  /// Uma paragem, um ponto ou um alojamento.
  Json? _um(String o, Json? base, Json? a, Json? b) {
    if (_igual(a, b)) return a;
    if (a == null || b == null) {
      final fica = a ?? b;
      // Apagada num lado sem se ter mexido nela no outro.
      return base != null && _igual(fica, base) ? null : fica;
    }
    return _campos(o, '', '${a['name'] ?? ''}', base ?? const {}, a, b);
  }

  /// A ordem de quem a mudou. O que só o outro tem entra a seguir ao que lá tinha antes.
  static List<T> _ordem<T>(List base, List a, List b, List<T> ficam) {
    final s = ficam.toSet();
    List<Object?> so(List l, Iterable de) => [for (final x in l) if (de.contains(x)) x];
    final comuns = {for (final x in base) if (a.contains(x)) x};
    final mudouA = canonico(so(a, comuns)) != canonico(so(base, comuns));
    final (um, outro) = mudouA || base.isEmpty ? (a, b) : (b, a);
    final r = [for (final x in um) if (s.contains(x)) x as T];
    for (final (i, x) in outro.indexed) {
      if (!s.contains(x) || r.contains(x)) continue;
      var onde = 0;
      for (var j = i - 1; j >= 0; j--) {
        final k = r.indexOf(outro[j] as T);
        if (k >= 0) {
          onde = k + 1;
          break;
        }
      }
      r.insert(onde, x as T);
    }
    return [...r, for (final x in ficam) if (!r.contains(x)) x];
  }

  static Map<String, int> _ondeEsta(List<Json> dias) => {
        for (final (i, d) in dias.indexed)
          for (final p in _mapas(d['stops'])) '${p['id']}': i
      };

  /// Os dias de uma versão deixaram de ser os mesmos: entrou ou saiu um a meio, ou a viagem começa noutra data.
  static bool _andaram(Json v, Json base) {
    final d = _mapas(v['days']), p = _mapas(base['days']);
    if (v['from'] != base['from'] && d.length != p.length) return true;
    if (d.length == p.length) return false;
    final x = _ondeEsta(d), y = _ondeEsta(p), comuns = x.keys.where(y.containsKey);
    if (comuns.any((i) => x[i] != y[i])) return true;
    return [for (var i = 0; i < math.min(d.length, p.length); i++) i].any((i) => '${p[i]['text'] ?? ''}' != '' && d.indexWhere((z) => z['text'] == p[i]['text']) > i);
  }

  List<Json> _dias(Json va, Json vb) {
    final p = base, a = _mapas(va['days']), b = _mapas(vb['days']);
    if (p != null) {
      final q = _mapas(p['days']);
      if (_igual(a, q)) return b;
      if (_igual(b, q)) return a;
      if (_andaram(va, p) || _andaram(vb, p)) throw const _SemConserto();
    } else if (a.length != b.length && va['from'] != vb['from']) {
      throw const _SemConserto();
    }
    final q = p == null ? const <Json>[] : _mapas(p['days']);
    // As paragens juntam-se todas primeiro: uma pode ter mudado de dia num lado e de texto no outro.
    Map<String, Json> todas(List<Json> l) => {for (final d in l) for (final s in _mapas(d['stops'])) '${s['id']}': s};
    final sp = todas(q), sa = todas(a), sb = todas(b), op = _ondeEsta(q), oa = _ondeEsta(a), ob = _ondeEsta(b);
    final juntas = <String, Json>{}, dia = <String, int>{};
    for (final i in {...sa.keys, ...sb.keys}) {
      final m = _um('stop/$i', sp[i], sa[i], sb[i]);
      if (m == null) continue;
      juntas[i] = m;
      dia[i] = oa[i] == null ? ob[i]! : ob[i] == null || oa[i] != op[i] ? oa[i]! : ob[i]!;
    }
    // Um dia que um lado tirou do fim só sai se lá não ficou nada.
    var n = math.max(a.length, b.length);
    while (n > 1 && n > math.min(a.length, b.length) && p != null && q.length >= n) {
      final k = n - 1, resta = k < a.length ? a[k] : b[k];
      if (dia.containsValue(k) || !_igual({...resta}..remove('stops'), {...q[k]}..remove('stops'))) break;
      n--;
    }
    List<String> codigos(List<Json> l, int i) => [if (i < l.length) for (final s in _mapas(l[i]['stops'])) '${s['id']}'];
    return [
      for (var i = 0; i < n; i++)
        {
          ..._campos('dia/$i', '', 'dia ${i + 1}', i < q.length ? q[i] : const {}, i < a.length ? a[i] : const {}, i < b.length ? b[i] : const {}, sem: const {'stops', 'paths'}),
          'paths': _campos('dia/$i/paths', 'paths', '', _mapa(i < q.length ? q[i]['paths'] : null), _mapa(i < a.length ? a[i]['paths'] : null), _mapa(i < b.length ? b[i]['paths'] : null)),
          'stops': [for (final s in _ordem(codigos(q, i), codigos(a, i), codigos(b, i), [for (final e in dia.entries) if (e.value == i) e.key])) juntas[s]!],
        }
    ];
  }
}

enum Lado { pc, telemovel, ambos }

/// Uma viagem que existe nos dois lados e já não está igual.
class Alterada {
  Alterada(this.id, this.nome, this.quem, this.duvidas);
  final String id, nome;

  /// Onde se mexeu.
  final Lado quem;
  final List<Duvida> duvidas;
}

/// Uma viagem que já esteve nos dois lados e foi apagada num.
class Apagada {
  Apagada(this.id, this.nome, this.onde, this.mudou);
  final String id, nome;

  /// Em que lado a apagaram, e se depois disso ainda se mexeu nela no outro.
  final Lado onde;
  final bool mudou;
}

enum Destino { manter, apagar, repor }

/// O que um aparelho tem de fazer. Vai pela rede para o telemóvel e fica no PC para ele próprio.
class Ordem {
  Ordem({Map<String, Json>? viagens, Set<String>? apagar, Map<String, bool?>? patrimonio, Map<String, bool?>? monumentos, this.lar})
      : viagens = viagens ?? {},
        apagar = apagar ?? {},
        patrimonio = patrimonio ?? {},
        monumentos = monumentos ?? {};
  final Map<String, Json> viagens;
  final Set<String> apagar;
  final Map<String, bool?> patrimonio, monumentos;
  Json? lar;

  bool get vazia => viagens.isEmpty && apagar.isEmpty && patrimonio.isEmpty && monumentos.isEmpty && lar == null;
  Set<String> get fotos => {for (final v in viagens.values) ...fotosDe(v)};

  Json paraJson() => {'viagens': viagens, 'apagar': [...apagar], 'patrimonio': patrimonio, 'monumentos': monumentos, 'lar': lar};

  static Ordem ler(Object? j) {
    final o = Ordem(lar: _mapa(j)['lar'] is Map ? _mapa(_mapa(j)['lar']) : null);
    for (final e in _mapa(_mapa(j)['viagens']).entries) {
      final v = viagemInteira(e.value);
      if (v == null || v['id'] != e.key) throw FormatException('viagem ${e.key}');
      o.viagens[e.key] = v;
    }
    for (final x in (_mapa(j)['apagar'] as List? ?? const [])) {
      if (x is! String || !idBom.hasMatch(x)) throw const FormatException('apagar');
      o.apagar.add(x);
    }
    for (final (k, m) in [('patrimonio', o.patrimonio), ('monumentos', o.monumentos)]) {
      m.addAll({for (final e in _mapa(_mapa(j)[k]).entries) if (e.value is bool?) e.key: e.value as bool?});
    }
    return o;
  }
}

/// As duas ordens e o que se guarda para a próxima vez.
class Acordo {
  Acordo(this.pc, this.telemovel, this.base, this.semFotos);
  final Ordem pc, telemovel;
  final Base base;

  /// Fotos que nenhum dos dois tem.
  final int semFotos;
}

/// O que há a fazer entre os dois aparelhos, antes de se mexer em alguma coisa.
class Plano {
  Plano(this.pc, this.telemovel, this.base) {
    final b = base;
    for (final id in {...pc.viagens.keys, ...telemovel.viagens.keys}) {
      final a = pc.viagens[id], t = telemovel.viagens[id], p = b?.viagens[id];
      if (a != null && t != null) {
        if (_igual(a, t)) {
          iguais++;
          continue;
        }
        alteradas.add(Alterada(id, _nome(t), p == null ? Lado.ambos : _igual(t, p) ? Lado.pc : _igual(a, p) ? Lado.telemovel : Lado.ambos, _junta(id, const {}).$2));
      } else if (p != null || (b?.sozinhas.contains(id) ?? false)) {
        if (!b!.sozinhas.contains(id)) apagadas.add(Apagada(id, _nome(a ?? t!), a == null ? Lado.pc : Lado.telemovel, !_igual(a ?? t, p)));
      } else {
        (a == null ? paraOPc : paraOTelemovel).add(id);
      }
    }
    int porNome(String x, String y) => compara(x, y);
    alteradas.sort((x, y) => porNome(x.nome, y.nome));
    apagadas.sort((x, y) => porNome(x.nome, y.nome));
    for (final (m, n) in [(pc.patrimonio, telemovel.patrimonio), (pc.monumentos, telemovel.monumentos)]) {
      for (final k in {...m.keys, ...n.keys}) {
        if (m[k] != n[k]) marcas++;
      }
    }
  }
  final Estado pc, telemovel;
  final Base? base;
  final paraOPc = <String>[], paraOTelemovel = <String>[];
  final alteradas = <Alterada>[];
  final apagadas = <Apagada>[];
  int iguais = 0;

  /// Monumentos marcados que ainda não estão nos dois.
  int marcas = 0;

  static String _nome(Json v) => '${v['name']}'.isEmpty ? 'Viagem' : '${v['name']}';
  static int compara(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  String nomeDe(String id) => _nome(pc.viagens[id] ?? telemovel.viagens[id] ?? const {'name': ''});

  bool get _lar => (pc.lar == null) != (telemovel.lar == null);

  /// Nada a perguntar nem a passar.
  bool get igual => paraOPc.isEmpty && paraOTelemovel.isEmpty && alteradas.isEmpty && apagadas.isEmpty && marcas == 0 && !_lar;
  List<Duvida> get duvidas => [for (final a in alteradas) ...a.duvidas];

  /// As fotos que as viagens novas levam consigo.
  int fotosNovas(List<String> ids, Estado de) => {for (final id in ids) ...fotosDe(de.viagens[id]!)}.length;

  (Json?, List<Duvida>) _junta(String id, Map<String, Fica> escolhas) {
    final a = pc.viagens[id]!, b = telemovel.viagens[id]!, p = base?.viagens[id];
    final j = _Juncao(id, p, escolhas, (pc.quando[id] ?? DateTime(2000)).isAfter(telemovel.quando[id] ?? DateTime(2000)));
    try {
      final r = viagemInteira(jsonDecode(jsonEncode(Viagem.ler(j.junta(a, b))!.paraJson())));
      if (r != null) return (r, j.duvidas);
    } on _SemConserto {
      // Segue para a escolha da viagem inteira.
    }
    String diz(Json v, Estado e) => [
          conta(_mapas(v['days']).length, 'dia', 'dias'),
          conta({for (final d in _mapas(v['days'])) for (final s in _mapas(d['stops'])) s['id']}.length, 'sítio', 'sítios'),
          conta(fotosDe(v).length, 'foto', 'fotos'),
        ].join(', ');
    final d = Duvida(id, 'inteira', 'os dias mudaram nos dois', diz(a, pc), diz(b, telemovel), inteira: true);
    final fica = escolhas[d.chave] ?? (j.pcMaisNovo ? Fica.doPc : Fica.doTelemovel);
    return (fica == Fica.doPc ? a : b, [d]);
  }

  static bool? _marca(bool? p, bool? a, bool? b) => a == b
      ? a
      : a == p
          ? b
          : b == p
              ? a
              : true;

  /// As que mudam mesmo alguma coisa em quem recebe. [quem] é o lado que recebe.
  List<Alterada> alteradasPara(Lado quem) => quem == Lado.ambos ? alteradas : [for (final x in alteradas) if (x.quem != quem) x];

  /// [quem] é o lado que recebe. Só num sentido, o outro fica exatamente como estava, e o que não passou volta a aparecer da próxima vez.
  Acordo resolver({bool atualizar = true, Map<Lado, Destino> destinos = const {}, Map<String, Fica> escolhas = const {}, DateTime? agora, Lado quem = Lado.ambos}) {
    final aoPc = quem != Lado.telemovel, aoTel = quem != Lado.pc;
    final op = Ordem(), ot = Ordem(), ficam = <String, Json>{}, sozinhas = <String>{};
    for (final id in {...pc.viagens.keys, ...telemovel.viagens.keys}) {
      final a = pc.viagens[id], t = telemovel.viagens[id];
      if (a != null && t != null && _igual(a, t)) ficam[id] = a;
      if ((a == null || t == null) && (base?.sozinhas.contains(id) ?? false)) sozinhas.add(id);
    }
    for (final id in aoPc ? paraOPc : const <String>[]) {
      ficam[id] = op.viagens[id] = telemovel.viagens[id]!;
    }
    for (final id in aoTel ? paraOTelemovel : const <String>[]) {
      ficam[id] = ot.viagens[id] = pc.viagens[id]!;
    }
    for (final x in alteradas) {
      final a = pc.viagens[x.id]!, t = telemovel.viagens[x.id]!;
      if (!atualizar) {
        // Da próxima vez parte-se do mesmo ponto, para se voltar a perguntar.
        if (base?.viagens[x.id] case final p?) ficam[x.id] = p;
        continue;
      }
      final (r, d) = _junta(x.id, escolhas);
      if (d.any((d) => d.inteira && escolhas[d.chave] == Fica.ambos)) {
        // Ficam as duas, lado a lado: a do PC passa a ter outro código.
        final id = novoId(), outra = viagemInteira(jsonDecode(jsonEncode({...a, 'id': id})))!;
        if (!aoTel) {
          ficam[x.id] = op.viagens[x.id] = t;
          op.viagens[id] = outra;
        } else if (!aoPc) {
          // O PC fica com a dele, por isso é a do telemóvel que passa a ter outro código.
          ficam[x.id] = ot.viagens[x.id] = a;
          ot.viagens[id] = viagemInteira(jsonDecode(jsonEncode({...t, 'id': id})))!;
        } else {
          ficam[x.id] = op.viagens[x.id] = t;
          ficam[id] = op.viagens[id] = ot.viagens[id] = outra;
        }
        continue;
      }
      // Num só sentido, parte-se da próxima vez da versão de quem não mudou.
      ficam[x.id] = !aoTel ? t : !aoPc ? a : r!;
      if (aoPc && !_igual(r, a)) op.viagens[x.id] = r!;
      if (aoTel && !_igual(r, t)) ot.viagens[x.id] = r!;
    }
    for (final x in apagadas) {
      final noPc = x.onde == Lado.pc, resta = noPc ? telemovel.viagens[x.id]! : pc.viagens[x.id]!;
      var faz = destinos[x.onde] ?? Destino.manter;
      // Nunca se mexe no lado que não recebe.
      if (faz == Destino.apagar && !(noPc ? aoTel : aoPc) || faz == Destino.repor && !(noPc ? aoPc : aoTel)) faz = Destino.manter;
      switch (faz) {
        case Destino.manter:
          sozinhas.add(x.id);
        case Destino.apagar:
          (noPc ? ot : op).apagar.add(x.id);
        case Destino.repor:
          ficam[x.id] = (noPc ? op : ot).viagens[x.id] = resta;
      }
    }
    Map<String, bool> marcas(Map<String, bool> a, Map<String, bool> t, Map<String, bool>? p, Map<String, bool?> doPc, Map<String, bool?> doTel) {
      final r = <String, bool>{};
      for (final k in {...a.keys, ...t.keys}) {
        final m = _marca(p?[k], a[k], t[k]);
        if (aoPc && m != a[k]) doPc[k] = m;
        if (aoTel && m != t[k]) doTel[k] = m;
        if ((!aoTel ? t[k] : !aoPc ? a[k] : m) case final f?) r[k] = f;
      }
      return r;
    }

    final mp = marcas(pc.patrimonio, telemovel.patrimonio, base?.patrimonio, op.patrimonio, ot.patrimonio);
    final mm = marcas(pc.monumentos, telemovel.monumentos, base?.monumentos, op.monumentos, ot.monumentos);
    if (aoPc && pc.lar == null) op.lar = telemovel.lar;
    if (aoTel && telemovel.lar == null) ot.lar = pc.lar;
    final todas = {...op.fotos, ...ot.fotos};
    return Acordo(op, ot, Base(viagens: ficam, patrimonio: mp, monumentos: mm, sozinhas: sozinhas, quando: agora ?? DateTime.now()),
        todas.where((f) => !pc.fotos.containsKey(f) && !telemovel.fotos.containsKey(f)).length);
  }
}
