import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'dados/armazem.dart';
import 'dados/copia_automatica.dart';
import 'dados/especie.dart';
import 'dados/lar.dart';
import 'dados/loja.dart';
import 'ecras/sincronizar.dart';
import 'ecras/entrada.dart';
import 'mapa/cartografia.dart';
import 'mapa/chao.dart';
import 'mapa/cidades.dart';
import 'ui/aparelho.dart';
import 'ui/casa.dart';
import 'ui/estilo.dart';
import 'ui/palco.dart';
import 'ui/pc/janelas.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // No Android esta pasta é só da app. No Windows são os Documentos da pessoa, e as viagens ficam numa pasta própria.
  final documentos = await getApplicationDocumentsDirectory();
  final pasta = Aparelho.pc ? await Directory('${documentos.path}/Pinstalgia').create(recursive: true) : documentos;
  final cidades = Cidades(Directory('${pasta.path}/mapas'));
  final temporaria = await getTemporaryDirectory();
  final chao = Chao(Directory('${pasta.path}/mapas/chao'), Directory('${temporaria.path}/pinstalgia_mapas'), cidades);
  final armazem = Armazem(pasta), cartas = Cartografia(cidades, chao);
  await armazem.abrir();
  await cidades.abrir();
  await chao.abrir();
  debugPrint('[PINSTALGIA_ABRIR] viagens=${armazem.viagens.length} estragados=${armazem.estragados}');
  CopiaAutomatica.eu = CopiaAutomatica(armazem, pasta, Aparelho.pastaDaCopia, (n) => File('${temporaria.path}/$n'), retratos: GaleriaDoAndroid.deFicheiros);
  runApp(App(armazem, cartas, File('${pasta.path}/definicoes.json')));
  if (Aparelho.pc) Janelas.titulo('Pinstalgia').catchError((Object e) => debugPrint('[PINSTALGIA_JANELA] $e'));
  cartas.abrir().catchError((Object e, StackTrace s) {
    debugPrint('[PINSTALGIA_MAPA] ERRO $e\n$s');
  });
}

class App extends StatefulWidget {
  const App(this.armazem, this.cartas, this.definicoes, {super.key});
  final Armazem armazem;
  final Cartografia cartas;
  final File definicoes;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  Definicoes _d = const Definicoes();

  /// Com que casa e com que mapa as viagens foram vistas.
  (Object?, Object?)? _vistas;

  @override
  void initState() {
    super.initState();
    try {
      if (widget.definicoes.existsSync()) {
        _d = Definicoes.ler(jsonDecode(widget.definicoes.readAsStringSync()));
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_ABRIR] definições: $e');
    }
    widget.armazem.aoPreparar = (v) => marcarCasa(v, _d.lar, widget.cartas.lugares);
    widget.cartas.chao?.pode = () async => _d.ruasDaNet && (_d.dadosMoveis || await Aparelho.redeLivre());
    widget.cartas.addListener(_verCasas);
    _verCasas();
    WidgetsBinding.instance.addObserver(this);
    EcraSincronizar.loja = Loja(widget.armazem, widget.definicoes.parent,
        nome: Aparelho.meuNome,
        lar: () => _d.paraJson()['lar'] as Map<String, Object?>?,
        porLar: (l) => _mudar(l == null ? _d.semCasa() : _d.com(lar: Definicoes.ler({'lar': l}).lar)),
        definicoes: () => _d.paraJson());
    CopiaAutomatica.eu
      ?..definicoes = (() => _d.paraJson())
      ..abrir();
  }

  /// Ao sair da app guarda logo, sem esperar. Ao voltar, vê se a cópia continua na pasta.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.resumed) CopiaAutomatica.eu?.guardar();
  }

  /// O mapa abriu ou a casa mudou: volta-se a ver de onde se parte em cada viagem.
  void _verCasas() {
    final agora = (_d.lar, widget.cartas.lugares);
    if (_vistas == agora) return;
    _vistas = agora;
    widget.armazem.prepararTodas();
    _aquecer();
  }

  /// Reconhece os sítios aos poucos, para nenhum ecrã ter de esperar por todos.
  Future<void> _aquecer() async {
    final l = widget.cartas.lugares;
    if (l == null) return;
    final s = Stopwatch()..start();
    for (final p in [for (final v in widget.armazem.viagens) ...v.paragens]) {
      if (!mounted || !identical(widget.cartas.lugares, l)) return;
      especieDe(p, l);
      if (s.elapsedMilliseconds < 5) continue;
      await Future<void>.delayed(const Duration(milliseconds: 12));
      s.reset();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.cartas.removeListener(_verCasas);
    super.dispose();
  }

  void _mudar(Definicoes d) {
    final net = d.ruasDaNet != _d.ruasDaNet || d.dadosMoveis != _d.dadosMoveis;
    setState(() => _d = d);
    _verCasas();
    if (net) widget.cartas.chao?.novos.value++;
    widget.definicoes.writeAsString(jsonEncode(d.paraJson())).then((_) {}, onError: (Object e) {
      debugPrint('[PINSTALGIA_GRAVAR] definições: $e');
    });
  }

  @override
  Widget build(BuildContext context) => Casa(
        armazem: widget.armazem,
        cartas: widget.cartas,
        definicoes: _d,
        aoMudar: _mudar,
        child: MaterialApp(
          title: 'Pinstalgia',
          debugShowCheckedModeBanner: false,
          theme: temaDaApp(Brightness.light, papel: _d.papel, cor: _d.cor),
          darkTheme: temaDaApp(Brightness.dark, papel: _d.papel, cor: _d.cor),
          themeMode: _d.aspeto,
          // No computador também se arrasta com o rato, como com o dedo.
          scrollBehavior: Aparelho.pc ? const MaterialScrollBehavior().copyWith(dragDevices: {...PointerDeviceKind.values}) : null,
          locale: const Locale('pt', 'PT'),
          supportedLocales: const [Locale('pt', 'PT')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Com a folga repartida por cima e por baixo, as letras ficam ao meio de botões e selos.
          builder: (_, w) => DefaultTextHeightBehavior(
              textHeightBehavior: const TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even), child: Aparelho.pc ? Moldura(child: w!) : w!),
          navigatorObservers: [if (Aparelho.pc) Moldura.vigia],
          home: const Entrada(),
        ),
      );
}
