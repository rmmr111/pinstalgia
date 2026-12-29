import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'armazem.dart';
import 'lar.dart' show ePonta;
import 'mapas.dart' show ErroDeLeitura, nomeDeFicheiro;
import 'modelos.dart';
import 'zip.dart';

/// Uma viagem que se manda a outra pessoa, num ficheiro. Quem a recebe fica com uma cópia só dela.
const _tipo = 'viagem-partilhada', _versao = 1, _dados = 'viagem.json';
const extensaoDaPartilha = 'pinstalgia';
const tipoDaPartilha = 'application/octet-stream';
final _nomeDeFoto = RegExp(r'^[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)$');

/// O que vai no ficheiro.
enum Leva { plano, diario, fotos }

/// O nome do ficheiro que se manda.
String nomeDaPartilha(Viagem v) => '${nomeDeFicheiro(v.nome)}.$extensaoDaPartilha';

/// As fotos que iriam com a viagem, as que ainda cá estão.
Future<List<String>> fotosDaPartilha(Viagem v, Armazem a, {bool partida = false}) async =>
    [for (final f in {for (final p in _ficam(v, partida)) ...p.fotos}) if (await a.ficheiroDaFoto(f).exists()) f];

/// As paragens que se mandam. Sem [partida], a casa e o sítio de onde se saiu ficam de fora.
List<Paragem> _ficam(Viagem v, bool partida) {
  final l = v.paragens.toList();
  if (partida) return l;
  var i = 0, j = l.length;
  while (i < j && ePonta(l[i])) {
    i++;
  }
  while (j > i && ePonta(l[j - 1])) {
    j--;
  }
  return [for (final p in l.sublist(i, j)) if (!p.casa) p];
}

/// Só o que a pessoa escolheu mandar. Diz-se o que entra, e não o que sai, para nada ir por esquecimento.
/// Quem chama já marcou a casa nas paragens. [quem] são os nomes de quem foi: nulo leva os da viagem, vazio não leva nenhum.
Map<String, Object?> dadosDaPartilha(Viagem v, {required Leva leva, bool alojamentos = false, bool partida = false, String? quem, Set<String> fotos = const {}}) {
  final j = v.paraJson(), diario = leva != Leva.plano, comFotos = leva == Leva.fotos;
  final ficam = {for (final p in _ficam(v, partida)) p.id}, dormidas = alojamentos ? {for (final a in v.alojamentos) 'dormir${a.id}'} : const <String>{};
  Map<String, Object?> so(Map m, Iterable<String> k) => {for (final x in k) if (m[x] != null) x: m[x]};
  bool vai(Object? f) => comFotos && fotos.contains(f);

  final casas = {for (final p in v.paragens) if (p.casa) p.id};

  Map<String, Object?> paragem(Map p) {
    final texto = StringBuffer(diario ? '${p['text'] ?? ''}' : '');
    if (diario && p['notes'] is Map) {
      // As notas de cada canto da cidade agarram-se ao local das fotos, que não vai. Juntam-se ao texto do sítio.
      for (final e in (p['notes'] as Map).entries) {
        final nome = p['names'] is Map ? (p['names'] as Map)[e.key] : null;
        if ('${e.value}'.trim().isEmpty) continue;
        if (texto.isNotEmpty) texto.write('\n');
        texto.write(nome == null || '$nome'.isEmpty ? '${e.value}' : '$nome: ${e.value}');
      }
    }
    return {
      ...so(p, const ['id', 'name', 'lat', 'lon', 'time', 'next', 'country', 'icon', 'fav', 'pass', 'addr', 'auto']),
      // Para quem recebe, a casa de outra pessoa é só o sítio de onde se partiu.
      if (casas.contains(p['id'])) ...{'pass': true, 'icon': null},
      if (diario && '${p['plan'] ?? ''}'.isNotEmpty) 'plan': p['plan'],
      if (texto.isNotEmpty) 'text': '$texto',
      if (comFotos) 'photos': [for (final f in p['photos'] as List) if (vai(f)) f],
      if (vai(p['cover'])) 'cover': p['cover'],
    };
  }

  return {
    ...so(j, const ['name', 'place', 'from', 'loose', 'with', 'color', 'at']),
    if ((quem ?? v.quem).isNotEmpty) 'who': quem ?? v.quem,
    if (diario) ...so(j, const ['hope', 'score', 'best', 'worst']),
    if (vai(j['cover'])) 'cover': j['cover'],
    if (comFotos) ...{
      if (v.legendas.isNotEmpty) 'captions': {for (final e in v.legendas.entries) if (vai(e.key)) e.key: e.value},
      if (v.cortes.isNotEmpty) 'crops': {for (final e in v.cortes.entries) if (vai(e.key)) e.key: e.value},
    },
    'days': [
      for (final (i, d) in (j['days'] as List).cast<Map>().indexed)
        {
          if (diario) ...so(d, const ['text']),
          if (alojamentos) ...so(d, const ['nohome', 'out', 'back']),
          // Como se foi de uma cidade para a outra não diz onde se dormiu.
          if (!alojamentos)
            if (v.dias[i].ida ?? v.dormida(i - 1)?.meio case final m? when v.dormida(i - 1)?.bordo ?? true) 'out': m.codigo,
          ...so(d, const ['nolink']),
          if (vai(d['photo'])) 'photo': d['photo'],
          'stops': [for (final p in (d['stops'] as List).cast<Map>()) if (ficam.contains(p['id'])) paragem(p)],
          'paths': {
            for (final e in (d['paths'] as Map).entries)
              if ('${e.key}'.split('|').every((x) => ficam.contains(x) || dormidas.contains(x))) '${e.key}': e.value
          },
        }
    ],
    'points': [
      for (final p in (j['points'] as List).cast<Map>()) so(p, ['id', 'name', 'lat', 'lon', 'icon', 'fav', 'addr', 'opt', if (diario) 'note'])
    ],
    if (alojamentos) 'stays': [for (final a in v.alojamentos) so(a.paraJson(), ['id', 'name', 'lat', 'lon', 'nights', 'aboard', 'addr', if (diario) 'note'])],
  };
}

/// Escreve o ficheiro. [de] é o nome de quem manda, se o quis dizer.
Future<void> escreverPartilha(File destino, Armazem a, Viagem v,
    {required Leva leva, String de = '', bool alojamentos = false, bool partida = false, String? quem, void Function(int, int)? aoAndar}) async {
  final fotos = leva == Leva.fotos ? await fotosDaPartilha(v, a, partida: partida) : const <String>[];
  final z = EscritorZip(destino);
  try {
    final j = {
      'tipo': _tipo, 'versao': _versao, 'leva': leva.name, if (de.trim().isNotEmpty) 'de': limpo(de), //
      'viagem': dadosDaPartilha(v, leva: leva, alojamentos: alojamentos, partida: partida, quem: quem, fotos: fotos.toSet()),
    };
    await z.junta(_dados, utf8.encode(jsonEncode(j)), comprimir: true);
    for (final (i, f) in fotos.indexed) {
      await z.junta('fotos/$f', semMetadados(await a.ficheiroDaFoto(f).readAsBytes()));
      aoAndar?.call(i + 1, fotos.length);
    }
    await z.fecha();
  } catch (_) {
    await z.desiste();
    rethrow;
  }
}

/// Um nome escrito por alguém, numa linha e sem exageros.
String limpo(String s, [int max = 60]) {
  final t = s.replaceAll(RegExp(r'[\x00-\x1f\x7f\u200b-\u200f\u2028-\u202e\u2066-\u2069]'), ' ').replaceAll(RegExp(r' +'), ' ').trim();
  return t.runes.length <= max ? t : String.fromCharCodes(t.runes.take(max)).trim();
}

/// Uma viagem que chegou de outra pessoa e ainda não se guardou.
class Partilhada {
  Partilhada._(this.ficheiro, this.de, this.leva, this._j, this._fotos);
  File ficheiro;
  final String de;
  final Leva leva;
  final Map<String, Object?> _j;
  final Set<String> _fotos;

  /// Para se ver antes de guardar, sem fotos.
  late final Viagem amostra = Viagem.ler({..._j, 'id': novoId(), 'kind': 'mem', 'done': true})!;
  late final int fotos = {for (final f in amostra.fotos) if (_fotos.contains(f)) f}.length;
  bool get temDiario =>
      amostra.temBalanco || amostra.espera.isNotEmpty || amostra.dias.any((d) => d.texto.isNotEmpty) || amostra.paragens.any((p) => p.texto.isNotEmpty || p.plano.isNotEmpty);

  static bool reconhece(LeitorZip z) => z.nomes.contains(_dados);

  /// Lê o que chegou, sem confiar no que lá vem. Lança [ErroDeLeitura] se não for uma viagem.
  static Future<Partilhada> ler(File f, LeitorZip z) async {
    try {
      final j = jsonDecode(utf8.decode(await z.ler(_dados, limite: 30000000)));
      if (j is! Map || j['tipo'] != _tipo || j['viagem'] is! Map) throw const ErroDeLeitura('Este ficheiro não traz uma viagem.');
      if (j['versao'] is! int || (j['versao'] as int) > _versao) throw const ErroDeLeitura('Esta viagem vem de uma Pinstalgia mais recente. Atualiza a app para a abrires.');
      final v = Map<String, Object?>.from(j['viagem'] as Map), dias = v['days'];
      if (dias is! List || dias.isEmpty || dias.length > 400) throw const ErroDeLeitura('Esta viagem está estragada.');
      final p = Partilhada._(f, j['de'] is String ? limpo(j['de'] as String) : '', Leva.values.where((l) => l.name == j['leva']).firstOrNull ?? Leva.plano,
          {
            for (final k in const ['name', 'place', 'from', 'loose', 'with', 'who', 'color', 'at', 'hope', 'score', 'best', 'worst', 'cover', 'captions', 'crops', 'days', 'points', 'stays'])
              if (v[k] != null) k: v[k]
          },
          {for (final n in z.nomes) if (n.startsWith('fotos/') && _nomeDeFoto.hasMatch(n.substring(6))) n.substring(6)});
      final a = p.amostra;
      a
        ..nome = a.nome.isEmpty ? 'Viagem' : limpo(a.nome, 200)
        ..quem = limpo(a.quem, 200);
      return p;
    } on ErroDeLeitura {
      rethrow;
    } catch (_) {
      throw const ErroDeLeitura('Esta viagem está estragada. Pede que ta enviem outra vez.');
    }
  }

  /// Como fica nas viagens de quem a recebe. Se também lá foi, é uma memória. Senão, é um plano que começa em [inicio].
  Future<Viagem> guardar(Armazem a, {required bool fui, DateTime? inicio, void Function(int, int)? aoAndar}) async {
    final novas = <String, String>{};
    if (fotos > 0) {
      final z = await LeitorZip.abrir(ficheiro), l = {for (final f in amostra.fotos) if (_fotos.contains(f)) f};
      try {
        for (final (i, f) in l.indexed) {
          final b = await z.ler('fotos/$f');
          // Só fotos a sério. O nome é dado aqui, para nunca se escrever por cima de outra.
          if (_eFoto(b)) novas[f] = await a.guardarFoto(semMetadados(b));
          aoAndar?.call(i + 1, l.length);
        }
      } on FormatException {
        throw const ErroDeLeitura('Há fotografias estragadas neste ficheiro. Pede que to enviem outra vez.');
      } finally {
        await z.fecha();
      }
    }
    final v = Viagem.ler({..._j, 'id': novoId(), 'kind': fui ? 'mem' : 'plan', 'done': false})!
      ..de = de
      ..favorita = false;
    v
      ..nome = amostra.nome
      ..quem = amostra.quem;
    for (final p in v.paragens) {
      p.fotos = [for (final f in p.fotos) if (novas[f] case final n?) n].toSet().toList();
      p.capa = novas[p.capa] ?? '';
      p.tiradas.clear();
    }
    for (final d in v.dias) {
      d.foto = novas[d.foto] ?? '';
      d.grande = '';
      d.soltas = {};
    }
    v.capa = novas[v.capa] ?? '';
    Map<String, T> troca<T>(Map<String, T> m) => {for (final e in m.entries) if (novas[e.key] case final n?) n: e.value};
    final legendas = troca(v.legendas), cortes = troca(v.cortes);
    v.legendas
      ..clear()
      ..addAll(legendas);
    v.cortes
      ..clear()
      ..addAll(cortes);
    // O que a outra pessoa escreveu leva o nome dela.
    for (final p in v.paragens) {
      p
        ..plano = _dela(p.plano)
        ..texto = _dela(p.texto);
    }
    for (final d in v.dias) {
      d.texto = _dela(d.texto);
    }
    if (!fui) _comoIdeia(v, inicio);
    return v;
  }

  String _dela(String s) => s.trim().isEmpty || de.isEmpty ? s : '$de: $s';

  /// O diário passa a ser um conselho, e o balanço da outra pessoa vai para o que se espera. Quem foi com ela não vai agora.
  void _comoIdeia(Viagem v, DateTime? inicio) {
    if (inicio != null) v.inicio = DateTime(inicio.year, inicio.month, inicio.day);
    v
      ..semDatas = false
      ..deCom = v.companhia
      ..com = null
      ..quem = '';
    for (final p in v.paragens) {
      p
        ..plano = [p.plano, p.texto].where((s) => s.trim().isNotEmpty).join('\n')
        ..texto = '';
    }
    final m = [
      if (v.balanco > 0) '${v.balanco} em 5',
      if (v.melhor.isNotEmpty) 'o melhor foi ${v.melhor}',
      if (v.pior.isNotEmpty) 'o pior foi ${v.pior}',
    ].join(', ');
    v
      ..espera = m.isEmpty ? '' : _dela('${m[0].toUpperCase()}${m.substring(1)}')
      ..melhor = ''
      ..pior = ''
      ..balanco = 0;
  }
}

/// O primeiro dia que se propõe a quem fica com a ideia: o mesmo dia do ano, ainda por vir.
DateTime proximaVez(DateTime d, [DateTime? agora]) {
  final h = agora ?? DateTime.now(), hoje = DateTime(h.year, h.month, h.day);
  var x = DateTime(d.year, d.month, d.day);
  while (x.isBefore(hoje)) {
    x = DateTime((x.year < hoje.year ? hoje.year : x.year + 1), d.month, d.month == 2 && d.day == 29 ? 28 : d.day);
  }
  return x;
}

bool _eFoto(Uint8List b) =>
    b.length > 12 &&
    (b[0] == 0xFF && b[1] == 0xD8 ||
        b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 ||
        b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45);

/// A mesma foto sem o que a câmara escreveu lá dentro: local, hora, modelo. A imagem fica igual, e a direito.
Uint8List semMetadados(Uint8List b) {
  try {
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) return _jpeg(b);
    if (b.length > 12 && b[0] == 0x52 && b[8] == 0x57) return _webp(b);
    if (b.length > 8 && b[0] == 0x89) return _png(b);
  } on RangeError {
    // Um ficheiro cortado: vai abaixo.
  }
  throw const FormatException('Foto que não se conhece');
}

Uint8List _jpeg(Uint8List b) {
  final o = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  var i = 2, virada = 1;
  final partes = <Uint8List>[];
  while (i + 4 <= b.length) {
    if (b[i] != 0xFF) throw const FormatException('JPEG');
    final m = b[i + 1];
    if (m == 0xFF) {
      i++;
      continue;
    }
    if (m == 0xDA) break;
    final n = b[i + 2] << 8 | b[i + 3], fim = i + 2 + n;
    if (n < 2 || fim > b.length) throw const FormatException('JPEG');
    // Fica o que faz falta à imagem: as cores (APP2 com ICC, APP14) e nada do resto.
    final app = m >= 0xE0 && m <= 0xEF, icc = m == 0xE2 && n > 14 && String.fromCharCodes(b, i + 4, i + 15) == 'ICC_PROFILE';
    if (m == 0xE1 && n > 8 && String.fromCharCodes(b, i + 4, i + 8) == 'Exif') virada = _virada(Uint8List.sublistView(b, i + 10, fim));
    if (!(app && m != 0xE0 && m != 0xEE && !icc) && m != 0xFE) partes.add(Uint8List.sublistView(b, i, fim));
    i = fim;
  }
  if (i + 1 >= b.length || b[i + 1] != 0xDA) throw const FormatException('JPEG');
  // Depois da imagem algumas câmaras colam mais coisas, como a miniatura ou um vídeo. Acaba-se no fim da primeira.
  var fim = i;
  while (fim + 1 < b.length) {
    if (b[fim] != 0xFF) {
      fim++;
      continue;
    }
    final m = b[fim + 1];
    if (m == 0xD9) break;
    // Zero e recomeços fazem parte da imagem. O resto são blocos com tamanho, entre passagens.
    if (m == 0 || m == 0xFF || m >= 0xD0 && m <= 0xD7 || fim + 3 >= b.length) {
      fim += m == 0xFF ? 1 : 2;
    } else {
      fim += 2 + (b[fim + 2] << 8 | b[fim + 3]);
    }
  }
  fim = fim + 1 < b.length ? fim + 2 : b.length;
  if (virada > 1) {
    o.add([0xFF, 0xE1, 0, 34, ...'Exif'.codeUnits, 0, 0, 0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, virada, 0, 0, 0, 0, 0, 0]);
  }
  partes.forEach(o.add);
  o.add(Uint8List.sublistView(b, i, fim));
  return o.takeBytes();
}

/// Para que lado está virada a foto, de 1 a 8.
int _virada(Uint8List t) {
  if (t.length < 14) return 1;
  final d = ByteData.sublistView(t), e = t[0] == 0x49 ? Endian.little : Endian.big, o = d.getUint32(4, e);
  if (o + 2 > t.length) return 1;
  for (var i = 0, n = d.getUint16(o, e); i < n && o + 14 + i * 12 <= t.length; i++) {
    if (d.getUint16(o + 2 + i * 12, e) == 0x112) {
      final v = d.getUint16(o + 10 + i * 12, e);
      return v > 0 && v < 9 ? v : 1;
    }
  }
  return 1;
}

Uint8List _webp(Uint8List b) {
  final d = ByteData.sublistView(b), corpo = BytesBuilder();
  for (var i = 12; i + 8 <= b.length;) {
    final nome = String.fromCharCodes(b, i, i + 4), n = d.getUint32(i + 4, Endian.little), fim = i + 8 + n + (n & 1);
    if (i + 8 + n > b.length) throw const FormatException('WebP');
    if (nome != 'EXIF' && nome != 'XMP ') {
      final x = Uint8List.fromList(b.sublist(i, fim > b.length ? b.length : fim));
      if (nome == 'VP8X') x[8] &= ~0x0C;
      corpo.add(x);
    }
    i = fim;
  }
  final c = corpo.takeBytes(), h = ByteData(12)..setUint32(4, c.length + 4, Endian.little);
  final o = h.buffer.asUint8List()
    ..setAll(0, 'RIFF'.codeUnits)
    ..setAll(8, 'WEBP'.codeUnits);
  return Uint8List.fromList([...o, ...c]);
}

Uint8List _png(Uint8List b) {
  final d = ByteData.sublistView(b), o = BytesBuilder()..add(b.sublist(0, 8));
  for (var i = 8; i + 12 <= b.length;) {
    final n = d.getUint32(i), nome = String.fromCharCodes(b, i + 4, i + 8), fim = i + 12 + n;
    if (fim > b.length) throw const FormatException('PNG');
    if (!const {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'}.contains(nome)) o.add(b.sublist(i, fim));
    if (nome == 'IEND') break;
    i = fim;
  }
  return o.takeBytes();
}

/// Há casa, ou um sítio de onde se saiu, que só vai se a pessoa quiser.
bool temPartida(Viagem v) => _ficam(v, false).length < v.paragens.length;
