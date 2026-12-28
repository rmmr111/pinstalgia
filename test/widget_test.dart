import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinstalgia/dados/armazem.dart';
import 'package:pinstalgia/dados/exemplo.dart';
import 'package:pinstalgia/dados/modelos.dart';
import 'package:pinstalgia/main.dart';
import 'package:pinstalgia/mapa/atlas.dart';
import 'package:pinstalgia/mapa/cartografia.dart';
import 'package:pinstalgia/mapa/geo.dart';
import 'package:pinstalgia/ui/casa.dart' show Foto;
import 'package:pinstalgia/ui/icones.dart';
import 'package:pinstalgia/ui/tracos.dart';

Future<void> _letras() async {
  Future<ByteData> ler(String f) async => ByteData.sublistView(File('assets/letra/$f').readAsBytesSync());
  await (FontLoader('Newsreader')
        ..addFont(ler('Newsreader-Texto.ttf'))
        ..addFont(ler('Newsreader-Italico.ttf')))
      .load();
  await (FontLoader('NewsreaderTitulo')..addFont(ler('Newsreader-Titulo.ttf'))).load();
}

void main() {
  setUpAll(_letras);

  test('todos os ícones se desenham dentro da grelha', () {
    for (final i in iconesPontos) {
      for (final d in [i.desenho]) {
        final r = lerTraco(d).getBounds();
        expect(r.left >= -.6 && r.top >= -.6 && r.right <= 24.6 && r.bottom <= 24.6, isTrue, reason: '${i.nome} $r');
      }
    }
  });

  testWidgets('percorrer os ecrãs principais sem erros', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_ecras');
    Directory('${pasta.path}/viagens').createSync();
    final armazem = Armazem(pasta);
    armazem.viagens.add(viagemDeExemplo());
    armazem.viagens.add(Viagem('São Miguel', DateTime(2024, 9, 5), [
      Dia([Paragem('Furnas', viagemDeExemplo().paragens.first.coord, texto: 'Banho quente e chuva miudinha. ' * 8)]),
      Dia(),
    ]));
    final x = Paragem('Baden-Baden', const Coord(48.7606, 8.2397), fotos: ['a.jpg', 'b.jpg'], tiradas: {
      'a.jpg': Tirada(DateTime(2025, 12, 12, 10), const Coord(48.7606, 8.2397)),
      'b.jpg': Tirada(DateTime(2025, 12, 12, 11), const Coord(48.7560, 8.2420)),
    });
    armazem.viagens.add(Viagem('Passeio', DateTime(2025, 12, 12), [Dia([x])], pontos: [Ponto('Fonte', x.coord, 5)])
      ..aconteceu = true);
    await tester.pumpWidget(App(armazem, Cartografia(), File('${pasta.path}/definicoes.json')));
    await tester.pumpAndSettle();
    Future<void> ver(Finder f, [double passo = 120]) async {
      await tester.scrollUntilVisible(f, passo, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
    }

    // Dentro de uma viagem, a lista que sobe e desce é a vertical.
    Future<void> ver2(Finder f, [double passo = 120]) async {
      await tester.scrollUntilVisible(f, passo,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
      await tester.pumpAndSettle();
    }

    await ver(find.text('São Miguel'));
    await ver(find.text('Exemplo'));
    await ver(find.text('Costa Vicentina'));
    await tester.tap(find.text('Costa Vicentina'));
    await tester.pumpAndSettle();
    // A tira de dias muda o dia em todas as vistas.
    expect(find.bySemanticsLabel('Toda a viagem'), findsOneWidget);
    // Os dias pequenos vêm abertos, com os sítios seguidos. Num sítio vê-se tudo dele.
    expect(find.text('Diário'), findsOneWidget);
    // Num plano não há álbum.
    expect(find.text('Álbum'), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('13 de junho')).first);
    await tester.pumpAndSettle();
    await ver2(find.textContaining('Praia do Malhão').first);
    await tester.tap(find.textContaining('Praia do Malhão').first);
    await tester.pumpAndSettle();
    // O sítio sobe num painel, por cima da página.
    expect(find.text('Juntar fotos'), findsOneWidget);
    await tester.tap(find.text('Favorito'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.expand((v) => v.paragens).any((p) => p.favorito), isTrue);
    await tester.tap(find.text('Mais'));
    await tester.pumpAndSettle();
    expect(find.text('Mudar sítio no mapa'), findsOneWidget);
    await tester.tap(find.text('Editar nome, hora e ícone'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    // O transporte muda-se na própria página.
    await ver2(find.bySemanticsLabel('Transporte: A pé. Mudar').first);
    await tester.tap(find.bySemanticsLabel('Transporte: A pé. Mudar').first);
    await tester.pumpAndSettle();
    expect(find.text('Cruzeiro'), findsOneWidget);
    await tester.tap(find.text('Carro'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    // Fechar e abrir os dias.
    await tester.tap(find.bySemanticsLabel('Toda a viagem'));
    await tester.pumpAndSettle();
    await ver2(find.text('Fechar dias'));
    await tester.tap(find.text('Fechar dias'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Praia do Malhão'), findsNothing);
    await tester.tap(find.text('Abrir dias'));
    await tester.pumpAndSettle();
    // O "+" junta tudo num sítio só. Num plano não oferece fotos.
    await tester.tap(find.bySemanticsLabel('Adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('Um sítio'), findsOneWidget);
    expect(find.text('Sítios de um ficheiro'), findsOneWidget);
    expect(find.text('Fotos'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Fechar').last);
    await tester.pumpAndSettle();
    // Alojamento: aparece no dia.
    final costa = armazem.viagens.firstWhere((v) => v.nome == 'Costa Vicentina');
    armazem.mudar(costa, () => costa.dormirEm(Alojamento('Casa do Mar', costa.paragens.first.coord), {0, 1}));
    await tester.pumpAndSettle();
    await ver2(find.text('Casa do Mar').first);
    await tester.tap(find.text('Mapa'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Aproximar'), findsOneWidget);
    // Tocar na lista mostra o sítio no mapa, sem sair daqui. Depois dá para voltar a ver tudo.
    expect(find.bySemanticsLabel('Ver tudo'), findsNothing);
    await tester.ensureVisible(find.textContaining('Praia do Malhão').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Praia do Malhão').first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Ver tudo'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Ver tudo'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Ver tudo'), findsNothing);
    // Filtros e pega.
    await tester.tap(find.text('Favoritos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tudo').last);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.bySemanticsLabel('Mudar o tamanho do mapa'));
      await tester.pumpAndSettle();
    }
    Navigator.of(tester.element(find.text('Diário'))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    // Uma memória com fotos.
    await ver(find.text('Passeio'), -120);
    await tester.tap(find.text('Passeio'));
    await tester.pumpAndSettle();
    // Uma memória com fotos abre no álbum.
    expect(find.text('1 de 2'), findsOneWidget);
    await tester.tap(find.text('Diário'));
    await tester.pumpAndSettle();
    // Balanço com pinos.
    await ver2(find.text('Como correu esta viagem?'));
    await tester.tap(find.text('Como correu esta viagem?'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('4 de 5, Melhor do que esperava'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'Passeio').balanco, 4);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    // Escrever o dia, e fechar guarda.
    await ver2(find.text('Como foi este dia?'));
    await tester.tap(find.text('Como foi este dia?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Muito frio e chocolate quente.');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'Passeio').dias.first.texto, 'Muito frio e chocolate quente.');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    // O sítio com fotos de dois lados mostra o passeio.
    await ver2(find.textContaining('Baden-Baden').last);
    await tester.tap(find.textContaining('Baden-Baden').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('2 sítios na cidade'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2 sítios na cidade'));
    await tester.pumpAndSettle();
    expect(find.text('Sítio 2'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Fechar').last);
    await tester.pumpAndSettle();
    // A grelha leva o carrossel à foto. Uma foto abre por cima, com as suas opções.
    await tester.tap(find.text('Álbum'));
    await tester.pumpAndSettle();
    // As fotos juntam-se aqui mesmo.
    expect(find.bySemanticsLabel('Adicionar fotos'), findsOneWidget);
    await tester.tap(find.text('1 de 2'));
    await tester.pumpAndSettle();
    expect(find.text('Todas as fotos'), findsOneWidget);
    await tester.tap(find.byType(Foto).last);
    await tester.pumpAndSettle();
    expect(find.text('2 de 2'), findsOneWidget);
    expect(find.text('Dia 1'), findsOneWidget);
    // A do meio do carrossel. A primeira da lista é a vizinha, que está quase toda fora do ecrã.
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Opções da foto'));
    await tester.pumpAndSettle();
    expect(find.text('Capa do sítio'), findsOneWidget);
    expect(find.text('Ajustar corte'), findsOneWidget);
    await tester.ensureVisible(find.text('Apagar foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagar foto'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'Passeio').fotos.length, 1);
    await tester.tap(find.text('Anular'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'Passeio').fotos.length, 2);
    // Uma viagem favorita.
    await tester.tap(find.bySemanticsLabel('Pôr a viagem nas favoritas'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'Passeio').favorita, isTrue);
    await tester.tap(find.text('Diário'));
    await tester.pumpAndSettle();
    // O que não tem dia está no fim da página.
    await ver2(find.text('Fonte'));
    expect(find.text('Sem dia marcado'), findsWidgets);
    await tester.ensureVisible(find.text('Ligar ao trajeto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ligar ao trajeto'));
    await tester.pumpAndSettle();
    final passeio = armazem.viagens.firstWhere((v) => v.nome == 'Passeio');
    expect(passeio.pontos.isEmpty, isTrue);
    expect(passeio.paragens.last.nome, 'Fonte');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    // Apagar a viagem e anular.
    await tester.tap(find.bySemanticsLabel('Opções da viagem'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apagar viagem'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagar viagem'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.length, 2);
    await tester.tap(find.text('Anular'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.length, 3);

    // As datas já passaram, mas fica nos planos até a pessoa dizer que aconteceu.
    await ver(find.text('São Miguel'));
    expect(find.text('Já aconteceu?'), findsOneWidget);
    await tester.tap(find.text('São Miguel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sim, já aconteceu'));
    await tester.pumpAndSettle();
    expect(armazem.viagens.firstWhere((v) => v.nome == 'São Miguel').memoria(), isTrue);
    expect(find.text('Álbum'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Opções da viagem'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exportar'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pumpAndSettle();
    expect(find.text('Diário'), findsOneWidget);
    await tester.tap(find.text('Mapa'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.text('10×15'), findsOneWidget);
    await tester.tap(find.text('Tira'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Deitada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deitada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monumentos'));
    await tester.pumpAndSettle();
    // Volta ao cimo da página, onde estão os separadores.
    await tester.drag(find.text('Deitada'), const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ficheiro'));
    await tester.pumpAndSettle();
    expect(find.text('KML'), findsOneWidget);
    Navigator.of(tester.element(find.text('KML'))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    // A procura vê as notas e os sítios.
    await tester.tap(find.bySemanticsLabel('Procurar em tudo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'chocolate');
    await tester.pumpAndSettle();
    expect(find.text('Notas'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Voltar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aspeto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Creme'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Escolher na roda'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Escolher na roda'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Roda de cores')) + const Offset(50, 30));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar esta cor'));
    await tester.pumpAndSettle();
    expect(find.text('Cor da app'), findsOneWidget);
    Navigator.of(tester.element(find.text('Cor da app'))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mapa'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Onde estou'), findsOneWidget);
    await tester.tap(find.text('Países'));
    await tester.pumpAndSettle();
    expect(find.text('Contam as viagens já feitas.'), findsOneWidget);
    await tester.tap(find.text('Viagens'));
    await tester.pumpAndSettle();

    // Na primeira vez pergunta de onde se parte.
    await tester.tap(find.text('Nova viagem'));
    await tester.pumpAndSettle();
    expect(find.text('De onde partes?'), findsOneWidget);
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();
    expect(find.text('Começar do zero'), findsOneWidget);
    await tester.tap(find.text('Já aconteceu'));
    await tester.pumpAndSettle();
    expect(find.text('Não me lembro dos dias certos'), findsOneWidget);
    expect(find.text('Cor da viagem'), findsOneWidget);
    expect(find.text('Com quem'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Com amigos'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Com amigos'));
    await tester.pumpAndSettle();
    expect(find.text('Com amigos'), findsOneWidget);
    // Volta ao cimo da folha, onde estão as setas.
    await tester.ensureVisible(find.bySemanticsLabel('Seguinte forma de começar'));
    await tester.pumpAndSettle();
    // As setas trocam a frase e dão a volta. Só aparece o que cada uma pede.
    await tester.tap(find.bySemanticsLabel('Seguinte forma de começar'));
    await tester.pumpAndSettle();
    expect(find.text('Criar a partir de fotos'), findsOneWidget);
    expect(find.text('Cor da viagem'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Outra forma de começar'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Outra forma de começar'));
    await tester.pumpAndSettle();
    expect(find.text('Criar a partir de localizações'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    try {
      pasta.deleteSync(recursive: true);
    } on FileSystemException {
      // No Windows um ficheiro acabado de gravar pode ainda estar preso.
    }
  });

  testWidgets('um plano mostra sugestões na zona e para um dia fora', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_sugestoes');
    Directory('${pasta.path}/viagens').createSync();
    Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));
    final armazem = Armazem(pasta), daquiA = DateTime.now().add(const Duration(days: 40));
    armazem.viagens.add(Viagem('Sevilha a dois', DateTime(daquiA.year, daquiA.month, daquiA.day), [
      Dia([Paragem('Hotel do centro', const Coord(37.3890, -5.9950))]),
      Dia(),
    ]));
    final cartas = Cartografia()..lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
    await tester.pumpWidget(App(armazem, cartas, File('${pasta.path}/definicoes.json')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sevilha a dois').first);
    await tester.pumpAndSettle();
    expect(find.text('Sugerido na zona', skipOffstage: false), findsWidgets);
    expect(find.text('Para um dia fora', skipOffstage: false), findsOneWidget);
    await tester.ensureVisible(find.text('Ver todas', skipOffstage: false).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver todas').first);
    await tester.pumpAndSettle();
    expect(find.text('A não perder', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('os monumentos seguem o mapa', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final pasta = Directory.systemTemp.createTempSync('pinstalgia_monumentos');
    Directory('${pasta.path}/viagens').createSync();
    Uint8List dados(String n) => Uint8List.fromList(gzip.decode(File('assets/dados/$n.gz').readAsBytesSync()));
    final armazem = Armazem(pasta);
    armazem.viagens.add(Viagem('Praga com amigos', DateTime(2024, 5, 1), [
      Dia([Paragem('Dancing House', const Coord(50.0755, 14.4141)), Paragem('Castelo de Praga', const Coord(50.0911, 14.4016))]),
    ], feita: true)..com = Companhia.amigos);
    final cartas = Cartografia()..lugares = Lugares.ler(dados('localidades.tsv'), dados('sitios.tsv'), dados('patrimonio.tsv'));
    await tester.pumpWidget(App(armazem, cartas, File('${pasta.path}/definicoes.json')));
    await tester.pumpAndSettle();
    expect(find.text('Com amigos'), findsOneWidget);
    await tester.tap(find.text('Mapa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Património e monumentos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monumentos'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Visitados'), findsOneWidget);
    await tester.tap(find.text('Visitados'));
    await tester.pumpAndSettle();
    expect(find.text('Casa Dançante', skipOffstage: false), findsOneWidget);
    // Numa memória, "Por ver" troca a lista pelos monumentos que faltaram.
    Navigator.of(tester.element(find.text('Visitados'))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Viagens'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Praga com amigos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mapa').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Por ver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Por ver'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ao pé de onde estiveste', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
