import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'atlas.dart';
import 'cidades.dart';
import 'geo.dart';
import 'guarda.dart';
import 'mosaico.dart';

/// Um quadro do chão: nível, coluna e linha.
typedef Quadradinho = (int, int, int);

/// Um país, ou a zona das viagens dentro dele, para ter sem internet.
class PaisGuardado {
  PaisGuardado(this.id, this.nome, this.quadros, {this.bytes = 0, this.feito = false, this.zona = false});
  final String id, nome;
  final Set<(int, int)> quadros;
  int bytes;

  /// Falso enquanto não veio tudo. Continua-se daí.
  bool feito;

  /// Só à volta das viagens, e não o país todo.
  final bool zona;

  Map<String, Object?> paraJson() =>
      {'id': id, 'nome': nome, 'quadros': [for (final (x, y) in quadros) ...[x, y]], 'bytes': bytes, 'feito': feito, 'zona': zona};

  static PaisGuardado? ler(Object? j) {
    if (j is! Map || j['quadros'] is! List || j['id'] is! String) return null;
    final q = (j['quadros'] as List).whereType<int>().toList();
    return PaisGuardado('${j['id']}', '${j['nome']}', {for (var i = 0; i + 1 < q.length; i += 2) (q[i], q[i + 1])},
        bytes: j['bytes'] is int ? j['bytes'] as int : 0, feito: j['feito'] == true, zona: j['zona'] == true);
  }
}

/// O chão do mapa entre as cidades: estradas, rios, matas, costa e localidades. O que se descarrega de um país fica guardado.
/// O resto vem da internet, só do que se está a ver, e vai saindo quando ocupa demais.
class Chao extends ChangeNotifier {
  Chao(this._pasta, this._doVisto, this.cidades, {this.pode = _nunca, this.limite = 300000000});
  final Directory _pasta;

  /// Onde fica o que se foi vendo. O sistema pode apagá-lo quando precisar de espaço.
  final Directory _doVisto;
  final Cidades cidades;

  /// Pode usar-se a internet agora, sem se perguntar?
  Future<bool> Function() pode;

  /// Quanto pode ocupar o que se foi vendo.
  final int limite;
  static Future<bool> _nunca() async => false;

  /// O nível dos países: já tem as estradas entre terras, mas não as ruas pequenas.
  static const doPais = 11;

  /// Mais do que isto é um país grande demais para trazer inteiro.
  static const maximo = 2500;

  final paises = <PaisGuardado>[];
  final _fixos = <(int, int)>{};
  final _vistos = <Quadradinho, (int, DateTime)>{};
  final _abertos = <Quadradinho, QuadroDaCidade>{}, _usos = <Quadradinho, DateTime>{};
  final _falhou = <Quadradinho, DateTime>{};
  List<Quadradinho> _quero = const [];
  final _aVir = <Quadradinho>{};
  bool _aLer = false;
  DateTime? _semRedeAte;
  Timer? _aviso, _outraVez, _pinta;

  /// Muda quando há quadros novos para pintar.
  final novos = ValueNotifier(0);

  /// Muda quando acabam de chegar as estradas da zona que se está a ver.
  final estradas = ValueNotifier(0);
  bool _haEstradas = false;
  int _ocupado = 0;
  bool _fechado = false;

  /// Nome do que se está a descarregar, quantos quadros já vieram e quantos são.
  (String, int, int)? emCurso;
  bool _parou = false;
  void parar() => _parou = true;

  Directory get _dosPaises => Directory('${_pasta.path}/pais');
  File get _indice => File('${_pasta.path}/paises.json');
  File _fixo(int x, int y) => File('${_dosPaises.path}/${x}_$y');
  File _passageiro(Quadradinho q) => File('${_doVisto.path}/${q.$1}_${q.$2}_${q.$3}');

  /// O que os países ocupam, e o que se foi vendo com internet.
  int get dosPaises => paises.fold(0, (n, p) => n + p.bytes);
  int get visto => _ocupado;

  static (List<String>, List<(String, int, DateTime)>) _lista((String, String) p) {
    String nome(FileSystemEntity f) => f.path.split(RegExp(r'[/\\]')).last;
    final a = [for (final f in Directory(p.$1).listSync()) if (f is File) nome(f)], b = <(String, int, DateTime)>[];
    for (final f in Directory(p.$2).listSync()) {
      if (f is! File) continue;
      final s = f.statSync();
      b.add((nome(f), s.size, s.modified));
    }
    return (a, b);
  }

  /// Ainda a ver o que está guardado. Até lá não se pede nada à internet, para não trazer o que já cá está.
  bool _aAbrir = false;

  /// Com muita coisa guardada, ver ficheiro a ficheiro demora, sobretudo no Windows. Sem [esperar], a app abre logo e isso fica para depois.
  Future<void> abrir({bool esperar = true}) async {
    _aAbrir = true;
    try {
      await _dosPaises.create(recursive: true);
      await _doVisto.create(recursive: true);
      if (await _indice.exists()) {
        paises.addAll((jsonDecode(await _indice.readAsString()) as List).map(PaisGuardado.ler).nonNulls);
      }
      if (await _dosPercursos.exists()) {
        for (final e in (jsonDecode(await _dosPercursos.readAsString()) as Map).entries) {
          final n = (e.value as List).cast<num>();
          _percursos['${e.key}'] = [for (var i = 0; i + 1 < n.length; i += 2) Coord(n[i].toDouble(), n[i + 1].toDouble())];
        }
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] abrir: $e');
    }
    final resto = _veOGuardado();
    if (esperar) {
      await resto;
    } else {
      unawaited(resto);
    }
  }

  Future<void> _veOGuardado() async {
    final s = Stopwatch()..start();
    try {
      final (a, b) = await compute(_lista, (_dosPaises.path, _doVisto.path));
      for (final n in a) {
        if (_partes(n) case [final x, final y]) _fixos.add((x, y));
      }
      for (final (n, t, q) in b) {
        if (_partes(n) case [final z, final x, final y]) {
          _vistos[(z, x, y)] = (t, q);
          _ocupado += t;
        }
      }
      debugPrint('[PINSTALGIA_CHAO] guardados ${a.length + b.length} em ${s.elapsedMilliseconds} ms');
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] guardados: $e');
    }
    _aAbrir = false;
    if (_fechado) return;
    notifyListeners();
    if (_fixos.isNotEmpty || _vistos.isNotEmpty) estradas.value++;
    _anda();
  }

  /// Um nome que não é o de um quadro, como o de um ficheiro que ficou a meio, dá uma lista vazia.
  static List<int> _partes(String n) {
    final p = n.split('_').map(int.tryParse).toList();
    return p.contains(null) ? const [] : p.cast<int>();
  }

  @override
  void dispose() {
    _fechado = true;
    _aviso?.cancel();
    _outraVez?.cancel();
    _pinta?.cancel();
    _aGravar?.cancel();
    super.dispose();
  }

  // ---------- ver ----------

  /// Os níveis que servem nesta aproximação, do mais largo ao mais fino.
  static List<int> niveis(double k) => [if (k >= 1500) doPais, if (k >= 5000) 13, if (k >= 14000) 14];

  static Iterable<(int, int)> _quais(int z, double x0, double y0, double x1, double y1) sync* {
    final a = QuadroDaCidade.em(x0, y0, z), b = QuadroDaCidade.em(x1, y1, z);
    for (var x = a.$1; x <= b.$1; x++) {
      for (var y = a.$2; y <= b.$2; y++) {
        yield (x, y);
      }
    }
  }

  /// Já está nas ruas guardadas de uma cidade.
  static bool _naCidade(int z, int x, int y, Set<(int, int)> ruas) {
    if (ruas.isEmpty || z < 13) return false;
    if (z == 14) return ruas.contains((x, y));
    return [(0, 0), (1, 0), (0, 1), (1, 1)].every((d) => ruas.contains((x * 2 + d.$1, y * 2 + d.$2)));
  }

  /// O que se está a ver mudou: abre-se o que está guardado e pede-se o que falta. Zona em longitudes e verticais.
  void pedir(double x0, double y0, double x1, double y1, double k, {Set<(int, int)> ruas = const {}}) {
    final n = niveis(k);
    if (n.isEmpty) {
      _quero = const [];
      return;
    }
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, l = <(double, Quadradinho)>[];
    // O do meio não faz falta quando já se vai ao mais fino.
    for (final z in [n.first, if (n.length > 1) n.last]) {
      for (final (x, y) in _quais(z, x0, y0, x1, y1)) {
        final q = (z, x, y);
        if (_abertos.containsKey(q)) {
          _usos[q] = DateTime.now();
          continue;
        }
        if (_naCidade(z, x, y, ruas)) continue;
        final m = 1 << z, dx = (x + .5) / m * 360 - 180 - cx, dy = ((y + .5) / m - .5) * 360 - cy;
        // Primeiro o chão todo, depois as ruas, do meio para fora.
        l.add(((z == doPais ? 0 : 1000) + math.sqrt(dx * dx + dy * dy), q));
      }
    }
    l.sort((a, b) => a.$1.compareTo(b.$1));
    _quero = [for (final x in l) x.$2];
    _anda();
  }

  /// O que há para pintar nesta zona, do nível mais largo ao mais fino. Só o que já está aberto.
  List<MapaDeCidade> aVista(double x0, double y0, double x1, double y1, double k, {Set<(int, int)> ruas = const {}}) {
    final n = niveis(k), o = <MapaDeCidade>[], agora = DateTime.now();
    if (n.isEmpty || _abertos.isEmpty) return const [];
    final feitos = <Quadradinho>{};
    // Do mais fino para o mais largo, para não se pintar o que fica tapado.
    for (final z in n.reversed) {
      final l = <QuadroDaCidade>[];
      for (final (x, y) in _quais(z, x0, y0, x1, y1)) {
        final q = _abertos[(z, x, y)];
        final tapado = _naCidade(z, x, y, ruas) || _filhos(z, x, y).every(feitos.contains);
        if (tapado || q != null) feitos.add((z, x, y));
        if (q == null) continue;
        _usos[(z, x, y)] = agora;
        // Um quadro sem nada pode ser mar alto: fica o mapa geral.
        if (!tapado && q.pecas.isNotEmpty) l.add(q);
      }
      if (l.isNotEmpty) o.add(MapaDeCidade('$z', '', l));
    }
    return o.reversed.toList();
  }

  static List<Quadradinho> _filhos(int z, int x, int y) {
    if (z >= 14) return const [(-1, 0, 0)];
    final d = z == doPais ? 2 : 1, n = 1 << d;
    return [for (var i = 0; i < n; i++) for (var j = 0; j < n; j++) (z + d, x * n + i, y * n + j)];
  }

  /// Há aqui mais do que o mapa geral, mesmo sem internet.
  bool temPais(Coord c) => _fixos.contains(QuadroDaCidade.de(c, doPais));

  /// Neste sítio já se viram ruas, e continuam cá.
  bool temRuas(Coord c) {
    final (x, y) = QuadroDaCidade.de(c);
    final (a, b) = QuadroDaCidade.de(c, 13);
    // Conta logo que se vê, mesmo que o ficheiro ainda esteja a ser gravado.
    return [(14, x, y), (13, a, b)].any((q) => _vistos.containsKey(q) || (_abertos[q]?.pecas.isNotEmpty ?? false));
  }

  void _avisa() => _aviso ??= Timer(const Duration(milliseconds: 140), () {
        _aviso = null;
        if (!_fechado) notifyListeners();
      });

  File? _onde(Quadradinho q) => q.$1 == doPais && _fixos.contains((q.$2, q.$3)) ? _fixo(q.$2, q.$3) : _vistos.containsKey(q) ? _passageiro(q) : null;

  static List<QuadroDaCidade?> _le(List<(int, String)> l) => [
        for (final (z, f) in l)
          () {
            try {
              return MapaDeCidade.ler(File(f).readAsBytesSync(), z: z).quadros.single;
            } catch (_) {
              return null;
            }
          }()
      ];

  void _guarda(Quadradinho q, QuadroDaCidade x) {
    final agora = DateTime.now();
    _abertos[q] = x;
    _usos[q] = agora;
    for (final n in aLargar(_abertos.keys, _usos, agora, 180)) {
      _abertos.remove(n);
      _usos.remove(n);
    }
    // Chegam muitos de seguida: pinta-se de vez em quando, e não a cada um.
    _pinta ??= Timer(const Duration(milliseconds: 140), () {
      _pinta = null;
      if (!_fechado) novos.value++;
    });
  }

  /// Ainda há quadros a chegar ou a ser gravados.
  bool get ocupadoAgora => _aVir.isNotEmpty || _aAliviar;

  void _anda() {
    if (_fechado || _aAbrir) return;
    if (!_aLer) unawaited(_abre());
    unawaited(_traz());
  }

  /// Abre o que já está guardado, uma mão-cheia de cada vez.
  Future<void> _abre() async {
    _aLer = true;
    try {
      while (!_fechado) {
        final l = [for (final q in _quero) if (!_abertos.containsKey(q)) if (_onde(q) case final f?) (q, f)].take(16).toList();
        if (l.isEmpty) break;
        final r = await compute(_le, [for (final (q, f) in l) (q.$1, f.path)]), ontem = DateTime.now().subtract(const Duration(days: 1));
        for (final (i, (q, f)) in l.indexed) {
          if (r[i] case final x?) {
            _guarda(q, x);
            // Conta como visto hoje, para não sair antes dos mais antigos.
            if (_vistos[q] case (final t, final quando) when quando.isBefore(ontem) && f.path == _passageiro(q).path) {
              _vistos[q] = (t, DateTime.now());
              f.setLastModified(DateTime.now()).catchError((Object _) {});
            }
          } else {
            // Ficheiro estragado ou apagado por fora: esquece-se, e volta a vir.
            if (_onde(q)?.path == _fixo(q.$2, q.$3).path) _fixos.remove((q.$2, q.$3));
            if (_vistos.remove(q) case (final t, _)) _ocupado -= t;
          }
        }
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] ler: $e');
    } finally {
      _aLer = false;
    }
    if (!_fechado) unawaited(_traz());
  }

  static (QuadroDaCidade, Uint8List) _limpa((Quadradinho, Uint8List) x) {
    final (z, a, b) = x.$1;
    final q = x.$2.isEmpty ? QuadroDaCidade(a, b, [], z: z) : QuadroDaCidade.daRede(a, b, x.$2, z: z);
    return (q, MapaDeCidade('', '', [q]).escrever());
  }

  int _mao = 0;
  bool _aPerguntar = false;

  /// Traz da internet o que se vê e não está guardado.
  Future<void> _traz() async {
    bool falta(Quadradinho q) {
      final f = _falhou[q];
      return !_abertos.containsKey(q) && !_aVir.contains(q) && _onde(q) == null && (f == null || DateTime.now().difference(f).inSeconds > 60);
    }

    if (_aPerguntar || _mao >= 4 || !_quero.any(falta)) return;
    if (_semRedeAte case final s? when DateTime.now().isBefore(s)) return;
    _aPerguntar = true;
    final sim = await pode().catchError((Object _) => false);
    _aPerguntar = false;
    if (!sim || _fechado) return;
    while (_mao < 4) {
      if (_quero.where(falta).firstOrNull == null) break;
      _mao++;
      unawaited(() async {
        try {
          while (!_fechado && (_semRedeAte == null || DateTime.now().isAfter(_semRedeAte!))) {
            // Olha-se outra vez para o que se quer: a pessoa pode já ter ido para outro lado.
            final q = _quero.where(falta).firstOrNull;
            if (q == null) break;
            await _um(q);
          }
        } finally {
          _mao--;
        }
      }());
    }
  }

  Future<void> _um(Quadradinho q) async {
    _aVir.add(q);
    try {
      final (x, b) = await compute(_limpa, (q, await cidades.cru(q.$1, q.$2, q.$3)));
      _semRedeAte = null;
      _falhou.remove(q);
      _guarda(q, x);
      await _grava(_passageiro(q), b);
      if (_vistos[q] case (final t, _)) _ocupado -= t;
      _vistos[q] = (b.length, DateTime.now());
      _ocupado += b.length;
      if (q.$1 == doPais) _haEstradas = true;
      if (_haEstradas && !_quero.any((q) => q.$1 == doPais && _onde(q) == null)) {
        _haEstradas = false;
        estradas.value++;
      }
      if (_ocupado > limite) await _alivia();
    } on FormatException catch (e) {
      debugPrint('[PINSTALGIA_CHAO] $q: $e');
      _falhou[q] = DateTime.now();
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] sem rede: $e');
      _falhou[q] = DateTime.now();
      if (e is SocketException || e is TimeoutException || e is HandshakeException) {
        _semRedeAte = DateTime.now().add(const Duration(seconds: 15));
        _outraVez ??= Timer(const Duration(seconds: 16), () {
          _outraVez = null;
          _falhou.clear();
          _anda();
        });
      }
    } finally {
      _aVir.remove(q);
    }
  }

  static Future<void> _grava(File f, Uint8List b) async {
    final n = File('${f.path}.novo');
    await n.writeAsBytes(b);
    await n.rename(f.path);
  }

  bool _aAliviar = false;

  /// Deita fora o que se viu há mais tempo, até sobrar folga.
  Future<void> _alivia() async {
    if (_aAliviar) return;
    _aAliviar = true;
    try {
      final l = _vistos.entries.toList()..sort((a, b) => a.value.$2.compareTo(b.value.$2));
      for (final e in l) {
        if (_ocupado <= limite * .8) break;
        _vistos.remove(e.key);
        _ocupado -= e.value.$1;
        await _passageiro(e.key).delete().then((_) {}, onError: (Object _) {});
      }
    } finally {
      _aAliviar = false;
    }
  }

  /// Apaga o que se foi vendo. Os países ficam.
  Future<void> apagarVisto() async {
    final l = _vistos.keys.toList();
    _vistos.clear();
    _ocupado = 0;
    for (final q in l) {
      await _passageiro(q).delete().then((_) {}, onError: (Object _) {});
    }
    notifyListeners();
  }

  // ---------- países ----------

  Future<void> _gravaIndice() async {
    final f = File('${_indice.path}.novo');
    await f.writeAsString(jsonEncode([for (final p in paises) p.paraJson()]), flush: true);
    await f.rename(_indice.path);
  }

  /// Os quadros por baixo de um país. Só as partes dele perto de [sitios]: quem foi a Lisboa não precisa dos Açores.
  static Set<(int, int)> quadrosDoPais(List<Forma> formas, Iterable<Coord> sitios, {double perto = 150}) {
    const z = doPais, n = 1 << z, passo = 360 / n;
    final o = <(int, int)>{};
    for (final f in formas) {
      final fora = f.aneis.first;
      bool serve(Coord c) {
        if (f.contem(c.lon, vert(c.lat))) return true;
        for (var i = 0; i + 1 < fora.length; i += 2) {
          if (km(Coord(latDe(fora[i + 1]), fora[i]), c) < perto) return true;
        }
        return false;
      }

      if (!sitios.any(serve)) continue;
      // A beira, com folga, porque o contorno dos países é mais grosseiro do que a costa.
      for (final r in f.aneis) {
        for (var i = 0; i + 1 < r.length; i += 2) {
          final j = (i + 2) % r.length, dx = r[j] - r[i], dy = r[j + 1] - r[i + 1], m = (math.max(dx.abs(), dy.abs()) / passo * 3).ceil().clamp(1, 4000);
          for (var s = 0; s <= m; s++) {
            for (final (a, b) in const [(-.03, 0.0), (.03, 0.0), (0.0, -.03), (0.0, .03)]) {
              o.add(QuadroDaCidade.em(r[i] + dx * s / m + a, r[i + 1] + dy * s / m + b, z));
            }
          }
        }
      }
      for (final (x, y) in _quais(z, f.x0, f.y0, f.x1, f.y1)) {
        if (!o.contains((x, y)) && f.contem((x + .5) * passo - 180, (y + .5) * passo - 180)) o.add((x, y));
      }
    }
    return o;
  }

  /// Os quadros à volta dos sítios e ao longo dos caminhos entre eles.
  static Set<(int, int)> quadrosDaZona(Iterable<List<Coord>> percursos) {
    final o = <(int, int)>{};
    void junta(Coord c, int r) {
      final (x, y) = QuadroDaCidade.de(c, doPais);
      for (var i = -r; i <= r; i++) {
        for (var j = -r; j <= r; j++) {
          if (i * i + j * j <= r * r + 1) o.add((x + i, y + j));
        }
      }
    }

    for (final l in percursos) {
      for (final (i, c) in l.indexed) {
        junta(c, 2);
        if (i == 0) continue;
        final a = l[i - 1], d = km(a, c);
        // Mais longe do que isto foi de avião.
        if (d > 450) continue;
        for (var s = 1, m = (d / 7).ceil(); s < m; s++) {
          junta(Coord(a.lat + (c.lat - a.lat) * s / m, a.lon + (c.lon - a.lon) * s / m), 1);
        }
      }
    }
    return o;
  }

  /// Quantos bytes faltam descarregar, medindo alguns quadros verdadeiros. O que vier para medir já não se pede outra vez.
  Future<int> medir(Set<(int, int)> quadros) async {
    final l = [for (final q in quadros) if (!_fixos.contains(q)) q]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    if (l.isEmpty) return 0;
    final k = math.min(12, l.length);
    var n = 0;
    try {
      final r = await Future.wait([
        for (var i = 0; i < k; i++)
          () async {
            final (x, y) = l[(i + .5) * l.length ~/ k];
            return (await cidades.cru(doPais, x, y)).length;
          }()
      ]);
      n = r.fold(0, (a, b) => a + b);
    } on Exception catch (e) {
      if (e is SocketException || e is TimeoutException || e is HandshakeException) throw const SemRede();
      rethrow;
    }
    // Alguma coisa há de vir, mesmo que a amostra tenha calhado toda no mar.
    return math.max(n * l.length ~/ k, l.length * 100);
  }

  /// Descarrega um país, ou o que lhe falta. Falso se a pessoa parou. Lança [SemRede] se a ligação falhar. O que já veio fica.
  Future<bool> descarregar(PaisGuardado p) async {
    if (emCurso != null) return false;
    _parou = false;
    final i = paises.indexWhere((x) => x.id == p.id);
    final novo = i < 0 ? p : PaisGuardado(p.id, p.nome, {...paises[i].quadros, ...p.quadros}, bytes: paises[i].bytes, zona: p.zona);
    novo.feito = false;
    i < 0 ? paises.add(novo) : paises[i] = novo;
    await _gravaIndice();
    final l = [for (final q in novo.quadros) if (!_fixos.contains(q)) q];
    var feitos = novo.quadros.length - l.length, k = 0;
    emCurso = (novo.nome, feitos, novo.quadros.length);
    notifyListeners();
    try {
      Future<void> trabalhador() async {
        while (k < l.length && !_parou) {
          final (x, y) = l[k++];
          final q = (doPais, x, y);
          Uint8List b;
          if (_vistos.containsKey(q)) {
            // Já se tinha visto com internet.
            b = await _passageiro(q).readAsBytes().catchError((Object _) => Uint8List(0));
          } else {
            b = Uint8List(0);
          }
          if (b.isEmpty) b = (await compute(_limpa, (q, await _teima(x, y)))).$2;
          await _grava(_fixo(x, y), b);
          _fixos.add((x, y));
          emCurso = (novo.nome, ++feitos, novo.quadros.length);
          _avisa();
        }
      }

      await Future.wait([for (var t = 0; t < 4; t++) trabalhador()], eagerError: false);
      novo.feito = !_parou;
      return !_parou;
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] ${novo.nome}: $e');
      if (e is SocketException || e is TimeoutException || e is HandshakeException) throw const SemRede();
      rethrow;
    } finally {
      emCurso = null;
      novo.bytes = await _pesa(novo);
      await _gravaIndice();
      debugPrint('[PINSTALGIA_CHAO] ${novo.nome} quadros=$feitos/${novo.quadros.length} bytes=${novo.bytes}');
      notifyListeners();
      novos.value++;
    }
  }

  Future<Uint8List> _teima(int x, int y) async {
    for (var i = 0;; i++) {
      try {
        return await cidades.cru(doPais, x, y);
      } catch (_) {
        if (i == 2 || _parou) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 900 * (i + 1)));
      }
    }
  }

  static int _soma(List<String> l) => l.fold(0, (n, f) => n + (File(f).existsSync() ? File(f).lengthSync() : 0));
  Future<int> _pesa(PaisGuardado p) => compute(_soma, [for (final (x, y) in p.quadros) if (_fixos.contains((x, y))) _fixo(x, y).path]);

  Future<void> apagarPais(String id) async {
    final p = paises.where((p) => p.id == id).firstOrNull;
    if (p == null) return;
    paises.remove(p);
    await _gravaIndice();
    // O que outro país também usa, na fronteira, fica.
    for (final q in p.quadros) {
      if (!_fixos.contains(q) || paises.any((o) => o.quadros.contains(q))) continue;
      _fixos.remove(q);
      await _fixo(q.$1, q.$2).delete().then((_) {}, onError: (Object _) {});
    }
    notifyListeners();
  }

  Future<void> apagarTudo() async {
    for (final p in [...paises]) {
      await apagarPais(p.id);
    }
    await apagarVisto();
    _percursos.clear();
    if (await _dosPercursos.exists()) await _dosPercursos.delete();
  }

  // ---------- estradas ----------

  bool _temEstradas(int x, int y) => _fixos.contains((x, y)) || _vistos.containsKey((doPais, x, y));

  /// Os ficheiros com as estradas entre dois sítios. Nulo se faltar alguma parte do caminho direito.
  List<String>? entre(Coord a, Coord b) {
    for (final c in [a, b]) {
      final (x, y) = QuadroDaCidade.de(c, doPais);
      if (!_temEstradas(x, y)) return null;
    }
    final d = km(a, b), m = (d / 5).ceil().clamp(1, 200), o = <(int, int)>{};
    final r = d < 40 ? 1 : 2;
    var faltam = 0;
    for (var i = 0; i <= m; i++) {
      final (x, y) = QuadroDaCidade.de(Coord(a.lat + (b.lat - a.lat) * i / m, a.lon + (b.lon - a.lon) * i / m), doPais);
      if (!_temEstradas(x, y)) faltam++;
      for (var u = -r; u <= r; u++) {
        for (var v = -r; v <= r; v++) {
          if (_temEstradas(x + u, y + v)) o.add((x + u, y + v));
        }
      }
    }
    if (faltam > m * .15) return null;
    return [for (final (x, y) in o) _onde((doPais, x, y))!.path];
  }

  final _percursos = <String, List<Coord>>{};
  File get _dosPercursos => File('${_pasta.path}/percursos.json');
  Timer? _aGravar;
  static String _entreQuais(Coord a, Coord b) => [a.lat, a.lon, b.lat, b.lon].map((v) => v.toStringAsFixed(5)).join(',');

  /// Um percurso que já se encontrou, mesmo que as estradas já cá não estejam.
  List<Coord>? percurso(Coord a, Coord b) => _percursos[_entreQuais(a, b)] ?? _percursos[_entreQuais(b, a)]?.reversed.toList();

  void guardarPercurso(Coord a, Coord b, List<Coord> p) {
    _percursos[_entreQuais(a, b)] = p;
    _aGravar?.cancel();
    _aGravar = Timer(const Duration(seconds: 2), () => gravarPercursos());
  }

  Future<void> gravarPercursos() async {
    _aGravar?.cancel();
    double r(double v) => (v * 1e5).round() / 1e5;
    try {
      await _grava(_dosPercursos, utf8.encode(jsonEncode({for (final e in _percursos.entries) e.key: [for (final c in e.value) ...[r(c.lat), r(c.lon)]]})));
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] percursos: $e');
    }
  }

  /// Muda quando há estradas novas.
  String get marca => [for (final p in paises) if (p.feito) '${p.id}${p.quadros.length}'].join(' ');
}
