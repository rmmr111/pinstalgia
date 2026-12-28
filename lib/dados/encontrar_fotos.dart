import 'dart:io';
import 'dart:typed_data';

import 'modelos.dart';

/// O que se guarda de cada foto na cópia leve, para a voltar a encontrar: a hora e uma impressão da imagem.
typedef Procurada = ({String nome, DateTime? quando, String retrato});

/// A Galeria, vista por quem procura uma foto.
abstract interface class GaleriaDeOrigem {
  /// O número e a data de cada foto, ou nulo se a pessoa não deu acesso.
  Future<List<(int, DateTime)>?> todas();

  /// A impressão de cada uma, igual à que se guardou.
  Future<List<String?>> retratos(List<int> ids);

  /// Põe na app, mais leves, as fotos destes números. Devolve as que conseguiu.
  Future<Set<int>> trazer(Map<int, File> para);
}

/// Em quantos dos 64 pontos duas impressões não concordam.
int diferenca(String a, String b) {
  if (a.length != 16 || b.length != 16) return 64;
  var n = 0;
  for (var i = 0; i < 16; i += 4) {
    final x = int.tryParse(a.substring(i, i + 4), radix: 16), y = int.tryParse(b.substring(i, i + 4), radix: 16);
    if (x == null || y == null) return 64;
    for (var d = x ^ y; d > 0; d >>= 1) {
      n += d & 1;
    }
  }
  return n;
}

/// As fotos destas viagens que já não estão na app, com o que a cópia sabe delas.
List<Procurada> porEncontrar(Iterable<Viagem> viagens, Map<String, String> retratos, bool Function(String) ja) {
  final o = <String, Procurada>{};
  for (final v in viagens) {
    for (final p in v.paragens) {
      for (final f in p.fotos) {
        final r = retratos[f];
        if (r == null || ja(f)) continue;
        o[f] = (nome: f, quando: p.tiradas[f]?.quando, retrato: r);
      }
    }
  }
  return [...o.values];
}

/// Procura cada foto na Galeria pela hora e confirma pela imagem. Devolve o número de cada uma.
/// A hora do telemóvel pode estar noutro fuso: aceita-se um desvio certo, de quartos de hora.
Future<Map<String, int>> encontrar(List<Procurada> l, List<(int, DateTime)> galeria, Future<List<String?>> Function(List<int>) retratosDe) async {
  final o = <String, int>{}, usadas = <int>{}, vistos = <int, String?>{};
  final g = [...galeria]..sort((a, b) => a.$2.compareTo(b.$2));
  // Como se fosse tudo no mesmo fuso, para as mudanças de hora não atrapalharem.
  int minuto(DateTime d) => DateTime.utc(d.year, d.month, d.day, d.hour, d.minute).millisecondsSinceEpoch ~/ 60000;
  final m = [for (final x in g) minuto(x.$2)];
  int desde(int q) {
    var a = 0, b = m.length;
    while (a < b) {
      final c = (a + b) >> 1;
      m[c] < q ? a = c + 1 : b = c;
    }
    return a;
  }

  Future<void> volta(int janela, bool Function(int) serve, int ate) async {
    final pares = <(Procurada, int)>[], pedir = <int>{};
    for (final p in l) {
      if (o.containsKey(p.nome) || p.quando == null) continue;
      final q = minuto(p.quando!);
      for (var i = desde(q - janela); i < m.length && m[i] <= q + janela; i++) {
        if (usadas.contains(g[i].$1) || !serve((m[i] - q).abs())) continue;
        pares.add((p, g[i].$1));
        if (!vistos.containsKey(g[i].$1)) pedir.add(g[i].$1);
      }
    }
    if (pedir.isNotEmpty) {
      final ids = [...pedir], r = await retratosDe(ids);
      for (final (i, id) in ids.indexed) {
        vistos[id] = i < r.length ? r[i] : null;
      }
    }
    // Primeiro as mais parecidas, para duas fotos seguidas não se trocarem.
    final certas = [
      for (final (p, id) in pares)
        if (diferenca(p.retrato, vistos[id] ?? '') case final d when d <= ate) (d, p.nome, id)
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, nome, id) in certas) {
      if (o.containsKey(nome) || !usadas.add(id)) continue;
      o[nome] = id;
    }
  }

  await volta(1, (_) => true, 12);
  await volta(15 * 60, (d) => d > 1 && (d % 15 <= 1 || d % 15 == 14), 9);
  // As que perderam a data ao mudar de telemóvel ficam com outra hora do mesmo dia.
  await volta(15 * 60, (_) => true, 5);
  return o;
}

/// A impressão de uma imagem, igual à que o Android faz: em 64 pontos, se a luz sobe ou desce para a direita.
String retratoDe(Uint8List rgba, int w, int h) {
  final soma = List.filled(72, 0), quantos = List.filled(72, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = (y * w + x) * 4, k = (y * 8 ~/ h) * 9 + x * 9 ~/ w;
      soma[k] += 299 * rgba[p] + 587 * rgba[p + 1] + 114 * rgba[p + 2];
      quantos[k]++;
    }
  }
  int luz(int k) => soma[k] ~/ (quantos[k] == 0 ? 1 : quantos[k]);
  return [
    for (var l = 0; l < 8; l++)
      for (var x = 0; x < 8; x += 4) [for (var i = x; i < x + 4; i++) luz(l * 9 + i) < luz(l * 9 + i + 1) ? 1 : 0].fold(0, (a, b) => a * 2 + b).toRadixString(16)
  ].join();
}
