import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'armazem.dart';
import 'copia_automatica.dart' show PastaDaCopia;
import 'encontrar_fotos.dart';
import 'mapas.dart';
import 'modelos.dart';
import 'viagem_partilhada.dart';
import 'passeio.dart';
import 'sincronia.dart' show canonico;
import 'zip.dart';

const _tipo = 'copia-de-viagens';
final _nomeDeFoto = RegExp(r'^[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)$');

/// Tamanho das fotos destas viagens, em bytes.
Future<int> tamanhoDasFotos(Armazem a, List<Viagem> l) async {
  var n = 0;
  for (final f in {for (final v in l) ...v.fotos}) {
    final x = a.ficheiroDaFoto(f);
    if (await x.exists()) n += await x.length();
  }
  return n;
}

/// O que se escreve numa cópia, sem as fotos.
Map<String, Object?> dadosDaCopia(Armazem a, List<Viagem> l, {bool fotos = true, Map<String, Object?>? definicoes}) {
  final viagens = [for (final v in l) v.paraJson()];
  if (!fotos) {
    for (final v in viagens) {
      for (final d in v['days'] as List) {
        for (final p in (d as Map)['stops'] as List) {
          (p as Map)['photos'] = <String>[];
        }
      }
    }
  }
  return {
    'tipo': _tipo, 'versao': 3, 'criada': DateTime.now().toIso8601String().substring(0, 10), 'viagens': viagens, //
    if (definicoes != null) 'definicoes': definicoes,
    if (l.length == a.viagens.length) ...{
      'patrimonio': {for (final e in a.patrimonio.entries) '${e.key}': e.value},
      'monumentos': {...a.monumentos},
    },
  };
}

/// Traz de volta uma cópia da pasta automática. As cópias antigas têm lá as fotos, que vêm uma a uma, só as que faltam.
/// As que não estão na pasta procuram-se na [galeria].
Future<Recuperado> recuperarDaPasta(PastaDaCopia pasta, String nome, Armazem a, File Function(String) temporario, {GaleriaDeOrigem? galeria}) async {
  Future<Uint8List> ler(String sub, String n) async {
    final f = temporario('da_copia.tmp');
    if (!await pasta.le(sub, n, f)) throw const ErroDeLeitura('Esta cópia já não está na pasta.');
    final b = await f.readAsBytes();
    await f.delete();
    return b;
  }

  final Object? j;
  try {
    j = jsonDecode(utf8.decode(await ler('', nome)));
  } on FormatException {
    throw const ErroDeLeitura('Esta cópia está estragada. Tenta a do dia anterior.');
  }
  final fotos = await pasta.lista('fotos');
  final semAcesso = await _daGaleria(j, a, fotos.containsKey, galeria);
  return _recuperar(j, a, fotos.containsKey, (n) => ler('fotos', n), semAcesso: semAcesso);
}

/// Vai buscar à Galeria as fotos de que a cópia só tem a hora e a impressão, e põe-nas na app com o mesmo nome.
/// Devolve verdadeiro se faltava alguma e a pessoa não deu acesso às fotos.
Future<bool> _daGaleria(Object? j, Armazem a, bool Function(String) tem, GaleriaDeOrigem? g) async {
  if (g == null || j is! Map || j['retratos'] is! Map || j['viagens'] is! List) return false;
  final retratos = {
    for (final e in (j['retratos'] as Map).entries)
      if (_nomeDeFoto.hasMatch('${e.key}') && e.value is String) '${e.key}': e.value as String
  };
  final viagens = [for (final v in (j['viagens'] as List).whereType<Map>()) Viagem.ler(Map<String, Object?>.from(v))].nonNulls;
  final ca = {for (final n in retratos.keys) if (await a.ficheiroDaFoto(n).exists()) n};
  final l = porEncontrar(viagens, retratos, (n) => ca.contains(n) || tem(n));
  if (l.isEmpty) return false;
  final todas = await g.todas();
  if (todas == null) return true;
  final achadas = await encontrar(l, todas, g.retratos);
  await g.trazer({for (final e in achadas.entries) e.value: a.ficheiroDaFoto(e.key)});
  return false;
}

/// Guarda as viagens num só ficheiro. Devolve quantas fotos já não estavam no telemóvel.
/// [definicoes] leva a casa e as cores, para um telemóvel novo ficar igual.
Future<int> escreverCopia(File destino, Armazem a, List<Viagem> l, {bool fotos = true, Map<String, Object?>? definicoes}) async {
  final z = EscritorZip(destino);
  try {
    await z.junta('viagens.json', utf8.encode(jsonEncode(dadosDaCopia(a, l, fotos: fotos, definicoes: definicoes))),
        comprimir: true);
    var faltam = 0;
    if (fotos) {
      for (final f in {for (final v in l) ...v.fotos}) {
        final x = a.ficheiroDaFoto(f);
        if (await x.exists()) {
          await z.junta('fotos/$f', await x.readAsBytes());
        } else {
          faltam++;
        }
      }
    }
    await z.fecha();
    return faltam;
  } catch (_) {
    await z.desiste();
    rethrow;
  }
}

class Recuperado {
  Recuperado(this.viagens, this.repetidas, this.fotosEmFalta, {this.mudadas = const [], this.definicoes, this.faltamEm = const [], this.semAcesso = false});

  /// Em que viagens faltam fotos, e quantas.
  final List<(String, int)> faltamEm;

  /// Não se procurou na Galeria, porque a pessoa não deixou.
  final bool semAcesso;
  final List<Viagem> viagens;

  /// Viagens que ainda cá estão, mas diferentes. Aqui vêm como estavam na cópia, com o mesmo código.
  final List<Viagem> mudadas;
  final Object? definicoes;
  final int repetidas, fotosEmFalta;
}

/// Um ficheiro que a pessoa abriu: uma cópia de viagens ou um mapa.
/// Com [exato], qualquer diferença conta, e não só as que se veem no diário.
Future<Object> abrirFicheiro(File f, Armazem a, {GaleriaDeOrigem? galeria, bool exato = false}) async {
  final c = await f.open();
  final b = await c.read(4096);
  await c.close();
  if (b.length > 1 && b[0] == 0x50 && b[1] == 0x4B) {
    final z = await LeitorZip.abrir(f);
    try {
      if (z.nomes.contains('viagens.json')) {
        final j = jsonDecode(utf8.decode(await z.ler('viagens.json')));
        final fotos = z.nomes.toSet();
        return await _recuperar(j, a, (n) => fotos.contains('fotos/$n'), (n) => z.ler('fotos/$n'));
      }
      if (Partilhada.reconhece(z)) return await Partilhada.ler(f, z);
      final mapa = z.nomes.where((n) => RegExp(r'\.(kml|gpx|csv|geojson)$', caseSensitive: false).hasMatch(n));
      if (mapa.isEmpty) throw const ErroDeLeitura('Este ZIP não traz viagens nem mapas.');
      return MapaLido.ler(MapaLido.textoDe(await z.ler(mapa.first)));
    } finally {
      await z.fecha();
    }
  }
  final inicio = utf8.decode(b, allowMalformed: true);
  if (inicio.contains(_tipo)) {
    final Object? j;
    try {
      j = jsonDecode(await f.readAsString());
    } on FormatException {
      throw const ErroDeLeitura('Esta cópia está estragada.');
    }
    final semAcesso = await _daGaleria(j, a, (_) => false, galeria);
    return _recuperar(j, a, (_) => false, (_) async => Uint8List(0), semAcesso: semAcesso, exato: exato);
  }
  if (await f.length() > 40000000) throw const ErroDeLeitura('O ficheiro é grande demais.');
  return MapaLido.ler(MapaLido.textoDe(await f.readAsBytes()));
}

/// A mesma viagem com outro código, para ficar ao lado da que já existe.
Viagem comOutroCodigo(Viagem v) => Viagem.ler(v.paraJson()..['id'] = novoId())!;

/// Conteúdo sem os códigos internos, para reconhecer uma viagem que já existe.
String _retrato(Map<String, Object?> j) => jsonEncode([
      j['name'], j['from'],
      for (final d in j['days'] as List)
        [
          (d as Map)['text'],
          for (final s in d['stops'] as List)
            [(s as Map)['name'], s['time'], s['plan'], s['text'], (s['photos'] as List).length]
        ],
      for (final p in j['points'] as List) [(p as Map)['name'], p['note']], //
    ]);

Future<Recuperado> _recuperar(Object? j, Armazem a, bool Function(String) tem, Future<Uint8List> Function(String) foto, {bool semAcesso = false, bool exato = false}) async {
  if (j is! Map || j['tipo'] != _tipo || j['viagens'] is! List) throw const ErroDeLeitura('Esta cópia está estragada.');
  final conhecidas = {for (final v in a.viagens) _retrato(v.paraJson())}, ids = {for (final v in a.viagens) v.id};
  final novas = <Viagem>[], mudadas = <Viagem>[];
  final faltamEm = <(String, int)>[];
  var repetidas = 0, faltam = 0;
  for (final bruta in (j['viagens'] as List).whereType<Map>().take(2000)) {
    final t = Map<String, Object?>.from(bruta), dias = t['days'];
    if (dias is! List) continue;
    final id = '${t['id']}';
    final daqui = a.viagem(id) != null && !mudadas.any((v) => v.id == id);
    t['id'] = RegExp(r'^[a-z0-9]{6,40}$').hasMatch(id) && (daqui || !ids.contains(id)) ? id : novoId();
    final embutidas = <String, Uint8List>{};
    t['days'] = [
      for (final d in dias.whereType<Map>())
        {
          'text': d['text'],
          for (final k in const ['nohome', 'out', 'back', 'loose', 'photo', 'big', 'closed'])
            if (d[k] != null) k: d[k],
          'stops': [
            for (final s in (d['stops'] is List ? d['stops'] as List : const []).whereType<Map>())
              {
                ...s,
                'photos': [
                  for (final f in (s['photos'] is List ? s['photos'] as List : const []))
                    if (f is String && _nomeDeFoto.hasMatch(f))
                      f
                    else if (f is Map && f['src'] is String && (f['src'] as String).startsWith('data:image/jpeg;base64,'))
                      // As cópias do protótipo trazem as fotos dentro do texto.
                      () {
                        final n = '${novoId()}.jpg';
                        embutidas[n] = base64Decode((f['src'] as String).substring(23));
                        return n;
                      }()
                ],
              }
          ],
          'paths': {
            if (d['paths'] case final Map p)
              for (final e in p.entries)
                if (e.value case final Map x)
                  '${e.key}': {
                    ...x,
                    'pts': [
                      for (final q in (x['pts'] is List ? x['pts'] as List : const []))
                        if (q is Map) ...[q['lat'], q['lon']] else q
                    ],
                    if (x['mode'] == null)
                      'mode': (d['stops'] as List).whereType<Map>().where((s) => s['id'] == '${e.key}'.split('|').first).firstOrNull?['next'],
                  }
          },
        }
    ];
    final v = Viagem.ler(t);
    if (v == null) continue;
    if (v.nome.isEmpty) v.nome = 'Viagem';
    var perdidas = 0;
    for (final p in v.paragens) {
      final antes = p.fotos.length;
      p.fotos = [
        for (final n in p.fotos)
          if (embutidas.containsKey(n) || tem(n) || await a.ficheiroDaFoto(n).exists()) n
      ];
      perdidas += antes - p.fotos.length;
      recolherNotas(p);
    }
    final outra = exato && daqui && canonico(v.paraJson()) != canonico(a.viagem(id)!.copia().paraJson());
    if (!conhecidas.add(_retrato(v.paraJson())) && !outra) {
      repetidas++;
      continue;
    }
    faltam += perdidas;
    if (perdidas > 0) faltamEm.add((v.nome, perdidas));
    for (final n in v.fotos) {
      final x = a.ficheiroDaFoto(n);
      if (!await x.exists()) await x.writeAsBytes(embutidas[n] ?? await foto(n), flush: true);
    }
    ids.add(v.id);
    (daqui ? mudadas : novas).add(v);
  }
  // O que já se respondeu neste telemóvel fica como está.
  final marcas = Armazem.lerPatrimonio(j['patrimonio'])..removeWhere((k, _) => a.patrimonio.containsKey(k));
  if (marcas.isNotEmpty) a.marcarPatrimonio(marcas);
  final outras = Armazem.lerMonumentos(j['monumentos'])..removeWhere((k, _) => a.monumentos.containsKey(k));
  if (outras.isNotEmpty) a.marcarMonumentos(outras);
  if (novas.isEmpty && mudadas.isEmpty && repetidas == 0 && marcas.isEmpty && outras.isEmpty) throw const ErroDeLeitura('Esta cópia não traz viagens.');
  return Recuperado(novas, repetidas, faltam, mudadas: mudadas, definicoes: j['definicoes'], faltamEm: faltamEm, semAcesso: semAcesso && faltam > 0);
}
