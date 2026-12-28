import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../mapa/cidades.dart' show SemRede;
import '../mapa/geo.dart';
import 'texto.dart';

/// Um sítio encontrado na internet. Dados do OpenStreetMap.
class AchadoWeb {
  const AchadoWeb(this.nome, this.morada, this.coord, this.tipo);
  final String nome, morada;
  final Coord coord;

  /// Categoria do OpenStreetMap: "hotel", "restaurant", "station"…
  final String tipo;

  bool get dormir => const {'hotel', 'hostel', 'guest_house', 'apartment', 'motel', 'chalet', 'camp_site', 'alpine_hut'}.contains(tipo);

  /// O ícone que lhe fica bem.
  int get icone => switch (tipo) {
        'restaurant' || 'fast_food' || 'food_court' => 2,
        'cafe' || 'bakery' || 'pastry' || 'ice_cream' => 3,
        'museum' || 'gallery' || 'arts_centre' => 12,
        'place_of_worship' || 'church' || 'cathedral' || 'chapel' || 'monastery' || 'mosque' => 10,
        'castle' || 'fort' => 11,
        'viewpoint' => 0,
        'beach' => 1,
        'park' || 'garden' => 16,
        'station' || 'halt' => 42,
        'aerodrome' || 'terminal' => 43,
        'theatre' || 'opera_house' => 31,
        'marketplace' || 'mall' => 38,
        'bridge' => 15,
        'tower' => 14,
        'ruins' || 'archaeological_site' => 13,
        _ => dormir ? 4 : 8,
      };
}

/// Procura moradas e nomes na internet, só quando a pessoa pede.
class ProcuraWeb {
  ProcuraWeb({Future<(int, Uint8List)> Function(Uri)? buscar, this.espera = const Duration(milliseconds: 1100)}) : _buscar = buscar ?? _daRede;
  static final eu = ProcuraWeb();

  final Future<(int, Uint8List)> Function(Uri) _buscar;

  /// Entre pedidos ao Nominatim, que só aceita um por segundo.
  final Duration espera;
  final _feitas = <String, List<AchadoWeb>>{};
  DateTime? _semPhotonAte;
  Future<void> _vez = Future.value();

  static final _cliente = HttpClient()
    ..userAgent = 'Pinstalgia/0.27 (app Android de viagens, uso pessoal)'
    ..connectionTimeout = const Duration(seconds: 6);

  static Future<(int, Uint8List)> _daRede(Uri u) async {
    final r = await (await _cliente.getUrl(u)).close().timeout(const Duration(seconds: 9));
    final b = BytesBuilder(copy: false);
    await for (final p in r.timeout(const Duration(seconds: 9))) {
      b.add(p);
    }
    return (r.statusCode, b.takeBytes());
  }

  /// Um pedido de cada vez. O resultado fica em memória, para não se pedir duas vezes o mesmo.
  /// [rapida] serve enquanto se escreve: só usa o serviço feito para isso.
  Future<List<AchadoWeb>> procurar(String texto, {Coord? perto, int limite = 7, bool rapida = false}) {
    final q = texto.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.length < 3) return Future.value(const []);
    final chave = '$q|${perto?.lat.toStringAsFixed(1)}|${perto?.lon.toStringAsFixed(1)}';
    if (_feitas[chave] case final l?) return Future.value(l);
    final c = Completer<List<AchadoWeb>>();
    _vez = _vez.then((_) async {
      try {
        final l = await _um(q, perto, limite, rapida);
        _feitas[chave] = l;
        c.complete(l);
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }

  Future<List<AchadoWeb>> _um(String q, Coord? perto, int limite, bool rapida) async {
    final agora = DateTime.now();
    if (_semPhotonAte == null || agora.isAfter(_semPhotonAte!)) {
      try {
        final (n, b) = await _buscar(Uri.https('photon.komoot.io', '/api/', {
          'q': q, 'limit': '$limite',
          if (perto != null) ...{'lat': '${perto.lat}', 'lon': '${perto.lon}', 'zoom': '12', 'location_bias_scale': '0.3'}, //
        }));
        if (n == 200) return lerPhoton(b);
      } on SocketException {
        // Pode ser só este serviço. Tenta-se o outro.
      } on TimeoutException {
        // Idem.
      } on HandshakeException {
        // Idem.
      } on HttpException {
        // Idem.
      } on FormatException {
        // Resposta que não se entende.
      }
      _semPhotonAte = agora.add(const Duration(minutes: 3));
    }
    if (rapida) throw const SemRede();
    try {
      await Future<void>.delayed(espera);
      final (n, b) = await _buscar(Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q, 'format': 'jsonv2', 'limit': '$limite', 'accept-language': 'pt', 'addressdetails': '1',
        if (perto != null) 'viewbox': '${perto.lon - .4},${perto.lat + .3},${perto.lon + .4},${perto.lat - .3}', //
      }));
      if (n == 200) return lerNominatim(b);
      throw HttpException('resposta $n');
    } on SocketException {
      // Não há ligação nenhuma: o outro serviço não tem culpa.
      _semPhotonAte = null;
      throw const SemRede();
    } on TimeoutException {
      throw const SemRede();
    } on HandshakeException {
      throw const SemRede();
    }
  }

  static List<AchadoWeb> lerPhoton(Uint8List b) {
    final j = jsonDecode(utf8.decode(b, allowMalformed: true)), o = <AchadoWeb>[];
    for (final f in (j is Map && j['features'] is List ? j['features'] as List : const []).whereType<Map>()) {
      final p = f['properties'], g = f['geometry'];
      if (p is! Map || g is! Map || g['coordinates'] is! List) continue;
      final x = (g['coordinates'] as List).whereType<num>().toList();
      if (x.length < 2) continue;
      String t(String k) => p[k] is String ? (p[k] as String).trim() : '';
      final rua = [t('street'), t('housenumber')].where((s) => s.isNotEmpty).join(' ');
      final nome = t('name').isEmpty ? rua : t('name');
      _poe(o, nome, [if (rua != nome) rua, t('city').isEmpty ? t('county') : t('city'), t('country')], x[1], x[0], t('osm_value'));
    }
    return o;
  }

  static List<AchadoWeb> lerNominatim(Uint8List b) {
    final j = jsonDecode(utf8.decode(b, allowMalformed: true)), o = <AchadoWeb>[];
    for (final p in (j is List ? j : const []).whereType<Map>()) {
      final lat = double.tryParse('${p['lat']}'), lon = double.tryParse('${p['lon']}');
      if (lat == null || lon == null) continue;
      final a = p['address'] is Map ? p['address'] as Map : const {};
      String t(String k) => a[k] is String ? (a[k] as String).trim() : '';
      final rua = [t('road'), t('house_number')].where((s) => s.isNotEmpty).join(' ');
      final nome = p['name'] is String && (p['name'] as String).isNotEmpty ? p['name'] as String : rua;
      final cidade = [t('city'), t('town'), t('village'), t('municipality')].firstWhere((s) => s.isNotEmpty, orElse: () => '');
      _poe(o, nome, [if (rua != nome) rua, cidade, t('country')], lat, lon, '${p['type'] ?? ''}');
    }
    return o;
  }

  static void _poe(List<AchadoWeb> o, String nome, List<String> morada, num lat, num lon, String tipo) {
    final c = Coord(lat.toDouble(), lon.toDouble());
    if (nome.isEmpty || !c.valida) return;
    // A mesma rua ou o mesmo edifício aparecem muitas vezes em bocados.
    if (o.any((x) => x.nome == nome && km(x.coord, c) < .4)) return;
    final m = <String>[];
    for (final s in morada) {
      if (s.isNotEmpty && !m.contains(s) && s != nome) m.add(s);
    }
    o.add(AchadoWeb(nome, m.join(', '), c, tipo));
  }
}

const _vazias = {'di', 'del', 'della', 'delle', 'dell', 'dei', 'degli', 'de', 'da', 'do', 'das', 'dos', 'la', 'il', 'lo', 'gli', 'le', 'el',
  'e', 'a', 'o', 'the', 'of', 'd', 'l', 'and', 'y', 'et', 'du', 'des', 'am', 'der', 'die', 'ex'};
const _iguais = {
  'galeria': 'galleria', 'gallery': 'galleria', 'estatua': 'statua', 'baptisterio': 'battistero', 'batisterio': 'battistero', 'baptistery': 'battistero',
  'campanario': 'campanile', 'estacao': 'stazione', 'station': 'stazione', 'railway': '', 'train': '', 'bahnhof': 'stazione', 'gare': 'stazione',
  'catedral': 'duomo', 'cathedral': 'duomo', 'cattedrale': 'duomo', 'square': 'piazza', 'praca': 'piazza', 'plaza': 'piazza', 'place': 'piazza',
  'palacio': 'palazzo', 'palace': 'palazzo', 'palais': 'palazzo', 'ponte': 'ponte', 'bridge': 'ponte', 'puente': 'ponte', 'pont': 'ponte',
  'igreja': 'chiesa', 'church': 'chiesa', 'iglesia': 'chiesa', 'basilica': 'chiesa', 'eglise': 'chiesa', 'mercado': 'mercato', 'market': 'mercato',
  'museu': 'museo', 'museum': 'museo', 'musee': 'museo', 'aeroporto': 'aeroporto', 'airport': 'aeroporto', 'aeropuerto': 'aeroporto', 'aeroport': 'aeroporto',
  'torre': 'torre', 'tower': 'torre', 'tour': 'torre', 'parque': 'parco', 'park': 'parco', 'castelo': 'castello', 'castle': 'castello', 'castillo': 'castello',
  'teatro': 'teatro', 'theatre': 'teatro', 'theater': 'teatro', 'biblioteca': 'biblioteca', 'library': 'biblioteca', 'jardim': 'giardino', 'garden': 'giardino',
  'jardins': 'giardino', 'gardens': 'giardino', 'giardini': 'giardino', 'sao': 'san', 'santo': 'san', 'st': 'san', 'saint': 'san', 'sant': 'san',
};

Set<String> palavrasDe(String s, [Set<String> fora = const {}]) =>
    {for (final p in simplificar(s).split(' ')) _iguais[p] ?? p}..removeWhere((p) => p.isEmpty || _vazias.contains(p) || fora.contains(p));

/// De 0 a 1, quanto dois nomes querem dizer o mesmo sítio, sem contar com o nome da cidade.
double parecidos(String a, String b, [Set<String> fora = const {}]) {
  final x = palavrasDe(a, fora), y = palavrasDe(b, fora);
  if (x.isEmpty || y.isEmpty) return 0;
  final n = x.intersection(y).length;
  return n / math.max(1, math.min(x.length, y.length)) * .5 + n / x.union(y).length * .5;
}
