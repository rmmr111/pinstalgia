import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'cifra.dart';
import 'loja.dart';
import 'sincronia.dart';

/// A porta onde o telemóvel atende.
const portaDaApp = 47653;
const _protocolo = 1;

/// O que correu mal, dito à pessoa.
class ErroDeLigacao implements Exception {
  const ErroDeLigacao(this.texto, {this.codigo = false, this.podeTerMudado = false});
  final String texto;

  /// É preciso voltar a escrever o código.
  final bool codigo;

  /// Caiu depois de o telemóvel já ter ordem para gravar.
  final bool podeTerMudado;
  @override
  String toString() => texto;
}

/// Os endereços deste aparelho em redes de casa, com os do Wi-Fi primeiro.
Future<List<String>> meusEnderecos() async {
  final l = <(int, String)>[];
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    final n = i.name.toLowerCase();
    // As redes de máquinas virtuais e as dos dados móveis não levam ao outro aparelho.
    if (RegExp(r'^(rmnet|ccmni|dummy|tun|tap|docker|veth)|vethernet|virtual|vmware|wsl|hyper-v').hasMatch(n)) continue;
    for (final a in i.addresses) {
      final p = a.rawAddress, casa = p[0] == 192 && p[1] == 168 || p[0] == 10 || p[0] == 172 && p[1] >= 16 && p[1] < 32;
      if (casa) l.add((RegExp(r'^wlan|^wi-?fi|^swlan|^ap').hasMatch(n) ? 0 : p[0] == 192 ? 1 : 2, a.address));
    }
  }
  l.sort((a, b) => a.$1 - b.$1);
  return [for (final x in l) x.$2];
}

Future<Uint8List> _corpo(Stream<List<int>> s, int maximo) async {
  final b = BytesBuilder(copy: false);
  await for (final p in s) {
    b.add(p);
    if (b.length > maximo) throw const FormatException('grande demais');
  }
  return b.takeBytes();
}

String _assina(List<int> chave, String sal, String n, String que, String caminho, List<int> corpo) =>
    prova(chave, '$sal|$n|$que|$caminho|${emHexa(sha256(corpo))}');

enum Fase { espera, ligado, passa, grava, fim, caiu }

/// O telemóvel: atende o PC enquanto o ecrã de sincronizar está aberto. Quem decide é a pessoa, no PC.
class Recetor {
  Recetor(this.loja, this.aoMudar, {this.porta = portaDaApp});
  final Loja loja;
  final void Function() aoMudar;
  int porta;

  Fase fase = Fase.espera;

  /// Os quatro algarismos que a pessoa escreve no PC.
  String codigo = _novoCodigo();
  String doPc = '';

  /// Quantas fotos passaram e quantas são, somando os dois sentidos.
  int feitas = 0, total = 0, aReceber = 0;
  Map<String, Object?> resumo = const {};
  Object? erro;

  HttpServer? _s;
  Combinar _meu = Combinar();
  String _sal = emHexa(acaso(16));
  int _tentativas = 0, _ultimo = 0;
  DateTime _visto = DateTime.now();
  Timer? _relogio;
  (String, Ordem, String)? _pronta;
  String _feita = '';
  Map<String, Object?> _resposta = const {};

  static String _novoCodigo() => '${Random.secure().nextInt(10000)}'.padLeft(4, '0');

  Future<void> abrir() async {
    _s = await HttpServer.bind(InternetAddress.anyIPv4, porta);
    porta = _s!.port;
    _s!.listen((q) => _atende(q).catchError((Object _) {}), onError: (Object _) {});
    // Se o PC se cala a meio, a pessoa fica a saber.
    _relogio = Timer.periodic(const Duration(seconds: 3), (_) {
      if ((fase == Fase.passa || fase == Fase.grava) && DateTime.now().difference(_visto).inSeconds > 40) _muda(Fase.caiu);
    });
  }

  void _muda(Fase f) {
    fase = f;
    aoMudar();
  }

  Future<void> fechar() async {
    _relogio?.cancel();
    await _s?.close(force: true);
    _s = null;
  }

  Future<void> _atende(HttpRequest q) async {
    final r = q.response, caminho = q.uri.path;
    Uint8List? chave;
    var n = '';
    Future<void> diz(int estado, Object o) async {
      final b = o is Uint8List ? o : utf8.encode(jsonEncode(o));
      r.statusCode = estado;
      r.contentLength = b.length;
      if (chave != null) r.headers.set('x-prova', prova(chave, 'r|$_sal|$n|$estado|${emHexa(sha256(b))}'));
      r.add(b);
      await r.close();
    }

    try {
      if (q.method == 'GET' && caminho == '/pinstalgia') {
        return await diz(200, {'app': 'pinstalgia', 'protocolo': _protocolo, 'dados': versaoDosDados, 'id': loja.id, 'nome': await loja.nome(), 'publica': _meu.publica, 'sal': _sal});
      }
      final corpo = await _corpo(q, caminho.startsWith('/foto/') ? 60000000 : 120000000);
      if (q.method == 'POST' && caminho == '/ligar') return await diz(200, await _ligar(corpo));

      final par = loja.pares[q.headers.value('x-id') ?? ''];
      n = q.headers.value('x-n') ?? '';
      if (par == null || !iguais(q.headers.value('x-prova') ?? '', _assina(par.chave, _sal, n, q.method, caminho, corpo))) return await diz(401, {'erro': 'desconhecido'});
      // Um pedido já visto não se repete.
      final k = int.tryParse(n) ?? 0;
      if (k <= _ultimo) return await diz(401, {'erro': 'repetido'});
      _ultimo = k;
      chave = par.chave;
      _visto = DateTime.now();
      doPc = par.nome;

      if (q.method == 'GET' && caminho.startsWith('/foto/')) {
        final b = await loja.foto(caminho.substring(6));
        if (b == null) return await diz(404, {'erro': 'foto'});
        await diz(200, b);
        feitas++;
        return aoMudar();
      }
      if (q.method == 'PUT' && caminho.startsWith('/foto/')) {
        await loja.chega(caminho.substring(6), corpo);
        await diz(200, {'ok': true});
        feitas++;
        return aoMudar();
      }
      final j = corpo.isEmpty ? const {} : jsonDecode(utf8.decode(corpo)) as Map;
      switch (caminho) {
        case '/estado':
          _pronta = null;
          _muda(Fase.ligado);
          return await diz(200, (await loja.estado()).paraJson());
        case '/passa':
          feitas = 0;
          aReceber = j['recebe'] as int;
          total = aReceber + (j['envia'] as int);
          _muda(Fase.passa);
          return await diz(200, {'ok': true});
        case '/preparar':
          _muda(Fase.grava);
          final o = Ordem.ler(j['ordem']), marca = '${j['marca']}';
          if ((await loja.estado()).marca != marca) throw const MudouEntretanto();
          for (final f in o.fotos) {
            if (!await loja.temFoto(f) && !(j['semEstas'] as List).contains(f)) return await diz(409, {'erro': 'falta', 'foto': f});
          }
          _pronta = ('${j['sessao']}', o, marca);
          resumo = (j['resumo'] as Map).cast();
          return await diz(200, {'ok': true});
        case '/aplicar':
          final s = '${j['sessao']}';
          // A resposta pode ter-se perdido: diz-se outra vez, sem repetir o trabalho.
          if (s == _feita) return await diz(200, _resposta);
          final p = _pronta;
          if (p == null || p.$1 != s) return await diz(409, {'erro': 'nada preparado'});
          await loja.aplicar(p.$2, s, p.$3);
          await loja.limpar();
          _pronta = null;
          _feita = s;
          _resposta = {'marca': (await loja.estado()).marca};
          return await diz(200, _resposta);
        case '/fim':
          // Muda-se antes de responder: quem recebe a resposta já encontra isto feito.
          _muda(Fase.fim);
          return await diz(200, {'ok': true});
        case '/igual':
          resumo = const {};
          _muda(Fase.fim);
          return await diz(200, {'ok': true});
        case '/adeus':
          _pronta = null;
          _muda(Fase.espera);
          return await diz(200, {'ok': true});
      }
      return await diz(404, {'erro': 'caminho'});
    } on MudouEntretanto {
      await diz(409, {'erro': 'mudou'});
      _muda(Fase.ligado);
    } catch (e) {
      erro = e;
      try {
        await diz(500, {'erro': e is FormatException ? 'versao' : 'gravar'});
      } catch (_) {
        // A ligação já não está lá.
      }
      if (fase == Fase.passa || fase == Fase.grava) _muda(Fase.caiu);
    }
  }

  Future<Map<String, Object?>> _ligar(Uint8List corpo) async {
    final j = jsonDecode(utf8.decode(corpo)) as Map, k = _meu.com('${j['publica']}');
    if (k == null || !idBom.hasMatch('${j['id']}') || !iguais('${j['prova']}', prova(k, 'pc|$codigo|$_sal'))) {
      // Ao fim de cinco enganos o código muda, para ninguém o adivinhar.
      if (++_tentativas >= 5) {
        _tentativas = 0;
        codigo = _novoCodigo();
        _meu = Combinar();
        _sal = emHexa(acaso(16));
        aoMudar();
      }
      return {'ok': false};
    }
    final certa = prova(k, 'telemovel|$codigo|$_sal');
    await loja.juntarPar(Par('${j['id']}', '${j['nome']}', hmac(k, utf8.encode('chave')), ''));
    codigo = _novoCodigo();
    aoMudar();
    return {'ok': true, 'prova': certa};
  }
}

/// Um telemóvel com a app à espera, nesta rede.
class Achado {
  Achado(this.id, this.nome, this.onde, this.publica, this.sal, this.serve);
  final String id, nome, onde, publica, sal;

  /// As duas apps entendem-se: a mesma maneira de falar e os mesmos dados.
  final bool serve;
}

/// Porque é que o telemóvel não atendeu, dito a quem está à frente do PC. [meus] são os endereços do PC.
String porqueNao(Object erro, String onde, List<String> meus) {
  String rede(String s) => s.substring(0, s.lastIndexOf('.') + 1);
  final r = onde.trim().split(':').first, x = '$erro'.toLowerCase(), codigo = erro is SocketException ? erro.osError?.errorCode : null;
  if (meus.isEmpty) return 'Este PC não está ligado a nenhuma rede de casa.';
  if (!meus.any((m) => rede(m) == rede(r)) && r != '127.0.0.1') {
    return 'O PC está noutra rede: o endereço dele é ${meus.first} e o do telemóvel $r. Liga os dois ao mesmo Wi-Fi.';
  }
  if (codigo == 111 || codigo == 10061 || codigo == 1225 || x.contains('refused')) return 'O telemóvel está na rede, mas a Pinstalgia não está à espera. Abre lá Sincronizar com o PC.';
  if (erro is FormatException) return 'Nesse endereço está outra coisa, e não a Pinstalgia.';
  return 'O telemóvel não respondeu. Desliga e volta a ligar o Wi-Fi dele, e desliga a VPN se tiveres alguma.';
}

/// O PC: procura o telemóvel, pede o que ele tem e conduz tudo.
class Emissor {
  Emissor(this.loja, {this.porta = portaDaApp, this.pausa = const Duration(seconds: 30)});
  final Loja loja;
  final int porta;

  /// Quanto se espera por uma resposta.
  final Duration pausa;
  final _c = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..idleTimeout = const Duration(seconds: 20)
    ..findProxy = (_) => 'DIRECT';
  Achado? _quem;
  Par? _par;
  int _n = 0;
  bool parou = false;

  /// O que impediu a última tentativa de [ver].
  Object? porque;

  void fechar() {
    parou = true;
    _c.close(force: true);
  }

  /// Vê se há uma Pinstalgia a atender neste endereço.
  Future<Achado?> ver(String onde, {Duration espera = const Duration(seconds: 4)}) async {
    final p = onde.trim().split(':'), maquina = p.first, porta = p.length > 1 ? int.tryParse(p[1]) ?? this.porta : this.porta;
    porque = null;
    if (InternetAddress.tryParse(maquina)?.type != InternetAddressType.IPv4) return null;
    try {
      final q = await _c.openUrl('GET', Uri(scheme: 'http', host: maquina, port: porta, path: '/pinstalgia')).timeout(espera);
      final r = await q.close().timeout(espera), j = jsonDecode(utf8.decode(await _corpo(r, 5000).timeout(espera)));
      if (j is! Map || j['app'] != 'pinstalgia') throw const FormatException('outra app');
      return Achado('${j['id']}', '${j['nome']}', '$maquina:$porta', '${j['publica']}', '${j['sal']}', j['protocolo'] == _protocolo && j['dados'] == versaoDosDados);
    } catch (e) {
      porque = e;
      return null;
    }
  }

  /// Bate à porta de todos os endereços da rede, a começar pelos últimos conhecidos. Só o PC pergunta, por isso a firewall do Windows
  /// não se mete no meio.
  Future<List<Achado>> procurar({List<String>? redes}) async {
    final r = <String, Achado>{};
    for (final p in loja.pares.values) {
      if (p.onde.isEmpty) continue;
      if (await ver(p.onde, espera: const Duration(milliseconds: 1500)) case final a?) return [a];
    }
    final meus = redes ?? await meusEnderecos(), todos = <String>{};
    for (final m in meus.take(4)) {
      final b = m.substring(0, m.lastIndexOf('.'));
      todos.addAll([for (var i = 1; i < 255; i++) '$b.$i']);
    }
    todos.removeAll(meus);
    final fila = todos.toList();
    var i = 0;
    Future<void> um() async {
      while (i < fila.length && !parou) {
        final onde = fila[i++];
        try {
          (await Socket.connect(onde, porta, timeout: const Duration(milliseconds: 900))).destroy();
        } catch (_) {
          continue;
        }
        if (await ver(onde) case final a?) r[a.id] = a;
      }
    }

    await Future.wait([for (var k = 0; k < 80; k++) um()]);
    return r.values.toList();
  }

  /// Já se conhecem de outra vez?
  bool conhece(Achado a) => loja.pares.containsKey(a.id);

  /// A primeira vez, com o código que o telemóvel mostra. Falso se não é esse.
  Future<bool> ligar(Achado a, String codigo, String meuNome) async {
    final q = await ver(a.onde) ?? (throw const ErroDeLigacao('O telemóvel deixou de responder.'));
    final eu = Combinar(), k = eu.com(q.publica);
    if (k == null) return false;
    try {
      final p = Uri.parse('http://${q.onde}/ligar'), r = await _c.postUrl(p).timeout(pausa);
      r.add(utf8.encode(jsonEncode({'id': loja.id, 'nome': meuNome, 'publica': eu.publica, 'prova': prova(k, 'pc|$codigo|${q.sal}')})));
      final j = jsonDecode(utf8.decode(await _corpo(await r.close().timeout(pausa), 5000)));
      if (j is! Map || j['ok'] != true || !iguais('${j['prova']}', prova(k, 'telemovel|$codigo|${q.sal}'))) return false;
    } on Exception {
      throw const ErroDeLigacao('O telemóvel deixou de responder.');
    }
    await loja.juntarPar(Par(q.id, q.nome, hmac(k, utf8.encode('chave')), q.onde));
    return true;
  }

  Future<Uint8List> _pede(String que, String caminho, {List<int> corpo = const [], Duration? espera, int maximo = 120000000}) async {
    final a = _quem!, p = _par!;
    // Cresce sempre, mesmo que a app se tenha fechado entretanto.
    _n = max(_n + 1, DateTime.now().microsecondsSinceEpoch);
    final int estado;
    final Uint8List b;
    final String assinatura;
    try {
      final q = await _c.openUrl(que, Uri.parse('http://${a.onde}$caminho')).timeout(pausa);
      q.headers
        ..set('x-id', loja.id)
        ..set('x-n', '$_n')
        ..set('x-prova', _assina(p.chave, a.sal, '$_n', que, caminho, corpo));
      q.contentLength = corpo.length;
      q.add(corpo);
      final r = await q.close().timeout(espera ?? pausa);
      b = await _corpo(r, maximo).timeout(espera ?? pausa);
      estado = r.statusCode;
      assinatura = r.headers.value('x-prova') ?? '';
    } on Exception {
      throw const ErroDeLigacao('A ligação caiu');
    }
    if (estado == 401) throw const ErroDeLigacao('O telemóvel já não conhece este PC.', codigo: true);
    if (!iguais(assinatura, prova(p.chave, 'r|${a.sal}|$_n|$estado|${emHexa(sha256(b))}'))) throw const ErroDeLigacao('A ligação caiu');
    if (estado == 200) return b;
    throw switch ('${(jsonDecode(utf8.decode(b)) as Map)['erro']}') {
      'mudou' => const ErroDeLigacao('Mexeste numa viagem no telemóvel. Faz o resumo outra vez.'),
      'versao' => const ErroDeLigacao('As duas apps não têm a mesma versão. Atualiza as duas.'),
      'gravar' => const ErroDeLigacao('O telemóvel não conseguiu gravar. Vê se tem espaço livre.'),
      _ => const ErroDeLigacao('A ligação caiu'),
    };
  }

  Future<Map> _diz(String caminho, [Object? o, Duration? espera]) async =>
      jsonDecode(utf8.decode(await _pede('POST', caminho, corpo: o == null ? const [] : utf8.encode(jsonEncode(o)), espera: espera))) as Map;

  /// Pergunta ao telemóvel o que tem e compara com o que há aqui.
  Future<Plano> resumo(Achado a) async {
    if (!a.serve) throw const ErroDeLigacao('As duas apps não têm a mesma versão. Atualiza as duas.');
    _quem = await ver(a.onde) ?? (throw const ErroDeLigacao('O telemóvel deixou de responder.'));
    final p = loja.pares[_quem!.id];
    if (p == null) throw const ErroDeLigacao('Falta o código.', codigo: true);
    _par = p;
    final Estado dele;
    try {
      final b = await _pede('POST', '/estado', espera: const Duration(seconds: 60));
      dele = Estado.ler(jsonDecode(utf8.decode(b)));
    } on FormatException {
      throw const ErroDeLigacao('As duas apps não têm a mesma versão. Atualiza as duas.');
    }
    if (p.onde != _quem!.onde || p.nome != _quem!.nome) await loja.juntarPar(Par(p.id, _quem!.nome, p.chave, _quem!.onde));
    return Plano(await loja.estado(), dele, await loja.base(p.id, dele.desfeita));
  }

  Future<void> adeus() async {
    if (_par != null) await _diz('/adeus').then((_) {}, onError: (Object _) {});
  }

  /// Está tudo igual: só se toma nota.
  Future<void> igual(Plano p) async {
    await loja.guardaBase(_par!.id, emHexa(acaso(8)), p.resolver().base, p.base);
    await _diz('/igual').then((_) => null, onError: (Object _) => null);
  }

  /// Passa as fotos que faltam, manda o telemóvel gravar e grava aqui. [aoPassar] recebe as fotos feitas, o total e os bytes de cada conta.
  Future<void> sincronizar(Plano p, Acordo o, Map<String, Object?> resumo, void Function(int, int, int, int) aoPassar, void Function() aoGravar) async {
    final sessao = emHexa(acaso(8));
    final semEstas = <String>{};
    List<(String, int)> faltam(Ordem o, Estado para, Estado de) => [
          for (final f in o.fotos)
            if (!para.fotos.containsKey(f))
              if (de.fotos[f] case final n?) ...[if (para.chegadas[f] != n) (f, n)] else () {
                semEstas.add(f);
                return ('', 0);
              }()
        ]..removeWhere((x) => x.$1.isEmpty);
    final recebo = faltam(o.pc, p.pc, p.telemovel), envio = faltam(o.telemovel, p.telemovel, p.pc);
    final total = recebo.length + envio.length, bytes = [for (final x in [...recebo, ...envio]) x.$2].fold(0, (a, b) => a + b);
    var feitas = 0, passados = 0;
    aoPassar(0, total, 0, bytes);
    await _diz('/passa', {'recebe': envio.length, 'envia': recebo.length});
    for (final (f, n) in recebo) {
      if (parou) throw const ErroDeLigacao('Paraste a sincronização');
      final b = await _pede('GET', '/foto/$f', maximo: 60000000);
      if (b.length != n) throw const ErroDeLigacao('A ligação caiu');
      await loja.chega(f, b);
      aoPassar(++feitas, total, passados += n, bytes);
    }
    for (final (f, n) in envio) {
      if (parou) throw const ErroDeLigacao('Paraste a sincronização');
      final b = await loja.foto(f);
      if (b == null) throw const ErroDeLigacao('Uma foto deste PC já não está cá. Faz o resumo outra vez.');
      await _pede('PUT', '/foto/$f', corpo: b);
      aoPassar(++feitas, total, passados += n, bytes);
    }
    if (parou) throw const ErroDeLigacao('Paraste a sincronização');
    aoGravar();
    await _diz('/preparar', {'sessao': sessao, 'ordem': o.telemovel.paraJson(), 'marca': p.telemovel.marca, 'semEstas': [...semEstas], 'resumo': resumo}, const Duration(seconds: 60));
    // Antes de o telemóvel gravar, vê-se se aqui também se pode: assim quase nunca fica um lado feito e o outro não.
    if ((await loja.estado()).marca != p.pc.marca) throw const ErroDeLigacao('Mexeste numa viagem neste PC. Faz o resumo outra vez.');
    for (final f in o.pc.fotos) {
      if (!await loja.temFoto(f) && !semEstas.contains(f)) throw const ErroDeLigacao('A ligação caiu');
    }
    try {
      await _diz('/aplicar', {'sessao': sessao}, const Duration(minutes: 3));
    } on ErroDeLigacao {
      // Pode só ter-se perdido a resposta. Pergunta-se outra vez antes de desistir.
      try {
        await Future<void>.delayed(const Duration(seconds: 2));
        await _diz('/aplicar', {'sessao': sessao}, const Duration(minutes: 3));
      } on ErroDeLigacao catch (e) {
        throw ErroDeLigacao(e.texto, podeTerMudado: e.texto == 'A ligação caiu');
      }
    }
    try {
      await loja.aplicar(o.pc, sessao, p.pc.marca);
    } on Exception {
      throw const ErroDeLigacao('Este PC não conseguiu gravar. Vê se há espaço livre.', podeTerMudado: true);
    }
    await loja.guardaBase(_par!.id, sessao, o.base, p.base);
    await loja.limpar();
    await _diz('/fim').then((_) => null, onError: (Object _) => null);
  }
}
