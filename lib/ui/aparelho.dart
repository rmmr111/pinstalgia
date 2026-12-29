import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../dados/copia_automatica.dart' show PastaDaCopia, SemAcesso;
import '../dados/encontrar_fotos.dart' show GaleriaDeOrigem;
import '../dados/linha_do_tempo.dart' show Momento;
import '../dados/pasta_no_disco.dart';
import '../mapa/geo.dart';
import 'gps.dart';
import 'pc/computador.dart';

/// Uma foto escolhida, já copiada em tamanho mais leve.
class FotoEscolhida {
  FotoEscolhida(this.ficheiro, this.quando, this.coord);
  final File ficheiro;
  final DateTime quando;
  final Coord? coord;
}

/// Um ficheiro ou um texto mandado por outra app. Num ficheiro, [texto] é o nome.
class Recebido {
  Recebido(this.texto, this.ficheiro);
  final String texto;
  final File? ficheiro;
}

/// Leva os pedidos ao Android. No Windows, responde-lhes a própria app.
class _Canal {
  _Canal() {
    if (!Aparelho.pc) _android.setMethodCallHandler(Aparelho._recebe);
  }
  static const _android = MethodChannel('pinstalgia/ficheiros');
  final _pc = Computador(getTemporaryDirectory, (n, t) => Aparelho.progresso.value = (n, t));

  Future<Object?> _noPc(String que, Object? x) => _pc.responde(que, x is Map ? x : const {});

  Future<T?> invokeMethod<T>(String que, [Object? x]) async => Aparelho.pc ? await _noPc(que, x) as T? : await _android.invokeMethod<T>(que, x);

  Future<List<T>?> invokeListMethod<T>(String que, [Object? x]) async =>
      Aparelho.pc ? (await _noPc(que, x) as List?)?.cast<T>() : await _android.invokeListMethod<T>(que, x);

  Future<Map<K, V>?> invokeMapMethod<K, V>(String que, [Object? x]) async =>
      Aparelho.pc ? (await _noPc(que, x) as Map?)?.cast<K, V>() : await _android.invokeMapMethod<K, V>(que, x);
}

/// O que só o aparelho sabe fazer: ficheiros, fotos e posição. A outra metade está em MainActivity.kt e, no Windows, em pc/.
class Aparelho {
  /// Está a correr num computador. Nos testes conta sempre como telemóvel.
  static final pc = Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');
  static String get nome => pc ? 'computador' : 'telemóvel';

  static PastaDaCopia pastaDaCopia(String uri) => pc ? PastaNoDisco(uri) : PastaDoAndroid(uri);
  static GaleriaDeOrigem galeriaDeOrigem() => pc ? FotosDeUmaPasta((p) => progresso.value = p) : const GaleriaDoAndroid();

  static final _canal = _Canal();

  /// Quantas fotos já foram lidas, enquanto se espera.
  static final progresso = ValueNotifier<(int, int)?>(null);

  /// O que chegou de outra app e ainda ninguém tratou.
  static final recebido = ValueNotifier<Recebido?>(null);

  static Future<void> pedirRecebido() async {
    try {
      final r = await _canal.invokeMapMethod<String, Object?>('recebido');
      if (r == null) return;
      final c = r['caminho'];
      recebido.value = Recebido('${r['nome'] ?? r['texto'] ?? ''}', c is String ? File(c) : null);
    } catch (e) {
      debugPrint('[PINSTALGIA_RECEBIDO] $e');
    }
  }

  static Future<void> _recebe(MethodCall c) async {
    final a = c.arguments;
    if (c.method == 'recebido') return pedirRecebido();
    if (c.method == 'progresso' && a is List) {
      progresso.value = (a[0] as int, a[1] as int);
    } else if (c.method == 'posicao' && a is Map) {
      final p = Coord((a['lat'] as num).toDouble(), (a['lon'] as num).toDouble()), hora = a['hora'];
      if (p.valida) {
        Gps.eu.recebe(Posicao(p, (a['erro'] as num?)?.toDouble() ?? 0,
            hora is int && hora > 0 ? DateTime.fromMillisecondsSinceEpoch(hora) : DateTime.now()));
      }
    }
  }

  static Future<File> temporario(String nome) async => File('${(await getTemporaryDirectory()).path}/$nome');

  /// Pergunta onde guardar. Devolve o endereço do ficheiro, ou nulo se a pessoa desistir.
  static Future<String?> guardar(File f, String nome, String tipo) =>
      _canal.invokeMethod<String>('guardar', {'caminho': f.path, 'nome': nome, 'tipo': tipo});

  /// Manda um ficheiro por outra app, com umas palavras a acompanhar. No PC não há esta folha.
  static Future<bool> partilhar(File f, String nome, String tipo, String texto) async =>
      await _canal.invokeMethod<bool>('partilhar', {'caminho': f.path, 'nome': nome, 'tipo': tipo, 'texto': texto}) ?? false;

  /// Pergunta por uma pasta e guarda lá tudo. Devolve quantos ficaram guardados, ou nulo se a pessoa desistir.
  static Future<int?> guardarVarios(List<(File, String)> l, String tipo) => _canal.invokeMethod<int>(
      'guardar_varios', {'caminhos': [for (final (f, _) in l) f.path], 'nomes': [for (final (_, n) in l) n], 'tipo': tipo});

  /// Escolhe a pasta da cópia automática e fica com autorização para lá escrever. Devolve o endereço e o nome.
  static Future<(String, String)?> escolherPasta() async {
    final r = await _canal.invokeMapMethod<String, Object?>('pasta_escolher');
    return r == null ? null : ('${r['uri']}', '${r['nome'] ?? ''}');
  }

  static Future<bool> ver(String uri, String tipo) async =>
      await _canal.invokeMethod<bool>('ver', {'uri': uri, 'tipo': tipo}) ?? false;

  static Future<(File, String)?> abrir() async {
    final r = await _canal.invokeMapMethod<String, Object?>('abrir');
    return r == null ? null : (File('${r['caminho']}'), '${r['nome'] ?? ''}');
  }

  static Future<bool> temGoogleFotos() async {
    try {
      return await _canal.invokeMethod<bool>('tem_google_fotos') ?? false;
    } catch (e) {
      return false;
    }
  }

  /// Uma foto no formato mais leve, ou nulo se este Android não souber fazê-lo.
  static Future<Uint8List?> comprimir(File f) => _canal.invokeMethod<Uint8List>('comprimir', {'caminho': f.path, 'jpeg': false});

  /// A mesma foto em JPEG, que é o que os PDF aceitam.
  static Future<Uint8List?> emJpeg(File f) => _canal.invokeMethod<Uint8List>('comprimir', {'caminho': f.path, 'jpeg': true});

  /// O nome com que este aparelho aparece no outro.
  static Future<String> meuNome() async {
    if (pc) return Platform.localHostname;
    try {
      return await _canal.invokeMethod<String>('nome_do_aparelho') ?? 'Telemóvel';
    } catch (e) {
      return 'Telemóvel';
    }
  }

  static (bool, DateTime)? _livre;

  /// Ligado por Wi-Fi ou cabo, sem gastar dados móveis. Pergunta-se de vez em quando, porque a rede muda.
  static Future<bool> redeLivre() async {
    if (_livre case (final b, final t) when DateTime.now().difference(t).inSeconds < 10) return b;
    var b = false;
    try {
      b = await _canal.invokeMethod<bool>('rede_livre') ?? false;
    } catch (_) {
      // Sem resposta, não se gasta nada.
    }
    _livre = (b, DateTime.now());
    return b;
  }

  /// Não deixa o ecrã apagar-se enquanto se sincroniza.
  static Future<void> acordado(bool sim) async {
    if (pc) return;
    try {
      await _canal.invokeMethod<void>('acordado', {'sim': sim});
    } catch (e) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] $e');
    }
  }

  static Future<void> definicoes(String de) => _canal.invokeMethod<void>('definicoes', {'de': de});

  static Future<void> ligarGps() async {
    if (Gps.eu.estado == EstadoGps.procura || Gps.eu.estado == EstadoGps.pronto) return;
    Gps.eu.muda(EstadoGps.procura);
    String? r;
    try {
      r = await _canal.invokeMethod<String>('gps', {'ligar': true});
    } catch (e) {
      debugPrint('[PINSTALGIA_GPS] $e');
    }
    debugPrint('[PINSTALGIA_GPS] $r');
    if (r == 'recusado') Gps.eu.muda(EstadoGps.recusado);
    if (r == null || r == 'sem_servico') Gps.eu.muda(EstadoGps.semServico);
  }

  static Future<void> desligarGps() async {
    if (Gps.eu.estado == EstadoGps.desligado) return;
    Gps.eu.muda(EstadoGps.desligado);
    try {
      await _canal.invokeMethod<String>('gps', {'ligar': false});
    } catch (e) {
      debugPrint('[PINSTALGIA_GPS] $e');
    }
  }

  /// Que acesso há às fotos ("tudo", "algumas" ou "recusado") e, de cada uma, o número e a data.
  static Future<(String, List<(int, DateTime)>)> galeria({bool pedir = false}) async {
    final r = await _canal.invokeMapMethod<String, Object?>('galeria', {'pedir': pedir}), ids = r?['ids'], q = r?['quando'];
    return (
      '${r?['acesso'] ?? 'recusado'}',
      [
        if (ids is List<int> && q is List<int>)
          for (var i = 0; i < ids.length; i++) (ids[i], DateTime.fromMillisecondsSinceEpoch(q[i])),
      ]
    );
  }

  static Future<Uint8List?> miniatura(int id) => _canal.invokeMethod<Uint8List>('miniatura', {'id': id});

  static Future<List<Object?>?> _pedeFotos(String de, List<int>? ids, bool soLocal) => ids != null
      ? _canal.invokeListMethod<Object?>('fotos_escolhidas', {'ids': Int64List.fromList(ids), 'so_local': soLocal})
      : _canal.invokeListMethod<Object?>('fotos', {'de': de, 'so_local': soLocal});

  /// Só a data e o local de cada foto, sem a copiar. Os números dizem quantas não trazem local ou data, e quantas não abriram.
  static Future<(List<Momento>, int, int)?> momentos({String de = 'galeria', List<int>? ids}) async {
    try {
      final r = await _pedeFotos(de, ids, true);
      if (r == null || r.isEmpty) return null;
      final o = <Momento>[];
      var semLocal = 0, mas = 0;
      for (final f in r.whereType<Map>()) {
        if (f['caminho'] is! String) {
          mas++;
          continue;
        }
        final m = RegExp(r'^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d)').firstMatch('${f['quando'] ?? ''}');
        final n = [for (var i = 1; i < 6; i++) int.parse(m?[i] ?? '0')], lat = f['lat'], lon = f['lon'];
        final c = lat is double && lon is double && (lat != 0 || lon != 0) ? Coord(lat, lon) : null;
        // A data do ficheiro não serve: pode ser a do dia em que se copiou.
        if (c == null || !c.valida || n[0] < 1901 || n[1] == 0 || n[2] == 0) {
          semLocal++;
          continue;
        }
        o.add(Momento(DateTime(n[0], n[1], n[2], n[3], n[4]), c));
      }
      debugPrint('[PINSTALGIA_FOTOS] momentos de=$de com=${o.length} sem=$semLocal falhadas=$mas');
      o.sort((a, b) => a.quando.compareTo(b.quando));
      return (o, semLocal, mas);
    } finally {
      progresso.value = null;
    }
  }

  /// Fotos com data e local. O segundo número diz quantas não se conseguiram abrir.
  static Future<(List<FotoEscolhida>, int)?> fotos({String de = 'galeria', List<int>? ids}) async {
    try {
      final r = await _pedeFotos(de, ids, false);
      if (r == null || r.isEmpty) return null;
      final o = <FotoEscolhida>[], como = <String, int>{};
      var mas = 0;
      for (final f in r.whereType<Map>()) {
        if (f['caminho'] is! String) {
          mas++;
          continue;
        }
        como.update('${f['como']}', (n) => n + 1, ifAbsent: () => 1);
        final m = RegExp(r'^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d)').firstMatch('${f['quando'] ?? ''}'), ms = f['mudada'];
        final n = [for (var i = 1; i < 6; i++) int.parse(m?[i] ?? '0')];
        final quando = m != null && n[0] > 1900 && n[1] > 0 && n[2] > 0
            ? DateTime(n[0], n[1], n[2], n[3], n[4])
            : ms is int && ms > 0
                ? DateTime.fromMillisecondsSinceEpoch(ms)
                : DateTime.now();
        final lat = f['lat'], lon = f['lon'];
        final c = lat is double && lon is double && (lat != 0 || lon != 0) ? Coord(lat, lon) : null;
        o.add(FotoEscolhida(File(f['caminho'] as String), quando, c != null && c.valida ? c : null));
      }
      debugPrint('[PINSTALGIA_FOTOS] de=$de lidas=${o.length} falhadas=$mas local=${o.where((f) => f.coord != null).length} $como');
      o.sort((a, b) => a.quando.compareTo(b.quando));
      return (o, mas);
    } finally {
      progresso.value = null;
    }
  }
}

/// As fotos do telemóvel, para voltar a encontrar as de uma cópia. A outra metade está em MainActivity.kt.
class GaleriaDoAndroid implements GaleriaDeOrigem {
  const GaleriaDoAndroid();

  /// A impressão de fotos que já estão na app.
  static Future<List<String?>> deFicheiros(List<File> l) async =>
      (await Aparelho._canal.invokeListMethod<String?>('retratos', {'caminhos': [for (final f in l) f.path]})) ?? const [];

  @override
  Future<List<(int, DateTime)>?> todas() async {
    var r = await Aparelho.galeria();
    if (r.$1 != 'tudo') r = await Aparelho.galeria(pedir: true);
    return r.$1 == 'recusado' ? null : r.$2;
  }

  @override
  Future<List<String?>> retratos(List<int> ids) async {
    final o = <String?>[];
    try {
      for (var i = 0; i < ids.length; i += 20) {
        Aparelho.progresso.value = (i, ids.length);
        final l = ids.sublist(i, i + 20 < ids.length ? i + 20 : ids.length);
        o.addAll(await Aparelho._canal.invokeListMethod<String?>('retratos', {'ids': Int64List.fromList(l)}) ?? List.filled(l.length, null));
      }
    } finally {
      Aparelho.progresso.value = null;
    }
    return o;
  }

  @override
  Future<Set<int>> trazer(Map<int, File> para) async {
    final ids = [...para.keys], o = <int>{};
    try {
      // Poucas de cada vez, para não encher o telemóvel com cópias por arrumar.
      for (var i = 0; i < ids.length; i += 10) {
        Aparelho.progresso.value = (i, ids.length);
        final l = ids.sublist(i, i + 10 < ids.length ? i + 10 : ids.length);
        final r = await Aparelho._canal.invokeListMethod<Object?>('fotos_escolhidas', {'ids': Int64List.fromList(l), 'so_local': false, 'calado': true}) ?? const [];
        for (final (k, f) in r.indexed) {
          if (k >= l.length || f is! Map || f['caminho'] is! String) continue;
          await File(f['caminho'] as String).copy(para[l[k]]!.path);
          o.add(l[k]);
        }
      }
    } finally {
      Aparelho.progresso.value = null;
    }
    debugPrint('[PINSTALGIA_COPIA] da galeria: ${o.length} de ${ids.length}');
    return o;
  }
}

/// A pasta que a pessoa escolheu para a cópia automática. A outra metade está em MainActivity.kt.
class PastaDoAndroid implements PastaDaCopia {
  const PastaDoAndroid(this.uri);
  final String uri;

  Future<T?> _pede<T>(String que, String sub, [String nome = '', String caminho = '']) async {
    try {
      return await Aparelho._canal.invokeMethod<T>(que, {'uri': uri, 'sub': sub, 'nome': nome, 'caminho': caminho});
    } on PlatformException catch (e) {
      if (e.code == 'sem_acesso') throw const SemAcesso();
      rethrow;
    }
  }

  @override
  Future<Map<String, int>> lista(String sub) async {
    final r = await _pede<Map<Object?, Object?>>('pasta_lista', sub) ?? const {};
    return {for (final e in r.entries) '${e.key}': (e.value as num).toInt()};
  }

  @override
  Future<void> escreve(String sub, String nome, File de) => _pede<bool>('pasta_escreve', sub, nome, de.path);

  @override
  Future<bool> le(String sub, String nome, File para) async => await _pede<bool>('pasta_le', sub, nome, para.path) ?? false;

  @override
  Future<void> apaga(String sub, String nome) => _pede<bool>('pasta_apaga', sub, nome);
}
