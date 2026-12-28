import '../mapa/geo.dart';

/// Tira de um texto partilhado o que serve para procurar, e a posição se vier escrita no endereço.
(String, Coord?) lerPartilha(String texto) {
  final enderecos = RegExp(r'\S+://\S+').allMatches(texto).map((m) => m[0]!).join(' ');
  final m = RegExp(r'(?:@|[?&](?:q|ll|query)=|/)(-?\d{1,2}\.\d{3,}),\+?(-?\d{1,3}\.\d{3,})').firstMatch(Uri.decodeFull(_seguro(enderecos)));
  final c = m == null ? null : Coord(double.parse(m[1]!), double.parse(m[2]!));
  final limpo = texto.replaceAll(RegExp(r'\S+://\S+'), ' ').split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).take(3).join(', ');
  return (limpo.length > 160 ? limpo.substring(0, 160) : limpo, c != null && c.valida ? c : null);
}

String _seguro(String s) {
  try {
    Uri.decodeFull(s);
    return s;
  } catch (_) {
    return '';
  }
}
