import 'dart:math' as math;

/// Cores afinadas para o papel da app. A primeira é a de origem.
const paleta = <(String, int)>[
  ('Tijolo', 0xB4232A), ('Terracota', 0xB5532A), ('Ocre', 0x94660F), ('Oliva', 0x5F6B2D), ('Musgo', 0x3F6B45),
  ('Esmeralda', 0x1F7A5C), ('Petróleo', 0x1F6F78), ('Azul', 0x2A64A0), ('Índigo', 0x3F4A8A), ('Violeta', 0x6A4790),
  ('Ameixa', 0x7A2E52), ('Grafite', 0x4A5054), //
];
const corDeOrigem = 0xB4232A;

double _luz(int c) {
  double f(int v) {
    final x = v / 255;
    return x <= .04045 ? x / 12.92 : math.pow((x + .055) / 1.055, 2.4).toDouble();
  }

  return .2126 * f(c >> 16 & 255) + .7152 * f(c >> 8 & 255) + .0722 * f(c & 255);
}

/// Contraste entre duas cores, de 1 a 21.
double contraste(int a, int b) {
  final x = _luz(a), y = _luz(b);
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

int _mistura(int a, int b, double f) {
  int m(int s) => ((a >> s & 255) + ((b >> s & 255) - (a >> s & 255)) * f).round();
  return m(16) << 16 | m(8) << 8 | m(0);
}

/// Escurece ou clareia uma cor, só o necessário para se ler sobre este fundo.
int legivel(int cor, int fundo, [double minimo = 4.5]) {
  if (contraste(cor, fundo) >= minimo) return cor;
  final escurece = _luz(fundo) > .18;
  final (h, s, _) = paraHsv(cor);
  // Em fundo escuro ganha luz e perde só um pouco de cor, para não ficar deslavada.
  final viva = escurece ? cor : deHsv(h, s * .55, 1), chega = escurece || contraste(viva, fundo) >= minimo;
  final alvo = escurece ? 0x000000 : chega ? viva : 0xFFFFFF;
  var a = 0.0, b = 1.0;
  for (var i = 0; i < 12; i++) {
    final m = (a + b) / 2;
    contraste(_mistura(cor, alvo, m), fundo) >= minimo ? b = m : a = m;
  }
  return _mistura(cor, alvo, b);
}

double contrasteMinimo(bool escuro) => escuro ? 5.5 : 4.5;

/// As cores que se leem sobre um fundo, da mais escura à mais clara. A roda e a barra só mostram estas.
class Gama {
  Gama(int fundo, bool escuro)
      : _de = escuro ? (_luz(fundo) + .05) * contrasteMinimo(true) * 1.02 - .05 : .03,
        _a = escuro ? .58 : (_luz(fundo) + .05) / contrasteMinimo(false) * .98 - .05;
  final double _de, _a;

  static double _raiz(double x) => math.pow(math.max(x, 0), 1 / 3).toDouble();

  /// [claro] vai de 0, o tom mais escuro que se lê, a 1, o mais claro.
  int cor(double h, double s, double claro) {
    final r = _raiz(_de) + (_raiz(_a) - _raiz(_de)) * claro.clamp(0.0, 1.0), luz = r * r * r;
    final pura = deHsv(h, s, 1), clareia = _luz(pura) < luz;
    var a = 0.0, b = 1.0;
    for (var i = 0; i < 14; i++) {
      final m = (a + b) / 2;
      _luz(clareia ? _mistura(pura, 0xFFFFFF, m) : _mistura(0, pura, m)) < luz ? a = m : b = m;
    }
    return clareia ? _mistura(pura, 0xFFFFFF, b) : _mistura(0, pura, b);
  }

  /// Onde fica uma cor na roda (matiz e saturação) e na barra.
  (double, double, double) onde(int c) {
    final (h, s, _) = paraHsv(c);
    return (h, s, ((_raiz(_luz(c)) - _raiz(_de)) / (_raiz(_a) - _raiz(_de))).clamp(0.0, 1.0));
  }
}

/// Matiz (0 a 360), saturação e brilho (0 a 1) para vermelho, verde e azul.
int deHsv(double h, double s, double v) {
  double f(int n) {
    final k = (n + h / 60) % 6;
    return v - v * s * math.max(0, math.min(math.min(k, 4 - k), 1));
  }

  return (f(5) * 255).round() << 16 | (f(3) * 255).round() << 8 | (f(1) * 255).round();
}

(double, double, double) paraHsv(int c) {
  final r = (c >> 16 & 255) / 255, g = (c >> 8 & 255) / 255, b = (c & 255) / 255;
  final v = math.max(r, math.max(g, b)), d = v - math.min(r, math.min(g, b));
  final h = d == 0
      ? 0.0
      : v == r
          ? 60 * (((g - b) / d) % 6)
          : v == g
              ? 60 * ((b - r) / d + 2)
              : 60 * ((r - g) / d + 4);
  return (h, v == 0 ? 0 : d / v, v);
}

/// A cor do outro lado da roda, com a mesma força. Um cinzento não tem oposta: usa-se [seCinza].
int corOposta(int cor, {int seCinza = corDeOrigem}) {
  final (h, s, v) = paraHsv(cor);
  if (s < .2) return paraHsv(seCinza).$2 < .2 ? corDeOrigem : seCinza;
  return deHsv((h + 180) % 360, s.clamp(.55, .8), v.clamp(.6, .9));
}

String nomeDaCor(int c) =>
    paleta.where((p) => p.$2 == c).firstOrNull?.$1 ?? '#${c.toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// As cores de um mapa, todas tiradas do papel escolhido e da cor da viagem.
class CoresMapa {
  const CoresMapa._(this.escuro, this.papel, this.tinta, this.suave, this.destaque, this.mar, this.terra, this.costa, this.fronteira,
      this.localidade, this.agua, this.rio, this.urbano, this.sombra, this.luz, this.nomeAgua, this.nomeSerra, this.nomePais, this.favorito);
  final bool escuro;
  final int papel, tinta, suave, destaque, mar, terra, costa, fronteira, localidade, agua, rio, urbano, sombra, luz, nomeAgua,
      nomeSerra, nomePais;

  /// Os favoritos: a cor oposta à da viagem.
  final int favorito;

  // O que só aparece nos mapas das cidades.
  int get rua => _mistura(terra, tinta, escuro ? .17 : .14);
  int get ruaGrande => _mistura(terra, tinta, escuro ? .27 : .23);
  int get verde => _mistura(terra, escuro ? 0x4F8A6A : 0x8FB07A, escuro ? .22 : .3);
  int get areia => _mistura(terra, escuro ? 0xA08F60 : 0xE6CF93, .3);

  factory CoresMapa.de(
      {required bool escuro, required int papel, required int tinta, required int suave, required int destaque,
      required int mar, required int terra, required int costa, required int fronteira, required int localidade, int seCinza = corDeOrigem}) {
    final azul = escuro ? 0x6FA6D6 : 0x4C86A8, barro = escuro ? 0xB9A3B0 : 0xA98F70;
    int le(int c) => legivel(c, terra, escuro ? 5 : 4.5);
    return CoresMapa._(
        escuro, papel, tinta, suave, destaque, mar, terra, costa, fronteira, localidade,
        _mistura(terra, azul, escuro ? .32 : .28), _mistura(terra, azul, escuro ? .78 : .72),
        _mistura(terra, barro, escuro ? .26 : .34), _mistura(terra, 0x000000, escuro ? .82 : .72),
        escuro ? _mistura(terra, 0x9FB4E6, .5) : 0xFFFFFF, le(azul), le(barro), le(_mistura(tinta, terra, .4)),
        legivel(corOposta(destaque, seCinza: seCinza), terra, contrasteMinimo(escuro)));
  }

  /// Para imprimir: papel claro e a cor da viagem, escurecida se for preciso.
  factory CoresMapa.papelClaro(int papel, int cor, {bool poupar = false, int seCinza = corDeOrigem}) => CoresMapa.de(
      seCinza: seCinza,
      escuro: false, papel: papel, tinta: 0x17191A, suave: 0x5B6062, destaque: legivel(cor, papel), mar: poupar ? papel : _mistura(papel, 0x8FB4C4, .3),
      terra: poupar ? papel : _mistura(papel, 0xF1EADB, .55), costa: 0x7F8B90, fronteira: 0x8A6F6A, localidade: 0x17191A);
}
