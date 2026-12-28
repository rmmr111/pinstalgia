/// As fotos do telemóvel arrumadas por dias, em filas de quatro, com as contas de que a barra de datas precisa.
class GrelhaDeFotos {
  /// [fotos] são o número de cada uma e quando foi tirada.
  GrelhaDeFotos(Iterable<(int, DateTime)> fotos, {this.colunas = 4}) {
    final l = [...fotos]..sort((a, b) => b.$2.compareTo(a.$2));
    for (final (id, q) in l) {
      final d = DateTime(q.year, q.month, q.day);
      if (dias.isEmpty || dias.last.dia != d) dias.add(DiaDeFotos(d));
      dias.last.fotos.add(id);
    }
    for (final (i, d) in dias.indexed) {
      linhas.add((i, -1));
      for (var k = 0; k < d.fotos.length; k += colunas) {
        linhas.add((i, k));
      }
    }
  }

  final int colunas;

  /// Do mais recente para o mais antigo.
  final dias = <DiaDeFotos>[];

  /// Cada linha: o dia e a primeira foto, ou -1 para o título do dia.
  final linhas = <(int, int)>[];

  /// Onde começa cada dia, com títulos de [titulo] e quadrados de [lado] de altura.
  List<double> _onde = const [];
  double _titulo = 0, _lado = 0, _total = 0;
  void mede(double titulo, double lado) {
    if (titulo == _titulo && lado == _lado && _onde.length == dias.length) return;
    _titulo = titulo;
    _lado = lado;
    _onde = [];
    _total = 0;
    for (final d in dias) {
      _onde.add(_total);
      _total += titulo + (d.fotos.length / colunas).ceil() * lado;
    }
  }

  double get altura => _total;
  double alturaDe(int linha) => linhas[linha].$2 < 0 ? _titulo : _lado;
  double ondeComeca(int dia) => _onde[dia];

  /// O dia que está nesta altura da página.
  int diaEm(double y) {
    var a = 0, b = dias.length - 1;
    while (a < b) {
      final m = (a + b + 1) ~/ 2;
      _onde[m] <= y + .5 ? a = m : b = m - 1;
    }
    return a;
  }

  /// O primeiro dia a mostrar para uma viagem: o último dela com fotos ou, se não houver, o anterior mais próximo.
  int diaDaViagem(DateTime fim) {
    final f = DateTime(fim.year, fim.month, fim.day), i = dias.indexWhere((d) => !d.dia.isAfter(f));
    return i < 0 ? dias.length - 1 : i;
  }

  List<int> entre(DateTime inicio, DateTime fim) {
    final a = DateTime(inicio.year, inicio.month, inicio.day), b = DateTime(fim.year, fim.month, fim.day);
    return [for (final d in dias) if (!d.dia.isBefore(a) && !d.dia.isAfter(b)) ...d.fotos];
  }

  /// Onde cada ano começa na barra, de 0 a 1. Os que ficariam por cima de outro saltam-se.
  List<(int, double)> anos(double perto) {
    final o = <(int, double)>[];
    int? antes;
    for (final (i, d) in dias.indexed) {
      if (d.dia.year == antes) continue;
      antes = d.dia.year;
      final f = _total == 0 ? 0.0 : _onde[i] / _total;
      if (o.isEmpty || f - o.last.$2 >= perto) o.add((d.dia.year, f));
    }
    return o;
  }
}

class DiaDeFotos {
  DiaDeFotos(this.dia);
  final DateTime dia;
  final fotos = <int>[];
}
