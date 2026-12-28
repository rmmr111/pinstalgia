import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/galeria.dart';

void main() {
  GrelhaDeFotos nova() => GrelhaDeFotos([
        for (var i = 0; i < 9; i++) (i, DateTime(2023, 6, 2, 10, i)),
        for (var i = 9; i < 11; i++) (i, DateTime(2023, 6, 5, 9)),
        for (var i = 11; i < 400; i++) (i, DateTime(2026, 12, 26).subtract(Duration(days: (i - 11) ~/ 3))),
      ])
        ..mede(50, 100);

  test('por dias, do mais recente para o mais antigo, em filas de quatro', () {
    final g = nova();
    expect(g.dias.first.dia, DateTime(2026, 12, 26));
    expect(g.dias.last.fotos.length, 9);
    // Título e três filas.
    expect(g.altura - g.ondeComeca(g.dias.length - 1), 350.0);
    expect(g.linhas.length, g.dias.fold<int>(0, (n, d) => n + 1 + (d.fotos.length / 4).ceil()));
    var y = 0.0;
    for (var i = 0; i < g.linhas.length; i++) {
      if (g.linhas[i].$2 < 0) expect(g.ondeComeca(g.linhas[i].$1), y);
      expect(g.diaEm(y), g.linhas[i].$1);
      y += g.alturaDe(i);
    }
    expect(y, g.altura);
  });

  test('abre no fim da viagem e sabe quais são as fotos dela', () {
    final g = nova();
    expect(g.dias[g.diaDaViagem(DateTime(2023, 6, 5))].dia, DateTime(2023, 6, 5));
    expect(g.dias[g.diaDaViagem(DateTime(2024, 1, 1))].dia, DateTime(2023, 6, 5));
    expect(g.diaDaViagem(DateTime(2001)), g.dias.length - 1);
    expect(g.entre(DateTime(2023, 6, 2), DateTime(2023, 6, 5)).length, 11);
  });

  test('os anos aparecem por ordem na barra, sem se taparem', () {
    final a = nova().anos(.02);
    expect(a.first.$1, 2026);
    expect(a.last.$1, 2023);
    for (var i = 1; i < a.length; i++) {
      expect(a[i].$2 - a[i - 1].$2 >= .02, true);
    }
    expect(GrelhaDeFotos(const []).anos(.1).isEmpty, true);
  });
}
