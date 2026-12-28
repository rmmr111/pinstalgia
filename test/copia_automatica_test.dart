import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/copia_automatica.dart';
import 'package:pinstalgia/dados/encontrar_fotos.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/mapa/geo.dart';

/// Uma pasta a sério, a fazer de conta que é a do Android.
class Pasta implements PastaDaCopia {
  Pasta(this.d);
  final Directory d;
  int escritas = 0;
  bool fechada = false;
  File _f(String s, String n) => File('${d.path}/$s/$n');
  @override
  Future<Map<String, int>> lista(String sub) async {
    if (fechada) throw const SemAcesso();
    final x = Directory('${d.path}/$sub');
    return x.existsSync() ? {for (final f in x.listSync().whereType<File>()) f.uri.pathSegments.last: f.lengthSync()} : {};
  }

  @override
  Future<void> escreve(String sub, String nome, File de) async {
    escritas++;
    _f(sub, nome).parent.createSync(recursive: true);
    de.copySync(_f(sub, nome).path);
  }

  @override
  Future<bool> le(String sub, String nome, File para) async {
    if (!_f(sub, nome).existsSync()) return false;
    _f(sub, nome).copySync(para.path);
    return true;
  }

  @override
  Future<void> apaga(String sub, String nome) async => _f(sub, nome).deleteSync();
}

/// Uma Galeria com fotos de verdade em ficheiros. A impressão é o primeiro byte que muda entre elas.
class Galeria implements GaleriaDeOrigem {
  Galeria(this.fotos);
  final Map<int, (DateTime, String, Uint8List)> fotos;
  bool deixa = true;
  @override
  Future<List<(int, DateTime)>?> todas() async => deixa ? [for (final e in fotos.entries) (e.key, e.value.$1)] : null;
  @override
  Future<List<String?>> retratos(List<int> ids) async => [for (final i in ids) fotos[i]!.$2];
  @override
  Future<Set<int>> trazer(Map<int, File> para) async {
    for (final e in para.entries) {
      e.value.writeAsBytesSync(fotos[e.key]!.$3);
    }
    return para.keys.toSet();
  }
}

void main() {
  Directory nova(String n) => Directory.systemTemp.createTempSync('auto_$n');
  Uint8List foto(int n) => Uint8List.fromList([0xFF, 0xD8, 0xFF, for (var i = 0; i < 500; i++) (i * n) % 251]);

  test('guarda sozinha, sem as fotos, e volta a encontrá-las na Galeria', () async {
    final raiz = nova('raiz'), tmp = nova('tmp'), p = Pasta(nova('pasta'));
    var hoje = DateTime(2026, 12, 27, 10), tirados = 0;
    final a = Armazem(raiz);
    await a.abrir();
    final c = CopiaAutomatica(a, raiz, (_) => p, (n) => File('${tmp.path}/$n'), espera: const Duration(milliseconds: 40), agora: () => hoje, retratos: (l) async {
      tirados += l.length;
      return [for (final x in l) x.readAsBytesSync()[4] == 3 ? 'ffff0000ffff0000' : '00ff00ff00ff00ff'];
    });
    await c.abrir();
    await c.ligar('uri', 'Documentos');
    await c.guardar();
    // Sem viagens não escreve nada.
    expect(p.escritas, 0);

    final f1 = await a.guardarFoto(foto(3)), f2 = await a.guardarFoto(foto(7));
    final v = Viagem('Glasgow', DateTime(2026, 8, 19), [Dia([Paragem('Museu', const Coord(55.86, -4.25), fotos: [f1, f2])])], feita: true)..foraDoPdf.add(f2);
    v.paragens.first.tiradas.addAll({f1: Tirada(DateTime(2026, 8, 19, 10, 5)), f2: Tirada(DateTime(2026, 8, 19, 10, 5))});
    v.dias.first.grande = f1;
    a.mudar(v, () {});
    a.marcarMonumentos({'x||1.000|2.000': true});
    // Guarda sozinha: espera-se que acabe, demore o que demorar.
    for (var i = 0; i < 400 && (c.quando == null || c.aGuardar); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect((p.escritas, tirados, c.erro), (1, 2, ''));
    expect((await c.copias()).join(), 'pinstalgia 2026-12-27.json');
    // Nada mudou: não volta a escrever.
    await c.guardar();
    expect(p.escritas, 1);
    expect(Directory('${p.d.path}/fotos').existsSync(), false);
    // Só o texto mudou: as impressões das fotos não se fazem outra vez.
    a.mudar(v, () => v.nome = 'Escócia');
    await c.guardar();
    expect((p.escritas, tirados), (2, 2));
    a.mudar(v, () => v.nome = 'Glasgow');
    await c.guardar();

    // Um ficheiro por dia, e só ficam os últimos dez.
    for (var i = 1; i < 14; i++) {
      hoje = DateTime(2026, 12, 27 + i, 10);
      a.mudar(v, () => v.dias.first.texto = 'dia $i');
      await c.guardar();
    }
    final l = await c.copias();
    expect((l.length, l.first, l.last), (10, 'pinstalgia 2027-01-09.json', 'pinstalgia 2026-12-31.json'));

    // Ao voltar a abrir a app, sabe onde estava.
    final c2 = CopiaAutomatica(a, raiz, (_) => p, (n) => File('${tmp.path}/$n'), agora: () => hoje);
    await c2.abrir();
    expect((c2.ligada, c2.nome, c2.quando), (true, 'Documentos', hoje));
    final antes = p.escritas;
    await c2.guardar();
    expect(p.escritas, antes);
    c2.dispose();

    // Apagaram a cópia da pasta: ao abrir a app volta a fazê-la, mesmo sem mudanças.
    File('${p.d.path}/${l.first}').deleteSync();
    final c3 = CopiaAutomatica(a, raiz, (_) => p, (n) => File('${tmp.path}/$n'), agora: () => hoje);
    await c3.abrir();
    await c3.guardar();
    expect((p.escritas, File('${p.d.path}/${l.first}').existsSync()), (antes + 1, true));
    c3.dispose();

    // Num telemóvel novo volta tudo, com as fotos que estão na Galeria.
    final raiz2 = nova('raiz2'), b = Armazem(raiz2);
    await b.abrir();
    final g = Galeria({
      // Trocadas de propósito, no mesmo minuto, com uma parecida e outra que não tem nada a ver.
      11: (DateTime(2026, 8, 19, 10, 5, 40), '00ff00ff00ff00fe', foto(70)),
      12: (DateTime(2026, 8, 19, 10, 5, 10), 'ffff0000ffff0001', foto(30)),
      13: (DateTime(2026, 8, 19, 10, 5, 20), '0123456789abcdef', foto(9)),
      14: (DateTime(2026, 8, 20, 10, 5), 'ffff0000ffff0000', foto(8)),
    });
    final r = await recuperarDaPasta(p, l.first, b, (n) => File('${tmp.path}/$n'), galeria: g);
    expect((r.viagens.length, r.fotosEmFalta, r.semAcesso), (1, 0, false));
    final w = r.viagens.first;
    expect((w.nome, w.fotos.length, w.dias.first.grande, w.foraDoPdf.join(), w.dias.first.texto), ('Glasgow', 2, f1, f2, 'dia 13'));
    expect(b.ficheiroDaFoto(f1).readAsBytesSync()[4], foto(30)[4]);
    expect(b.ficheiroDaFoto(f2).readAsBytesSync()[4], foto(70)[4]);
    expect(b.monumentos.length, 1);

    // Uma que se apagou da Galeria: diz em que viagem falta.
    final b2 = Armazem(nova('raiz3'));
    await b2.abrir();
    g.fotos.remove(11);
    final r2 = await recuperarDaPasta(p, l.first, b2, (n) => File('${tmp.path}/$n'), galeria: g);
    expect((r2.fotosEmFalta, r2.faltamEm.single), (1, ('Glasgow', 1)));

    // Sem acesso às fotos, a viagem volta na mesma. Aberta como ficheiro, também.
    final b3 = Armazem(nova('raiz4'));
    await b3.abrir();
    g.deixa = false;
    final r3 = await abrirFicheiro(File('${p.d.path}/${l.first}'), b3, galeria: g) as Recuperado;
    expect((r3.viagens.length, r3.fotosEmFalta, r3.semAcesso), (1, 2, true));

    // Uma cópia estragada diz o que se passa.
    File('${p.d.path}/${l.first}').writeAsStringSync('{"tipo": "co');
    var disse = '';
    try {
      await recuperarDaPasta(p, l.first, b, (n) => File('${tmp.path}/$n'));
    } catch (e) {
      disse = '${(e as dynamic).texto}';
    }
    expect(disse.contains('estragada'), true);

    // Sem acesso à pasta, avisa e não perde nada.
    p.fechada = true;
    a.mudar(v, () => v.nome = 'Outra');
    await c.guardar();
    expect(c.erro.isNotEmpty, true);
    p.fechada = false;
    await c.guardar();
    expect(c.erro, '');
    expect((jsonDecode(File('${p.d.path}/${(await c.copias()).first}').readAsStringSync()) as Map)['tipo'], 'copia-de-viagens');
    c.dispose();
  });
}
