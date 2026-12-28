import 'dart:math' as math;
import 'dart:typed_data';

import '../mapa/troco.dart';
import 'desenho.dart';
import 'especie.dart';
import 'mapa_impresso.dart';
import 'modelos.dart';
import 'paginas.dart';
import 'palavras.dart';
import 'passeio.dart';
import 'pdf.dart';
import 'plantas.dart';
import 'terras.dart';
import 'zip.dart';

/// Uma peça para colar: desenha-se nas suas medidas e imprime-se com [cm] de largura.
class Peca {
  Peca(this.nome, this.w, this.h, this.cm, this.desenha);
  final String nome;
  final double w, h, cm;
  final void Function(Folha p) desenha;
}

/// Tamanhos de papel fotográfico e de álbum, em centímetros.
enum Medida {
  f10x15('10×15', 10, 15),
  f13x18('13×18', 13, 18),
  q10('10×10', 10, 10),
  q20('20×20', 20, 20),
  a5('A5', 14.8, 21),
  a4('A4', 21, 29.7);

  const Medida(this.nome, this.w, this.h);
  final String nome;
  final double w, h;
  bool get quadrada => w == h;
}

/// O que se escolhe para a imagem do mapa.
class EscolhasMapa {
  Medida medida = Medida.f10x15;
  bool deitado = false, titulo = true, local = true, datas = true, pontos = true, ateBorda = false;

  /// 0 branco, 1 creme, 2 tom do ecrã.
  int papel = 0;
}

/// O mapa da viagem, ou o de uma cidade vista de perto, como imagem para imprimir ou colar.
Peca mapaEmImagem(Viagem v, List<List<Troco>> trocos, MapaImpresso mapa, EscolhasMapa o, {Planta? cidade, String pais = '', List<(Troco?, Troco?)> voltas = const [], List<Troco> Function(Paragem, Passeio)? ruas}) {
  final l = mapa.letras, c = mapa.cores, sangra = o.ateBorda ? .3 : 0.0;
  final deitado = o.deitado && !o.medida.quadrada;
  final cm = (deitado ? o.medida.h : o.medida.w) + 2 * sangra, altoCm = (deitado ? o.medida.w : o.medida.h) + 2 * sangra;
  const pt = 72 / 2.54;
  final w = cm * pt, h = altoCm * pt, menor = math.min(w, h), esc = .44 + menor / 1050;
  final m = o.ateBorda ? sangra * pt + menor * .05 : menor * .062;
  final titulo = cidade?.nome ?? v.nome;
  return Peca(cidade == null ? 'Mapa' : cidade.nome, w, h, cm, (p) {
    p.cheio([caixa(0, 0, w, h)], c.papel);
    var y = m;
    final local = cidade != null ? pais : destinoDe(v, mapa.lugares);
    final sub = [if (o.local) local, if (o.datas) cidade == null ? periodo(v) : quandoSe(v, cidade.dias)].where((s) => s.isNotEmpty).join(', ');
    if (o.titulo) {
      final cheio = menor * .088, largo = l.largura(titulo, cheio, Letra.titulo), corpo = math.max(math.min(cheio, cheio * (w - 2 * m) / largo), menor * .066);
      // Um nome comprido ocupa duas linhas, em vez de ficar cortado.
      var nomes = l.linhas(titulo, w - 2 * m, corpo, Letra.titulo);
      if (nomes.length > 2) nomes = [nomes.first, l.corta(nomes.skip(1).join(' '), w - 2 * m, corpo, Letra.titulo)];
      final nome = nomes.last;
      for (final (i, t) in nomes.indexed) {
        y += corpo * (i == 0 ? .78 : 1.02);
        p.texto(t, m - 1, y, corpo, Letra.titulo, c.tinta);
      }
      if (sub.isNotEmpty) {
        final s = 11 * esc, livre = w - 2 * m - l.largura(nome, corpo, Letra.titulo) - 14 * esc, ls = l.largura(sub, s, Letra.italico);
        if (ls <= livre) {
          p.texto(sub, w - m, y, s, Letra.italico, c.suave, Lado.direita);
        } else {
          y += s * 1.5;
          p.texto(l.corta(sub, w - 2 * m, s, Letra.italico), m, y, s, Letra.italico, c.suave);
        }
      }
      y += 9 * esc;
    } else if (sub.isNotEmpty) {
      y += 9 * esc;
      p.texto(l.corta(sub, w - 2 * m, 12 * esc, Letra.italico), m, y, 12 * esc, Letra.italico, c.tinta);
      y += 9 * esc;
    }
    final comTexto = y > m;
    if (comTexto) {
      p.traco([
        [(o.ateBorda ? 0 : m, y), (o.ateBorda ? w : w - m, y)]
      ], c.tinta, .6 * esc);
      if (!o.ateBorda) y += 9 * esc;
    }
    final x = o.ateBorda ? 0.0 : m, topo = o.ateBorda && !comTexto ? 0.0 : y, mw = w - 2 * x, mh = h - topo - x;
    if (cidade != null) {
      mapa.comCirculos(p, x, topo, mw, mh, cidade, esc: esc * 1.15, moldura: !o.ateBorda, folga: o.ateBorda ? sangra * pt : 0, quando: (q) => o.datas ? quandoCurto(v, q.dias) : '');
      return;
    }
    final vista = enquadrarViagem(v, trocos, mapa.lugares), tudo = vista.pontos;
    if (tudo.isEmpty) return;
    final perto = MapaImpresso.camara(tudo, mw, mh).k >= MapaImpresso.maisPerto(mw, mh) - .1;
    final passeio = perto
        ? Volta.maior([
            for (var i = 0; i < v.dias.length; i++) ...[
              for (final p in v.dias[i].paragens) Volta.dePasseio(p, mapa.lugares, ruas),
              Volta.doDia(v, i, trocos[i], mapa.lugares),
            ]
          ])
        : null;
    mapa.desenha(p, x, topo, mw, mh,
        enquadra: tudo, linhas: [
          for (final (i, l) in trocos.indexed) ...[
            if (i < voltas.length && voltas[i].$1 != null) voltas[i].$1!,
            ...l,
            if (i < voltas.length && voltas[i].$2 != null) voltas[i].$2!,
          ]
        ], paragens: v.paragens.toList(), pontos: o.pontos ? destaquesDe(v, v.paragens, mapa.lugares) : const [],
        passeio: passeio, fora: vista.fora, esc: esc, moldura: !o.ateBorda, folga: o.ateBorda ? sangra * pt : 0);
  });
}

/// Escreve no PNG quantos pontos tem por polegada, para sair no tamanho certo.
Uint8List comResolucao(Uint8List png, double dpi) {
  final n = (dpi / .0254).round(), d = ByteData(21)
    ..setUint32(0, 9)
    ..setUint32(8, n)
    ..setUint32(12, n)
    ..setUint8(16, 1);
  final b = d.buffer.asUint8List()..setRange(4, 8, 'pHYs'.codeUnits);
  d.setUint32(17, crc32(b.sublist(4, 17)));
  return Uint8List.fromList([...png.take(33), ...b, ...png.skip(33)]);
}
