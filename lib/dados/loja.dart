import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'armazem.dart';
import 'cifra.dart';
import 'copia.dart';
import 'pasta_no_disco.dart' show nomeDoCaminho;
import 'sincronia.dart';

/// Um aparelho com que este já se ligou.
class Par {
  Par(this.id, this.nome, this.chave, this.onde);
  final String id, nome;
  final Uint8List chave;

  /// O último endereço em que esteve.
  final String onde;
}

/// Não se pode seguir porque alguma coisa mudou desde que se fez o resumo.
class MudouEntretanto implements Exception {
  const MudouEntretanto();
}

/// O lado de cada aparelho na sincronização: o que tem, onde guarda o que chega, e como o põe no lugar sem perder nada.
/// Fica tudo numa pasta própria, à parte das viagens.
class Loja {
  Loja(this.a, this._raiz, {required this.nome, required this.lar, required this.porLar, this.definicoes});
  final Armazem a;
  final Directory _raiz;
  final Future<String> Function() nome;

  /// A casa da pessoa, e como a mudar se ela não tiver nenhuma.
  final Json? Function() lar;
  final void Function(Json?) porLar;
  final Json Function()? definicoes;

  late String id;
  final pares = <String, Par>{};
  String _desfeita = '';

  Directory get _pasta => Directory('${_raiz.path}/sincronia');
  Directory get _chegou => Directory('${_pasta.path}/chegou');
  File get _eu => File('${_pasta.path}/eu.json');

  /// Uma cópia das viagens como estavam antes da última sincronização. Abre-se como as outras cópias.
  File get antes => File('${_pasta.path}/antes.json');
  File get _desfazer => File('${_pasta.path}/desfazer.json');
  File _base(String par) => File('${_pasta.path}/base_$par.json');

  Future<void> abrir() async {
    await _chegou.create(recursive: true);
    Object? j;
    try {
      if (await _eu.exists()) j = jsonDecode(await _eu.readAsString());
    } on FormatException {
      // Sem isto começa-se de novo: os aparelhos voltam a pedir o código.
    }
    if (j is Map && idBom.hasMatch('${j['id']}')) {
      id = '${j['id']}';
      _desfeita = '${j['desfeita'] ?? ''}';
      pares.clear();
      for (final p in (j['pares'] as List? ?? const []).whereType<Map>()) {
        pares['${p['id']}'] = Par('${p['id']}', '${p['nome']}', base64Decode('${p['chave']}'), '${p['onde'] ?? ''}');
      }
    } else {
      id = emHexa(acaso(12));
      await _guardaEu();
    }
  }

  Future<void> _escreve(File f, String t) async {
    final n = File('${f.path}.novo');
    await n.writeAsString(t, flush: true);
    await n.rename(f.path);
  }

  Future<void> _guardaEu() => _escreve(
      _eu,
      jsonEncode({
        'id': id, 'desfeita': _desfeita, //
        'pares': [for (final p in pares.values) {'id': p.id, 'nome': p.nome, 'chave': base64Encode(p.chave), 'onde': p.onde}],
      }));

  Future<void> juntarPar(Par p) async {
    pares[p.id] = p;
    await _guardaEu();
  }

  Future<void> esquecer(String par) async {
    pares.remove(par);
    await _guardaEu();
  }

  /// O que este aparelho tem agora. A viagem de exemplo não conta.
  Future<Estado> estado() async {
    await a.esperar();
    final viagens = <String, Json>{}, quando = <String, DateTime>{};
    for (final v in a.viagens) {
      if (v.exemplo) continue;
      // Passa pelo texto e volta, como vai passar pela rede.
      final j = viagemInteira(jsonDecode(jsonEncode(v.copia().paraJson())));
      if (j == null) throw FormatException('viagem ${v.id}');
      viagens[v.id] = j;
      quando[v.id] = await a.gravadaEm(v.id) ?? DateTime(2000);
    }
    final fotos = <String, int>{};
    for (final f in {for (final v in viagens.values) ...fotosDe(v)}) {
      final x = a.ficheiroDaFoto(f);
      if (fotoBoa.hasMatch(f) && await x.exists()) fotos[f] = await x.length();
    }
    return Estado(
        id: id,
        nome: await nome(),
        viagens: viagens,
        quando: quando,
        patrimonio: {for (final e in a.patrimonio.entries) '${e.key}': e.value},
        monumentos: {...a.monumentos},
        lar: lar(),
        fotos: fotos,
        chegadas: await chegadas(),
        desfeita: _desfeita);
  }

  /// As fotos que já vieram numa transferência que ainda não acabou.
  Future<Map<String, int>> chegadas() async => {
        await for (final f in _chegou.list())
          if (f is File && fotoBoa.hasMatch(nomeDoCaminho(f.path))) nomeDoCaminho(f.path): await f.length()
      };

  Future<bool> temFoto(String n) async => fotoBoa.hasMatch(n) && (await a.ficheiroDaFoto(n).exists() || await File('${_chegou.path}/$n').exists());

  Future<Uint8List?> foto(String n) async {
    if (!fotoBoa.hasMatch(n)) return null;
    final f = a.ficheiroDaFoto(n);
    return await f.exists() ? f.readAsBytes() : null;
  }

  Future<void> chega(String n, Uint8List b) async {
    if (!fotoBoa.hasMatch(n) || b.isEmpty) throw const FormatException('foto');
    final t = File('${_chegou.path}/$n.novo');
    await t.writeAsBytes(b, flush: true);
    if (await t.length() != b.length) throw const FileSystemException('A foto não ficou inteira');
    await t.rename('${_chegou.path}/$n');
  }

  /// O que ficou combinado com um aparelho da última vez. Se um dos dois a desfez, vale a de antes.
  Future<Base?> base(String par, String desfeitaLa) async {
    final f = _base(par);
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await f.readAsString()) as Map, s = '${j['sessao']}', desfeita = s == desfeitaLa || s == _desfeita;
      final b = j[desfeita ? 'anterior' : 'base'];
      return b == null ? null : Base.ler(b);
    } catch (_) {
      // Sem base junta-se tudo e não se apaga nada.
      return null;
    }
  }

  Future<void> guardaBase(String par, String sessao, Base b, Base? anterior) =>
      _escreve(_base(par), jsonEncode({'sessao': sessao, 'base': b.paraJson(), 'anterior': anterior?.paraJson()}));

  /// Põe tudo no lugar. [marca] é a do estado sobre o qual se decidiu: se já não for essa, não se mexe em nada.
  Future<void> aplicar(Ordem o, String sessao, String marca) async {
    final e = await estado();
    if (e.marca != marca) throw const MudouEntretanto();
    // A anterior já não se desfaz: agora é esta.
    if (await _desfazer.exists()) await _desfazer.delete();
    if (o.vazia) return;
    // Primeiro a cópia, para haver sempre por onde voltar.
    await _escreve(antes, jsonEncode(dadosDaCopia(a, a.viagens, definicoes: definicoes?.call())));
    for (final f in o.fotos) {
      final x = File('${_chegou.path}/$f'), para = a.ficheiroDaFoto(f);
      if (await x.exists()) {
        if (await para.exists()) await para.delete();
        await x.rename(para.path);
      }
    }
    await a.aplicar({for (final v in o.viagens.entries) v.key: jsonEncode(v.value)}, o.apagar);
    await _marcas(o.patrimonio, o.monumentos);
    if (o.lar != null && lar() == null) porLar(o.lar);
    final depois = await estado();
    for (final v in o.viagens.entries) {
      if (marcaDe(depois.viagens[v.key]) != marcaDe(v.value)) throw FileSystemException('Não ficou como devia', v.key);
    }
    await _escreve(
        _desfazer,
        jsonEncode({
          'sessao': sessao,
          'antes': {for (final id in {...o.viagens.keys, ...o.apagar}) id: e.viagens[id]},
          'depois': {for (final id in {...o.viagens.keys, ...o.apagar}) id: marcaDe(depois.viagens[id])},
          'patrimonio': {for (final k in o.patrimonio.keys) k: e.patrimonio[k]},
          'monumentos': {for (final k in o.monumentos.keys) k: e.monumentos[k]},
          'lar': o.lar != null && e.lar == null,
        }));
  }

  /// O que sobrou de uma transferência deixa de fazer falta.
  Future<void> limpar() async {
    await for (final f in _chegou.list()) {
      if (f is File) await f.delete();
    }
  }

  Future<void> _marcas(Map<String, bool?> p, Map<String, bool?> m) async {
    if (p.isNotEmpty) a.marcarPatrimonio({for (final e in p.entries) if (int.tryParse(e.key) case final k?) k: e.value});
    if (m.isNotEmpty) {
      m.forEach((k, v) => v == null ? a.monumentos.remove(k) : null);
      a.marcarMonumentos({for (final e in m.entries) if (e.value != null) e.key: e.value!});
    }
    a.ultimoErro = null;
    await a.esperar();
    if (a.ultimoErro case final x?) throw FileSystemException('$x');
  }

  Future<Map?> _porDesfazer() async {
    try {
      return await _desfazer.exists() ? jsonDecode(await _desfazer.readAsString()) as Map : null;
    } on FormatException {
      return null;
    }
  }

  /// Só se pode desfazer enquanto não se mexeu em nenhuma das viagens que a sincronização mudou.
  Future<bool> podeDesfazer() async {
    final j = await _porDesfazer();
    if (j == null) return false;
    final e = await estado();
    return (j['depois'] as Map).entries.every((x) => marcaDe(e.viagens[x.key]) == x.value);
  }

  Future<bool> desfazer() async {
    if (!await podeDesfazer()) return false;
    final j = (await _porDesfazer())!, antes = (j['antes'] as Map).cast<String, Object?>();
    await a.aplicar({for (final x in antes.entries) if (x.value != null) x.key: jsonEncode(x.value)}, {for (final x in antes.entries) if (x.value == null) x.key});
    await _marcas((j['patrimonio'] as Map).cast(), (j['monumentos'] as Map).cast());
    if (j['lar'] == true) porLar(null);
    _desfeita = '${j['sessao']}';
    await _guardaEu();
    await _desfazer.delete();
    return true;
  }
}
