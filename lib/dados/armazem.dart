import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'modelos.dart';

/// Guarda cada viagem num ficheiro próprio e as fotos numa pasta, só neste telemóvel.
class Armazem extends ChangeNotifier {
  Armazem(this._raiz);
  final Directory _raiz;
  final viagens = <Viagem>[];

  /// Vê o que não se guarda, como a casa. Corre sempre que uma viagem entra ou muda.
  void Function(Viagem)? aoPreparar;

  /// Volta a preparar todas, quando muda a casa ou o mapa acaba de abrir.
  void prepararTodas() {
    _vez++;
    if (aoPreparar case final f?) viagens.forEach(f);
    notifyListeners();
  }

  int _vez = 0;

  /// O mesmo, uma viagem de cada vez e com folgas, para o ecrã não prender com muitas viagens. Diz se chegou ao fim.
  Future<bool> prepararAosPoucos() async {
    final vez = ++_vez, s = Stopwatch()..start();
    for (final v in [...viagens]) {
      if (vez != _vez) return false;
      aoPreparar?.call(v);
      if (s.elapsedMilliseconds < 6) continue;
      await Future<void>.delayed(Duration.zero);
      s.reset();
    }
    if (vez != _vez) return false;
    notifyListeners();
    return true;
  }

  /// Património Mundial: verdadeiro se já lá esteve, falso se respondeu que não.
  final patrimonio = <int, bool>{};
  File get _doPatrimonio => File('${_raiz.path}/patrimonio.json');

  /// Marca, desmarca ou, com nulo, volta a deixar por responder.
  void marcarPatrimonio(Map<int, bool?> m) {
    for (final e in m.entries) {
      e.value == null ? patrimonio.remove(e.key) : patrimonio[e.key] = e.value!;
    }
    final t = jsonEncode({for (final e in patrimonio.entries) '${e.key}': e.value});
    _depois(() async {
      final f = File('${_doPatrimonio.path}.novo');
      await f.writeAsString(t, flush: true);
      await f.rename(_doPatrimonio.path);
    });
    notifyListeners();
  }

  /// Os outros monumentos marcados à mão, pela chave de cada um.
  final monumentos = <String, bool>{};
  File get _dosMonumentos => File('${_raiz.path}/monumentos.json');

  void marcarMonumentos(Map<String, bool> m) {
    monumentos.addAll(m);
    final t = jsonEncode(monumentos);
    _depois(() async {
      final f = File('${_dosMonumentos.path}.novo');
      await f.writeAsString(t, flush: true);
      await f.rename(_dosMonumentos.path);
    });
    notifyListeners();
  }

  static Map<String, bool> lerMonumentos(Object? j) => {
        if (j is Map)
          for (final e in j.entries)
            if (e.value case final bool v) '${e.key}': v
      };

  static Map<int, bool> lerPatrimonio(Object? j) => {
        if (j is Map)
          for (final e in j.entries)
            if ((int.tryParse('${e.key}'), e.value) case (final int k, final bool v)) k: v
      };

  /// Ficheiros que não se conseguiram ler. Ficam guardados com a terminação .estragado.
  int estragados = 0;
  Object? ultimoErro;
  Future<void> _fila = Future.value();

  Directory get _pasta => Directory('${_raiz.path}/viagens');
  Directory get _fotos => Directory('${_raiz.path}/fotos');
  File ficheiroDaFoto(String nome) => File('${_fotos.path}/$nome');
  File _ficheiro(String id) => File('${_pasta.path}/$id.json');

  Future<void> abrir() async {
    await _pasta.create(recursive: true);
    await _fotos.create(recursive: true);
    viagens.clear();
    await for (final f in _pasta.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      Viagem? v;
      try {
        v = Viagem.ler(jsonDecode(await f.readAsString()));
      } catch (e) {
        ultimoErro = e;
      }
      if (v != null) {
        viagens.add(v);
        // Fica escrito se já era uma memória, para não voltar a depender do dia de hoje.
        if (v.antiga) {
          final texto = jsonEncode(v.paraJson()), id = v.id;
          _depois(() => _escrever(id, texto));
        }
      } else {
        estragados++;
        await f.rename('${f.path}.estragado');
      }
    }
    patrimonio.clear();
    try {
      if (await _doPatrimonio.exists()) patrimonio.addAll(lerPatrimonio(jsonDecode(await _doPatrimonio.readAsString())));
    } catch (e) {
      ultimoErro = e;
    }
    monumentos.clear();
    try {
      if (await _dosMonumentos.exists()) monumentos.addAll(lerMonumentos(jsonDecode(await _dosMonumentos.readAsString())));
    } catch (e) {
      ultimoErro = e;
    }
    arrumadas.clear();
    if (await _antes.exists()) {
      await for (final f in _antes.list()) {
        final n = f.uri.pathSegments.last;
        if (n.endsWith('.json')) arrumadas.add(n.substring(0, n.length - 5));
      }
    }
    arrumou = await _marca13.exists();
    // Numa instalação nova não há nada para arrumar.
    if (!arrumou && viagens.isEmpty) await fecharArrumacao();
    if (estragados == 0) await _limparFotos();
    notifyListeners();
  }

  /// Apaga fotos que já nenhuma viagem usa. Só ao abrir, para o "Anular" continuar a funcionar.
  Future<void> _limparFotos() async {
    final haEstragados = await _pasta.list().any((f) => f.path.endsWith('.estragado'));
    if (haEstragados) return;
    final usadas = {for (final v in viagens) ...v.fotos};
    for (final id in arrumadas) {
      try {
        usadas.addAll(Viagem.ler(jsonDecode(await _deAntes(id).readAsString()))?.fotos ?? const []);
      } catch (_) {
        return;
      }
    }
    // Para se poder desfazer a última sincronização, as fotos que ela tirou esperam pela próxima.
    final antes = File('${_raiz.path}/sincronia/antes.json');
    if (await antes.exists()) {
      try {
        usadas.addAll([for (final m in RegExp(r'[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)').allMatches(await antes.readAsString())) m[0]!]);
      } catch (_) {
        return;
      }
    }
    await for (final f in _fotos.list()) {
      if (f is File && !usadas.contains(f.uri.pathSegments.last)) await f.delete();
    }
  }

  // ---------- arrumação das fotos, uma só vez ----------

  Directory get _antes => Directory('${_raiz.path}/antes13');
  File get _marca13 => File('${_raiz.path}/arrumado13');
  File _deAntes(String id) => File('${_antes.path}/$id.json');

  /// Já se passaram as viagens antigas para os sítios certos.
  bool arrumou = false;

  /// Viagens que ainda podem voltar a como estavam.
  final arrumadas = <String>{};

  /// Troca uma viagem pela versão arrumada. A antiga fica guardada antes de se mexer.
  Future<void> arrumar(Viagem nova) async {
    final v = viagem(nova.id);
    if (v == null) return;
    await _fila;
    if (!arrumadas.contains(v.id)) {
      await _antes.create(recursive: true);
      await _deAntes(v.id).writeAsString(jsonEncode(v.paraJson()), flush: true);
      arrumadas.add(v.id);
    }
    repor(jsonEncode(nova.paraJson()));
  }

  Future<void> voltarAtras(String id) async {
    await _fila;
    final f = _deAntes(id);
    if (!await f.exists()) return;
    repor(await f.readAsString());
    await _fila;
    arrumadas.remove(id);
    await f.delete();
    notifyListeners();
  }

  Future<void> fecharArrumacao() async {
    await _marca13.writeAsString('1', flush: true);
    arrumou = true;
    // As da versão anterior já não fazem falta.
    final velha = Directory('${_raiz.path}/antes12');
    if (await velha.exists()) await velha.delete(recursive: true);
  }

  /// Escreve primeiro ao lado e só depois troca, para nunca ficar meia viagem gravada.
  Future<void> _escrever(String id, String texto) async {
    final t = File('${_ficheiro(id).path}.novo');
    await t.writeAsString(texto, flush: true);
    await t.rename(_ficheiro(id).path);
  }

  void _depois(Future<void> Function() f) => _fila = _fila.then((_) => f()).catchError((Object e) {
        ultimoErro = e;
        debugPrint('[PINSTALGIA_GRAVAR] $e');
        notifyListeners();
      });

  Future<void> esperar() => _fila;

  /// Muda uma viagem e grava-a. Devolve como anular a mudança.
  VoidCallback mudar(Viagem v, void Function() f) {
    final antes = viagens.contains(v) ? jsonEncode(v.paraJson()) : null;
    f();
    aoPreparar?.call(v);
    if (!viagens.contains(v)) {
      viagens
        ..removeWhere((x) => x.id == v.id)
        ..add(v);
    }
    final texto = jsonEncode(v.paraJson());
    _depois(() => _escrever(v.id, texto));
    notifyListeners();
    return () {
      if (antes == null) {
        apagar(v);
      } else {
        repor(antes);
      }
    };
  }

  /// Troca, junta e apaga várias viagens de uma vez. Só acaba bem depois de reler o que gravou, e se alguma coisa falhar deixa
  /// tudo como estava. Ao contrário de [mudar], quem chama fica a saber.
  Future<void> aplicar(Map<String, String> novas, Set<String> apagar) async {
    await _fila;
    final antes = <String, String?>{};
    for (final id in {...novas.keys, ...apagar}) {
      final f = _ficheiro(id);
      antes[id] = await f.exists() ? await f.readAsString() : null;
    }
    final lidas = {for (final e in novas.entries) e.key: Viagem.ler(jsonDecode(e.value))!};
    try {
      for (final e in novas.entries) {
        await _escrever(e.key, e.value);
        if (await _ficheiro(e.key).readAsString() != e.value) throw FileSystemException('Não ficou como se escreveu', e.key);
      }
      for (final id in apagar) {
        if (await _ficheiro(id).exists()) await _ficheiro(id).delete();
      }
    } catch (_) {
      for (final e in antes.entries) {
        try {
          if (e.value case final t?) {
            await _escrever(e.key, t);
          } else if (await _ficheiro(e.key).exists()) {
            await _ficheiro(e.key).delete();
          }
        } catch (x) {
          ultimoErro = x;
          debugPrint('[PINSTALGIA_GRAVAR] repor ${e.key}: $x');
        }
      }
      rethrow;
    }
    lidas.values.forEach(aoPreparar ?? (_) {});
    viagens
      ..removeWhere((v) => apagar.contains(v.id) || lidas.containsKey(v.id))
      ..addAll(lidas.values);
    notifyListeners();
  }

  /// Quando uma viagem foi gravada pela última vez.
  Future<DateTime?> gravadaEm(String id) async => await _ficheiro(id).exists() ? await _ficheiro(id).lastModified() : null;

  VoidCallback apagar(Viagem v) {
    final antes = jsonEncode(v.paraJson());
    viagens.removeWhere((x) => x.id == v.id);
    _depois(() async {
      final f = _ficheiro(v.id);
      if (await f.exists()) await f.delete();
    });
    notifyListeners();
    return () => repor(antes);
  }

  void repor(String antes) {
    final v = Viagem.ler(jsonDecode(antes))!;
    aoPreparar?.call(v);
    viagens
      ..removeWhere((x) => x.id == v.id)
      ..add(v);
    _depois(() => _escrever(v.id, antes));
    notifyListeners();
  }

  Viagem? viagem(String id) => viagens.where((v) => v.id == id).firstOrNull;

  /// O nome sai do conteúdo: a mesma foto guarda-se uma só vez.
  Future<String> guardarFoto(Uint8List bytes) async {
    final nome = 'f${_marca(bytes)}.${_formato(bytes)}', f = ficheiroDaFoto(nome);
    if (!await f.exists() || await f.length() != bytes.length) await f.writeAsBytes(bytes, flush: true);
    return nome;
  }

  static String _formato(Uint8List b) => b.length > 11 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45
      ? 'webp'
      : b.length > 1 && b[0] == 0x89 && b[1] == 0x50
          ? 'png'
          : 'jpg';

  static String _marca(Uint8List b) {
    var x = 0x811c9dc5, y = 0x1b873593;
    for (final v in b) {
      x = (x ^ v) * 0x01000193 & 0xFFFFFFFF;
      y = ((y << 5 ^ y >> 27) + v * 31) & 0xFFFFFFFF;
    }
    return '${x.toRadixString(16)}${y.toRadixString(16)}${b.length.toRadixString(16)}';
  }

  /// Troca uma foto por outra mais leve, em todas as viagens que a usam.
  Future<void> trocarFoto(String antiga, Uint8List bytes) async {
    final nova = await guardarFoto(bytes);
    if (nova == antiga) return;
    for (final v in [...viagens]) {
      if (!v.fotos.contains(antiga) && v.capa != antiga) continue;
      // Os nomes e as notas dos sítios guardam-se com o nome da foto.
      final x = Viagem.ler(jsonDecode(jsonEncode(v.paraJson()).replaceAll('"$antiga"', '"$nova"')))!;
      aoPreparar?.call(x);
      viagens[viagens.indexOf(v)] = x;
      final texto = jsonEncode(x.paraJson());
      _depois(() => _escrever(x.id, texto));
    }
    // As viagens guardadas antes da arrumação também a usam.
    for (final id in [...arrumadas]) {
      _depois(() async {
        final f = _deAntes(id);
        if (await f.exists()) await f.writeAsString((await f.readAsString()).replaceAll('"$antiga"', '"$nova"'), flush: true);
      });
    }
    await _fila;
    final f = ficheiroDaFoto(antiga);
    if (ultimoErro == null && await f.exists()) await f.delete();
  }

  /// Fotos no formato antigo, mais pesado.
  Iterable<String> get fotosAntigas => {for (final v in viagens) ...v.fotos}.where((f) => !f.endsWith('.webp'));

  void fotosTrocadas() => notifyListeners();
}
