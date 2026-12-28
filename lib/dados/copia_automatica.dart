import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'armazem.dart';
import 'copia.dart';

/// Uma pasta fora da app. [sub] é vazio ou "fotos".
abstract interface class PastaDaCopia {
  /// Os nomes do que lá está e o tamanho de cada um.
  Future<Map<String, int>> lista(String sub);
  Future<void> escreve(String sub, String nome, File de);

  /// Falso se já lá não estiver.
  Future<bool> le(String sub, String nome, File para);
  Future<void> apaga(String sub, String nome);
}

/// O Android já não deixa escrever naquela pasta: foi apagada, ou tiraram a autorização.
class SemAcesso implements Exception {
  const SemAcesso();
}

/// Guarda as viagens sozinha numa pasta escolhida pela pessoa, quando alguma coisa muda.
/// Um ficheiro por dia, para se poder voltar atrás. Vai sempre a hora de cada foto e uma impressão da imagem, para a app as
/// voltar a encontrar na Galeria. Se a pessoa quiser, vão também as próprias fotos, cada uma uma só vez.
class CopiaAutomatica extends ChangeNotifier {
  CopiaAutomatica(this.a, this._raiz, this._pasta, this._temporario, {this.retratos, this.espera = const Duration(seconds: 20), DateTime Function()? agora}) : _agora = agora ?? DateTime.now;
  final Armazem a;
  final Directory _raiz;
  final PastaDaCopia Function(String uri) _pasta;
  final File Function(String nome) _temporario;
  final Duration espera;

  /// A impressão de cada foto, pela mesma ordem. Nula quando não se consegue abrir.
  final Future<List<String?>> Function(List<File>)? retratos;
  final DateTime Function() _agora;

  static CopiaAutomatica? eu;

  /// Cópias de dias diferentes que ficam na pasta.
  static const quantas = 10;
  static final _nome = RegExp(r'^pinstalgia \d{4}-\d{2}-\d{2}\.json$');

  Map<String, Object?> Function()? definicoes;
  String uri = '', nome = '';
  DateTime? quando;
  String _marca = '';

  /// O que correu mal na última vez, já em palavras.
  String erro = '';
  bool aGuardar = false, _outraVez = false, _outraSempre = false;

  /// As fotos também vão para a pasta.
  bool imagens = false;

  /// Quantas fotos já foram e quantas faltava levar, enquanto se copiam.
  (int, int)? aLevar;
  Timer? _relogio;

  bool get ligada => uri.isNotEmpty;
  PastaDaCopia get pasta => _pasta(uri);
  File get _guardados => File('${_raiz.path}/retratos.json');
  File get _estado => File('${_raiz.path}/copia.json');

  Future<void> abrir() async {
    try {
      if (await _estado.exists()) {
        final j = jsonDecode(await _estado.readAsString());
        if (j is Map) {
          uri = '${j['uri'] ?? ''}';
          nome = '${j['nome'] ?? ''}';
          _marca = '${j['marca'] ?? ''}';
          quando = DateTime.tryParse('${j['quando'] ?? ''}');
          imagens = j['imagens'] == true;
        }
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] estado: $e');
    }
    a.addListener(_mudou);
    if (ligada) _mudou();
  }

  Future<void> _escreveEstado() =>
      _estado.writeAsString(jsonEncode({'uri': uri, 'nome': nome, 'marca': _marca, 'imagens': imagens, if (quando != null) 'quando': quando!.toIso8601String()}), flush: true);

  void _mudou() {
    if (!ligada) return;
    _relogio?.cancel();
    _relogio = Timer(espera, () => unawaited(guardar()));
  }

  Future<void> ligar(String novo, String nomeDela) async {
    uri = novo;
    nome = nomeDela;
    _marca = erro = '';
    quando = null;
    await _escreveEstado();
    notifyListeners();
  }

  Future<void> desligar() async {
    _relogio?.cancel();
    uri = nome = _marca = erro = '';
    quando = null;
    await _escreveEstado();
    notifyListeners();
  }

  /// Levar também as fotos, ou deixar de as levar. As que já lá estão ficam, porque há cópias que contam com elas.
  Future<void> comImagens(bool b) async {
    if (imagens == b) return;
    imagens = b;
    await _escreveEstado();
    notifyListeners();
    await guardar(sempre: true);
  }

  /// As cópias que estão na pasta, da mais nova para a mais antiga.
  Future<List<String>> copias() async => _so(await pasta.lista(''));
  static List<String> _so(Map<String, int> l) => l.keys.where(_nome.hasMatch).toList()..sort((a, b) => b.compareTo(a));
  static DateTime diaDe(String nome) => DateTime.parse(nome.substring(11, 21));

  Set<String> get _fotos => {for (final v in a.viagens) if (!v.exemplo) ...v.fotos};

  /// Está na pasta tudo o que devia estar? Vê-se sempre, porque a pessoa pode ter mexido nela.
  Future<bool> _estaLa(PastaDaCopia p) async {
    if (!(await p.lista('')).containsKey('pinstalgia ${quando?.toIso8601String().split('T').first}.json')) return false;
    if (!imagens) return true;
    final la = await p.lista('fotos');
    for (final f in _fotos) {
      if (!la.containsKey(f) && await a.ficheiroDaFoto(f).exists()) return false;
    }
    return true;
  }

  /// Guarda, se alguma coisa mudou desde a última vez ou se falta alguma coisa na pasta. Com [sempre], guarda de qualquer maneira.
  Future<void> guardar({bool sempre = false}) async {
    _relogio?.cancel();
    if (!ligada) return;
    if (aGuardar) {
      _outraVez = true;
      _outraSempre |= sempre;
      return;
    }
    // Sem viagens não há nada a guardar, e não se passa por cima do que lá está.
    if (a.viagens.every((v) => v.exemplo)) return;
    aGuardar = true;
    final para = uri;
    try {
      final dados = dadosDaCopia(a, [...a.viagens], definicoes: definicoes?.call()), dia = dados.remove('criada') as String, marca = _marcaDe(jsonEncode(dados));
      if (!sempre && marca == _marca && erro.isEmpty && await _estaLa(_pasta(para))) return;
      notifyListeners();
      await a.esperar();
      final p = _pasta(para), h = _agora().toIso8601String().substring(0, 10), nova = !(await p.lista('')).containsKey('pinstalgia $h.json');
      // Primeiro as fotos: uma cópia nunca conta com uma que ainda não chegou.
      if (imagens) await _levarFotos(p);
      dados['retratos'] = await _tirarRetratos();
      final t = _temporario('copia_automatica.json');
      await t.writeAsString(jsonEncode({...dados, 'criada': dia}), flush: true);
      await p.escreve('', 'pinstalgia $h.json', t);
      await t.delete();
      for (final velha in _so(await p.lista('')).skip(quantas)) {
        await p.apaga('', velha);
      }
      // Uma vez por dia chega: ler as cópias todas demora.
      if (imagens && nova) await _tirarFotosSoltas(p);
      if (para != uri) return;
      _marca = marca;
      quando = _agora();
      erro = '';
      await _escreveEstado();
      debugPrint('[PINSTALGIA_COPIA] guardada');
    } on SemAcesso {
      if (para == uri) erro = 'Já não consigo escrever nesta pasta. Escolhe-a outra vez.';
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] automática: $e');
      if (para == uri) erro = 'A última cópia não ficou guardada.';
    } finally {
      aGuardar = false;
      aLevar = null;
      notifyListeners();
      final outra = _outraVez, sempre = _outraSempre;
      _outraVez = _outraSempre = false;
      if (sempre) {
        unawaited(guardar(sempre: true));
      } else if (outra) {
        _mudou();
      }
    }
  }

  /// Leva para a pasta as fotos que ainda lá não estão.
  Future<void> _levarFotos(PastaDaCopia p) async {
    final la = await p.lista('fotos'), faltam = <(String, File)>[];
    for (final f in _fotos) {
      final x = a.ficheiroDaFoto(f), n = la[f];
      if (!await x.exists()) continue;
      // Um tamanho negativo quer dizer que a pasta não o sabe.
      if (n == null || n >= 0 && n != await x.length()) faltam.add((f, x));
    }
    for (final (i, (f, x)) in faltam.indexed) {
      if (i % 5 == 0) {
        aLevar = (i, faltam.length);
        notifyListeners();
      }
      if (await x.exists()) await p.escreve('fotos', f, x);
    }
  }

  /// Tira as fotos que já não são de nenhuma viagem nem de nenhuma das cópias que ficaram.
  Future<void> _tirarFotosSoltas(PastaDaCopia p) async {
    final la = await p.lista('fotos'), servem = _fotos, t = _temporario('ver_copia.json');
    if (la.keys.every(servem.contains)) return;
    for (final n in _so(await p.lista(''))) {
      // Sem conseguir ler uma, não se arrisca.
      if (!await p.le('', n, t)) return;
      servem.addAll([for (final m in _umaFoto.allMatches(await t.readAsString())) m[0]!]);
    }
    if (await t.exists()) await t.delete();
    for (final f in la.keys) {
      if (_umaFoto.stringMatch(f) == f && !servem.contains(f)) await p.apaga('fotos', f);
    }
  }

  static final _umaFoto = RegExp(r'[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)');

  /// As impressões das fotos de todas as viagens. O nome de cada foto vem do conteúdo, por isso só se fazem uma vez.
  Future<Map<String, String>> _tirarRetratos() async {
    final fotos = {for (final v in a.viagens) if (!v.exemplo) ...v.fotos}, o = <String, String>{};
    try {
      if (await _guardados.exists()) {
        final j = jsonDecode(await _guardados.readAsString());
        if (j is Map) {
          for (final e in j.entries) {
            if (fotos.contains(e.key) && e.value is String) o['${e.key}'] = e.value as String;
          }
        }
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] retratos: $e');
    }
    final faltam = [for (final f in fotos) if (!o.containsKey(f) && await a.ficheiroDaFoto(f).exists()) f];
    if (faltam.isEmpty || retratos == null) return o;
    for (var i = 0; i < faltam.length; i += 40) {
      final l = faltam.skip(i).take(40).toList(), r = await retratos!([for (final f in l) a.ficheiroDaFoto(f)]);
      for (final (k, f) in l.indexed) {
        if (k < r.length && r[k] != null) o[f] = r[k]!;
      }
    }
    await _guardados.writeAsString(jsonEncode(o), flush: true);
    return o;
  }

  static String _marcaDe(String s) {
    var x = 0x811c9dc5, y = 0x1b873593;
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      x = (x ^ c) * 0x01000193 & 0xFFFFFFFF;
      y = ((y << 5 ^ y >> 27) + c * 31) & 0xFFFFFFFF;
    }
    return '${s.length}-$x-$y';
  }

  @override
  void dispose() {
    _relogio?.cancel();
    a.removeListener(_mudou);
    super.dispose();
  }
}
