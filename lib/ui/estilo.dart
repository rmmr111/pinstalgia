import 'package:flutter/material.dart';

import '../dados/cores.dart';

/// As cores da app: papel, tinta e uma só cor de destaque, que pode mudar em cada viagem.
class Tons extends ThemeExtension<Tons> {
  const Tons._({
    required this.papel, required this.tinta, required this.suave, required this.linha, required this.destaque,
    required this.perigo, required this.mar, required this.terra, required this.costa, required this.grelha,
    required this.fronteira, required this.estrada, required this.estradaGrande, required this.apagado,
    required this.localidade, required this.mapa, required this.favorito, //
  });
  final Color papel, tinta, suave, linha, destaque, perigo;

  /// Do outro lado da roda das cores, para os favoritos se distinguirem.
  final Color favorito;
  final Color mar, terra, costa, grelha, fronteira, estrada, estradaGrande, apagado, localidade;

  /// As mesmas cores e as que só o mapa usa: rios, lagos, relevo e nomes.
  final CoresMapa mapa;

  static const papeisClaros = ['Branco', 'Creme', 'Cinza'], papeisEscuros = ['Carvão', 'Preto', 'Noite'];

  // Papel, tinta, suave, linha, mar, terra, costa, grelha, fronteira, estrada, estrada grande, apagado, localidade.
  static const _claros = [
    [0xFFFFFF, 0x17191A, 0x5B6062, 0xD3D7D8, 0xE6EDEF, 0xFFFFFF, 0x8E999D, 0xCBD5D8, 0xA9AEAF, 0xE3E4E1, 0xC9C9C2, 0xA9AEAF, 0x666C6E],
    [0xFAF5EA, 0x1E1B16, 0x625C50, 0xDBD3C2, 0xE4E8E1, 0xFAF5EA, 0x98988A, 0xCDD2C6, 0xB0AB9C, 0xE6DFCF, 0xCFC6B2, 0xB0AB9C, 0x6A6557],
    [0xF1F2F2, 0x17191A, 0x575C5E, 0xCBCFD0, 0xDCE4E7, 0xF1F2F2, 0x87929A, 0xC2CCD0, 0xA2A7A8, 0xDADBD9, 0xC0C1BB, 0xA2A7A8, 0x5F6567],
  ];
  static const _escuros = [
    [0x131516, 0xECEAE6, 0xA9ABAB, 0x35393B, 0x0E1619, 0x1B1E1F, 0x56636A, 0x223036, 0x565B5D, 0x2A2E2F, 0x44494A, 0x5C6264, 0xA4A8A8],
    [0x000000, 0xECEAE6, 0xA6A8A8, 0x2E3132, 0x060C0E, 0x101213, 0x4C585E, 0x17232A, 0x4C5153, 0x202324, 0x3A3F40, 0x53585A, 0x9DA1A1],
    [0x10172A, 0xE9EBF2, 0xA6AEC2, 0x313A54, 0x0A1020, 0x18203A, 0x55618A, 0x1D2745, 0x555F80, 0x262F4C, 0x404A6B, 0x59637F, 0xA0A8C0],
  ];
  static final _feitos = <(bool, int, int, int), Tons>{};

  /// O mesmo pedido devolve sempre o mesmo objeto, para o mapa não se voltar a desenhar sem razão.
  /// [app] é a cor da app: serve aos favoritos das viagens cinzentas.
  static Tons para(Brightness b, int papel, int cor, [int app = corDeOrigem]) {
    final escuro = b == Brightness.dark, p = papel.clamp(0, 2);
    return _feitos[(escuro, p, cor, app)] ??= () {
      final l = (escuro ? _escuros : _claros)[p];
      Color c(int v) => Color(0xFF000000 | v);
      final mapa = CoresMapa.de(
          escuro: escuro, papel: l[0], tinta: l[1], suave: l[2], destaque: legivel(cor, l[5], contrasteMinimo(escuro)), mar: l[4],
          terra: l[5], costa: l[6], fronteira: l[8], localidade: l[12], seCinza: app);
      return Tons._(
        papel: c(l[0]), tinta: c(l[1]), suave: c(l[2]), linha: c(l[3]), mar: c(l[4]), terra: c(l[5]), costa: c(l[6]),
        grelha: c(l[7]), fronteira: c(l[8]), estrada: c(l[9]), estradaGrande: c(l[10]), apagado: c(l[11]),
        localidade: c(l[12]), destaque: c(legivel(cor, l[5], contrasteMinimo(escuro))), mapa: mapa, favorito: c(mapa.favorito),
        perigo: c(legivel(escuro ? 0xF2726A : corDeOrigem, l[0])), //
      );
    }();
  }

  static Tons de(BuildContext c) {
    final t = Theme.of(c);
    return t.extension<Tons>() ?? para(t.brightness, 0, corDeOrigem);
  }

  @override
  Tons copyWith() => this;
  @override
  Tons lerp(Tons? o, double t) => o == null || t < .5 ? this : o;
}

ThemeData temaDaApp(Brightness b, {int papel = 0, int cor = corDeOrigem}) {
  final t = Tons.para(b, papel, cor);
  return ThemeData(
    brightness: b,
    fontFamily: 'Newsreader',
    fontFamilyFallback: const ['Outras'],
    scaffoldBackgroundColor: t.papel,
    splashFactory: NoSplash.splashFactory,
    extensions: [t],
    colorScheme: ColorScheme(
      brightness: b, primary: t.tinta, onPrimary: t.papel, secondary: t.destaque, onSecondary: t.papel,
      error: t.perigo, onError: t.papel, surface: t.papel, onSurface: t.tinta, //
    ),
    textSelectionTheme: _selecao(t),
    datePickerTheme: const DatePickerThemeData(shape: RoundedRectangleBorder()),
  );
}

TextSelectionThemeData _selecao(Tons t) => TextSelectionThemeData(
    cursorColor: t.destaque, selectionColor: t.destaque.withOpacity(.25), selectionHandleColor: t.destaque);

/// O mesmo aspeto, com outra cor de destaque.
ThemeData comOutraCor(ThemeData t, int papel, int cor, [int app = corDeOrigem]) {
  final n = Tons.para(t.brightness, papel, cor, app);
  return t.copyWith(
      extensions: [n], colorScheme: t.colorScheme.copyWith(secondary: n.destaque), textSelectionTheme: _selecao(n));
}

extension Letras on BuildContext {
  Tons get tons => Tons.de(this);

  TextStyle titulo(double corpo) => TextStyle(
      fontFamily: 'NewsreaderTitulo', fontFamilyFallback: const ['Outras'], fontSize: corpo, height: 1.06, letterSpacing: corpo * -.012, color: tons.tinta);
  TextStyle get corpo => TextStyle(fontSize: 18, height: 1.45, color: tons.tinta);
  TextStyle get nome => TextStyle(fontSize: 19, height: 1.22, color: tons.tinta);
  TextStyle get nota => TextStyle(fontSize: 16, height: 1.35, color: tons.suave);
  TextStyle get italico => nota.copyWith(fontStyle: FontStyle.italic);
}
