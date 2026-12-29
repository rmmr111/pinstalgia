import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

/// As janelas de abrir e guardar do Windows, chamadas diretamente ao sistema, sem mais pacotes.
/// Cada uma corre à parte, para a app continuar a desenhar-se enquanto a pessoa escolhe.
class Janelas {
  /// A janela da app, para a de escolher ficar por cima dela.
  static int _dona() => DynamicLibrary.open('user32.dll').lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow')();

  /// Um ou vários ficheiros. [tipos] são pares de nome e filtro, como ('Fotografias', '*.jpg;*.png').
  static Future<List<String>> abrir(String titulo, List<(String, String)> tipos, {bool varios = false}) {
    final dona = _dona();
    return Isolate.run(() => _ficheiro('GetOpenFileNameW', dona, titulo, '', tipos, _existe | (varios ? _muitos : 0)));
  }

  static Future<String?> guardar(String titulo, String nome) {
    final dona = _dona(), p = nome.lastIndexOf('.'), fim = p > 0 ? nome.substring(p + 1) : '';
    return Isolate.run(() {
      final l = _ficheiro('GetSaveFileNameW', dona, titulo, nome, [if (fim.isNotEmpty) (fim.toUpperCase(), '*.$fim'), ('Todos os ficheiros', '*.*')], _pergunta, fim);
      return l.isEmpty ? null : l.first;
    });
  }

  static Future<String?> pasta(String titulo) {
    final dona = _dona();
    return Isolate.run(() => _pasta(dona, titulo));
  }

  /// Abre com o programa que a pessoa costuma usar.
  static bool ver(String caminho) {
    final m = _Memoria();
    try {
      final f = DynamicLibrary.open('shell32.dll').lookupFunction<
          IntPtr Function(IntPtr, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Int32),
          int Function(int, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, int)>('ShellExecuteW');
      return f(0, m.texto('open'), m.texto(caminho), nullptr, nullptr, 1) > 32;
    } finally {
      m.larga();
    }
  }

  /// O nome por cima da janela.
  static Future<void> titulo(String s) => Isolate.run(() => _comJanela((j) => j.titulo(s)));

  /// Traz para a frente a janela de outra Pinstalgia já aberta.
  static Future<void> trazer(String titulo, [String classe = _classe]) => Isolate.run(() => _trazer(titulo, classe));

  /// A janela passa a tapar o ecrã onde está, sem barras. Devolve o que é preciso para a repor, ou nulo se não a encontrou.
  static Future<List<int>?> encher([String classe = _classe]) => Isolate.run(() => _comJanela((j) => j.enche(), classe));

  /// Volta a ficar como estava antes de [encher].
  static Future<void> repor(List<int> antes, [String classe = _classe]) => Isolate.run(() => _comJanela((j) => j.repoe(antes), classe));
}

const _existe = 0x1000 | 0x800, _muitos = 0x200, _pergunta = 0x2 | 0x800, _sempre = 0x80000 | 0x8 | 0x4;

/// Memória pedida ao Windows, que se devolve toda no fim.
class _Memoria {
  static final _ole = DynamicLibrary.open('ole32.dll');
  static final _pede = _ole.lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('CoTaskMemAlloc');
  static final devolve = _ole.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CoTaskMemFree');
  final _tudo = <Pointer<Void>>[];

  Pointer<Void> bytes(int n) {
    final p = _pede(n);
    if (p == nullptr) throw StateError('sem memória');
    p.cast<Uint8>().asTypedList(n).fillRange(0, n, 0);
    _tudo.add(p);
    return p;
  }

  Pointer<Void> texto(String s, [int? lugares]) {
    final u = s.codeUnits, n = lugares ?? u.length + 2, p = bytes(n * 2);
    p.cast<Uint16>().asTypedList(n).setRange(0, u.length, u);
    return p;
  }

  void larga() {
    _tudo.forEach(devolve);
    _tudo.clear();
  }
}

/// Lê textos seguidos, separados por um zero, até dois zeros.
List<String> _textos(Uint16List l) {
  final o = <String>[];
  for (var i = 0; i < l.length;) {
    var f = i;
    while (f < l.length && l[f] != 0) {
      f++;
    }
    if (f == i) break;
    o.add(String.fromCharCodes(l, i, f));
    i = f + 1;
  }
  return o;
}

/// OPENFILENAMEW, em 64 bits. Os números são o lugar de cada campo.
List<String> _ficheiro(String funcao, int dona, String titulo, String nome, List<(String, String)> tipos, int modo, [String fim = '']) {
  const lugares = 1 << 16;
  final m = _Memoria();
  try {
    final o = m.bytes(152), b = ByteData.sublistView(o.cast<Uint8>().asTypedList(152));
    final caminho = m.texto(nome, lugares);
    void p(int onde, Pointer<Void> q) => b.setUint64(onde, q.address, Endian.little);
    b
      ..setUint32(0, 152, Endian.little)
      ..setUint64(8, dona, Endian.little)
      ..setUint32(44, 1, Endian.little)
      ..setUint32(56, lugares, Endian.little)
      ..setUint32(96, modo | _sempre, Endian.little);
    p(24, m.texto('${[for (final (n, f) in tipos) '$n\u0000$f'].join('\u0000')}\u0000'));
    p(48, caminho);
    p(88, m.texto(titulo));
    if (fim.isNotEmpty) p(104, m.texto(fim));
    final f = DynamicLibrary.open('comdlg32.dll').lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(funcao);
    if (f(o) == 0) {
      final erro = DynamicLibrary.open('comdlg32.dll').lookupFunction<Uint32 Function(), int Function()>('CommDlgExtendedError')();
      if (erro != 0) throw StateError('janela: $erro');
      return const [];
    }
    final l = _textos(caminho.cast<Uint16>().asTypedList(lugares));
    // Com vários, o primeiro é a pasta e os outros são os nomes.
    return l.length < 2 ? l : [for (final n in l.skip(1)) l.first.endsWith(r'\') ? '${l.first}$n' : '${l.first}\\$n'];
  } finally {
    m.larga();
  }
}

/// Um identificador do Windows, como o escrevem os manuais.
Uint8List _guid(String s) {
  final h = s.replaceAll('-', ''), b = [for (var i = 0; i < 32; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
  return Uint8List.fromList([b[3], b[2], b[1], b[0], b[5], b[4], b[7], b[6], ...b.skip(8)]);
}

/// A função número [n] de um objeto do Windows.
Pointer<Void> _da(Pointer<Void> objeto, int n) => Pointer<Void>.fromAddress(Pointer<Uint64>.fromAddress(objeto.cast<Uint64>().value)[n]);

typedef _Num = int Function(Pointer<Void>, int);
typedef _Pon = int Function(Pointer<Void>, Pointer<Void>);

/// IFileOpenDialog, a janela de escolher pastas.
String? _pasta(int dona, String titulo) {
  final ole = DynamicLibrary.open('ole32.dll'), m = _Memoria();
  final abriu = ole.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>('CoInitializeEx')(nullptr, 2 | 4) >= 0;
  Pointer<Void> janela = nullptr, item = nullptr;
  void larga(Pointer<Void> o) {
    if (o != nullptr) _da(o, 2).cast<NativeFunction<Uint32 Function(Pointer<Void>)>>().asFunction<int Function(Pointer<Void>)>()(o);
  }

  Pointer<Void> guid(String s) {
    final p = m.bytes(16);
    p.cast<Uint8>().asTypedList(16).setAll(0, _guid(s));
    return p;
  }

  _Num num(Pointer<Void> o, int n) => _da(o, n).cast<NativeFunction<Int32 Function(Pointer<Void>, Uint32)>>().asFunction();
  _Pon pon(Pointer<Void> o, int n) => _da(o, n).cast<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Void>)>>().asFunction();
  try {
    final sai = m.bytes(8), cria = ole.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Void>, Uint32, Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>, int, Pointer<Void>, Pointer<Void>)>('CoCreateInstance');
    final r = cria(guid('DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7'), nullptr, 1, guid('D57C7288-D4AD-4768-BE02-9D969532D960'), sai);
    if (r < 0) throw StateError('pasta: $r');
    janela = Pointer<Void>.fromAddress(sai.cast<Uint64>().value);
    // Só pastas, e das que existem mesmo no disco.
    num(janela, 9)(janela, 0x20 | 0x40 | 0x800 | 0x8);
    pon(janela, 17)(janela, m.texto(titulo));
    final mostra = _da(janela, 3).cast<NativeFunction<Int32 Function(Pointer<Void>, IntPtr)>>().asFunction<_Num>();
    if (mostra(janela, dona) < 0) return null;
    if (pon(janela, 20)(janela, sai) < 0) return null;
    item = Pointer<Void>.fromAddress(sai.cast<Uint64>().value);
    final nome = _da(item, 5).cast<NativeFunction<Int32 Function(Pointer<Void>, Uint32, Pointer<Void>)>>().asFunction<int Function(Pointer<Void>, int, Pointer<Void>)>();
    if (nome(item, 0x80058000, sai) < 0) return null;
    final texto = Pointer<Uint16>.fromAddress(sai.cast<Uint64>().value);
    var n = 0;
    while (texto[n] != 0) {
      n++;
    }
    final s = String.fromCharCodes(texto.asTypedList(n));
    _Memoria.devolve(texto.cast());
    return s;
  } finally {
    larga(item);
    larga(janela);
    m.larga();
    if (abriu) ole.lookupFunction<Void Function(), void Function()>('CoUninitialize')();
  }
}

/// O nome que o Flutter dá à classe da sua janela.
const _classe = 'FLUTTER_RUNNER_WIN32_WINDOW';

/// Procura a janela deste programa. Estas ordens vêm de outra linha de execução: a da app tem de ficar livre para lhes responder.
T? _comJanela<T>(T Function(_Janela) f, [String classe = _classe]) {
  final u = DynamicLibrary.open('user32.dll'), m = _Memoria();
  try {
    final procura = u.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Void>, Pointer<Void>), int Function(int, int, Pointer<Void>, Pointer<Void>)>('FindWindowExW');
    final de = u.lookupFunction<Uint32 Function(IntPtr, Pointer<Void>), int Function(int, Pointer<Void>)>('GetWindowThreadProcessId');
    final eu = DynamicLibrary.open('kernel32.dll').lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId')();
    final nome = m.texto(classe), quem = m.bytes(4);
    var j = 0;
    while ((j = procura(0, j, nome, nullptr)) != 0) {
      de(j, quem);
      if (quem.cast<Uint32>().value == eu) return f(_Janela(u, m, j));
    }
    return null;
  } finally {
    m.larga();
  }
}

bool _trazer(String titulo, String classe) {
  final u = DynamicLibrary.open('user32.dll'), m = _Memoria();
  try {
    final procura = u.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Void>, Pointer<Void>), int Function(int, int, Pointer<Void>, Pointer<Void>)>('FindWindowExW');
    final de = u.lookupFunction<Uint32 Function(IntPtr, Pointer<Void>), int Function(int, Pointer<Void>)>('GetWindowThreadProcessId');
    final minima = u.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
    final eu = DynamicLibrary.open('kernel32.dll').lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId')();
    final nome = m.texto(classe), letra = m.texto(titulo), quem = m.bytes(4);
    var j = 0;
    while ((j = procura(0, j, nome, letra)) != 0) {
      de(j, quem);
      if (quem.cast<Uint32>().value == eu) continue;
      if (minima(j) != 0) u.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow')(j, 9);
      return u.lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetForegroundWindow')(j) != 0;
    }
    return false;
  } finally {
    m.larga();
  }
}

class _Janela {
  _Janela(this._u, this._m, this._j);
  final DynamicLibrary _u;
  final _Memoria _m;
  final int _j;

  late final _estilo = _u.lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>('GetWindowLongPtrW');
  late final _poeEstilo = _u.lookupFunction<IntPtr Function(IntPtr, Int32, IntPtr), int Function(int, int, int)>('SetWindowLongPtrW');
  late final _poe = _u.lookupFunction<Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int)>('SetWindowPos');
  int _comBytes(String funcao, Pointer<Void> p, [int? de]) =>
      _u.lookupFunction<Int32 Function(IntPtr, Pointer<Void>), int Function(int, Pointer<Void>)>(funcao)(de ?? _j, p);

  /// O número do estilo, a moldura com título e botões, se está maximizada, e "a moldura mudou".
  static const _oEstilo = -16, _moldura = 0x00CF0000, _maxima = 0x01000000, _mudou = 0x20 | 0x200;

  void titulo(String s) => _comBytes('SetWindowTextW', _m.texto(s));

  List<int> enche() {
    final estilo = _estilo(_j, _oEstilo);
    // WINDOWPLACEMENT: onde estava e se estava maximizada.
    final onde = _m.bytes(44);
    onde.cast<Uint32>().value = 44;
    _comBytes('GetWindowPlacement', onde);
    // MONITORINFO: a medida do ecrã começa no quinto byte.
    final ecra = _m.bytes(40);
    ecra.cast<Uint32>().value = 40;
    final qual = _u.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow')(_j, 2);
    if (_comBytes('GetMonitorInfoW', ecra, qual) == 0) throw StateError('ecrã');
    final r = ecra.cast<Int32>();
    _poeEstilo(_j, _oEstilo, estilo & ~_moldura & ~_maxima);
    _poe(_j, 0, r[1], r[2], r[3] - r[1], r[4] - r[2], _mudou);
    return [estilo, ...onde.cast<Uint8>().asTypedList(44)];
  }

  void repoe(List<int> antes) {
    _poeEstilo(_j, _oEstilo, antes.first & ~_maxima);
    final onde = _m.bytes(44);
    onde.cast<Uint8>().asTypedList(44).setAll(0, antes.skip(1));
    // Primeiro no tamanho normal, e só depois maximizada, se o estava.
    onde.cast<Uint32>()[2] = 1;
    _comBytes('SetWindowPlacement', onde);
    // Sem mexer no lugar, no tamanho nem na ordem.
    _poe(_j, 0, 0, 0, 0, 0, _mudou | 1 | 2 | 4);
    if (antes.first & _maxima != 0) _u.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow')(_j, 3);
  }
}
