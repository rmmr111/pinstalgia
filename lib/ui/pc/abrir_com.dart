import 'dart:async';
import 'dart:io';

import '../../dados/pasta_no_disco.dart' show nomeDoCaminho;

/// Duplo clique num ficheiro, no Windows: arranca o programa com o caminho do ficheiro.
/// Se a app já está aberta, a segunda entrega-lhe o ficheiro e fecha-se, para não haver duas a mexer nas mesmas viagens.
class AbrirCom {
  AbrirCom(Directory temporaria) : _pasta = Directory('${temporaria.path}/pinstalgia_abrir');
  final Directory _pasta;
  RandomAccessFile? _dono;
  Timer? _relogio;

  /// O primeiro ficheiro dos que vieram com o arranque, se existir.
  static File? doArranque(List<String> args) => [for (final a in args) if (!a.startsWith('-')) File(a)].where((f) => f.existsSync()).firstOrNull;

  /// Fica como a app que está aberta. Falso se já houver outra. Ao fechar, mesmo de repente, o sistema larga a vez.
  Future<bool> souAPrimeira() async {
    // Tem de se usar o ficheiro de vez em quando: sem uso, a app compilada fechava-o sozinha e perdia o lugar.
    if (_dono case final d?) {
      try {
        await d.position();
        return true;
      } catch (_) {
        _dono = null;
      }
    }
    RandomAccessFile? f;
    try {
      await _pasta.create(recursive: true);
      f = await File('${_pasta.path}/aberta').open(mode: FileMode.append);
      await f.lock(FileLock.exclusive);
      _dono = f;
      return true;
    } catch (_) {
      await f?.close();
      return false;
    }
  }

  /// Deixa uma cópia do ficheiro para a app que está aberta. Só ganha o nome certo depois de inteira.
  Future<File> entregar(File f) async {
    await _pasta.create(recursive: true);
    final n = DateTime.now().microsecondsSinceEpoch, nome = nomeDoCaminho(f.path);
    final p = await f.copy('${_pasta.path}/$n.parte');
    return p.rename('${_pasta.path}/$n-$nome.abrir');
  }

  /// Se a app que estava aberta ficou com o ficheiro. Se não respondeu, retira-o de lá, para o abrir quem o entregou.
  Future<bool> foiRecebido(File entregue, {Duration ate = const Duration(seconds: 4)}) async {
    final fim = DateTime.now().add(ate);
    while (DateTime.now().isBefore(fim)) {
      if (!await entregue.exists()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    try {
      await entregue.delete();
      return false;
    } catch (_) {
      // Foi levado neste instante.
      return !await entregue.exists();
    }
  }

  /// Repara nos ficheiros entregues, um de cada vez. O que recebe fica com a cópia e apaga-a.
  /// Se a app que estava à frente fechou entretanto, esta fica com o lugar dela.
  void esperar(void Function(File, String) aoChegar, {Duration cada = const Duration(milliseconds: 700)}) {
    // O que ficou de outro dia já ninguém o espera. Vê-se pela hora da entrega: a data do ficheiro é a de quem o fez.
    final antes = DateTime.now().subtract(const Duration(minutes: 2)).microsecondsSinceEpoch;
    if (_dono != null && _pasta.existsSync()) {
      for (final f in _pasta.listSync()) {
        final n = int.tryParse(RegExp(r'^\d+').stringMatch(nomeDoCaminho(f.path)) ?? '');
        if (f is File && n != null && n < antes) _apaga(f);
      }
    }
    var ocupado = false;
    _relogio = Timer.periodic(cada, (_) async {
      if (ocupado) return;
      ocupado = true;
      try {
        if (!await souAPrimeira()) return;
        final f = _chegados().firstOrNull;
        if (f == null) return;
        final nome = nomeDoCaminho(f.path).replaceFirst(RegExp(r'^\d+-'), '').replaceFirst(RegExp(r'\.abrir$'), '');
        aoChegar(await f.rename('${_pasta.path}/${DateTime.now().microsecondsSinceEpoch}.aberto'), nome);
      } catch (_) {
        // Ainda a ser escrito, ou a pasta foi limpa: fica para a próxima volta.
      } finally {
        ocupado = false;
      }
    });
  }

  List<File> _chegados() => _pasta.existsSync() ? ([for (final f in _pasta.listSync()) if (f is File && f.path.endsWith('.abrir')) f]..sort((a, b) => a.path.compareTo(b.path))) : const [];

  static void _apaga(File f) {
    try {
      f.deleteSync();
    } catch (_) {}
  }

  Future<void> fechar() async {
    _relogio?.cancel();
    await _dono?.close();
    _dono = null;
  }
}
