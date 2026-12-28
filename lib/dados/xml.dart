/// Um elemento de XML, sem o prefixo do nome. Chega para ler KML e GPX.
class No {
  No(this.nome, this.atributos, this.pai);
  final String nome;
  final Map<String, String> atributos;
  final No? pai;
  final filhos = <No>[];
  final _texto = StringBuffer();

  String get texto => '$_texto'.trim();
  No? filho(String n) => filhos.where((f) => f.nome == n).firstOrNull;
  String valor(String n) => filho(n)?.texto ?? '';

  /// Todos os elementos com este nome, a qualquer profundidade e pela ordem do ficheiro.
  Iterable<No> todos(String n) sync* {
    for (final f in filhos) {
      if (f.nome == n) yield f;
      yield* f.todos(n);
    }
  }
}

const _nomes = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', //
};

String semEntidades(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|\w+);'), (m) {
        final n = m[1]!;
        if (n[0] != '#') return _nomes[n] ?? m[0]!;
        final c = n[1] == 'x' ? int.tryParse(n.substring(2), radix: 16) : int.tryParse(n.substring(1));
        return c == null || c == 0 || c > 0x10FFFF || c >= 0xD800 && c < 0xE000 ? '' : String.fromCharCode(c);
      });

String _semPrefixo(String s) => s.substring(s.indexOf(':') + 1);
final _atributo = RegExp(r'''([^\s=]+)\s*=\s*("([^"]*)"|'([^']*)')''');

/// Lê o texto e devolve o elemento de topo.
No lerXml(String s) {
  final raiz = No('', const {}, null);
  var aqui = raiz, i = 0, fundo = 0;
  int depois(String fim, int de) {
    final k = s.indexOf(fim, de);
    if (k < 0) throw const FormatException('XML incompleto');
    return k + fim.length;
  }

  while (i < s.length) {
    final a = s.indexOf('<', i);
    if (a < 0) break;
    if (a > i && fundo > 0) aqui._texto.write(semEntidades(s.substring(i, a)));
    if (s.startsWith('<!--', a)) {
      i = depois('-->', a);
    } else if (s.startsWith('<![CDATA[', a)) {
      i = depois(']]>', a);
      aqui._texto.write(s.substring(a + 9, i - 3));
    } else if (s.startsWith('<?', a)) {
      i = depois('?>', a);
    } else if (s.startsWith('<!', a)) {
      final abre = s.indexOf('[', a), fecha = depois('>', a);
      i = abre > 0 && abre < fecha ? depois(']>', a) : fecha;
    } else if (s.startsWith('</', a)) {
      i = depois('>', a);
      if (aqui.pai == null || _semPrefixo(s.substring(a + 2, i - 1).trim()) != aqui.nome) {
        throw const FormatException('XML mal fechado');
      }
      aqui = aqui.pai!;
      fundo--;
    } else {
      // O sinal > pode aparecer dentro de um atributo.
      var f = a + 1;
      String? aspa;
      for (; f < s.length; f++) {
        final c = s[f];
        if (aspa != null) {
          if (c == aspa) aspa = null;
        } else if (c == '"' || c == "'") {
          aspa = c;
        } else if (c == '>') {
          break;
        }
      }
      if (f >= s.length) throw const FormatException('XML incompleto');
      final so = s[f - 1] == '/', dentro = s.substring(a + 1, so ? f - 1 : f), e = dentro.indexOf(RegExp(r'\s'));
      final n = No(_semPrefixo(e < 0 ? dentro : dentro.substring(0, e)),
          {
            if (e > 0)
              for (final m in _atributo.allMatches(dentro.substring(e))) _semPrefixo(m[1]!): semEntidades(m[3] ?? m[4] ?? '')
          },
          aqui);
      aqui.filhos.add(n);
      if (!so) {
        aqui = n;
        if (++fundo > 200) throw const FormatException('XML fundo demais');
      }
      i = f + 1;
    }
  }
  if (fundo != 0 || raiz.filhos.isEmpty) throw const FormatException('XML incompleto');
  return raiz.filhos.first;
}
