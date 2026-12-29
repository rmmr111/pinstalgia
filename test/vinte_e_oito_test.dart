import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/exif.dart';
import 'package:pinstalgia/dados/mapas.dart' show ErroDeLeitura;
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/sincronia.dart';
import 'package:pinstalgia/dados/viagem_partilhada.dart';
import 'package:pinstalgia/dados/zip.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/ui/pc/abrir_com.dart';

/// Um JPEG com local e hora no Exif, em pé (6), duas passagens e um vídeo colado no fim.
Uint8List foto(int n) {
  final t = <int>[0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 3];
  t.addAll([1, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0]);
  t.addAll([1, 0x32, 0, 2, 0, 0, 0, 20, 0, 0, 0, 50]);
  t.addAll([0x88, 0x25, 0, 4, 0, 0, 0, 1, 0, 0, 0, 70, 0, 0, 0, 0]);
  t.addAll([...ascii.encode('2026:05:08 10:11:12'), 0]);
  t.addAll([0, 4, 0, 1, 0, 2, 0, 0, 0, 2, 0x4E, 0, 0, 0, 0, 2, 0, 5, 0, 0, 0, 3, 0, 0, 0, 124]);
  t.addAll([0, 3, 0, 2, 0, 0, 0, 2, 0x57, 0, 0, 0, 0, 4, 0, 5, 0, 0, 0, 3, 0, 0, 0, 148, 0, 0, 0, 0]);
  for (final (g, m) in [(55, 57), (3, 11)]) {
    t.addAll([0, 0, 0, g, 0, 0, 0, 1, 0, 0, 0, m, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1]);
  }
  final app = [0xFF, 0xE1, 0, t.length + 8, ...ascii.encode('Exif'), 0, 0, ...t];
  List<int> passagem(int x) => [0xFF, 0xDA, 0, 4, 1, 2, x, 0xFF, 0, 7, 0xFF, 0xD0, 9];
  return Uint8List.fromList([
    0xFF, 0xD8, ...app, 0xFF, 0xFE, 0, 9, ...ascii.encode('SEGREDO'), 0xFF, 0xDB, 0, 4, 1, 1, //
    ...passagem(n), 0xFF, 0xC4, 0, 5, 0xFF, 0xD9, 3, ...passagem(n + 1), 0xFF, 0xD9, ...ascii.encode('VIDEOCOLADO'),
  ]);
}

Viagem viagem(List<String> f) {
  final casa = Paragem('Casa em Faro', const Coord(37.0161, -7.9351), id: 'casa', morada: 'Rua Secreta 1')..casa = true;
  final a = Paragem('Castelo', const Coord(55.9486, -3.1999), id: 'a', hora: '10:00', plano: 'PLANOA', texto: 'TEXTOA', fotos: [f[0], f[1]], favorito: true, tiradas: {f[0]: Tirada(DateTime(2026, 5, 8, 10), const Coord(55.94861, -3.19991))}, notas: {f[0]: 'NOTADAFOTO'}, nomes: {f[0]: 'Pátio'})..capa = f[1];
  final b = Paragem('Glencoe', const Coord(56.68, -5.1), id: 'b', fotos: [f[2]]);
  final volta = Paragem('Faro', const Coord(37.0161, -7.9351), id: 'volta')..casa = true;
  final v = Viagem('Terras Altas', DateTime(2026, 5, 8), [
    Dia([casa, a], {'casa|a': Desenho(const [Coord(37.0161, -7.9351), Coord(55.9, -3.2)], 2500, Transporte.aviao)})..texto = 'DIARIO1',
    Dia([b, volta], {'dormirH|b': Desenho(const [Coord(55.95, -3.21), Coord(56.68, -5.1)], 150, Transporte.carro)})..texto = 'DIARIO2',
  ], id: 'minha', feita: true, capa: f[2], cor: 0x207A58)
    ..com = Companhia.amigos
    ..quem = 'Marta e João'
    ..favorita = true
    ..casa = ('CASASECRETA', const Coord(37.0161, -7.9351))
    ..balanco = 4
    ..melhor = 'MELHOR'
    ..pior = 'PIOR'
    ..espera = 'ESPERA';
  v.legendas[f[0]] = 'LEGENDA';
  v.cortes[f[1]] = .5;
  v.alojamentos.add(Alojamento('Hotel Tal', const Coord(55.95, -3.21), id: 'H', morada: 'HOTELRUA', nota: 'CODIGO', noites: {0}));
  v.pontos.add(Ponto('Miradouro', const Coord(56, -4), 3, nota: 'NOTAPONTO'));
  v.escondidos.add('ESCONDIDO');
  return v;
}

void main() {
  late Directory d;
  late Armazem de, para;
  late Viagem v;
  Future<Armazem> armazem(String n) async {
    final a = Armazem(Directory('${d.path}/$n'));
    await a.abrir();
    return a;
  }

  /// Tudo de novo em cada teste.
  void teste(String nome, Future<void> Function() f) => test(nome, () async {
        d = await Directory.systemTemp.createTemp('p28');
        de = await armazem('de');
        para = await armazem('para');
        v = viagem([for (var i = 0; i < 3; i++) await de.guardarFoto(foto(i * 2 + 1))]);
        await f();
        await de.esperar();
        await para.esperar();
        await d.delete(recursive: true);
      });

  Future<Partilhada> manda(Leva l, {String nome = 'Ricardo', bool aloj = false, bool partida = false, String? quem}) async {
    final f = File('${d.path}/${nomeDaPartilha(v)}');
    await escreverPartilha(f, de, v, leva: l, de: nome, alojamentos: aloj, partida: partida, quem: quem);
    return await abrirFicheiro(f, para) as Partilhada;
  }

  /// Tudo o que vai no ficheiro, em texto.
  Future<String> tudo(Partilhada p) async {
    final z = await LeitorZip.abrir(p.ficheiro), o = StringBuffer();
    for (final n in z.nomes) {
      o.write('$n ${latin1.decode(await z.ler(n))}');
    }
    await z.fecha();
    return '$o';
  }

  teste('só o plano não leva nada do diário nem da casa', () async {
    final p = await manda(Leva.plano), s = await tudo(p);
    for (final x in ['PLANOA', 'TEXTOA', 'NOTADAFOTO', 'DIARIO', 'MELHOR', 'PIOR', 'ESPERA', 'LEGENDA', 'Faro', 'CASASECRETA', 'Secreta', '37.01', 'Hotel', 'HOTELRUA', 'CODIGO', 'NOTAPONTO', 'ESCONDIDO', '.jpg', 'score', 'minha', '55.95']) {
      expect(s.contains(x) ? x : '', '');
    }
    expect(p.amostra.nome, 'Terras Altas');
    expect(p.amostra.companhia, 'Amigos, com Marta e João');
    expect([for (final x in p.amostra.paragens) x.nome], ['Castelo', 'Glencoe']);
    expect(p.amostra.paragens.first.hora, '10:00');
    expect(p.amostra.cor, 0x207A58);
    expect(p.fotos, 0);
    expect(p.temDiario, false);
  });

  teste('os nomes ficam de fora, mas a categoria vai sempre', () async {
    final p = await manda(Leva.fotos, quem: '', nome: '');
    expect((await tudo(p)).contains('Marta'), false);
    expect(p.amostra.companhia, 'Com amigos');
    expect((await p.guardar(para, fui: true)).recebida, 'Recebida');
    expect((await manda(Leva.plano, quem: 'Só a Marta')).amostra.companhia, 'Amigos, com Só a Marta');
    expect(v.quem, 'Marta e João');
  });

  teste('com o diário, sem fotografias nem local delas', () async {
    final p = await manda(Leva.diario), s = await tudo(p);
    expect(p.temDiario, true);
    expect(s.contains('.jpg'), false);
    expect(s.contains('55.94861'), false);
    expect(p.amostra.paragens.first.texto, 'TEXTOA\nPátio: NOTADAFOTO');
    expect(s.contains('CODIGO'), false);
  });

  teste('alojamentos e partida só quando se pede', () async {
    final p = await manda(Leva.plano, aloj: true, partida: true);
    expect(p.amostra.alojamentos.single.morada, 'HOTELRUA');
    expect(p.amostra.alojamentos.single.nota, '');
    expect(p.amostra.paragens.length, 4);
    expect(p.amostra.paragens.first.passagem, true);
    expect(p.amostra.dias[0].desenhos.length, 1);
    expect(p.amostra.dias[1].desenhos.length, 1);
    expect(p.amostra.casa, null);
    expect((await tudo(p)).contains('CASASECRETA'), false);
  });

  teste('as fotografias vão sem local, hora nem o que está escondido, e continuam em pé', () async {
    final p = await manda(Leva.fotos), s = await tudo(p);
    expect(p.fotos, 3);
    for (final x in ['2026:05:08', 'SEGREDO', 'VIDEOCOLADO']) {
      expect(s.contains(x) ? x : '', '');
    }
    expect(lerExif(foto(1)).lat != null, true);
    final z = await LeitorZip.abrir(p.ficheiro), b = await z.ler(z.nomes.firstWhere((n) => n.startsWith('fotos/')));
    await z.fecha();
    expect(lerExif(b).lat, null);
    expect(lerExif(b).quando, null);
    // Orientação guardada e as duas passagens inteiras.
    expect(b[31], 6);
    expect(b.sublist(b.length - 2), [0xFF, 0xD9]);
    expect('${b.sublist(b.length - 15, b.length - 2)}', '${foto(1).sublist(foto(1).length - 26, foto(1).length - 13)}');
    expect('${semMetadados(b)}', '$b');
  });

  teste('guardar como ideia', () async {
    final p = await manda(Leva.fotos), n = await p.guardar(para, fui: false, inicio: DateTime(2027, 5, 8));
    expect(n.memoria(), false);
    expect(n.id == 'minha', false);
    expect(n.inicio, DateTime(2027, 5, 8));
    expect(n.recebida, 'De Ricardo');
    expect(n.companhia, '');
    expect(n.deCom, 'Amigos, com Marta e João');
    expect(n.paragens.first.texto, '');
    expect(n.paragens.first.plano, 'Ricardo: PLANOA\nRicardo: TEXTOA\nPátio: NOTADAFOTO');
    expect(n.dias.first.texto, 'Ricardo: DIARIO1');
    expect(n.espera, 'Ricardo: 4 em 5, o melhor foi MELHOR, o pior foi PIOR');
    expect(n.balanco, 0);
    expect(n.favorita, false);
    for (final f in n.fotos) {
      expect(para.ficheiroDaFoto(f).existsSync(), true);
    }
    expect(n.fotos.contains(n.capa), true);
    expect(n.legendas.length, 1);
    expect(n.fotos.contains(n.legendas.keys.single), true);
    expect(n.paragens.first.fotos.contains(n.paragens.first.capa), true);
    // Guardada e lida outra vez, continua igual.
    para.mudar(n, () {});
    await para.esperar();
    final outra = await armazem('para');
    expect(jsonEncode(outra.viagem(n.id)!.paraJson()), jsonEncode(n.paraJson()));
  });

  teste('também fui: memória com as datas e a pontuação', () async {
    final p = await manda(Leva.diario), n = await p.guardar(para, fui: true);
    expect(n.memoria(), true);
    expect(n.inicio, DateTime(2026, 5, 8));
    expect(n.companhia, 'Amigos, com Marta e João');
    expect(n.balanco, 4);
    expect(n.dias.first.texto, 'Ricardo: DIARIO1');
  });

  teste('duas vezes dá duas viagens, e nada do que havia muda', () async {
    para.mudar(viagem(['x.jpg', 'y.jpg', 'z.jpg']), () {});
    final antes = jsonEncode(para.viagem('minha')!.paraJson()), p = await manda(Leva.fotos);
    final a = await p.guardar(para, fui: true), b = await p.guardar(para, fui: false, inicio: DateTime(2027));
    para.mudar(a, () {});
    final anular = para.mudar(b, () {});
    expect(para.viagens.where((v) => !v.exemplo).length, 3);
    expect(jsonEncode(para.viagem('minha')!.paraJson()), antes);
    anular();
    expect(para.viagem(b.id), null);
    expect(para.viagem(a.id) != null, true);
  });

  teste('ficheiros estragados ou de má-fé', () async {
    Future<String> tenta(Object j, [Map<String, List<int>> mais = const {}]) async {
      final f = File('${d.path}/mau'), z = EscritorZip(f);
      await z.junta('viagem.json', utf8.encode(j is String ? j : jsonEncode(j)), comprimir: true);
      for (final e in mais.entries) {
        await z.junta(e.key, Uint8List.fromList(e.value));
      }
      await z.fecha();
      try {
        final p = await abrirFicheiro(f, para) as Partilhada;
        final n = await p.guardar(para, fui: true);
        return '${n.nome}|${n.fotos.length}';
      } on ErroDeLeitura catch (e) {
        return e.texto;
      }
    }

    Map<String, Object?> com(Object? v, [int versao = 1]) => {'tipo': 'viagem-partilhada', 'versao': versao, 'viagem': v};
    expect((await tenta('{')).contains('estragada'), true);
    expect((await tenta({'tipo': 'outro'})).contains('não traz'), true);
    expect((await tenta(com({'name': 'X', 'from': '2026-01-01', 'days': [{}]}, 9))).contains('mais recente'), true);
    expect((await tenta(com({'name': 'X', 'days': [{}]}))).contains('estragada'), true);
    expect((await tenta(com({'name': 'X', 'from': '2026-01-01', 'days': []}))).contains('estragada'), true);
    // Um caminho para fora da pasta, e uma foto que não é foto.
    final sitio = {'name': 'S', 'lat': 1, 'lon': 1, 'photos': ['../../fora.jpg', 'virus.jpg']};
    final r = await tenta(com({'name': 'X\n\u202eY', 'from': '2026-01-01', 'id': 'minha', 'example': true, 'days': [{'stops': [sitio]}]}), {
      'fotos/../../fora.jpg': foto(1),
      'fotos/virus.jpg': utf8.encode('isto não é uma fotografia'),
    });
    expect(r, 'X Y|0');
    expect(File('${d.path}/fora.jpg').existsSync(), false);
  });

  teste('duplo clique: a que está aberta recebe, a segunda entrega', () async {
    final t = Directory('${d.path}/temp')..createSync(), um = AbrirCom(t), chegou = <(File, String)>[];
    expect(await um.souAPrimeira(), true);
    // Um ficheiro feito há muito tempo não é um pedido antigo.
    final f = File('${d.path}/Verão às 5 - Itália.pinstalgia')
      ..writeAsStringSync('abc')
      ..setLastModifiedSync(DateTime(2026, 5, 8));
    expect(AbrirCom.doArranque(['--opcao', '${d.path}/nada', f.path])!.path, f.path);
    expect(AbrirCom.doArranque(['${d.path}/nada']), null);
    um.esperar((f, n) => chegou.add((f, n)), cada: const Duration(milliseconds: 20));
    expect(await AbrirCom(t).foiRecebido(await AbrirCom(t).entregar(f)), true);
    for (var i = 0; i < 100 && chegou.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(chegou.single.$2, 'Verão às 5 - Itália.pinstalgia');
    expect(chegou.single.$1.readAsStringSync(), 'abc');
    expect(f.existsSync(), true);
    await um.fechar();
    // Ninguém responde: quem entregou volta a ficar com ele.
    expect(await AbrirCom(t).foiRecebido(await AbrirCom(t).entregar(f), ate: const Duration(milliseconds: 200)), false);
    expect(t.listSync(recursive: true).where((x) => x.path.endsWith('.abrir')).length, 0);
    expect(await um.souAPrimeira(), true);
    await um.fechar();
  });

  test('a data que se propõe está sempre por vir', () {
    final h = DateTime(2026, 12, 28);
    expect(proximaVez(DateTime(2026, 5, 8), h), DateTime(2027, 5, 8));
    expect(proximaVez(DateTime(2019, 12, 30), h), DateTime(2026, 12, 30));
    expect(proximaVez(DateTime(2027, 3, 1), h), DateTime(2027, 3, 1));
    expect(proximaVez(DateTime(2024, 2, 29), h), DateTime(2027, 2, 28));
  });

  test('os nomes e quem mandou entram na sincronização', () {
    Map<String, Object?> j(void Function(Viagem) f) {
      final x = viagem(['a.jpg', 'b.jpg', 'c.jpg']);
      f(x);
      return jsonDecode(jsonEncode(x.paraJson())) as Map<String, Object?>;
    }

    Estado e(Map<String, Object?> x) => Estado(id: 'x', nome: '', viagens: {'minha': x});
    final base = j((_) {}), a = j((v) => v.quem = 'Marta'), b = j((v) => v.nome = 'Outro');
    final r = Viagem.ler(Plano(e(a), e(b), Base(viagens: {'minha': base})).resolver().pc.viagens['minha'])!;
    expect(r.quem, 'Marta');
    expect(r.nome, 'Outro');
    final recebida = viagemInteira(j((v) => v
      ..de = ''
      ..deCom = 'Com amigos'));
    expect(Viagem.ler(recebida)!.recebida, 'Recebida');
    expect(Viagem.ler(recebida)!.deCom, 'Com amigos');
    expect(Viagem.ler(base)!.recebida, null);
  });
}
