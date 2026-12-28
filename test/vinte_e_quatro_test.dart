import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/copia_automatica.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/pasta_no_disco.dart';
import 'package:pinstalgia/mapa/geo.dart';

void main() {
  Directory nova(String n) => Directory.systemTemp.createTempSync('vq_$n');
  Uint8List foto(int n) => Uint8List.fromList([0xFF, 0xD8, 0xFF, for (var i = 0; i < 500; i++) (i * n) % 251]);
  List<String> em(Directory d) => d.existsSync() ? ([for (final f in d.listSync().whereType<File>()) nomeDoCaminho(f.path)]..sort()) : [];

  test('guardar agora grava sempre, e a cópia apagada volta', () async {
    final raiz = nova('raiz'), tmp = nova('tmp'), fora = nova('fora'), a = Armazem(raiz);
    var hoje = DateTime(2026, 12, 27, 10);
    await a.abrir();
    CopiaAutomatica faz() => CopiaAutomatica(a, raiz, PastaNoDisco.new, (n) => File('${tmp.path}/$n'), espera: const Duration(minutes: 5), agora: () => hoje);
    final c = faz();
    await c.abrir();
    await c.ligar(fora.path, 'fora');
    final f1 = await a.guardarFoto(foto(3)), f2 = await a.guardarFoto(foto(7));
    final v = Viagem('Glasgow', DateTime(2026, 8, 19), [Dia([Paragem('Museu', const Coord(55.86, -4.25), fotos: [f1, f2])])], feita: true);
    a.mudar(v, () {});
    await c.guardar();
    final d = Directory('${fora.path}/Pinstalgia'), copia = File('${d.path}/pinstalgia 2026-12-27.json'), fotos = Directory('${d.path}/fotos');
    expect((copia.existsSync(), em(fotos).length), (true, 0));

    // Apagada com a app aberta: a app dá pela falta, sem fechar.
    d.deleteSync(recursive: true);
    await c.guardar();
    expect(copia.existsSync(), true);

    // Nada mudou: sozinha não escreve, mas o botão escreve.
    hoje = DateTime(2026, 12, 27, 11);
    await c.guardar();
    expect(c.quando!.hour, 10);
    await c.guardar(sempre: true);
    expect(c.quando!.hour, 11);

    // Com imagens, vão as duas, e só uma vez.
    await c.comImagens(true);
    expect((em(fotos).join(), c.aLevar), (([f1, f2]..sort()).join(), null));
    // Uma foto que falte também volta.
    File('${fotos.path}/$f1').deleteSync();
    await c.guardar();
    expect(em(fotos).length, 2);
    // A escolha fica guardada.
    final c2 = faz();
    await c2.abrir();
    expect(c2.imagens, true);
    c2.dispose();

    // Recupera-se tudo num aparelho vazio, sem Galeria.
    final b = Armazem(nova('raiz2'));
    await b.abrir();
    final r = await recuperarDaPasta(c.pasta, (await c.copias()).first, b, (n) => File('${tmp.path}/$n'));
    expect((r.viagens.single.fotos.length, r.fotosEmFalta, b.ficheiroDaFoto(f2).existsSync()), (2, 0, true));

    // Uma foto que saiu da viagem fica, enquanto houver uma cópia que conte com ela.
    hoje = DateTime(2026, 12, 28, 10);
    a.mudar(v, () => v.paragens.first.fotos.remove(f2));
    await c.guardar();
    expect(em(fotos).length, 2);
    // Dez dias depois já não há, e sai.
    for (var i = 0; i < 10; i++) {
      hoje = DateTime(2026, 12, 29 + i, 10);
      a.mudar(v, () => v.dias.first.texto = 'dia $i');
      await c.guardar();
    }
    expect(em(fotos).join(), f1);
    expect((await c.copias()).length, 10);

    // Sem imagens, a cópia continua e as que lá estão ficam.
    await c.comImagens(false);
    expect((em(fotos).length, (jsonDecode(copiaDe(d)) as Map)['viagens'] is List), (1, true));

    // Apagar a própria pasta escolhida diz o que se passa.
    fora.deleteSync(recursive: true);
    await c.guardar(sempre: true);
    expect(c.erro.contains('Escolhe-a outra vez'), true);
    c.dispose();
  });
}

String copiaDe(Directory d) => ([for (final f in d.listSync().whereType<File>()) f]..sort((a, b) => a.path.compareTo(b.path))).last.readAsStringSync();
