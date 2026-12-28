import 'dart:io';

import 'copia_automatica.dart' show PastaDaCopia, SemAcesso;

/// Só o nome, tanto com as barras do Windows como com as outras.
String nomeDoCaminho(String caminho) => caminho.split(RegExp(r'[\\/]')).last;

/// "mapa.png", ou "mapa (2).png" se já houver um.
String nomeLivre(String nome, bool Function(String) ja) {
  if (!ja(nome)) return nome;
  final p = nome.lastIndexOf('.'), a = p > 0 ? nome.substring(0, p) : nome, b = p > 0 ? nome.substring(p) : '';
  var i = 2;
  while (ja('$a ($i)$b')) {
    i++;
  }
  return '$a ($i)$b';
}

/// A pasta da cópia automática, no disco. As cópias ficam numa pasta Pinstalgia dentro dela, como no telemóvel.
class PastaNoDisco implements PastaDaCopia {
  const PastaNoDisco(this.uri);
  final String uri;

  Directory _em(String sub) => Directory('$uri/Pinstalgia${sub.isEmpty ? '' : '/$sub'}');

  Future<T> _tenta<T>(Future<T> Function() f) async {
    if (!await Directory(uri).exists()) throw const SemAcesso();
    return f();
  }

  @override
  Future<Map<String, int>> lista(String sub) => _tenta(() async {
        final d = _em(sub);
        return {
          if (await d.exists())
            await for (final f in d.list())
              if (f is File) nomeDoCaminho(f.path): await f.length()
        };
      });

  @override
  Future<void> escreve(String sub, String nome, File de) => _tenta(() async {
        final d = await _em(sub).create(recursive: true);
        // Primeiro ao lado: se o PC se desligar a meio, a cópia de antes não se estraga.
        final novo = await de.copy('${d.path}/$nome.novo');
        await novo.rename('${d.path}/$nome');
      });

  @override
  Future<bool> le(String sub, String nome, File para) => _tenta(() async {
        final f = File('${_em(sub).path}/$nome');
        if (!await f.exists()) return false;
        await f.copy(para.path);
        return true;
      });

  @override
  Future<void> apaga(String sub, String nome) => _tenta(() async {
        final f = File('${_em(sub).path}/$nome');
        if (await f.exists()) await f.delete();
      });
}
