import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/troco.dart';
import '../ui/tracos.dart';
import 'cores.dart';
import 'esboco.dart';
import 'modelos.dart';
import 'paginas.dart';
import 'palavras.dart';
import 'texto.dart';
import 'xml.dart';

/// Ficheiros de mapa que outras apps leem. Tudo no telemóvel, sem contas nem ligações.
enum Formato {
  kml('KML', 'application/vnd.google-earth.kml+xml',
      'Google My Maps, Google Earth e a maioria das apps. Leva paragens, percursos e pontos.'),
  gpx('GPX', 'application/gpx+xml', 'Apps de caminhada e aparelhos de GPS. Leva percursos e pontos.'),
  csv('CSV', 'text/csv', 'Tabela simples para folha de cálculo ou My Maps. Só paragens e pontos.');

  const Formato(this.nome, this.tipo, this.nota);
  final String nome, tipo, nota;
}

/// Nome de ficheiro sem sinais que dão problemas.
String nomeDeFicheiro(String s) {
  final o = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (RegExp(r'[A-Za-z0-9 _.-]').hasMatch(c)) {
      o.write(c);
    } else {
      final b = simplificar(c);
      o.write(c == c.toLowerCase() ? b : b.toUpperCase());
    }
  }
  final l = '$o'.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
  return l.isEmpty ? 'Viagem' : l.substring(0, math.min(l.length, 80));
}

String _x(Object? s) => '$s'
    .replaceAll(RegExp('[\x00-\x08\x0b\x0c\x0e-\x1f]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
String _c(double v) => v.toStringAsFixed(5).replaceFirst(RegExp(r'\.?0+$'), '');
String _dataIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _dia(Viagem v, int i) => v.semDatas ? 'Percurso' : 'Dia ${i + 1}, ${v.data(i).day} de ${mes(v.data(i))}';
String _frases(List<String> l) => l.where((s) => s.isNotEmpty).join('. ');

String criarMapa(Formato f, Viagem v, List<List<Troco>> trocos, {int corPadrao = corDeOrigem}) => switch (f) {
      Formato.kml => paraKml(v, trocos, corPadrao: corPadrao),
      Formato.gpx => paraGpx(v, trocos),
      Formato.csv => paraCsv(v),
    };

String paraKml(Viagem v, List<List<Troco>> trocos, {int corPadrao = corDeOrigem}) {
  final h = legivel(v.cor ?? corPadrao, 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  // O KML escreve as cores ao contrário: azul, verde, vermelho.
  final cor = 'ff${h.substring(4)}${h.substring(2, 4)}${h.substring(0, 2)}';
  String mais(Map<String, Object?> m) =>
      '<ExtendedData>${[for (final e in m.entries) if (e.value != null && e.value != '') '<Data name="${e.key}"><value>${_x(e.value)}</value></Data>'].join()}</ExtendedData>';
  String marca(String nome, String nota, Map<String, Object?> m, Coord c, String estilo) =>
      '<Placemark><name>${_x(nome)}</name>${nota.isEmpty ? '' : '<description>${_x(nota)}</description>'}<styleUrl>#$estilo</styleUrl>${mais(m)}<Point><coordinates>${_c(c.lon)},${_c(c.lat)}</coordinates></Point></Placemark>';
  final paragens = <List<String>>[], linhas = <List<String>>[];
  for (final (i, d) in v.dias.indexed) {
    paragens.add([
      for (final (j, p) in d.paragens.indexed)
        marca(
            p.nome,
            _frases([p.hora, p.plano]),
            {
              'tipo': 'paragem', 'dia': i + 1, 'ordem': j + 1, 'hora': p.hora, 'plano': p.plano,
              'transporte': j + 1 < d.paragens.length ? p.seguinte.codigo : '', //
            },
            p.coord,
            'paragem')
    ]);
    linhas.add([
      for (final (j, t) in trocos[i].indexed)
        '<Placemark><name>${_x('${t.a.nome} a ${t.b.nome}')}</name><description>${_x('${t.modo.nome}, ${kmDosTrocos([t])}')}</description><styleUrl>#percurso</styleUrl>${mais({
              'tipo': 'percurso', 'dia': i + 1, 'ordem': j + 1, 'transporte': t.modo.codigo, 'km': t.km.toStringAsFixed(2),
              'desenhado': d.desenhos[Dia.chave(t.a, t.b)]?.modo == t.modo ? 'sim' : '', //
            })}<LineString><tessellate>1</tessellate><coordinates>${t.pontos.map((q) => '${_c(q.lon)},${_c(q.lat)}').join(' ')}</coordinates></LineString></Placemark>'
    ]);
  }
  final pontos = [
    for (final p in v.pontos)
      marca(
          p.nome,
          _frases([p.morada, p.nota]),
          {
            'tipo': 'ponto', 'icone': iconesPontos[p.icone].nome, 'favorito': p.favorito ? 'sim' : '', 'morada': p.morada,
            'nota': p.nota, //
          },
          p.coord,
          p.favorito ? 'favorito' : 'ponto')
  ];
  String pasta(String n, Iterable<String> l) => l.isEmpty ? '' : '<Folder><name>${_x(n)}</name>${l.join('\n')}</Folder>\n';
  // O My Maps aceita dez camadas. Em viagens longas junta tudo em três.
  final cabe = paragens.where((d) => d.isNotEmpty).length + (pontos.isEmpty ? 0 : 1) <= 10;
  String estilo(String id, String cor, String icone) =>
      '<Style id="$id"><IconStyle><color>$cor</color><Icon><href>http://maps.google.com/mapfiles/kml/paddle/$icone.png</href></Icon></IconStyle></Style>';
  return '<?xml version="1.0" encoding="UTF-8"?>\n<kml xmlns="http://www.opengis.net/kml/2.2"><Document><name>${_x(v.nome)}</name><description>${_x(periodo(v))}</description>${mais({
        'inicio': _dataIso(v.inicio), 'dias': v.dias.length, 'tipoviagem': v.memoria() ? 'mem' : 'plan',
        'semdatas': v.semDatas ? 'sim' : '', 'local': v.local,
        'cor': v.cor?.toRadixString(16).padLeft(6, '0'), //
      })}\n${estilo('paragem', 'ff1a1917', 'wht-blank')}${estilo('ponto', cor, 'wht-circle')}${estilo('favorito', cor, 'wht-stars')}<Style id="percurso"><LineStyle><color>$cor</color><width>3</width></LineStyle></Style>\n'
      '${cabe ? [for (var i = 0; i < v.dias.length; i++) pasta(_dia(v, i), [...paragens[i], ...linhas[i]])].join() : pasta('Paragens', paragens.expand((d) => d)) + pasta('Percursos', linhas.expand((d) => d))}'
      '${pasta('Pontos', pontos)}</Document></kml>\n';
}

String paraGpx(Viagem v, List<List<Troco>> trocos) {
  String marca(Coord c, String nome, String nota) =>
      '<wpt lat="${_c(c.lat)}" lon="${_c(c.lon)}"><name>${_x(nome)}</name>${nota.isEmpty ? '' : '<desc>${_x(nota)}</desc>'}</wpt>\n';
  final o = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="Pinstalgia" xmlns="http://www.topografix.com/GPX/1/1"><metadata><name>${_x(v.nome)}</name></metadata>\n');
  for (final (i, d) in v.dias.indexed) {
    for (final p in d.paragens) {
      o.write(marca(p.coord, p.nome, _frases([_dia(v, i), p.hora, p.plano])));
    }
  }
  for (final p in v.pontos) {
    o.write(marca(p.coord, p.nome, _frases([p.morada, p.nota])));
  }
  for (final (i, l) in trocos.indexed) {
    if (l.isEmpty) continue;
    o.write('<trk><name>${_x(_dia(v, i))}</name>');
    for (final t in l) {
      o.write('<trkseg>${t.pontos.map((q) => '<trkpt lat="${_c(q.lat)}" lon="${_c(q.lon)}"/>').join()}</trkseg>');
    }
    o.write('</trk>\n');
  }
  return '$o</gpx>\n';
}

String paraCsv(Viagem v) {
  String q(Object? x) {
    var s = '$x';
    // Um texto que comece por = não pode virar fórmula na folha de cálculo.
    if (RegExp(r'^[=+@\t\r]|^-\D').hasMatch(s)) s = "'$s";
    return RegExp('[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final l = <List<Object>>[
    ['Nome', 'Latitude', 'Longitude', 'Tipo', 'Dia', 'Hora', 'Favorito', 'Morada', 'Nota'],
    for (final (i, d) in v.dias.indexed)
      for (final p in d.paragens) [p.nome, _c(p.coord.lat), _c(p.coord.lon), 'Paragem', i + 1, p.hora, '', '', p.plano],
    for (final p in v.pontos)
      [
        p.nome, _c(p.coord.lat), _c(p.coord.lon), iconesPontos[p.icone].nome, '', '', p.favorito ? 'sim' : '', p.morada,
        p.nota, //
      ],
  ];
  return '\ufeff${l.map((r) => r.map(q).join(',')).join('\r\n')}\r\n';
}

// ---------- ler ----------

class MarcaLida {
  MarcaLida(this.nome, this.coord, this.nota, this.mais);
  final String nome, nota;
  final Coord coord;
  final Map<String, String> mais;
}

class LinhaLida {
  LinhaLida(this.pontos, this.mais);
  final List<Coord> pontos;
  final Map<String, String> mais;
}

class CamadaLida {
  final marcas = <MarcaLida>[], linhas = <LinhaLida>[];
}

/// Erro com uma explicação que se pode mostrar à pessoa.
class ErroDeLeitura implements Exception {
  const ErroDeLeitura(this.texto);
  final String texto;
}

class MapaLido {
  String nome = '';
  Map<String, String> mais = const {};
  final camadas = <String, CamadaLida>{};

  /// As linhas de uma tabela com moradas ou dias.
  List<List<String>>? tabela;
  CamadaLida camada(String n) => camadas.putIfAbsent(n, CamadaLida.new);
  Iterable<MarcaLida> get marcas => camadas.values.expand((c) => c.marcas);
  Iterable<LinhaLida> get linhas => camadas.values.expand((c) => c.linhas);

  static String textoDe(Uint8List b) {
    if (b.length > 1 && (b[0] == 0xFF && b[1] == 0xFE || b[0] == 0xFE && b[1] == 0xFF)) {
      final d = ByteData.sublistView(b), e = b[0] == 0xFF ? Endian.little : Endian.big;
      return String.fromCharCodes([for (var i = 2; i + 1 < b.length; i += 2) d.getUint16(i, e)]);
    }
    try {
      return utf8.decode(b);
    } on FormatException {
      return latin1.decode(b);
    }
  }

  static String _curto(String s, int n) => s.length <= n ? s : s.substring(0, n);
  static String _limpo(String s, [int n = 600]) => _curto(
      semEntidades(semEntidades(s)
              .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n')
              .replaceAll(RegExp(r'<[^>]*>'), ''))
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim(),
      n);

  static MapaLido ler(String texto) {
    final t = texto.replaceFirst('\ufeff', '').trimLeft(), m = MapaLido();
    if (t.isEmpty || t.substring(0, math.min(2000, t.length)).contains('\x00')) throw const FormatException('Não é texto');
    if (t[0] == '<') {
      final r = lerXml(t);
      if (r.nome == 'kml') {
        m._kml(r);
      } else if (r.nome == 'gpx') {
        m._gpx(r);
      } else {
        throw const FormatException('Não é um mapa');
      }
    } else if (t[0] == '{') {
      m._geojson(jsonDecode(t));
    } else {
      m._csv(t);
    }
    m.camadas.removeWhere((_, c) => c.marcas.isEmpty && c.linhas.isEmpty);
    if (m.camadas.isEmpty && m.tabela == null) throw const ErroDeLeitura('Este ficheiro não tem sítios nem percursos.');
    return m;
  }

  static bool _serve(Coord c) => c.valida && (c.lat != 0 || c.lon != 0);

  static List<Coord> _coords(String s) => [
        for (final p in s.trim().split(RegExp(r'\s+')))
          if (p.split(',') case final q when q.length > 1)
            if (Coord(double.tryParse(q[1]) ?? double.nan, double.tryParse(q[0]) ?? double.nan) case final c when _serve(c)) c
      ];

  static Map<String, String> _dados(No n) => {
        for (final d in n.filho('ExtendedData')?.todos('Data') ?? const <No>[])
          d.atributos['name'] ?? '': _curto(d.valor('value'), 1000)
      };

  void _kml(No raiz) {
    final doc = raiz.todos('Document').firstOrNull ?? raiz;
    nome = doc.valor('name');
    mais = _dados(doc);
    for (final p in raiz.todos('Placemark')) {
      final c = camada(p.pai?.nome == 'Folder' ? p.pai!.valor('name') : '');
      final n = _curto(p.valor('name'), 200), nota = _limpo(p.valor('description')), d = _dados(p);
      for (final x in p.todos('Point')) {
        final q = _coords(x.valor('coordinates')).firstOrNull;
        if (q != null) c.marcas.add(MarcaLida(n, q, nota, d));
      }
      for (final x in p.todos('LineString')) {
        final q = _coords(x.valor('coordinates'));
        if (q.length > 1) c.linhas.add(LinhaLida(q, d));
      }
      for (final x in p.todos('Track')) {
        final q = [for (final y in x.todos('coord')) ..._coords(y.texto.split(RegExp(r'\s+')).take(2).join(','))];
        if (q.length > 1) c.linhas.add(LinhaLida(q, d));
      }
    }
    if (camadas.isEmpty && raiz.todos('NetworkLink').isNotEmpty) {
      throw const ErroDeLeitura('Este KML só tem uma ligação à internet. Exporta-o de novo com os dados incluídos.');
    }
  }

  void _gpx(No raiz) {
    Coord c(No n) => Coord(double.tryParse(n.atributos['lat'] ?? '') ?? double.nan, double.tryParse(n.atributos['lon'] ?? '') ?? double.nan);
    nome = raiz.filho('metadata')?.valor('name') ?? '';
    for (final w in raiz.todos('wpt')) {
      final q = c(w), nota = w.valor('desc');
      if (_serve(q)) {
        camada('').marcas.add(MarcaLida(_curto(w.valor('name'), 200), q, _limpo(nota.isEmpty ? w.valor('cmt') : nota), const {}));
      }
    }
    for (final k in [...raiz.todos('trk'), ...raiz.todos('rte')]) {
      final rota = k.nome == 'rte', n = k.valor('name');
      if (nome.isEmpty) nome = n;
      for (final s in rota ? [k] : k.todos('trkseg')) {
        final q = s.todos(rota ? 'rtept' : 'trkpt').map(c).where(_serve).toList();
        if (q.length > 1) camada(n.isEmpty ? 'Percurso' : n).linhas.add(LinhaLida(q, const {}));
      }
    }
  }

  void _geojson(Object? j) {
    final l = j is Map ? (j['type'] == 'FeatureCollection' ? j['features'] : j['type'] == 'Feature' ? [j] : null) : null;
    if (l is! List) throw const FormatException('Não é GeoJSON');
    if ((j as Map)['name'] case final String s) nome = s;
    Coord c(Object? p) => p is List && p.length > 1 && p[0] is num && p[1] is num
        ? Coord((p[1] as num).toDouble(), (p[0] as num).toDouble())
        : const Coord(double.nan, 0);
    for (final f in l.whereType<Map>()) {
      final p = f['properties'] is Map ? f['properties'] as Map : const {}, g = f['geometry'];
      if (g is! Map || g['coordinates'] is! List) continue;
      final onde = p['location'] ?? p['Location'];
      String um(List<Object?> v) => '${v.firstWhere((x) => x is String && x.isNotEmpty, orElse: () => '')}';
      final sitio = onde is Map ? onde : const {};
      final n = _curto(um([p['name'], p['Name'], p['title'], p['Title'], sitio['name'], sitio['Business Name']]), 200);
      final nota = _limpo(um([p['description'], p['desc'], p['Comment'], sitio['address'], sitio['Address']]));
      final x = g['coordinates'] as List;
      if (g['type'] == 'Point') {
        if (_serve(c(x))) camada('').marcas.add(MarcaLida(n, c(x), nota, const {}));
      } else if (g['type'] == 'LineString' || g['type'] == 'MultiLineString') {
        for (final s in g['type'] == 'LineString' ? [x] : x.whereType<List>()) {
          final q = s.map(c).where(_serve).toList();
          if (q.length > 1) camada('').linhas.add(LinhaLida(q, const {}));
        }
      }
    }
  }

  static List<List<String>> _tabela(String t) {
    final fim = t.indexOf('\n'), topo = fim < 0 ? t : t.substring(0, fim);
    int n(String c) => c.allMatches(topo).length;
    final sep = n(';') > n(',') ? ';' : topo.contains('\t') ? '\t' : ',', o = <List<String>>[];
    var r = <String>[], aspas = false;
    final f = StringBuffer();
    void campo() {
      r.add('$f');
      f.clear();
    }

    for (var i = 0; i < t.length; i++) {
      final c = t[i];
      if (aspas) {
        if (c != '"') {
          f.write(c);
        } else if (i + 1 < t.length && t[i + 1] == '"') {
          f.write('"');
          i++;
        } else {
          aspas = false;
        }
      } else if (c == '"') {
        aspas = true;
      } else if (c == sep) {
        campo();
      } else if (c == '\n') {
        campo();
        o.add(r);
        r = [];
      } else if (c != '\r') {
        f.write(c);
      }
    }
    if (f.isNotEmpty || r.isNotEmpty) {
      campo();
      o.add(r);
    }
    return o.where((r) => r.any((c) => c.isNotEmpty)).toList();
  }

  void _csv(String t) {
    final l = _tabela(t);
    if (l.isEmpty) throw const FormatException('Tabela vazia');
    final topo = l.first.map(simplificar).toList();
    int col(String nomes) => topo.indexWhere((h) => nomes.split('|').contains(h));
    final la = col('lat|latitude|y'), lo = col('lon|lng|long|longitude|x'), wkt = col('wkt|geometry');
    final nm = col('nome|name|titulo|title|local|place'), nt = col('nota|notas|note|notes|descricao|description|comment|comentario');
    final ad = col('morada|address|endereco'), tp = col('tipo|type'), fv = col('favorito'), dd = col('dia'), hr = col('hora');
    // Uma tabela só com moradas, ou com o dia de cada sítio, lê-se de outra maneira.
    if (Esboco.daTabela(l, '') case final e? when wkt < 0 && (la < 0 || lo < 0 || e.nDias > 1)) tabela = l;
    if (wkt < 0 && (la < 0 || lo < 0)) {
      if (tabela == null) throw const ErroDeLeitura('Este CSV precisa de uma coluna com o nome e outra com a morada, ou com a latitude e a longitude.');
      return;
    }
    for (final r in l.skip(1)) {
      String g(int i) => i < 0 || i >= r.length ? '' : r[i].replaceFirst(RegExp(r"^'(?=[=+@-])"), '').trim();
      double n(int i) => double.tryParse(g(i).replaceAll(',', '.')) ?? double.nan;
      final nota = _limpo(g(nt)), paragem = simplificar(g(tp)) == 'paragem' && (int.tryParse(g(dd)) ?? 0) > 0;
      final d = {
        'morada': g(ad), 'icone': g(tp), 'favorito': g(fv),
        if (paragem) ...{'tipo': 'paragem', 'dia': g(dd), 'hora': g(hr), 'plano': g(nt)}, //
      };
      if (wkt >= 0) {
        final w = g(wkt);
        final c = [
          for (final x in RegExp(r'(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)').allMatches(w))
            Coord(double.parse(x[2]!), double.parse(x[1]!))
        ].where(_serve).toList();
        if (w.toUpperCase().startsWith('POINT') && c.isNotEmpty) {
          camada('').marcas.add(MarcaLida(_curto(g(nm), 200), c.first, nota, d));
        } else if (w.toUpperCase().startsWith('LINESTRING') && c.length > 1) {
          camada('').linhas.add(LinhaLida(c, const {}));
        }
      } else if (_serve(Coord(n(la), n(lo)))) {
        camada('').marcas.add(MarcaLida(_curto(g(nm), 200), Coord(n(la), n(lo)), nota, d));
      }
    }
  }
}

const _porNome = {
  'praia': 1, 'restaurante': 2, 'tasca': 2, 'cafe': 3, 'pastelaria': 3, 'hotel': 4, 'hostel': 4, 
  'fonte': 5, 'lago': 20, 'lagoa': 20, 'lake': 20, 'montanha': 21, 'monte': 21, 'serra': 21, 'mount': 21, 'floresta': 22,
  'forest': 22, 'ilha': 23, 'island': 23, 'vulcao': 24, 'palacio': 26, 'palace': 26, 'estatua': 27, 'mesquita': 29,
  'mosque': 29, 'moinho': 30, 'teatro': 31, 'estadio': 32, 'zoo': 34, 'aquario': 34, 'termas': 35, 'adega': 37, 'vinhas': 37,
  'campismo': 39, 'camping': 39, 'trilho': 40, 'marina': 41, 'estacao': 42, 'aeroporto': 43, 'airport': 43, 'estacionamento': 6, 'mercado': 38, 'loja': 9, 'igreja': 10, 'catedral': 10, 'se': 10, 'capela': 10,
  'mosteiro': 10, 'castelo': 11, 'forte': 11, 'museu': 12, 'ruinas': 13, 'templo': 28, 'temple': 28, 'torre': 14, 'farol': 25, 'lighthouse': 25,
  'ponte': 15, 'jardim': 16, 'parque': 16, 'cascata': 17, 'gruta': 18, 'miradouro': 0, 'beach': 1, 'restaurant': 2,
  'church': 10, 'castle': 11, 'museum': 12, 'tower': 14, 'bridge': 15, 'park': 16, //
};

int iconePeloNome(String nome) {
  final s = ' ${simplificar(nome)} ';
  for (final e in _porNome.entries) {
    if (s.contains(' ${e.key} ')) return e.value;
  }
  return 8;
}

/// O que um ficheiro de mapa dá quando vira viagem.
class MapaEmViagem {
  MapaEmViagem(this.dias, this.pontos);
  final List<Dia> dias;
  final List<Ponto> pontos;
}

Ponto pontoDe(MarcaLida m, Lugares l) {
  final d = m.mais, i = iconesPontos.indexWhere((x) => simplificar(x.nome) == simplificar(d['icone'] ?? ''));
  return Ponto(m.nome.isEmpty ? l.nomeDe(m.coord) : m.nome, m.coord, i >= 0 ? i : iconePeloNome(m.nome),
      favorito: d['favorito'] == 'sim', nota: d['tipo'] == 'ponto' ? d['nota'] ?? '' : m.nota, morada: d['morada'] ?? '');
}

List<Coord> _menosPontos(List<Coord> p) {
  const n = 700;
  return p.length <= n ? p : [for (var i = 0; i < n; i++) p[(i * (p.length - 1) / (n - 1)).round()]];
}

/// Os ficheiros desta app trazem o dia de cada paragem. Nos outros, cada camada com percursos dá um dia.
MapaEmViagem emViagem(MapaLido m, Lugares l) {
  int n(String? s) => int.tryParse(s ?? '') ?? 0;
  Transporte? modo(String? s) => Transporte.values.where((t) => t.codigo == s).firstOrNull;
  final todas = m.marcas.toList();
  final minhas = todas.where((p) => p.mais['tipo'] == 'paragem' && n(p.mais['dia']) > 0 && n(p.mais['dia']) <= 90).toList();
  List<Ponto> pontos(Iterable<MarcaLida> r) => r.take(2000).map((p) => pontoDe(p, l)).toList();
  if (minhas.isNotEmpty) {
    final quantos = [n(m.mais['dias']), for (final p in minhas) n(p.mais['dia'])].reduce(math.max).clamp(1, 90);
    final dias = <Dia>[];
    for (var i = 1; i <= quantos; i++) {
      final daqui = [for (final (k, p) in minhas.indexed) if (n(p.mais['dia']) == i) (n(p.mais['ordem']), k, p)]
        ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
      dias.add(Dia([
        for (final (_, _, p) in daqui)
          Paragem(p.nome.isEmpty ? l.nomeDe(p.coord) : p.nome, p.coord,
              hora: RegExp(r'^\d\d:\d\d$').hasMatch(p.mais['hora'] ?? '') ? p.mais['hora']! : '',
              plano: p.mais['plano'] ?? '',
              seguinte: modo(p.mais['transporte']) ?? Transporte.carro)
      ]));
    }
    for (final x in m.linhas) {
      final i = n(x.mais['dia']) - 1, j = n(x.mais['ordem']) - 1;
      if (i < 0 || i >= dias.length || j < 0 || j + 1 >= dias[i].paragens.length) continue;
      final a = dias[i].paragens[j], b = dias[i].paragens[j + 1];
      if (x.mais['desenhado'] != 'sim') continue;
      dias[i].desenhos[Dia.chave(a, b)] = Desenho(_menosPontos(x.pontos), comprimento(x.pontos), a.seguinte);
    }
    return MapaEmViagem(dias, pontos(todas.where((p) => !minhas.contains(p))));
  }
  final usadas = <MarcaLida>{}, dias = <Dia>[];
  for (final c in m.camadas.values) {
    if (c.linhas.isEmpty) continue;
    final d = Dia();
    Paragem junta(Coord q) {
      final ja = d.paragens.lastOrNull;
      if (ja != null && km(ja.coord, q) < .3) return ja;
      MarcaLida? perto;
      for (final p in todas) {
        if (km(p.coord, q) < .3 && (perto == null || km(p.coord, q) < km(perto.coord, q))) perto = p;
      }
      if (perto != null) usadas.add(perto);
      final s = Paragem(perto != null && perto.nome.isNotEmpty ? perto.nome : l.nomeDe(q), q);
      d.paragens.add(s);
      return s;
    }

    void liga(Paragem a, Paragem b, List<Coord> p) {
      final k = comprimento(p);
      a.seguinte = k > 40 ? Transporte.carro : Transporte.pe;
      d.desenhos[Dia.chave(a, b)] = Desenho(_menosPontos(p), k, a.seguinte);
    }

    for (final x in c.linhas.take(40)) {
      final p = x.pontos, a = junta(p.first), b = junta(p.last);
      if (!identical(a, b)) {
        liga(a, b, p);
        continue;
      }
      // Volta que acaba onde começou: para também a meio, para se poder ver.
      final meio = p.length ~/ 2;
      if (km(a.coord, p[meio]) < .3) continue;
      final s = Paragem(l.nomeDe(p[meio]), p[meio]), f = Paragem(a.nome, a.coord);
      d.paragens.addAll([s, f]);
      liga(a, s, p.sublist(0, meio + 1));
      liga(s, f, p.sublist(meio));
    }
    if (d.paragens.isNotEmpty) dias.add(d);
  }
  return MapaEmViagem(
      dias.take(90).toList(),
      pontos(todas.where((p) => !usadas.contains(p) && !usadas.any((q) => q.nome == p.nome && km(p.coord, q.coord) < .3))));
}
