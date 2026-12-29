import 'dart:math' as math;

import '../ui/tracos.dart';
import 'modelos.dart';
import 'pdf.dart';

/// Peças pequenas, iguais no ecrã, no PDF e nas imagens.
Linha circulo(double x, double y, double r, [int n = 48]) =>
    [for (var i = 0; i <= n; i++) (x + r * math.cos(i * 2 * math.pi / n), y + r * math.sin(i * 2 * math.pi / n))];

Linha caixa(double x, double y, double w, double h) => [(x, y), (x + w, y), (x + w, y + h), (x, y + h), (x, y)];

Linha curva(Pt a, Pt b, Pt c, Pt d, [int n = 24]) => [
      for (var i = 0; i <= n; i++)
        () {
          final u = i / n, v = 1 - u, k = [v * v * v, 3 * v * v * u, 3 * v * u * u, u * u * u];
          return (k[0] * a.$1 + k[1] * b.$1 + k[2] * c.$1 + k[3] * d.$1, k[0] * a.$2 + k[1] * b.$2 + k[2] * c.$2 + k[3] * d.$2);
        }()
    ];

const sinaisDeTransporte = {
  Transporte.pe: Tracos.pe,
  Transporte.carro: Tracos.carro,
  Transporte.autocarro: Tracos.autocarro,
  Transporte.comboio: Tracos.comboio,
  Transporte.aviao: Tracos.aviao,
  Transporte.barco: Tracos.barco,
  Transporte.cruzeiro: Tracos.cruzeiro,
  Transporte.funicular: Tracos.funicular,
};

List<Linha> _posto(String d, double x, double y, double f) =>
    [for (final l in linhasDoIcone(d)) [for (final q in l) (x + (q.$1 - 12) * f, y + (q.$2 - 12) * f)]];

/// Um botão ou transporte, em linha.
void sinal(Folha p, String d, double x, double y, double lado, int cor, double g) => p.traco(_posto(d, x, y, lado / 24), cor, g);

/// A segunda linha à volta de um círculo, que diz que é Património Mundial.
void contornoDuplo(Folha p, double x, double y, double r, int cor, int papel, [double esc = 1]) => p
  ..traco([circulo(x, y, r + 1.4 * esc)], papel, 2.6 * esc)
  ..traco([circulo(x, y, r + 2 * esc)], cor, .5 * esc);

/// A cama, num quadrado como os outros selos.
void cama(Folha p, double x, double y, double z, int cor, int papel) {
  p
    ..cheio([_suave(x, y, z * 1.2)], papel)
    ..traco([_suave(x, y, z)], cor, z * .17);
  icone(p, 4, x, y, z * 1.45, cor);
}

Linha _suave(double x, double y, double z) {
  final o = <Pt>[], r = z * .36;
  for (final (i, (a, b)) in [(x + z - r, y + z - r), (x - z + r, y + z - r), (x - z + r, y - z + r), (x + z - r, y - z + r)].indexed) {
    for (var k = 0; k <= 6; k++) {
      final g = (i + k / 6) * math.pi / 2;
      o.add((a + r * math.cos(g), b + r * math.sin(g)));
    }
  }
  return o..add(o.first);
}

/// O selo redondo de um ponto, com coração se for favorito.
void selo(Folha p, Ponto q, double x, double y, double r, int cor, int papel) {
  p
    ..traco([circulo(x, y, r)], cor, .45)
    ..cheio(_posto(iconesPontos[q.icone].desenho, x, y, r / 17.8), cor);
  if (!q.favorito) return;
  final a = x + r * .78, b = y - r * .74;
  p
    ..cheio([circulo(a, b, r * .48)], papel)
    ..cheio(_posto(Tracos.coracao, a, b, r * .82 / 24), cor);
}

/// O desenho de um tipo de sítio, em mancha.
void icone(Folha p, int qual, double x, double y, double lado, int cor) => p.cheio(_posto(iconesPontos[qual].desenho, x, y, lado / 24), cor);

/// [corte] diz que parte se vê quando a foto não cabe toda: -1 o cimo, 1 o fundo.
void foto(Folha p, Imagem f, double x, double y, double w, double h, [double corte = 0]) {
  final k = math.max(w / f.w, h / f.h);
  p
    ..recorta(x, y, w, h)
    ..imagem(f, x + (w - f.w * k) / 2, y + (h - f.h * k) * (1 + corte) / 2, f.w * k, f.h * k)
    ..larga();
}

/// Letras espaçadas, centradas em [x].
void espacado(Folha p, Letras4 l, String s, double x, double y, double corpo, double espaco, Letra letra, int cor, {(int, double)? aura}) {
  final r = [for (final c in s.runes) String.fromCharCode(c)], w = [for (final c in r) l.largura(c, corpo, letra) + espaco];
  var q = x - (w.fold(0.0, (a, b) => a + b) - espaco) / 2;
  for (final (i, c) in r.indexed) {
    if (aura != null) p.aura(c, q, y, corpo, letra, aura.$1, aura.$2);
    q += w[i];
  }
  q = x - (w.fold(0.0, (a, b) => a + b) - espaco) / 2;
  for (final (i, c) in r.indexed) {
    p.texto(c, q, y, corpo, letra, cor);
    q += w[i];
  }
}

double larguraEspacada(Letras4 l, String s, double corpo, double espaco, Letra letra) =>
    l.largura(s, corpo, letra) + espaco * (s.runes.length - 1);
