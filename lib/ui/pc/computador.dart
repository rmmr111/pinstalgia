import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../dados/encontrar_fotos.dart';
import '../../dados/exif.dart';
import '../../dados/jpeg.dart';
import '../../dados/pasta_no_disco.dart';
import 'janelas.dart';

/// Os mesmos pedidos que no telemóvel vão para MainActivity.kt, respondidos no Windows.
class Computador {
  Computador(this._temporaria, this._progresso);
  final Future<Directory> Function() _temporaria;
  final void Function(int feitas, int total) _progresso;

  /// O lado maior das fotos guardadas na app, como no telemóvel.
  static const lado = 1800;
  static const _fotos = [('Fotografias', '*.jpg;*.jpeg;*.png;*.webp;*.bmp;*.gif'), ('Todos os ficheiros', '*.*')];

  Future<Object?> responde(String que, Map<Object?, Object?> x) async {
    switch (que) {
      case 'guardar':
        final para = await Janelas.guardar('Guardar', '${x['nome']}');
        if (para == null) return null;
        await File('${x['caminho']}').copy(para);
        return para;
      case 'guardar_varios':
        final onde = await Janelas.pasta('Onde queres guardar');
        if (onde == null) return null;
        final de = (x['caminhos'] as List).cast<String>(), nomes = (x['nomes'] as List).cast<String>();
        for (final (i, f) in de.indexed) {
          await File(f).copy('$onde/${nomeLivre(nomes[i], (n) => File('$onde/$n').existsSync())}');
        }
        return de.length;
      case 'abrir':
        final l = await Janelas.abrir('Abrir um ficheiro', const [
          ('Viagens, cópias e mapas', '*.pinstalgia;*.zip;*.json;*.kml;*.kmz;*.gpx;*.geojson;*.csv'),
          ('Todos os ficheiros', '*.*'),
        ]);
        if (l.isEmpty) return null;
        // Quem o lê apaga-o a seguir: trabalha-se numa cópia.
        final nome = nomeDoCaminho(l.first), para = File('${(await _temporaria()).path}/aberto_$nome');
        await File(l.first).copy(para.path);
        return {'caminho': para.path, 'nome': nome};
      case 'pasta_escolher':
        final p = await Janelas.pasta('Pasta para a cópia automática');
        return p == null ? null : {'uri': p, 'nome': nomeDoCaminho(p).isEmpty ? p : nomeDoCaminho(p)};
      case 'ver':
        return Janelas.ver('${x['uri']}');
      case 'fotos':
        final l = await Janelas.abrir('Escolher fotografias', _fotos, varios: true);
        return l.isEmpty ? null : lerFotos(l, soLocal: x['so_local'] == true);
      case 'comprimir':
        final f = File('${x['caminho']}');
        final b = await f.readAsBytes();
        if (b.length > 1 && b[0] == 0xFF && b[1] == 0xD8) return b;
        return _leve(b, 1 << 20);
      case 'retratos':
        return [for (final c in ((x['caminhos'] as List?) ?? const []).cast<String>()) await retrato(File(c))];
      case 'gps':
        return x['ligar'] == true ? 'sem_servico' : 'desligado';
      case 'rede_livre':
        return true;
      case 'tem_google_fotos':
        return false;
    }
    return null;
  }

  /// A hora, o local e, se for para guardar, uma versão mais leve de cada foto.
  Future<List<Map<String, Object?>>> lerFotos(List<String> l, {bool soLocal = false}) async {
    final pasta = Directory('${(await _temporaria()).path}/fotos_lidas');
    if (await pasta.exists()) await pasta.delete(recursive: true);
    await pasta.create(recursive: true);
    final o = <Map<String, Object?>>[];
    for (final (i, c) in l.indexed) {
      _progresso(i + 1, l.length);
      try {
        final f = File(c), e = lerExif(await principio(f));
        final como = e.lat == null ? 'sem local' : 'ficheiro';
        if (soLocal) {
          o.add({'caminho': '', 'quando': e.quando, 'lat': e.lat, 'lon': e.lon, 'como': como});
          continue;
        }
        final b = await _leve(await f.readAsBytes(), lado);
        if (b == null) {
          o.add({'caminho': null});
          continue;
        }
        final para = File('${pasta.path}/$i.jpg');
        await para.writeAsBytes(b);
        o.add({'caminho': para.path, 'quando': e.quando, 'mudada': (await f.lastModified()).millisecondsSinceEpoch, 'lat': e.lat, 'lon': e.lon, 'como': como});
      } catch (_) {
        o.add({'caminho': null});
      }
    }
    return o;
  }

  /// O Exif vem logo no princípio.
  static Future<Uint8List> principio(File f) async {
    final r = await f.open();
    try {
      return await r.read(1 << 18);
    } finally {
      await r.close();
    }
  }

  /// A imagem já direita, sem passar de [maior], em pontos de quatro bytes. Nula se o formato não se conseguir abrir.
  static Future<(Uint8List, int, int)?> _pontos(Uint8List b, int Function(int w, int h) maior) async {
    try {
      final c = await ui.instantiateImageCodecWithSize(await ui.ImmutableBuffer.fromUint8List(b), getTargetSize: (w, h) {
        final k = math.min(1.0, maior(w, h) / math.max(w, h));
        // Só um dos lados: o outro acerta-se sozinho, mesmo numa foto tirada ao alto.
        return w >= h ? ui.TargetImageSize(width: math.max(1, (w * k).round())) : ui.TargetImageSize(height: math.max(1, (h * k).round()));
      });
      final i = (await c.getNextFrame()).image, d = await i.toByteData();
      final w = i.width, h = i.height;
      i.dispose();
      c.dispose();
      return d == null ? null : (d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes), w, h);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _leve(Uint8List b, int maior) async {
    final p = await _pontos(b, (_, __) => maior);
    if (p == null) return null;
    final (rgba, w, h) = p;
    return Isolate.run(() => fazerJpeg(rgba, w, h));
  }

  static Future<String?> retrato(File f) async {
    try {
      final p = await _pontos(await f.readAsBytes(), (w, h) => (160 * math.max(w, h) / math.min(w, h)).ceil());
      return p == null ? null : retratoDe(p.$1, p.$2, p.$3);
    } catch (_) {
      return null;
    }
  }
}

/// No PC não há Galeria: as fotos de uma cópia procuram-se numa pasta que a pessoa escolhe, e no que estiver lá dentro.
class FotosDeUmaPasta implements GaleriaDeOrigem {
  FotosDeUmaPasta(this._progresso);
  final void Function((int, int)?) _progresso;
  final _l = <File>[];
  static final _foto = RegExp(r'\.(jpe?g|png|webp|heic|heif)$', caseSensitive: false);

  @override
  Future<List<(int, DateTime)>?> todas() async {
    final p = await Janelas.pasta('Onde estão as fotografias destas viagens');
    if (p == null) return null;
    final o = <(int, DateTime)>[];
    await for (final f in Directory(p).list(recursive: true).handleError((Object _) {})) {
      if (f is! File || !_foto.hasMatch(f.path)) continue;
      try {
        final m = RegExp(r'^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d)').firstMatch(lerExif(await Computador.principio(f)).quando ?? '');
        final n = [for (var i = 1; i < 6; i++) int.parse(m?[i] ?? '0')];
        o.add((_l.length, m == null || n[0] < 1901 ? await f.lastModified() : DateTime(n[0], n[1], n[2], n[3], n[4])));
        _l.add(f);
      } catch (_) {
        // Uma foto que não se deixa ler fica de fora.
      }
    }
    return o;
  }

  @override
  Future<List<String?>> retratos(List<int> ids) async {
    final o = <String?>[];
    for (final (i, id) in ids.indexed) {
      _progresso((i, ids.length));
      o.add(await Computador.retrato(_l[id]));
    }
    _progresso(null);
    return o;
  }

  @override
  Future<Set<int>> trazer(Map<int, File> para) async {
    final o = <int>{};
    for (final (i, e) in para.entries.indexed) {
      _progresso((i, para.length));
      try {
        final b = await Computador._leve(await _l[e.key].readAsBytes(), Computador.lado);
        if (b == null) continue;
        await e.value.writeAsBytes(b, flush: true);
        o.add(e.key);
      } catch (_) {
        continue;
      }
    }
    _progresso(null);
    return o;
  }
}
