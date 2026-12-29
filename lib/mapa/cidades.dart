import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../dados/lar.dart';
import '../dados/modelos.dart';
import '../dados/passeio.dart';
import 'atlas.dart';
import 'geo.dart';
import 'mosaico.dart';

/// Uma parte de cidade que vale a pena ter no telemóvel.
class ZonaDaCidade {
  ZonaDaCidade(this.nome, this.quadros);
  final String nome;
  final Set<(int, int)> quadros;

  /// Quanto se conta descarregar, em bytes. O que fica guardado é menos.
  int get aBaixar => quadros.length * 150000;
}

/// Um mapa guardado, sem o abrir.
class MapaGuardado {
  MapaGuardado(this.id, this.nome, this.quadros, this.bytes, this.leve);
  final String id, nome;
  final Set<(int, int)> quadros;
  final int bytes;
  final bool leve;

  Map<String, Object?> paraJson() =>
      {'id': id, 'nome': nome, 'quadros': [for (final (x, y) in quadros) ...[x, y]], 'bytes': bytes, 'leve': leve};

  static MapaGuardado? ler(Object? j) {
    if (j is! Map || j['quadros'] is! List) return null;
    final q = (j['quadros'] as List).whereType<int>().toList();
    return MapaGuardado('${j['id']}', '${j['nome']}', {for (var i = 0; i + 1 < q.length; i += 2) (q[i], q[i + 1])},
        j['bytes'] is int ? j['bytes'] as int : 0, j['leve'] == true);
  }
}

class SemRede implements Exception {
  const SemRede();
}

/// Mapas de ruas das cidades: descarregam-se uma vez e ficam no telemóvel.
class Cidades extends ChangeNotifier {
  Cidades(this._pasta, {this.buscar = _daRede});
  final Directory _pasta;

  /// Vai buscar um endereço. Nos testes não há rede.
  final Future<Uint8List> Function(Uri) buscar;

  final guardados = <MapaGuardado>[];
  final _abertos = <String, MapaDeCidade>{}, _aAbrir = <String>{};

  /// Quantos mapas fazem falta ao mesmo tempo na vista de agora.
  int _aVista = 0;
  final _rotas = <String, List<Coord>>{};

  /// Nome do que se está a descarregar, quantos já vieram e quantos são.
  (String, int, int)? emCurso;

  File get _indice => File('${_pasta.path}/indice.json');
  File get _dasRotas => File('${_pasta.path}/rotas.json');
  File _ficheiro(String id) => File('${_pasta.path}/$id.cidade');

  static final _cliente = HttpClient()
    ..userAgent = 'Pinstalgia/0.27 (app Android de viagens; mapas offline)'
    ..connectionTimeout = const Duration(seconds: 12)
    ..maxConnectionsPerHost = 4;

  static Future<Uint8List> _daRede(Uri u) async {
    final r = await (await _cliente.getUrl(u)).close().timeout(const Duration(seconds: 25));
    final b = BytesBuilder(copy: false);
    await for (final p in r.timeout(const Duration(seconds: 25))) {
      b.add(p);
    }
    if (r.statusCode == 404 || r.statusCode == 204) return Uint8List(0);
    if (r.statusCode != 200) throw HttpException('resposta ${r.statusCode}', uri: u);
    return b.takeBytes();
  }

  Future<void> abrir() async {
    try {
      await _pasta.create(recursive: true);
      if (await _indice.exists()) {
        final j = jsonDecode(await _indice.readAsString());
        for (final m in (j as List).map(MapaGuardado.ler).nonNulls) {
          if (await _ficheiro(m.id).exists()) guardados.add(m);
        }
      }
      if (await _dasRotas.exists()) {
        final j = jsonDecode(await _dasRotas.readAsString()) as Map;
        for (final e in j.entries) {
          final n = (e.value as List).cast<num>();
          _rotas['${e.key}'] = [for (var i = 0; i + 1 < n.length; i += 2) Coord(n[i].toDouble(), n[i + 1].toDouble())];
        }
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] abrir: $e');
    }
    notifyListeners();
  }

  Future<void> _gravaIndice() async {
    final f = File('${_indice.path}.novo');
    await f.writeAsString(jsonEncode([for (final m in guardados) m.paraJson()]), flush: true);
    await f.rename(_indice.path);
  }

  Future<void> apagarTudo() async {
    for (final m in [...guardados]) {
      await apagar(m.id);
    }
    _rotas.clear();
    if (await _dasRotas.exists()) await _dasRotas.delete();
  }

  int get ocupado => guardados.fold(0, (n, m) => n + m.bytes);

  /// Há ruas guardadas neste sítio, e não só a água.
  bool temRuas(Coord c) {
    final q = QuadroDaCidade.de(c);
    return guardados.any((m) => !m.leve && m.quadros.contains(q));
  }

  // ---------- desenhar ----------

  /// Os mapas que tocam nesta zona do mapa. Os que faltam abrir abrem-se e avisam.
  List<MapaDeCidade> aVista(double x0, double y0, double x1, double y1) {
    if (guardados.isEmpty) return const [];
    final a = QuadroDaCidade.de(Coord(latDe(y0), x0)), b = QuadroDaCidade.de(Coord(latDe(y1), x1)), o = <MapaDeCidade>[];
    var n = 0;
    for (final m in guardados) {
      if (!m.quadros.any((q) => q.$1 >= a.$1 && q.$1 <= b.$1 && q.$2 >= a.$2 && q.$2 <= b.$2)) continue;
      n++;
      final c = _abertos.remove(m.id);
      if (c != null) {
        o.add(_abertos[m.id] = c);
      } else {
        abrirMapa(m.id);
      }
    }
    _aVista = n;
    return o;
  }

  static MapaDeCidade _ler(Uint8List b) => MapaDeCidade.ler(b);

  Future<MapaDeCidade?> abrirMapa(String id) async {
    if (_abertos[id] case final c?) return c;
    if (!_aAbrir.add(id)) return null;
    try {
      final c = await compute(_ler, await _ficheiro(id).readAsBytes());
      _abertos[id] = c;
      while (_abertos.length > (_aVista > 4 ? _aVista : 4)) {
        _abertos.remove(_abertos.keys.first);
      }
      notifyListeners();
      return c;
    } catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] ler $id: $e');
      return null;
    } finally {
      _aAbrir.remove(id);
    }
  }

  /// Espera pelos mapas desta zona. Serve para imprimir.
  Future<List<MapaDeCidade>> garantir(Iterable<Coord> l) async {
    final q = {for (final c in l) QuadroDaCidade.de(c)}, o = <MapaDeCidade>[];
    for (final m in guardados) {
      if (!m.quadros.any(q.contains)) continue;
      for (var i = 0; i < 100 && _aAbrir.contains(m.id); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (await abrirMapa(m.id) case final c?) o.add(c);
    }
    return o;
  }

  // ---------- caminhos ----------

  static String _chave(Coord a, Coord b, [Transporte t = Transporte.pe]) =>
      '${switch (t.via) { Transporte.pe => '', Transporte.comboio when km(a, b) < 15 => 'carris:', _ => '${t.via.codigo}:' }}${a.lat.toStringAsFixed(5)},${a.lon.toStringAsFixed(5)};${b.lat.toStringAsFixed(5)},${b.lon.toStringAsFixed(5)}';

  /// Caminho guardado quando se libertou espaço.
  List<Coord>? rotaGuardada(Coord a, Coord b, [Transporte t = Transporte.pe]) =>
      _rotas[_chave(a, b, t)] ?? _rotas[_chave(b, a, t)]?.reversed.toList();

  /// Guarda percursos já acertados, para não voltar a precisar das ruas.
  Future<void> guardarRotas(Iterable<(Transporte, List<Coord>)> rotas) async {
    double r(double v) => (v * 1e5).round() / 1e5;
    for (final (t, p) in rotas) {
      if (p.length > 1) _rotas[_chave(p.first, p.last, t)] = p;
    }
    final t = File('${_dasRotas.path}.novo');
    await t.writeAsString(jsonEncode({for (final e in _rotas.entries) e.key: [for (final c in e.value) ...[r(c.lat), r(c.lon)]]}), flush: true);
    await t.rename(_dasRotas.path);
  }

  /// Um mapa com ruas neste sítio.
  MapaGuardado? ruasEm(Coord a) {
    final p = QuadroDaCidade.de(a);
    return guardados.where((m) => !m.leve && m.quadros.contains(p)).firstOrNull;
  }

  /// O mapa com ruas que cobre os dois sítios.
  MapaGuardado? comRuas(Coord a, Coord b) {
    final p = QuadroDaCidade.de(a), q = QuadroDaCidade.de(b);
    return guardados.where((m) => !m.leve && m.quadros.contains(p) && m.quadros.contains(q)).firstOrNull;
  }

  String caminhoDe(String id) => _ficheiro(id).path;

  static List<Coord>? _cabo((List<String>, Coord, Coord) x) =>
      RuasAPe([for (final f in x.$1) ...MapaDeCidade.ler(File(f).readAsBytesSync()).quadros], so: Coisa.funicular).linhaEntre(x.$2, x.$3);

  /// A linha do funicular ou do teleférico entre dois sítios, se estiver num mapa guardado com ruas.
  Future<List<Coord>?> funicular(Coord a, Coord b) async {
    final l = {for (final c in [a, b]) if (ruasEm(c) case final m?) caminhoDe(m.id)};
    if (l.isEmpty) return null;
    try {
      return await compute(_cabo, (l.toList(), a, b));
    } catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] funicular: $e');
      return null;
    }
  }

  static List<String> _nomes((String, List<Coord>) x) {
    final m = MapaDeCidade.ler(File(x.$1).readAsBytesSync());
    return [for (final c in x.$2) if (marcoEm(m, c) case final n when n.isNotEmpty) '$sinalDeMarco$n' else ruaEm(m, c)];
  }

  /// O nome do monumento, com [sinalDeMarco], ou da rua de cada sítio, dos que estão em cidades com ruas guardadas. Vazio quando não há rua por perto.
  Future<Map<String, String>> ruasDe(Map<String, Coord> sitios) async {
    final por = <String, List<String>>{};
    for (final e in sitios.entries) {
      if (ruasEm(e.value) case final m?) (por[m.id] ??= []).add(e.key);
    }
    final o = <String, String>{};
    for (final e in por.entries) {
      final n = await compute(_nomes, (caminhoDe(e.key), [for (final k in e.value) sitios[k]!]));
      for (final (i, k) in e.value.indexed) {
        o[k] = n[i];
      }
    }
    return o;
  }

  // ---------- o que falta ----------

  /// Junta os sítios da viagem em cidades e diz que quadros é preciso ter.
  static List<ZonaDaCidade> zonas(Viagem v, Lugares l, {int? dia}) {
    final sitios = <Coord>[], pares = <(Coord, Coord)>[];
    for (final (i, d) in v.dias.indexed) {
      if (dia != null && i != dia) continue;
      final dela = <Coord>[
        if (v.dormida(i - 1) case final a? when !a.bordo) a.coord,
        for (final p in d.paragens) ...[
          p.coord,
          for (final x in Passeio.de(p)?.passos ?? const <Passo>[]) x.coord,
        ],
        if (v.dormida(i) case final a? when !a.bordo) a.coord,
      ];
      sitios.addAll(dela);
      for (var k = 1; k < dela.length; k++) {
        if (km(dela[k - 1], dela[k]) < 6) pares.add((dela[k - 1], dela[k]));
      }
    }
    if (dia == null) sitios.addAll([for (final p in v.pontos) p.coord]);
    final por = <String, Set<(int, int)>>{};
    String nomeDe(Coord c) => l.cidadeEm(c)?.nome ?? '';
    void junta(String nome, Coord c, double raio) {
      final f = 1 / 111.2, g = f / _cos(c.lat), s = por[nome] ??= {};
      for (final (a, b) in const [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (.7, .7), (-.7, .7), (.7, -.7), (-.7, -.7)]) {
        s.add(QuadroDaCidade.de(Coord(c.lat + a * raio * f, c.lon + b * raio * g)));
      }
    }

    // Uma cidade onde só se apanhou o avião não precisa das ruas.
    final passagem = {for (final p in soDePassagem(v, l)) p.coord}, vistas = {for (final c in sitios) if (!passagem.contains(c)) nomeDe(c)};
    for (final c in sitios) {
      final n = nomeDe(c);
      if (n.isNotEmpty && vistas.contains(n)) junta(n, c, .7);
    }
    for (final (a, b) in pares) {
      final n = nomeDe(a), m = nomeDe(b);
      if (!vistas.contains(n) || !vistas.contains(m) || n.isEmpty || m.isEmpty) continue;
      for (var i = 1; i < 8; i++) {
        junta(n, Coord(a.lat + (b.lat - a.lat) * i / 8, a.lon + (b.lon - a.lon) * i / 8), .3);
      }
    }
    // Um funicular costuma ir até onde já não há cidade.
    for (final (i, d) in v.dias.indexed) {
      if (dia != null && i != dia) continue;
      for (var k = 0; k + 1 < d.paragens.length; k++) {
        final a = d.paragens[k], b = d.paragens[k + 1];
        if (a.seguinte != Transporte.funicular) continue;
        final n = [nomeDe(b.coord), nomeDe(a.coord), b.nome, 'Funicular'].firstWhere((s) => s.isNotEmpty);
        junta(n, a.coord, 1.4);
        junta(n, b.coord, 1.4);
        for (var j = 1; j < 8 && km(a.coord, b.coord) < 12; j++) {
          junta(n, Coord(a.coord.lat + (b.coord.lat - a.coord.lat) * j / 8, a.coord.lon + (b.coord.lon - a.coord.lon) * j / 8), .3);
        }
      }
    }
    // Terras coladas umas às outras ficam num só mapa, com o nome da que tem mais.
    final z = [for (final e in por.entries) ZonaDaCidade(e.key, e.value)]..sort((a, b) => b.quadros.length - a.quadros.length);
    final o = <ZonaDaCidade>[];
    for (final x in z) {
      final mesmo = o.where((y) => y.quadros.any(x.quadros.contains)).firstOrNull;
      mesmo == null ? o.add(x) : mesmo.quadros.addAll(x.quadros);
    }
    return o;
  }

  static double _cos(double lat) {
    // cos por série chega bem para isto e evita divisões por zero nos polos.
    final x = lat.abs().clamp(0, 80) * 3.141592653589793 / 180;
    return 1 - x * x / 2 + x * x * x * x / 24 - x * x * x * x * x * x / 720;
  }

  (String, Set<(int, int)>)? _todosComRuas;

  /// Os quadros que já têm ruas guardadas.
  Set<(int, int)> get comRuasGuardadas {
    final k = [for (final m in guardados) '${m.id}${m.bytes}${m.leve}'].join(' ');
    if (_todosComRuas case (final a, final s) when a == k) return s;
    return (_todosComRuas = (k, _temos())).$2;
  }

  Set<(int, int)> _temos({bool comRuas = true}) => {for (final m in guardados) if (!comRuas || !m.leve) ...m.quadros};

  /// Das zonas da viagem, as que ainda não têm ruas.
  List<ZonaDaCidade> emFalta(List<ZonaDaCidade> l) {
    final t = _temos();
    return [
      for (final z in l)
        if ({for (final q in z.quadros) if (!t.contains(q)) q} case final f when f.isNotEmpty) ZonaDaCidade(z.nome, f)
    ];
  }

  /// Os mapas guardados que servem esta viagem.
  List<MapaGuardado> daViagem(List<ZonaDaCidade> l) =>
      [for (final m in guardados) if (l.any((z) => z.quadros.any(m.quadros.contains))) m];

  // ---------- descarregar ----------

  static const _origem = 'https://tiles.openfreemap.org/planet';
  String? _modelo;

  static QuadroDaCidade _limpa((int, int, Uint8List) x) => QuadroDaCidade.daRede(x.$1, x.$2, x.$3);
  static Uint8List _junta((MapaDeCidade, Uint8List?) x) => (x.$2 == null ? x.$1 : MapaDeCidade.ler(x.$2!).juntar(x.$1)).escrever();

  /// O serviço aceita até 3000 quadros por pedido. Aqui ficamos muito abaixo.
  static const maximo = 260;

  /// Enquanto se exporta, o que vem da internet fica à mão, para não se pedir duas vezes.
  Map<(int, int), QuadroDaCidade>? aMao;

  Future<void> _endereco() async {
    if (_modelo != null) return;
    final j = jsonDecode(utf8.decode(await buscar(Uri.parse(_origem))));
    final t = j is Map && j['tiles'] is List ? '${(j['tiles'] as List).firstOrNull ?? ''}' : '';
    if (!t.startsWith('https://') || !t.contains('{z}')) throw const FormatException('sem endereço dos mapas');
    _modelo = t;
  }

  Uri _uri(int z, int x, int y) => Uri.parse(_modelo!.replaceAll('{z}', '$z').replaceAll('{x}', '$x').replaceAll('{y}', '$y'));

  /// Um quadro tal como vem do serviço, a qualquer nível. Vazio onde não há nada.
  Future<Uint8List> cru(int z, int x, int y) async {
    await _endereco();
    return buscar(_uri(z, x, y));
  }

  Future<QuadroDaCidade> _umQuadro(int x, int y) async {
    if (aMao?[(x, y)] case final q?) return q;
    final u = _uri(QuadroDaCidade.nivel, x, y);
    Uint8List b;
    try {
      b = await buscar(u);
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      b = await buscar(u);
    }
    final q = b.isEmpty ? QuadroDaCidade(x, y, []) : await compute(_limpa, (x, y, b));
    aMao?[(x, y)] = q;
    return q;
  }

  /// Traz quadros só para usar agora: nada fica gravado. O que já veio fica em [aMao], mesmo que a ligação falhe.
  Future<void> trazer(Iterable<(int, int)> quais, {void Function(int, int)? aoAndar}) async {
    aMao ??= {};
    final l = [for (final q in quais) if (!aMao!.containsKey(q)) q];
    if (l.isEmpty) return;
    try {
      await _endereco();
      var i = 0, n = 0;
      Future<void> trabalhador() async {
        while (i < l.length) {
          final (x, y) = l[i++];
          await _umQuadro(x, y);
          aoAndar?.call(++n, l.length);
        }
      }

      await Future.wait([for (var k = 0; k < 4; k++) trabalhador()], eagerError: true);
    } on SocketException catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] sem rede: $e');
      throw const SemRede();
    } on TimeoutException {
      throw const SemRede();
    } on HandshakeException {
      throw const SemRede();
    }
  }

  /// Descarrega uma zona. Lança [SemRede] se não houver ligação.
  Future<void> descarregar(ZonaDaCidade z) async {
    if (emCurso != null) return;
    final l = z.quadros.take(maximo).toList(), feitos = <QuadroDaCidade>[];
    emCurso = (z.nome, 0, l.length);
    notifyListeners();
    try {
      await _endereco();
      var i = 0;
      Future<void> trabalhador() async {
        while (i < l.length) {
          final (x, y) = l[i++];
          feitos.add(await _umQuadro(x, y));
          emCurso = (z.nome, feitos.length, l.length);
          notifyListeners();
        }
      }

      await Future.wait([for (var k = 0; k < 4; k++) trabalhador()], eagerError: true);
      // Se já havia parte desta cidade, junta-se.
      final antes = guardados
          .where((m) => m.quadros.any((q) => l.contains(q) || l.any((r) => (r.$1 - q.$1).abs() <= 1 && (r.$2 - q.$2).abs() <= 1)))
          .firstOrNull;
      final id = antes?.id ?? novoId(), nome = antes?.nome ?? z.nome;
      final b = await compute(_junta, (MapaDeCidade(id, nome, feitos), antes == null ? null : await _ficheiro(id).readAsBytes()));
      final f = File('${_ficheiro(id).path}.novo');
      await f.writeAsBytes(b, flush: true);
      await f.rename(_ficheiro(id).path);
      guardados
        ..removeWhere((m) => m.id == id)
        ..add(MapaGuardado(id, nome, {...l, ...?antes?.quadros}, b.length, false));
      _abertos.remove(id);
      await _gravaIndice();
      debugPrint('[PINSTALGIA_CIDADES] $nome quadros=${l.length} bytes=${b.length}');
    } on SocketException catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] sem rede: $e');
      throw const SemRede();
    } on TimeoutException {
      throw const SemRede();
    } on HandshakeException {
      throw const SemRede();
    } finally {
      emCurso = null;
      notifyListeners();
    }
  }

  // ---------- espaço ----------

  static Uint8List _alivia(Uint8List b) => MapaDeCidade.ler(b).aliviado().escrever();

  /// Tira as ruas e guarda os contornos e os caminhos [rotas] já calculados.
  Future<void> aliviar(String id, Iterable<(Transporte, List<Coord>)> rotas) async {
    final i = guardados.indexWhere((m) => m.id == id);
    if (i < 0 || guardados[i].leve) return;
    await guardarRotas(rotas);
    final b = await compute(_alivia, await _ficheiro(id).readAsBytes()), f = File('${_ficheiro(id).path}.novo');
    await f.writeAsBytes(b, flush: true);
    await f.rename(_ficheiro(id).path);
    final m = guardados[i];
    guardados[i] = MapaGuardado(m.id, m.nome, m.quadros, b.length, true);
    _abertos.remove(id);
    await _gravaIndice();
    notifyListeners();
  }

  Future<void> apagar(String id) async {
    guardados.removeWhere((m) => m.id == id);
    _abertos.remove(id);
    final f = _ficheiro(id);
    if (await f.exists()) await f.delete();
    await _gravaIndice();
    notifyListeners();
  }
}

/// Procura caminhos à parte do ecrã, com as ruas já montadas.
class OficinaDeRuas {
  SendPort? _porta;
  Future<SendPort>? _aAbrir;
  final _pedidos = <int, Completer<List<Coord>?>>{};
  int _n = 0;

  Future<SendPort> _abre() => _aAbrir ??= () async {
        final volta = ReceivePort(), chegou = Completer<SendPort>();
        await Isolate.spawn(_trabalha, volta.sendPort);
        volta.listen((m) {
          if (m is SendPort) {
            chegou.complete(m);
          } else if (m is List) {
            final r = m[1];
            _pedidos.remove(m[0])?.complete(r is Float64List ? [for (var i = 0; i < r.length; i += 2) Coord(r[i], r[i + 1])] : null);
          }
        });
        return _porta = await chegou.future;
      }();

  static void _trabalha(SendPort volta) {
    final porta = ReceivePort(), ruas = <String, RuasAPe>{};
    volta.send(porta.sendPort);
    porta.listen((m) {
      m as List;
      Float64List? r;
      try {
        final id = m[1] as String;
        final x = ruas.remove(id) ?? (m[2] is List
            ? RuasAPe([for (final f in (m[2] as List).cast<String>()) ...MapaDeCidade.ler(File(f).readAsBytesSync(), z: 11).quadros], carro: true, z: 11, longe: 5)
            : RuasAPe(MapaDeCidade.ler(File(m[2] as String).readAsBytesSync()).quadros, carro: id.endsWith('carro'), so: id.endsWith('carris') ? Coisa.comboio : null));
        ruas[id] = x;
        while (ruas.length > 2) {
          ruas.remove(ruas.keys.first);
        }
        final p = x.caminho(Coord(m[3] as double, m[4] as double), Coord(m[5] as double, m[6] as double));
        if (p != null) r = Float64List.fromList([for (final c in p) ...[c.lat, c.lon]]);
      } catch (_) {
        r = null;
      }
      volta.send([m[0], r]);
    });
  }

  /// Pelas estradas do chão guardado nestes ficheiros.
  Future<List<Coord>?> pelasEstradas(List<String> ficheiros, Coord a, Coord b) async {
    final p = _porta ?? await _abre(), id = _n++, c = Completer<List<Coord>?>();
    _pedidos[id] = c;
    p.send([id, 'pais ${Object.hashAll(ficheiros)}', ficheiros, a.lat, a.lon, b.lat, b.lon]);
    return c.future;
  }

  /// [marca] muda quando o mapa é outro, para não usar ruas antigas.
  Future<List<Coord>?> caminho(String marca, String ficheiro, Coord a, Coord b, {bool carro = false, bool carris = false}) async {
    final p = _porta ?? await _abre(), id = _n++, c = Completer<List<Coord>?>();
    _pedidos[id] = c;
    p.send([id, carris ? '$marca carris' : carro ? '$marca carro' : marca, ficheiro, a.lat, a.lon, b.lat, b.lon]);
    return c.future;
  }
}
