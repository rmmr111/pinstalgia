import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/cidades.dart' show SemRede;
import 'especie.dart';
import 'mapas.dart';
import 'modelos.dart';
import 'paises.dart';
import 'procura_web.dart';
import 'texto.dart';

enum Estado { certo, duvida, falta }

/// Uma linha de um ficheiro, a caminho de ser paragem ou alojamento.
class SitioLido {
  SitioLido(this.nome, {this.morada = '', this.nota = '', this.hora = '', this.dia = 0, this.coord, this.dormir = false});
  String nome;
  final String morada, nota, hora;
  int dia;
  Coord? coord;
  bool dormir;
  late Estado estado = coord == null ? Estado.falta : Estado.certo;

  /// O que a procura deu, quando não há certeza.
  List<AchadoWeb> candidatos = const [];

  /// Nome do que ficou marcado, para a pessoa conferir.
  String marcado = '';
}

/// Uma viagem lida de uma tabela ou de um mapa, antes de ser criada.
class Esboco {
  Esboco(this.nome, this.sitios, this.nDias, {this.inicio, this.percursos = const []});
  final String nome;
  final List<SitioLido> sitios;
  final int nDias;
  final DateTime? inicio;
  final List<LinhaLida> percursos;

  Iterable<SitioLido> com(Estado e) => sitios.where((s) => s.estado == e);

  // ---------- ler ----------

  static const _meses = {
    'jan': 1, 'fev': 2, 'feb': 2, 'fevereiro': 2, 'mar': 3, 'abr': 4, 'apr': 4, 'avr': 4, 'mai': 5, 'may': 5, 'mag': 5, 'jun': 6, 'giu': 6, 'jui': 6,
    'jul': 7, 'lug': 7, 'ago': 8, 'aug': 8, 'aou': 8, 'set': 9, 'sep': 9, 'out': 10, 'oct': 10, 'ott': 10, 'okt': 10, 'nov': 11, 'dez': 12, 'dec': 12, 'dic': 12, //
  };

  /// Uma data escrita de quase qualquer forma.
  static DateTime? data(String s) {
    DateTime? d(int a, int m, int x) {
      if (a < 100) a += a < 70 ? 2000 : 1900;
      final r = DateTime(a, m, x);
      return a > 1900 && a < 2200 && r.month == m && r.day == x ? r : null;
    }

    if (RegExp(r'\b(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b').firstMatch(s) case final m?) {
      return d(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    if (RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b').firstMatch(s) case final m?) {
      return d(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    final t = simplificar(s);
    if (RegExp(r'\b(\d{1,2}) (?:de )?([a-z]{3})[a-z]* (?:de )?(\d{4})\b').firstMatch(t) case final m? when _meses[m[2]] != null) {
      return d(int.parse(m[3]!), _meses[m[2]]!, int.parse(m[1]!));
    }
    if (RegExp(r'\b([a-z]{3})[a-z]* (\d{1,2}) (\d{4})\b').firstMatch(t) case final m? when _meses[m[1]] != null) {
      return d(int.parse(m[3]!), _meses[m[1]]!, int.parse(m[2]!));
    }
    return null;
  }

  /// "Dia 3", "Day 3", ou só um número.
  static int? numeroDoDia(String s) {
    final t = simplificar(s);
    final m = RegExp(r'\b(?:dia|day|giorno|jour|tag) (\d{1,3})\b').firstMatch(t) ?? RegExp(r'^(\d{1,2})$').firstMatch(t);
    return m == null ? null : int.parse(m[1]!);
  }

  static String horaDe(String s) {
    final m = RegExp(r'\b([01]?\d|2[0-3])[:hH]([0-5]\d)\b').firstMatch(s);
    return m == null ? '' : '${m[1]!.padLeft(2, '0')}:${m[2]}';
  }

  static bool ehDormir(String nome, String nota) {
    final t = ' ${simplificar('$nome $nota')} ';
    if (RegExp(r'\bb\s*&\s*b\b', caseSensitive: false).hasMatch(nome)) return true;
    return RegExp(' (alojamento|hotel|hostel|airbnb|pousada|dormida|accommodation|lodging|guesthouse|alloggio|albergo|alojamiento) ').hasMatch(t) &&
        !RegExp(' (restaurante|restaurant|ristorante|bar|perto do hotel) ').hasMatch(' ${simplificar(nota)} ');
  }

  /// Arruma as linhas em dias: pelo número do dia, se o houver, ou pelas datas.
  static Esboco? _monta(String nome, List<(SitioLido, String)> l, {List<LinhaLida> percursos = const []}) {
    if (l.isEmpty) return null;
    final numeros = [for (final (_, d) in l) numeroDoDia(d)], datas = [for (final (_, d) in l) data(d)];
    DateTime? inicio;
    var n = 1;
    if (numeros.nonNulls.length * 2 > l.length) {
      final primeiro = numeros.nonNulls.reduce((a, b) => a < b ? a : b), base = primeiro < 1 ? primeiro : 1;
      var antes = 0;
      for (final (i, (s, _)) in l.indexed) {
        s.dia = antes = (numeros[i] == null ? antes : numeros[i]! - base).clamp(0, 89);
        if (datas[i] case final d? when inicio == null && numeros[i] != null) inicio = DateTime(d.year, d.month, d.day - s.dia);
      }
    } else if (datas.nonNulls.isNotEmpty) {
      inicio = datas.nonNulls.reduce((a, b) => a.isBefore(b) ? a : b);
      var antes = 0;
      for (final (i, (s, _)) in l.indexed) {
        final d = datas[i];
        s.dia = antes = d == null
            ? antes
            : DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(inicio.year, inicio.month, inicio.day)).inDays.clamp(0, 89);
      }
    }
    for (final (s, _) in l) {
      if (s.dia >= n) n = s.dia + 1;
    }
    return Esboco(nome, [for (final (s, _) in l) s], n, inicio: inicio, percursos: percursos);
  }

  /// Uma tabela com nomes e, de preferência, moradas e dias. Nulo se não se percebe.
  static Esboco? daTabela(List<List<String>> t, String nome) {
    if (t.length < 2) return null;
    final topo = [for (final c in t.first) simplificar(c).split(' ').toSet()], usadas = <int>{};
    int col(Set<String> que) {
      for (final (i, c) in topo.indexed) {
        if (!usadas.contains(i) && c.any(que.contains)) {
          usadas.add(i);
          return i;
        }
      }
      return -1;
    }

    final la = col(const {'lat', 'latitude'}), lo = col(const {'lon', 'lng', 'long', 'longitude'});
    final ad = col(const {'morada', 'endereco', 'address', 'localizacao', 'location', 'direccion', 'adresse', 'indirizzo'});
    final nm = col(const {'nome', 'name', 'titulo', 'title', 'local', 'sitio', 'place', 'lugar', 'paragem', 'stop', 'atividade', 'activity'});
    final dd = col(const {'dia', 'data', 'day', 'date', 'fecha', 'giorno'}), hr = col(const {'hora', 'horas', 'time', 'horario'});
    final nt = col(const {'nota', 'notas', 'note', 'notes', 'descricao', 'description', 'observacoes', 'comentario', 'comentarios', 'comment'});
    final tp = col(const {'tipo', 'type', 'categoria', 'category'});
    if (nm < 0 && ad < 0 || ad < 0 && dd < 0 && la < 0) return null;
    final l = <(SitioLido, String)>[];
    for (final r in t.skip(1).take(1000)) {
      String g(int i) => i < 0 || i >= r.length ? '' : r[i].replaceAll(RegExp(r'\s+'), ' ').trim();
      final n = g(nm).isEmpty ? g(ad).split(',').first.trim() : g(nm);
      if (n.isEmpty) continue;
      final c = Coord(double.tryParse(g(la).replaceAll(',', '.')) ?? double.nan, double.tryParse(g(lo).replaceAll(',', '.')) ?? double.nan);
      l.add((
        SitioLido(n,
            morada: g(ad), nota: g(nt), hora: horaDe(g(hr)), coord: c.valida && (c.lat != 0 || c.lon != 0) ? c : null, dormir: ehDormir(n, '${g(nt)} ${g(tp)}')),
        g(dd)
      ));
    }
    return _monta(nome, l);
  }

  static final _colunaDoDia = RegExp(r'\b(dia|data|day|date|fecha)\b');

  /// Um mapa do My Maps. Com [camadas], cada camada é um dia.
  static Esboco? doMapa(MapaLido m, String nome, {bool camadas = false}) {
    String dado(MarcaLida p, RegExp que) =>
        [for (final e in p.mais.entries) if (que.hasMatch(simplificar(e.key)) && e.value.trim().isNotEmpty) e.value.trim()].firstOrNull ?? '';
    String diaDe(MarcaLida p) {
      final d = dado(p, _colunaDoDia);
      if (d.isNotEmpty) return d;
      return [for (final x in p.nota.split('\n')) if (_colunaDoDia.hasMatch(simplificar(x.split(':').first)) && x.contains(':')) x.split(':').skip(1).join(':').trim()]
              .firstOrNull ??
          '';
    }

    final l = <(SitioLido, String)>[];
    var comDia = 0, k = 0;
    for (final c in m.camadas.entries) {
      if (c.value.marcas.isEmpty) continue;
      k++;
      final daCamada = numeroDoDia(c.key) != null || data(c.key) != null;
      for (final p in c.value.marcas) {
        final d = diaDe(p), dia = d.isNotEmpty ? d : daCamada ? c.key : camadas ? 'dia $k' : '';
        if (dia.isNotEmpty) comDia++;
        final nota = dado(p, RegExp(r'\b(nota|notas|notes|note|descricao|description|comentarios?)\b'));
        final limpa = nota.isNotEmpty
            ? nota
            : [for (final x in p.nota.split('\n')) if (!p.mais.keys.any((q) => q.isNotEmpty && x.startsWith('$q:'))) x].join('\n').trim();
        l.add((
          SitioLido(p.nome.isEmpty ? 'Sítio ${l.length + 1}' : p.nome,
              morada: dado(p, RegExp(r'\b(morada|endereco|address|localizacao|location)\b')),
              nota: limpa,
              hora: horaDe(dado(p, RegExp(r'\b(hora|horas|time)\b'))),
              coord: p.coord,
              dormir: ehDormir(p.nome, limpa)),
          dia
        ));
      }
    }
    if (comDia * 2 < l.length) return null;
    return _monta(m.nome.isEmpty ? nome : m.nome, l, percursos: m.linhas.toList());
  }

  // ---------- encontrar ----------

  static const _emIngles = {
    'italy': 'IT', 'italia': 'IT', 'switzerland': 'CH', 'svizzera': 'CH', 'schweiz': 'CH', 'suisse': 'CH', 'spain': 'ES', 'espana': 'ES', 'france': 'FR',
    'germany': 'DE', 'deutschland': 'DE', 'austria': 'AT', 'osterreich': 'AT', 'greece': 'GR', 'united kingdom': 'GB', 'uk': 'GB', 'england': 'GB',
    'scotland': 'GB', 'wales': 'GB', 'ireland': 'IE', 'netherlands': 'NL', 'nederland': 'NL', 'belgium': 'BE', 'luxembourg': 'LU', 'denmark': 'DK',
    'sweden': 'SE', 'norway': 'NO', 'finland': 'FI', 'iceland': 'IS', 'poland': 'PL', 'czechia': 'CZ', 'czech republic': 'CZ', 'slovakia': 'SK',
    'hungary': 'HU', 'romania': 'RO', 'bulgaria': 'BG', 'croatia': 'HR', 'slovenia': 'SI', 'serbia': 'RS', 'bosnia and herzegovina': 'BA', 'montenegro': 'ME',
    'albania': 'AL', 'north macedonia': 'MK', 'turkey': 'TR', 'turkiye': 'TR', 'cyprus': 'CY', 'malta': 'MT', 'estonia': 'EE', 'latvia': 'LV', 'lithuania': 'LT',
    'ukraine': 'UA', 'russia': 'RU', 'morocco': 'MA', 'maroc': 'MA', 'algeria': 'DZ', 'tunisia': 'TN', 'egypt': 'EG', 'israel': 'IL', 'jordan': 'JO',
    'united arab emirates': 'AE', 'uae': 'AE', 'qatar': 'QA', 'oman': 'OM', 'saudi arabia': 'SA', 'india': 'IN', 'nepal': 'NP', 'sri lanka': 'LK',
    'thailand': 'TH', 'vietnam': 'VN', 'cambodia': 'KH', 'laos': 'LA', 'malaysia': 'MY', 'singapore': 'SG', 'indonesia': 'ID', 'philippines': 'PH',
    'japan': 'JP', 'china': 'CN', 'south korea': 'KR', 'korea': 'KR', 'taiwan': 'TW', 'hong kong': 'HK', 'australia': 'AU', 'new zealand': 'NZ',
    'united states': 'US', 'usa': 'US', 'canada': 'CA', 'mexico': 'MX', 'cuba': 'CU', 'dominican republic': 'DO', 'costa rica': 'CR', 'panama': 'PA',
    'colombia': 'CO', 'peru': 'PE', 'bolivia': 'BO', 'chile': 'CL', 'argentina': 'AR', 'uruguay': 'UY', 'brazil': 'BR', 'cape verde': 'CV', 'cabo verde': 'CV',
    'south africa': 'ZA', 'namibia': 'NA', 'mozambique': 'MZ', 'angola': 'AO', 'kenya': 'KE', 'tanzania': 'TZ', 'senegal': 'SN', 'madagascar': 'MG',
    'mauritius': 'MU', 'seychelles': 'SC', 'maldives': 'MV', //
  };

  static String? paisDaParte(String s) {
    final q = simplificar(s);
    if (nacoes.values.any((n) => simplificar(n) == q)) return 'GB';
    return _emIngles[q] ?? paises.entries.where((e) => simplificar(e.value) == q).firstOrNull?.key;
  }

  /// A cidade de uma morada: a última parte que é nome de terra, no país escrito no fim.
  static Lugar? cidadeDaMorada(String morada, Lugares l) {
    final p = [for (final x in morada.split(',')) x.trim()].where((x) => x.isNotEmpty).toList();
    String? pais;
    if (p.isNotEmpty) pais = paisDaParte(p.last);
    if (pais != null && p.length > 1) p.removeLast();
    for (final x in p.reversed) {
      final q = simplificar(x.replaceAll(RegExp(r'\b\d{4,5}(-\d{3})?\b'), ''));
      if (q.length < 2) continue;
      Lugar? b;
      for (final t in l.terras) {
        if (pais != null && t.pais != pais || b != null && t.gente <= b.gente) continue;
        final o = '|${t.outros}|';
        if (t.chave == q || o.contains('|$q|') || t.gente > 20 && (o.contains('|$q ') || o.contains(' $q|'))) b = t;
      }
      if (b != null) return b;
    }
    return null;
  }

  static const _exigentes = {'stazione', 'aeroporto'};

  static double _nota(SitioLido s, String achado, Set<String> fora) {
    final parte = s.morada.split(',').first, a = palavrasDe(achado);
    // Uma estação não é a igreja com o mesmo nome.
    final pede = {...palavrasDe(s.nome), ...palavrasDe(parte)}.intersection(_exigentes);
    if (pede.isNotEmpty && a.intersection(pede).isEmpty) return 0;
    final x = parecidos(s.nome, achado, fora), y = parecidos(parte, achado, fora);
    return x > y ? x : y;
  }

  /// Procura só com o que a app já sabe.
  static bool semRede(SitioLido s, Lugares l) {
    if (s.coord != null) return true;
    final c = cidadeDaMorada(s.morada.isEmpty ? s.nome : s.morada, l);
    if (c == null) return false;
    final fora = {...palavrasDe(c.nome), for (final o in c.outros.split('|').take(12)) ...palavrasDe(o)};
    // A própria terra, ou uma terra pequena ao lado, como Murano.
    final partes = s.morada.split(',').map((p) => p.trim()).toList();
    if (simplificar(partes.first) case final q when q == simplificar(s.nome) && q != c.chave) {
      final t = l.terras.where((t) => t.chave == q && km(t.coord, c.coord) < 20).firstOrNull;
      if (t != null) {
        s
          ..coord = t.coord
          ..marcado = t.nome
          ..estado = Estado.certo;
        return true;
      }
    }
    if (palavrasDe(partes.first).difference(fora).isEmpty) {
      final igual = palavrasDe(s.nome).difference(fora).isEmpty;
      s
        ..coord = c.coord
        ..marcado = c.nome
        ..estado = igual ? Estado.certo : Estado.duvida;
      return igual;
    }
    Lugar? b;
    var m = .94;
    for (final x in l.sitios) {
      if ((x.coord.lat - c.coord.lat).abs() > .12 || (x.coord.lon - c.coord.lon).abs() > .2) continue;
      var n = _nota(s, x.nome, fora);
      for (final o in x.outros.split('|')) {
        if (o.isEmpty) continue;
        final k = _nota(s, o, fora);
        if (k > n) n = k;
      }
      if (n > m) {
        m = n;
        b = x;
      }
    }
    if (b == null) return false;
    s
      ..coord = b.coord
      ..marcado = b.nome
      ..estado = Estado.certo;
    return true;
  }

  /// Procura na internet. Deixa em dúvida o que não tem o mesmo nome.
  static Future<void> comRede(SitioLido s, Lugares l, ProcuraWeb web) async {
    final c = cidadeDaMorada(s.morada.isEmpty ? s.nome : s.morada, l);
    final fora = c == null ? const <String>{} : {...palavrasDe(c.nome), for (final o in c.outros.split('|').take(12)) ...palavrasDe(o)};
    final perguntas = {
      if (s.morada.isNotEmpty) s.morada,
      [s.nome.replaceAll(RegExp(r'[?"]'), ''), if (c != null && !palavrasDe(s.nome).containsAll(palavrasDe(c.nome))) c.nome].join(', '),
    };
    final achados = <AchadoWeb>[];
    AchadoWeb? b;
    var m = 0.0;
    for (final q in perguntas) {
      for (final x in await web.procurar(q, perto: c?.coord)) {
        if (c != null && km(x.coord, c.coord) > 60) continue;
        if (!achados.any((y) => y.nome == x.nome && km(y.coord, x.coord) < .2)) achados.add(x);
        final n = _nota(s, x.nome, fora);
        if (n > m) {
          m = n;
          b = x;
        }
      }
      if (m >= .6) break;
    }
    if (achados.isEmpty) return;
    final x = b ?? achados.first;
    s
      ..candidatos = achados.take(6).toList()
      ..coord = x.coord
      ..marcado = [x.nome, x.morada].where((t) => t.isNotEmpty).join(', ')
      ..estado = m >= .6 ? Estado.certo : Estado.duvida;
  }

  /// Procura tudo o que falta. [aoAndar] recebe quantos já foram. Devolve falso se ficou sem rede.
  Future<bool> encontrar(Lugares l, ProcuraWeb web, void Function(int, int) aoAndar, {bool Function()? parar}) async {
    final faltam = [for (final s in sitios) if (s.estado != Estado.certo) s];
    final online = <SitioLido>[];
    for (final (i, s) in faltam.indexed) {
      if (!semRede(s, l)) online.add(s);
      // Folga para o ecrã responder.
      if (i % 4 == 3) await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    var feitos = faltam.length - online.length;
    aoAndar(feitos, faltam.length);
    var falhas = 0;
    for (final s in online) {
      if (parar?.call() ?? false) return true;
      try {
        await comRede(s, l, web);
        falhas = 0;
      } on SemRede {
        return false;
      } catch (_) {
        if (++falhas > 3) return false;
      }
      aoAndar(++feitos, faltam.length);
    }
    return true;
  }

  // ---------- criar ----------

  static Transporte comoIr(Coord a, Coord b, String nomes) {
    final d = km(a, b), p = palavrasDe(nomes);
    if (p.intersection(const {'ferry', 'vaporetto', 'traghetto', 'barco', 'cruzeiro'}).isNotEmpty && d > .3) return Transporte.barco;
    if (d > 700 || d > 150 && p.contains('aeroporto')) return Transporte.aviao;
    if (d < 3.5) return Transporte.pe;
    if (d > 15 && p.intersection(const {'stazione', 'comboio', 'treno', 'express', 'centrale'}).isNotEmpty) return Transporte.comboio;
    return Transporte.carro;
  }

  /// A viagem. O que não tem sítio fica guardado à parte, para localizar depois.
  Viagem criar(String nome, DateTime inicio, {required bool feita, int? cor, String Function(Coord)? paisDe}) {
    final v = Viagem(nome, inicio, List.generate(nDias, (_) => Dia()), feita: feita, cor: cor);
    for (final (i, s) in sitios.indexed) {
      if (s.coord == null) {
        v.porLocalizar.add(PorLocalizar(s.nome,
            morada: s.morada, nota: s.nota, hora: s.hora, dia: s.dia, ordem: i, depois: v.dias[s.dia].paragens.lastOrNull?.id ?? '', dormir: s.dormir));
        continue;
      }
      if (s.dormir) {
        // Fica nas noites deste dia em diante, até haver outro alojamento.
        final seguinte = [for (final x in sitios) if (x.dormir && x.dia > s.dia) x.dia, nDias - 1].reduce((a, b) => a < b ? a : b);
        final ja = v.alojamentos.where((a) => km(a.coord, s.coord!) < .05).firstOrNull;
        final a = ja ?? Alojamento(s.nome, s.coord!, morada: s.morada, nota: s.nota);
        v.dormirEm(a, {...a.noites, for (var n = s.dia; n < (seguinte > s.dia ? seguinte : s.dia + 1) && n < nDias - 1; n++) n});
        continue;
      }
      v.dias[s.dia].paragens.add(Paragem(s.nome, s.coord!, hora: s.hora, plano: s.nota));
    }
    ligarDias(v);
    final l = {for (final p in v.paragens) if (!pelasPalavras(p.nome).$2) paisDe?.call(p.coord) ?? ''}.where((p) => p.isNotEmpty).toList();
    v
      ..local = l.isEmpty
          ? ''
          : l.length > 3
              ? '${l.length} países'
              : l.length == 1
                  ? l.first
                  : '${l.sublist(0, l.length - 1).join(', ')} e ${l.last}'
      ..centro = v.paragens.firstOrNull?.coord;
    return v;
  }

  static void ligarDias(Viagem v) {
    for (final d in v.dias) {
      for (var i = 0; i + 1 < d.paragens.length; i++) {
        final a = d.paragens[i], b = d.paragens[i + 1];
        a.seguinte = comoIr(a.coord, b.coord, '${a.nome} ${b.nome}');
      }
    }
  }
}

/// Junta à viagem um sítio que estava por localizar, no dia e no lugar certos.
void localizar(Viagem v, PorLocalizar x, Coord c) {
  v.porLocalizar.removeWhere((p) => p.id == x.id);
  final i = x.dia.clamp(0, v.dias.length - 1);
  if (x.dormir) {
    final outro = [for (final y in v.porLocalizar) if (y.dormir && y.dia > i) y.dia, v.dias.length - 1].reduce((a, b) => a < b ? a : b);
    final livres = {for (var n = i; n < outro && v.dormida(n) == null; n++) n};
    v.dormirEm(Alojamento(x.nome, c, morada: x.morada, nota: x.nota), livres.isEmpty ? {i} : livres);
    return;
  }
  final d = v.dias[i], p = Paragem(x.nome, c, hora: x.hora, plano: x.nota);
  final onde = x.depois.isEmpty ? 0 : (d.paragens.indexWhere((q) => q.id == x.depois) + 1);
  d.paragens.insert(x.depois.isNotEmpty && onde == 0 ? d.paragens.length : onde, p);
  // Os que vinham a seguir a este continuam a seguir a ele.
  for (final y in v.porLocalizar) {
    if (y.dia == x.dia && y.depois == x.depois && y.ordem > x.ordem) y.depois = p.id;
  }
  final meu = d.paragens.indexOf(p);
  for (var k = meu - 1; k <= meu; k++) {
    if (k < 0 || k + 1 >= d.paragens.length) continue;
    final a = d.paragens[k], b = d.paragens[k + 1];
    if (!d.desenhos.containsKey(Dia.chave(a, b))) a.seguinte = Esboco.comoIr(a.coord, b.coord, '${a.nome} ${b.nome}');
  }
}

/// O que um ficheiro dá quando traz os dias de cada sítio. Nulo quando não traz.
Esboco? esbocoDe(MapaLido m, String nome, {bool camadas = false}) {
  if (m.marcas.any((p) => p.mais['tipo'] == 'paragem')) return null;
  if (m.tabela case final t?) return Esboco.daTabela(t, nome);
  return Esboco.doMapa(m, nome, camadas: camadas);
}
