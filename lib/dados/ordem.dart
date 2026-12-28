import 'marcar.dart';
import 'modelos.dart';

/// Como a entrada arruma as viagens. O exemplo fica sempre de fora.
class Ordem {
  Ordem._(this.destaque, this.legenda, this.planeadas, this.memorias);
  final Viagem? destaque;

  /// Porque é que esta viagem está em destaque.
  final String legenda;

  /// Da mais próxima para a mais distante.
  final List<Viagem> planeadas;

  /// Por ano, da mais recente para a mais antiga.
  final List<(int, List<Viagem>)> memorias;

  static Ordem de(Iterable<Viagem> todas, [DateTime? quando]) {
    final agora = quando ?? DateTime.now(), l = todas.where((v) => !v.exemplo).toList();
    DateTime fim(Viagem v) => v.data(v.dias.length - 1);
    final planos = l.where((v) => !v.memoria()).toList()..sort((a, b) => a.inicio.compareTo(b.inicio));
    final mems = l.where((v) => v.memoria()).toList()
      ..sort((a, b) => fim(b) != fim(a) ? fim(b).compareTo(fim(a)) : b.inicio.compareTo(a.inicio));
    final aqui = viagemDeHoje(l, agora), d = aqui ?? planos.where((v) => !v.passou(agora)).firstOrNull ?? mems.firstOrNull ?? planos.firstOrNull;
    final legenda = d == null
        ? ''
        : identical(d, aqui)
            ? 'A decorrer${d.dias.length > 1 ? ', dia ${diaMaisProximo(d, agora) + 1} de ${d.dias.length}' : ''}'
            : d.memoria()
                ? 'Última viagem'
                : d.passou(agora)
                ? 'Já aconteceu?'
                : 'Próxima viagem, ${daquiA(d.inicio, agora)}';
    final anos = <int, List<Viagem>>{};
    for (final v in mems) {
      if (!identical(v, d)) (anos[fim(v).year] ??= []).add(v);
    }
    return Ordem._(d, legenda, [for (final v in planos) if (!identical(v, d)) v], [for (final e in anos.entries) (e.key, e.value)]);
  }
}

/// "amanhã", "daqui a 12 dias", "daqui a 6 meses"
String daquiA(DateTime d, DateTime agora) {
  final n = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(agora.year, agora.month, agora.day)).inDays;
  if (n <= 0) return 'hoje';
  if (n == 1) return 'amanhã';
  if (n < 60) return 'daqui a $n dias';
  final m = (n / 30.44).round();
  if (m < 24) return 'daqui a $m meses';
  return 'daqui a ${(n / 365.25).round()} anos';
}

/// O balanço, de 1 a 5. Mede-se contra o que se esperava.
const balancos = ['Ficou aquém', 'Abaixo do que esperava', 'Como esperava', 'Melhor do que esperava', 'Superou'];
