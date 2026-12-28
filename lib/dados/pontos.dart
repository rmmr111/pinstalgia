import 'modelos.dart';

/// Separa os pontos: num plano, o que se quer ver e o que é opcional; numa memória, o que se viu e o que ficou.
List<(String, List<Ponto>)> gruposDePontos(Viagem v, Iterable<Ponto> pontos) {
  if (!v.memoria()) {
    return [
      ('A ver', [for (final p in pontos) if (!p.opcional) p]),
      ('Se der tempo', [for (final p in pontos) if (p.opcional) p]),
    ].where((g) => g.$2.isNotEmpty).toList();
  }
  final fora = [for (final p in pontos) if (ficouPorVer(v, p)) p];
  if (fora.isEmpty) return [('', pontos.toList())];
  return [
    ('Vistos', [for (final p in pontos) if (!fora.contains(p)) p]),
    ('Ficou para a próxima', fora),
  ].where((g) => g.$2.isNotEmpty).toList();
}

/// Sem resposta, só conta como falhado se a viagem foi planeada e se marcaram outros como vistos.
bool ficouPorVer(Viagem v, Ponto p) => p.visto == false || p.visto == null && !v.feita && v.pontos.any((q) => q.visto ?? false);

/// A viagem está a acontecer.
bool aDecorrer(Viagem v, [DateTime? agora]) => !v.memoria() && v.comecou(agora) && !v.passou(agora);

/// Já se pode escrever o que se viveu: aconteceu, ou começou e ainda ninguém o confirmou.
bool viveu(Viagem v, [DateTime? agora]) => v.memoria() || v.comecou(agora);

/// Falta a pessoa dizer se aconteceu mesmo.
bool porConfirmar(Viagem v, [DateTime? agora]) => !v.exemplo && !v.memoria() && v.comecou(agora);
