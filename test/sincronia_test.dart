import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/cifra.dart';
import 'package:pinstalgia/dados/copia.dart';
import 'package:pinstalgia/dados/loja.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/dados/rede.dart';
import 'package:pinstalgia/dados/sincronia.dart';
import 'package:pinstalgia/mapa/geo.dart';

class Lado2 {
  Lado2(this.a, this.loja, this.raiz);
  final Armazem a;
  final Loja loja;
  final Directory raiz;
}

Future<Lado2> aparelho(String nome) async {
  final r = Directory.systemTemp.createTempSync('sinc_');
  final a = Armazem(r);
  await a.abrir();
  Json? lar;
  final l = Loja(a, r, nome: () async => nome, lar: () => lar, porLar: (x) => lar = x);
  await l.abrir();
  return Lado2(a, l, r);
}

Uint8List foto(int n) => Uint8List.fromList([0xFF, 0xD8, 0xFF, for (var i = 0; i < 3000 + n; i++) (i * (n + 3) + n) % 251]);
Paragem sitio(String n, [String texto = '']) => Paragem(n, Coord(40 + n.length / 10, 5), texto: texto);
Viagem viagem(String n, List<List<Paragem>> d) => Viagem(n, DateTime(2026, 9, 17), [for (final x in d) Dia(x)], feita: true);
Json j(Viagem v) => viagemInteira(jsonDecode(jsonEncode(v.copia().paraJson())))!;
String retrato(Armazem a) => canonico({for (final v in a.viagens) v.id: j(v)});

void main() {
  test('contas de segurança', () {
    expect(emHexa(sha256(const [])), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    expect(emHexa(sha256(utf8.encode('abc'))), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(emHexa(sha256(List.filled(1000000, 97))), 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0');
    expect(prova(utf8.encode('key'), 'The quick brown fox jumps over the lazy dog'), 'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8');
    final a = Combinar(), b = Combinar();
    expect(emHexa(a.com(b.publica)!), emHexa(b.com(a.publica)!));
    expect((a.com('1'), a.com('zz'), a.com('0')), (null, null, null));
  });

  test('juntar o que se fez nos dois', () {
    final p = viagem('Toscana', [
      [sitio('Pisa'), sitio('Lucca')],
      [sitio('Siena', 'Chegámos tarde.')]
    ])
      ..melhor = 'A praça';
    Estado e(String id, List<Viagem> l, [int hora = 0]) => Estado(id: id, nome: id, viagens: {for (final v in l) v.id: j(v)}, quando: {for (final v in l) v.id: DateTime(2026, 12, 28, hora)});
    final pc = p.copia(), tel = p.copia(), base = Base(viagens: {p.id: j(p)});
    pc
      ..dias[1].texto = 'Um dia sem relógio.'
      ..paragens.first.texto = 'A torre é mais pequena.'
      ..balanco = 4
      ..dias[0].paragens.insert(1, sitio('Vinci'));
    tel
      ..paragens.last.fotos.addAll(['fa.jpg', 'fb.jpg'])
      ..legendas['fa.jpg'] = 'Ao fim da tarde'
      ..favorita = true
      ..dias[0].paragens.removeWhere((x) => x.nome == 'Lucca');
    final plano = Plano(e('pc', [pc]), e('tel', [tel]), base), a = plano.alteradas.single;
    expect((a.quem, a.duvidas.length), (Lado.ambos, 0));
    final r = plano.resolver(), v = Viagem.ler(r.pc.viagens[p.id])!;
    expect(v.dias[0].paragens.map((x) => x.nome).join(','), 'Pisa,Vinci');
    expect((v.dias[1].texto, v.paragens.first.texto, v.balanco, v.favorita, v.fotos.length, v.legendas.length), ('Um dia sem relógio.', 'A torre é mais pequena.', 4, true, 2, 1));
    expect(canonico(r.pc.viagens), canonico(r.telemovel.viagens));

    // O mesmo texto nos dois: pergunta-se, e cada resposta é respeitada.
    pc.melhor = 'O gelado';
    tel.melhor = 'O vinho';
    final q = Plano(e('pc', [pc], 9), e('tel', [tel], 8), base), d = q.duvidas.single;
    expect((d.onde, d.doPc, d.doTelemovel), ('o melhor', 'O gelado', 'O vinho'));
    String com(Fica f) => Viagem.ler(q.resolver(escolhas: {d.chave: f}).pc.viagens[p.id] ?? q.pc.viagens[p.id])!.melhor;
    expect((com(Fica.doPc), com(Fica.doTelemovel), com(Fica.ambos)), ('O gelado', 'O vinho', 'O vinho\n\nO gelado'));

    // Um sítio que mudou de dia num lado e de texto no outro não se duplica nem perde o texto.
    final x = p.copia(), y = p.copia();
    x.dias[1].paragens.add(x.dias[0].paragens.removeAt(0));
    y.dias[0].paragens[0].texto = 'Torta.';
    final z = Viagem.ler(Plano(e('pc', [x]), e('tel', [y]), base).resolver().pc.viagens[p.id])!;
    expect((z.dias[0].paragens.length, z.dias[1].paragens.last.nome, z.dias[1].paragens.last.texto), (1, 'Pisa', 'Torta.'));

    // Um dia metido a meio, com o outro lado também mexido: escolhe-se a viagem inteira, ou ficam as duas.
    final m = p.copia(), n = p.copia();
    m.dias.insert(1, Dia([sitio('Volterra')]));
    n.dias[1].texto = 'Outro texto';
    final s = Plano(e('pc', [m]), e('tel', [n]), base), i = s.duvidas.single;
    expect(i.inteira, true);
    final ambas = s.resolver(escolhas: {i.chave: Fica.ambos});
    expect((ambas.pc.viagens.length, ambas.telemovel.viagens.length, ambas.base.viagens.length), (2, 1, 2));
    // Se o outro lado não mexeu nos dias, passa sozinho.
    expect(Plano(e('pc', [m]), e('tel', [p]), base).duvidas.length, 0);

    // Apagar num lado, mexer no outro.
    final u = p.copia(), w = p.copia();
    u.dias[0].paragens.removeAt(1);
    w.dias[0].paragens[1].texto = 'As muralhas';
    expect(Viagem.ler(Plano(e('pc', [u]), e('tel', [w]), base).resolver().pc.viagens[p.id])!.dias[0].paragens.length, 2);
  });

  test('só num sentido', () {
    final nova = viagem('Glasgow', [[sitio('Museu')]]), minha = viagem('Praga', [[sitio('Ponte')]]), foi = viagem('Lixo', [[sitio('X')]]), la = viagem('Velha', [[sitio('Y')]]);
    final base = Base(viagens: {foi.id: j(foi), la.id: j(la)}, patrimonio: {'1': true});
    Estado e(String id, List<Viagem> l, Map<String, bool> m) => Estado(id: id, nome: id, viagens: {for (final v in l) v.id: j(v)}, patrimonio: m);
    // "Lixo" foi apagada no telemóvel e "Velha" no PC.
    final p = Plano(e('pc', [minha, foi], {'1': true, '2': true}), e('tel', [nova, la], {'3': true}), base);
    var r = p.resolver(quem: Lado.pc, destinos: {Lado.telemovel: Destino.apagar, Lado.pc: Destino.repor});
    expect(r.telemovel.vazia, true);
    expect((r.pc.viagens.keys.toSet().containsAll({nova.id, la.id}), r.pc.viagens.length, r.pc.apagar.single), (true, 2, foi.id));
    expect((r.pc.patrimonio['3'], r.pc.patrimonio.containsKey('1'), r.pc.patrimonio['1']), (true, true, null));
    expect(r.base.viagens.containsKey(minha.id), false);
    // O que mexia no telemóvel não se faz.
    r = p.resolver(quem: Lado.pc, destinos: {Lado.telemovel: Destino.repor, Lado.pc: Destino.apagar});
    expect((r.telemovel.vazia, r.pc.apagar.length), (true, 0));
    // Da próxima vez, o que não passou continua por passar.
    final depois = Plano(e('pc', [minha, nova], {'2': true, '3': true}), e('tel', [nova], {'3': true}), p.resolver(quem: Lado.pc, destinos: {Lado.telemovel: Destino.apagar}).base);
    expect((depois.paraOTelemovel.single, depois.resolver().telemovel.patrimonio['2']), (minha.id, true));
  });

  test('porque é que o telemóvel não atende', () {
    const s = SocketException('x', osError: OSError('recusada', 10061)), t = SocketException('timed out');
    expect(porqueNao(s, '192.168.1.116', ['192.168.1.5']).contains('não está à espera'), true);
    expect(porqueNao(t, '192.168.1.116', ['192.168.1.5']).contains('Wi-Fi'), true);
    expect(porqueNao(t, '192.168.1.116', ['192.168.0.5']).contains('192.168.0.5'), true);
    expect(porqueNao(t, '192.168.1.116', []).contains('nenhuma rede'), true);
  });

  test('ao acaso: nada do que só um escreveu se perde', () {
    final r = Random(7);
    var juntas = 0, inteiras = 0;
    for (var k = 0; k < 1500; k++) {
      final p = viagem('V', [for (var i = 0; i < 1 + r.nextInt(4); i++) [for (var s = 0; s < r.nextInt(5); s++) sitio('s$i$s', r.nextBool() ? 't$i$s' : '')]]);
      var n = 0;
      final escritos = <String>{}, apagados = <String>{};
      void mexe(Viagem v, String quem) {
        for (var m = 0; m < 1 + r.nextInt(6); m++) {
          final d = v.dias[r.nextInt(v.dias.length)], que = r.nextInt(9);
          if (que == 0) {
            final t = '$quem${n++}';
            escritos.add(t);
            d.paragens.insert(r.nextInt(d.paragens.length + 1), sitio('novo', t));
          } else if (que == 1 && d.paragens.isNotEmpty) {
            final x = d.paragens.removeAt(r.nextInt(d.paragens.length));
            apagados.add(x.id);
            escritos.remove(x.texto);
          } else if (que == 2 && d.paragens.length > 1) {
            d.mover(0, d.paragens.length - 1);
          } else if (que == 3 && d.paragens.isNotEmpty) {
            v.dias[r.nextInt(v.dias.length)].paragens.add(d.paragens.removeLast());
          } else if (que == 4) {
            v.dias.add(Dia());
          } else if (que == 5 && v.dias.length > 1 && r.nextInt(3) == 0) {
            escritos.removeAll([for (final x in d.paragens) x.texto]);
            v.dias.remove(d);
          } else if (que == 6 && d.paragens.isNotEmpty) {
            d.paragens.first.fotos.add('$quem${n++}.jpg');
          } else if (que == 7) {
            v.foraDoPdf.add('$quem${n++}.jpg');
          } else {
            v.balanco = 1 + r.nextInt(5);
          }
        }
      }

      final a = p.copia(), b = p.copia();
      mexe(a, 'a');
      mexe(b, 'b');
      final base = k % 5 == 0 ? null : Base(viagens: {p.id: j(p)});
      Plano plano(Viagem x, Viagem y) => Plano(Estado(id: 'x', nome: '', viagens: {p.id: j(x)}), Estado(id: 'y', nome: '', viagens: {p.id: j(y)}), base);
      final q = plano(a, b), o = q.resolver();
      final fim = Viagem.ler(o.base.viagens[p.id])!, ids = [for (final x in fim.paragens) x.id];
      expect(ids.toSet().length, ids.length);
      if (q.duvidas.any((d) => d.inteira)) {
        inteiras++;
        continue;
      }
      juntas++;
      final textos = {for (final x in fim.paragens) x.texto}, todos = {for (final x in a.paragens) x.texto, for (final x in b.paragens) x.texto};
      for (final t in escritos.where(todos.contains)) {
        expect(textos.contains(t), true);
      }
      for (final f in {...a.foraDoPdf, ...b.foraDoPdf}) {
        expect(fim.foraDoPdf.contains(f), true);
      }
      final fotos = fim.fotos.toSet();
      for (final v in [a, b]) {
        for (final x in v.paragens) {
          // As fotos novas ficam, mesmo que o outro tenha apagado o sítio.
          for (final f in x.fotos) {
            expect(fotos.contains(f), true);
          }
        }
      }
      // Depois de aplicado nos dois, não há mais nada a fazer.
      final pc = o.pc.viagens[p.id] ?? j(a), tel = o.telemovel.viagens[p.id] ?? j(b);
      expect(canonico(pc), canonico(tel));

      // Primeiro só num sentido: o outro lado não muda, e a seguir, nos dois, acaba igual e sem perder nada.
      final so = k.isEven ? Lado.pc : Lado.telemovel, m = q.resolver(quem: so);
      expect((so == Lado.pc ? m.telemovel : m.pc).vazia, true);
      final a2 = Viagem.ler(m.pc.viagens[p.id] ?? j(a))!, b2 = Viagem.ler(m.telemovel.viagens[p.id] ?? j(b))!;
      final q2 = Plano(Estado(id: 'x', nome: '', viagens: {p.id: j(a2)}), Estado(id: 'y', nome: '', viagens: {p.id: j(b2)}), m.base), o2 = q2.resolver();
      expect(q2.alteradasPara(so).isEmpty, true);
      if (q2.duvidas.any((d) => d.inteira)) continue;
      final fa = o2.pc.viagens[p.id] ?? j(a2), fb = o2.telemovel.viagens[p.id] ?? j(b2);
      expect(canonico(fa), canonico(fb));
      final t2 = {for (final x in Viagem.ler(fa)!.paragens) x.texto};
      for (final t in escritos.where(todos.contains)) {
        expect(t2.contains(t), true);
      }
    }
    print('juntas=$juntas inteiras=$inteiras');
    expect(juntas > inteiras * 2, true);
  });

  test('os dois sentidos pela rede, com falhas a meio', () async {
    final pc = await aparelho('PC'), tel = await aparelho('Galaxy S25 Ultra');
    var mudas = 0;
    final rec = Recetor(tel.loja, () => mudas++, porta: 0);
    await rec.abrir();
    var em = Emissor(pc.loja, porta: rec.porta, pausa: const Duration(seconds: 4));
    final aqui = '127.0.0.1:${rec.porta}';

    // Encontra-se sozinho, e o código errado não entra.
    final achados = await em.procurar(redes: ['127.0.0.77']);
    expect(achados.any((a) => a.nome == 'Galaxy S25 Ultra'), true);
    final a = (await em.ver(aqui))!;
    Future<String> falha(Future<Object?> f) async {
      try {
        await f;
        return '';
      } on ErroDeLigacao catch (e) {
        return e.codigo ? 'codigo' : e.texto;
      }
    }

    expect(await falha(em.resumo(a)), 'codigo');
    final certo = rec.codigo, errado = certo == '0000' ? '0001' : '0000';
    expect(await em.ligar(a, errado, 'PC'), false);
    expect(await em.ligar(a, certo, 'PC'), true);
    expect(rec.codigo == certo, false);

    final f = [for (var i = 0; i < 8; i++) await tel.a.guardarFoto(foto(i))], g = await pc.a.guardarFoto(foto(50));
    final glasgow = viagem('Glasgow', [
      [sitio('Museu')..fotos.addAll(f.take(5))]
    ]);
    final toscana = viagem('Toscana', [
      [sitio('Siena', 'Praça')..fotos.addAll(f.skip(5))]
    ]);
    final praga = viagem('Praga', [
      [sitio('Ponte')..fotos.add(g)]
    ]);
    tel.a
      ..mudar(glasgow, () {})
      ..mudar(toscana, () {})
      ..marcarPatrimonio({12: true});
    pc.a
      ..mudar(praga, () {})
      ..marcarMonumentos({'danca': true});
    tel.loja.porLar({'nome': 'Lisboa', 'lat': 38.7, 'lon': -9.1});

    Future<void> tudo(Plano p, {Map<Lado, Destino> destinos = const {}, void Function(int)? aoPassar, bool atualizar = true}) =>
        em.sincronizar(p, p.resolver(destinos: destinos, atualizar: atualizar), {'n': 1}, (n, _, __, ___) => aoPassar?.call(n), () {});

    // A primeira: a rede cai a meio das fotos. Ninguém muda.
    var p = await em.resumo(a);
    expect((p.paraOPc.length, p.paraOTelemovel.length, p.alteradas.length, p.apagadas.length, p.marcas), (2, 1, 0, 0, 2));
    final antesPc = retrato(pc.a), antesTel = retrato(tel.a);
    expect((await falha(tudo(p, aoPassar: (n) => n == 4 ? rec.fechar() : null))).isEmpty, false);
    expect((retrato(pc.a) == antesPc, retrato(tel.a) == antesTel, (await pc.loja.chegadas()).length), (true, true, 4));

    // Outra vez, noutra porta: só passa o que faltava.
    final rec2 = Recetor(tel.loja, () {}, porta: 0);
    await rec2.abrir();
    em.fechar();
    em = Emissor(pc.loja, porta: rec2.porta, pausa: const Duration(seconds: 4));
    final b = (await em.ver('127.0.0.1'))!;
    p = await em.resumo(b);
    var total = 0;
    await em.sincronizar(p, p.resolver(), const {}, (n, t, _, __) => total = t, () {});
    expect((total, rec2.fase), (5, Fase.fim));
    expect((retrato(pc.a) == retrato(tel.a), pc.a.viagens.length, tel.a.viagens.length), (true, 3, 3));
    for (final v in [pc, tel]) {
      for (final x in v.a.viagens) {
        for (final n in x.fotos) {
          expect(await v.a.ficheiroDaFoto(n).exists(), true);
        }
      }
      expect((v.a.patrimonio[12], v.a.monumentos['danca'], v.loja.lar()?['nome']), (true, true, 'Lisboa'));
    }
    p = await em.resumo(b);
    expect((p.igual, p.iguais), (true, 3));
    await em.igual(p);

    // Apagar no telemóvel, mexer nos dois.
    tel.a.apagar(tel.a.viagem(glasgow.id)!);
    final tt = tel.a.viagem(toscana.id)!, tp = pc.a.viagem(toscana.id)!, nova = await tel.a.guardarFoto(foto(90));
    tel.a.mudar(tt, () => tt.paragens.first.fotos.add(nova));
    pc.a.mudar(tp, () => tp.paragens.first.texto = 'A praça ao fim do dia');
    p = await em.resumo(b);
    expect((p.apagadas.single.nome, p.apagadas.single.onde, p.alteradas.single.nome, p.duvidas.length), ('Glasgow', Lado.telemovel, 'Toscana', 0));

    // Sem atualizar, volta a perguntar; mantida, já não pergunta.
    await tudo(p, atualizar: false);
    p = await em.resumo(b);
    expect((p.apagadas.length, p.alteradas.length, pc.a.viagens.length, tel.a.viagens.length), (0, 1, 3, 2));
    final antes = retrato(pc.a), la = retrato(tel.a);
    await tudo(p);
    for (final x in [pc, tel]) {
      final v = x.a.viagem(toscana.id)!;
      expect((v.paragens.first.texto, v.fotos.length), ('A praça ao fim do dia', 4));
    }

    // Desfazer no PC: volta ao que era, e na próxima propõe-se o mesmo.
    expect(await pc.loja.podeDesfazer(), true);
    expect(await pc.loja.desfazer(), true);
    expect((retrato(pc.a) == antes, await pc.loja.podeDesfazer()), (true, false));
    p = await em.resumo(b);
    expect((p.alteradas.single.nome, p.duvidas.length), ('Toscana', 0));
    await tudo(p);
    expect(pc.a.viagem(toscana.id)!.fotos.length, 4);
    // Agora no telemóvel, mas já com uma mudança por cima: não se pode, e a cópia de antes continua lá.
    p = await em.resumo(b);
    expect(p.igual, true);
    expect(la.isNotEmpty, true);

    // Apagar nos dois.
    pc.a.apagar(pc.a.viagem(praga.id)!);
    p = await em.resumo(b);
    expect((p.apagadas.single.nome, p.apagadas.single.onde), ('Praga', Lado.pc));
    await tudo(p, destinos: {Lado.pc: Destino.apagar});
    expect(tel.a.viagem(praga.id), null);
    // E desfaz-se, com a foto, mesmo depois de fechar e abrir a app.
    final outra = Armazem(tel.raiz);
    await outra.abrir();
    expect(await outra.ficheiroDaFoto(g).exists(), true);
    expect(await tel.loja.desfazer(), true);
    expect(tel.a.viagem(praga.id)!.fotos.length, 1);
    p = await em.resumo(b);
    expect((p.apagadas.single.nome, p.paraOPc.length), ('Praga', 0));
    await tudo(p, destinos: {Lado.pc: Destino.repor});
    expect(pc.a.viagem(praga.id) != null, true);

    // Mexer no telemóvel depois do resumo: não se grava por cima.
    p = await em.resumo(b);
    final novaNoPc = viagem('Faro', [[sitio('Sé')]]);
    pc.a.mudar(novaNoPc, () {});
    p = await em.resumo(b);
    final t2 = tel.a.viagem(toscana.id)!;
    tel.a.mudar(t2, () => t2.melhor = 'Tudo');
    expect((await falha(tudo(p))).startsWith('Mexeste numa viagem no telemóvel'), true);
    expect((tel.a.viagem(novaNoPc.id), t2.melhor), (null, 'Tudo'));

    // O telemóvel grava e cai antes de o dizer: da próxima vez acerta-se sem perguntas nem perdas.
    p = await em.resumo(b);
    final o = p.resolver();
    await tel.loja.aplicar(o.telemovel, 'x', p.telemovel.marca);
    p = await em.resumo(b);
    expect((p.duvidas.length, p.apagadas.length), (0, 0));
    if (!p.igual) await tudo(p);
    expect(retrato(pc.a) == canonico({...jsonDecode(retratoLimpo(tel.a)) as Map, glasgow.id: j(pc.a.viagem(glasgow.id)!)}), true);

    // O disco não deixa gravar no telemóvel: nenhum dos dois muda.
    final w = pc.a.viagem(toscana.id)!;
    pc.a.mudar(w, () => w.pior = 'As malas');
    p = await em.resumo(b);
    final r1 = retrato(tel.a), tranca = Directory('${tel.raiz.path}/viagens/${toscana.id}.json.novo')..createSync();
    expect((await falha(tudo(p))).contains('gravar'), true);
    expect(retrato(tel.a), r1);
    tranca.deleteSync();
    p = await em.resumo(b);
    await tudo(p);
    expect(tel.a.viagem(toscana.id)!.pior, 'As malas');

    // A cópia de antes abre-se como as outras.
    final c = await abrirFicheiro(tel.loja.antes, tel.a, exato: true) as Recuperado;
    expect(c.mudadas.single.pior, '');

    // Uma app reinstalada é outro aparelho: não conta como ter apagado tudo.
    final novo = await aparelho('Galaxy S25 Ultra');
    await rec2.fechar();
    final rec3 = Recetor(novo.loja, () {}, porta: 0);
    await rec3.abrir();
    final d = (await em.ver('127.0.0.1:${rec3.porta}'))!;
    expect(em.conhece(d), false);
    expect(await em.ligar(d, rec3.codigo, 'PC'), true);
    p = await em.resumo(d);
    expect((p.apagadas.length, p.paraOTelemovel.length), (0, pc.a.viagens.length));
    await rec3.fechar();
    em.fechar();
  });

  test('de fora não se mexe em nada', () async {
    final tel = await aparelho('T'), rec = Recetor(tel.loja, () {}, porta: 0);
    await rec.abrir();
    final c = HttpClient();
    Future<int> pede(String que, String caminho, [Map<String, String> h = const {}]) async {
      final q = await c.openUrl(que, Uri.parse('http://127.0.0.1:${rec.porta}$caminho'));
      h.forEach(q.headers.set);
      final r = await q.close();
      await r.drain<void>();
      return r.statusCode;
    }

    expect(await pede('POST', '/estado'), 401);
    expect(await pede('GET', '/foto/..%2F..%2Feu.json'), 401);
    await tel.loja.juntarPar(Par('pcfalso', 'x', Uint8List(32), ''));
    expect(await pede('POST', '/estado', {'x-id': 'pcfalso', 'x-n': '1', 'x-prova': 'ab'}), 401);
    // Cinco códigos errados e ele muda.
    final em = Emissor(tel.loja, porta: rec.porta), a = (await em.ver('127.0.0.1'))!, antes = rec.codigo;
    for (var i = 0; i < 5; i++) {
      expect(await em.ligar(a, 'nada', 'x'), false);
    }
    expect(rec.codigo.length, 4);
    expect((await em.ver('127.0.0.1'))!.sal == a.sal, false);
    expect(antes.length, 4);
    expect((viagemInteira({'id': '../x', 'from': '2026-01-01'}), viagemInteira({...j(viagem('V', [[]])), 'campo novo': 1})), (null, null));
    c.close(force: true);
    em.fechar();
    await rec.fechar();
  });
}

String retratoLimpo(Armazem a) => jsonEncode({for (final v in a.viagens) v.id: j(v)});
