import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../dados/ordem.dart';
import '../dados/palavras.dart';
import '../dados/esboco.dart';
import '../dados/especie.dart';
import '../dados/lar.dart';
import '../dados/marcar.dart';
import '../dados/passeio.dart';
import '../dados/pontos.dart';
import '../dados/procura_web.dart';
import '../dados/sugestoes.dart' show Sugestoes, PorVer;
import '../mapa/cidades.dart' show SemRede;
import '../mapa/atlas.dart' show Lugar, Lugares;
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/casa.dart';
import '../ui/diario.dart';
import '../ui/estilo.dart';
import '../ui/aparelho.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'album.dart';
import 'dormir.dart';
import 'ficheiros.dart';
import 'folhas.dart';
import 'marcar.dart';
import 'pagina.dart';
import 'percurso.dart';
import 'ponto.dart';
import 'ruas.dart';
import 'sitio.dart';
import 'sugeridos.dart';

/// Aproximar, afastar e, depois de se mexer no mapa, voltar a ver tudo.
class BotoesZoom extends StatefulWidget {
  const BotoesZoom(this.mapa, {super.key, this.recentrar = true});
  final GlobalKey<EstadoMapa> mapa;
  final bool recentrar;

  @override
  State<BotoesZoom> createState() => _BotoesZoomState();
}

class _BotoesZoomState extends State<BotoesZoom> {
  ValueNotifier<bool>? _mexido;

  @override
  void initState() {
    super.initState();
    if (!widget.recentrar) return;
    // O mapa só existe depois do primeiro desenho.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mexido = widget.mapa.currentState?.mexido?..addListener(_mudou);
    });
  }

  void _mudou() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mexido?.removeListener(_mudou);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
        right: 14,
        bottom: 14,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_mexido?.value ?? false) ...[
            BotaoIcone(Tracos.tudo, 'Ver tudo', () => widget.mapa.currentState?.recentrar(), noMapa: true),
            const SizedBox(height: 6),
          ],
          BotaoIcone(Tracos.mais, 'Aproximar', () => widget.mapa.currentState?.zoom(1.6), noMapa: true),
          BotaoIcone(Tracos.menos, 'Afastar', () => widget.mapa.currentState?.zoom(1 / 1.6), noMapa: true),
        ]),
      );
}

/// Zonas do mapa ocupadas por botões.
List<Rect Function(Size)> zonasDosBotoes(BuildContext c, {double direita = 160, bool baixo = false}) {
  final cima = MediaQuery.paddingOf(c).top;
  return [
    (s) => Rect.fromLTWH(s.width - 66, s.height - 164, 66, 164),
    (s) => Rect.fromLTWH(0, 0, 66, cima + 64),
    (s) => Rect.fromLTWH(s.width - direita, 0, direita, cima + 64),
    if (baixo) (s) => Rect.fromLTWH(0, s.height - 66, s.width - 66, 66),
  ];
}

class MapaComBotoes extends StatelessWidget {
  const MapaComBotoes(this.filhos, {super.key, this.fracao = .4});
  final List<Widget> filhos;
  final double fracao;

  @override
  Widget build(BuildContext context) => Palco.largo(context)
      ? NoPalco(Stack(fit: StackFit.expand, children: filhos))
      : Container(
        height: MediaQuery.sizeOf(context).height * fracao,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.tinta))),
        child: Stack(fit: StackFit.expand, children: filhos),
      );
}

/// O mapa em cima e uma lista em baixo, com uma pega para dar mais lugar a um ou a outro.
/// Só o mapa, metade ou só a lista. Tocar na pega passa à altura seguinte.
class MapaELista extends StatefulWidget {
  const MapaELista({super.key, required this.mapa, required this.filhos, required this.lista, this.cima, this.soLista = false, this.semFolga = false});

  /// Com o mapa ao lado, a lista encosta ao que está por cima.
  final bool semFolga;
  final GlobalKey<EstadoMapa> mapa;

  /// O que vai por cima do mapa, com ele incluído.
  final List<Widget> filhos;
  final Widget lista;

  /// Filtros, entre a pega e a lista.
  final Widget? cima;

  /// Esconde o mapa, sem o fechar.
  final bool soLista;

  @override
  State<MapaELista> createState() => _MapaEListaState();
}

class _MapaEListaState extends State<MapaELista> {
  static const _alturas = [.92, .5, .16];
  int _qual = 1;

  /// Quanto se está a arrastar, enquanto o dedo não larga.
  double? _dedo;

  void _para(int i) {
    setState(() {
      _qual = i;
      _dedo = null;
    });
    // Se ninguém mexeu no mapa, volta a enquadrar-se na altura nova.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final m = widget.mapa.currentState;
      if (mounted && m != null && !m.mexido.value) m.recentrar();
    });
  }

  @override
  Widget build(BuildContext context) => Palco.largo(context)
      // Num computador, o mapa fica no lado esquerdo e a lista com o painel todo.
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          NoPalco(Stack(fit: StackFit.expand, children: widget.filhos)),
          if (!widget.semFolga) const SizedBox(height: 12),
          if (widget.cima != null) widget.cima!,
          Expanded(child: widget.lista),
        ])
      : LayoutBuilder(builder: (context, q) {
        final t = context.tons, util = q.maxHeight - _Pega.alto, alto = util * _alturas[_qual], onde = widget.soLista ? 0.0 : (alto + (_dedo ?? 0)).clamp(util * .1, util);
        return Stack(children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: alto,
            child: Stack(fit: StackFit.expand, children: widget.filhos),
          ),
          // Só a lista acompanha o dedo. O mapa muda de tamanho uma vez, ao largar.
          Positioned(
            top: onde,
            left: 0,
            right: 0,
            height: q.maxHeight - (widget.soLista ? 0 : _dedo == null ? alto : util * .1),
            child: ColoredBox(
              color: t.papel,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Semantics(
                  button: true,
                  label: 'Mudar o tamanho do mapa',
                  onTap: () => _para((_qual + 1) % 3),
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _para((_qual + 1) % 3),
                    onVerticalDragStart: (_) => setState(() => _dedo = 0),
                    onVerticalDragUpdate: (d) => setState(() => _dedo = (_dedo ?? 0) + d.delta.dy),
                    onVerticalDragCancel: () => setState(() => _dedo = null),
                    onVerticalDragEnd: (d) {
                      final f = (alto + (_dedo ?? 0)) / util + (d.primaryVelocity ?? 0) / 5000;
                      _para(f > .7 ? 0 : f > .33 ? 1 : 2);
                    },
                    child: const _Pega(),
                  ),
                ),
                if (widget.cima != null && _qual != 0) widget.cima!,
                Expanded(child: widget.lista),
              ]),
            ),
          ),
        ]);
      });
}

class _Pega extends StatelessWidget {
  const _Pega();
  static const alto = 30.0;

  @override
  Widget build(BuildContext context) => Container(
        height: alto,
        alignment: Alignment.center,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tons.tinta))),
        child: Container(width: 46, height: 4, decoration: BoxDecoration(color: context.tons.suave, borderRadius: BorderRadius.circular(2))),
      );
}

/// As vistas da mesma viagem.
enum Vista { album, diario, mapa }

class EcraViagem extends StatefulWidget implements DaViagem {
  const EcraViagem(this.id, {super.key, this.dia, this.vista, this.foto, this.sitio});
  @override
  final String id;
  final int? dia;

  /// Sem dizer qual, uma memória com fotos abre no álbum e o resto no diário. Com [dia], é sempre o diário.
  final Vista? vista;

  /// A foto onde o álbum abre.
  final String? foto;

  /// O sítio que o mapa mostra.
  final String? sitio;

  @override
  State<EcraViagem> createState() => _EcraViagemState();
}

class _EcraViagemState extends State<EcraViagem> {
  Vista _vista = Vista.diario;

  /// O sítio escolhido noutra vista, para o mapa mostrar.
  late String? _sitio = widget.sitio;

  /// Troço que se vai desenhar à mão no mapa: dia e posição.
  (int, int)? _desenha;
  int? _dia;
  bool _comecou = false;

  /// Quantas vezes se pediu para ver um sítio, num lado e no outro. Pedir outra vez o mesmo também conta.
  int _pedidos = 0;

  /// O sítio que se escolheu no mapa, para o diário o mostrar.
  (String, int)? _noPainel;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    final v = Casa.de(context).armazem.viagem(widget.id);
    if (v == null) return;
    _vista = widget.vista ?? (widget.dia == null && v.memoria() && v.fotos.isNotEmpty ? Vista.album : Vista.diario);
    _dia = widget.dia ?? (aDecorrer(v) && v.dias.length > 1 ? diaMaisProximo(v, DateTime.now()) : null);
  }

  void _aoDia(int? i) => setState(() {
        _dia = i;
        _desenha = null;
      });

  void _aVista(Vista x) => setState(() {
        _vista = x;
        _desenha = null;
        _sitio = null;
      });

  void _noMapa(String id) => setState(() {
        _vista = Vista.mapa;
        _desenha = null;
        _sitio = id;
        _pedidos++;
        _noPainel = null;
      });

  void _noDiario(int dia) => setState(() {
        _vista = Vista.diario;
        _desenha = null;
        _dia = dia;
      });

  /// Num computador, o diário leva o mapa consigo.
  Widget _comMapa(Viagem v, bool largo, Widget diario) => !largo
      ? diario
      : ParteMapa(v.id,
          key: const ValueKey('ao lado'),
          painel: diario,
          dia: _dia,
          pedidos: _pedidos,
          desenha: _desenha,
          sitio: _sitio,
          aoSitio: (id) => setState(() => _noPainel = (id, ++_pedidos)),
          aoAcabar: () => setState(() => _desenha = null));

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id);
        if (v == null) return const Scaffold();
        if (_dia != null && _dia! >= v.dias.length) _dia = v.dias.length - 1;
        // Num plano ainda não há fotos para folhear.
        final mem = v.memoria(), largo = Palco.largo(context);
        // Com o mapa sempre à vista, deixa de ser um separador.
        final vista = _vista == Vista.album && !mem || _vista == Vista.mapa && largo ? Vista.diario : _vista;
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                child: Row(children: [
                  BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context)),
                  const SizedBox(width: 4),
                  Expanded(
                    // No diário, o nome está logo em baixo.
                    child: vista == Vista.diario ? const SizedBox(height: 44) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.titulo(25)),
                      Text(periodo(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                    ]),
                  ),
                  BotaoIcone(Tracos.coracao, v.favorita ? 'Tirar a viagem das favoritas' : 'Pôr a viagem nas favoritas',
                      () => casa.armazem.mudar(v, () => v.favorita = !v.favorita),
                      cheio: v.favorita, cor: v.favorita ? context.tons.destaque : context.tons.suave),
                  BotaoIcone(Tracos.menu, 'Opções da viagem', () => menuDaViagem(context, v, favorita: false)),
                ]),
              ),
              Separadores([if (mem) (Vista.album, 'Álbum'), (Vista.diario, 'Diário'), if (!largo) (Vista.mapa, 'Mapa')], vista, _aVista, forte: true),
              if ((vista == Vista.diario || largo && vista == Vista.album) && v.dias.length > 1) ...[const SizedBox(height: 6), TiraDeDias(v, _dia, _aoDia), const SizedBox(height: 6)],
              Expanded(
                child: NaViagem(noMapa: _noMapa, noDiario: _noDiario, child: switch (vista) {
                  Vista.diario => _comMapa(v, largo, ParteViagem(v.id, _dia, _aoDia,
                      mostra: largo ? _noPainel : null,
                      aoDesenhar: (i, n) => setState(() {
                            _vista = Vista.mapa;
                            _desenha = (i, n);
                          }),
                      aoConfirmar: () {
                        confirmarViagem(context, v);
                        if (v.fotos.isNotEmpty) _aVista(Vista.album);
                      })),
                  Vista.album => ParteAlbum(v.id, foto: widget.foto, dia: largo ? _dia : null),
                  Vista.mapa => ParteMapa(v.id, key: ValueKey(_sitio), desenha: _desenha, sitio: _sitio, aoAcabar: () => setState(() => _desenha = null)),
                }),
              ),
            ]),
          ),
        );
      });
}

/// A pessoa diz que a viagem aconteceu: passa para as memórias.
void confirmarViagem(BuildContext context, Viagem v) => avisar(context, '${v.nome} passou para as memórias', anular: Casa.de(context).armazem.mudar(v, () => v.aconteceu = true));

/// Volta a ser um plano. O que se escreveu e as fotos ficam.
void voltarAPlano(BuildContext context, Viagem v) => avisar(context, '${v.nome} voltou aos planos',
    anular: Casa.de(context).armazem.mudar(v, () => v
      ..aconteceu = false
      ..feita = false));

/// "Tudo" e os dias, sempre à vista. Um ponto marca os dias que já têm notas ou fotos.
class TiraDeDias extends StatefulWidget {
  const TiraDeDias(this.v, this.dia, this.aoMudar, {super.key});
  final Viagem v;
  final int? dia;
  final ValueChanged<int?> aoMudar;

  @override
  State<TiraDeDias> createState() => _TiraDeDiasState();
}

class _TiraDeDiasState extends State<TiraDeDias> {
  final _rolo = ScrollController(), _escolhido = GlobalKey();

  @override
  void initState() {
    super.initState();
    _mostra(Duration.zero);
  }

  @override
  void didUpdateWidget(TiraDeDias o) {
    super.didUpdateWidget(o);
    if (o.dia != widget.dia) _mostra(const Duration(milliseconds: 220));
  }

  void _mostra(Duration d) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _escolhido.currentContext;
        if (mounted && c != null) {
          Scrollable.ensureVisible(c, alignment: .5, duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : d);
        }
      });

  @override
  void dispose() {
    _rolo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v, t = context.tons;
    Widget um(int? i, String cima, String baixo, bool marca) {
      final on = widget.dia == i;
      return Semantics(
        key: on ? _escolhido : null,
        container: true,
        button: true,
        selected: on,
        label: i == null ? 'Toda a viagem' : nomeDoDia(v, i),
        onTap: () => widget.aoMudar(i),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.aoMudar(i),
          child: Container(
            constraints: const BoxConstraints(minWidth: 49),
            padding: const EdgeInsets.fromLTRB(8, 3, 8, 4),
            decoration: BoxDecoration(border: Border.all(color: on ? t.tinta : const Color(0x00000000))),
            child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (cima.isNotEmpty) Text(cima, style: context.italico.copyWith(fontSize: 14, height: 1.1)),
              Text(baixo, style: context.titulo(cima.isEmpty ? 20 : 25).copyWith(height: 1.05, color: on ? t.destaque : t.tinta)),
              const SizedBox(height: 2),
              Container(
                  width: 5, height: 5, decoration: BoxDecoration(shape: BoxShape.circle, color: marca ? t.destaque : const Color(0x00000000))),
            ]),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      controller: _rolo,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          um(null, '', 'Tudo', false),
          for (final (i, d) in v.dias.indexed)
            um(i, v.semDatas ? '' : diaCurto(v.data(i)), v.semDatas ? 'Momentos' : '${v.data(i).day}',
                d.texto.isNotEmpty || d.paragens.any((p) => p.texto.isNotEmpty || p.fotos.isNotEmpty)),
        ]),
      ),
    );
  }
}

/// Deslizar para o lado muda de dia. Antes do primeiro está a viagem toda.
class Desliza extends StatelessWidget {
  const Desliza(this.dia, this.quantos, this.aoDia, {super.key, required this.child, this.comTudo = true});
  final int? dia;
  final int quantos;
  final ValueChanged<int?> aoDia;
  final bool comTudo;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (g) {
          final f = g.primaryVelocity ?? 0, i = dia ?? -1;
          if (f < -250 && i + 1 < quantos) aoDia(i + 1);
          if (f > 250 && i > (comTudo ? -1 : 0)) aoDia(i == 0 ? null : i - 1);
        },
        child: child,
      );
}

/// Volta a procurar na internet tudo o que ficou por localizar.
Future<void> localizarTudo(BuildContext context, Viagem v) async {
  final casa = Casa.de(context), l = casa.cartas.lugares;
  if (l == null) return avisar(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
  final faltam = [...v.porLocalizar], achados = <(PorLocalizar, Coord)>[];
  var rede = true;
  await comEspera(context, 'A procurar ${conta(faltam.length, 'sítio', 'sítios')}…', () async {
    var falhas = 0;
    for (final x in faltam) {
      final s = SitioLido(x.nome, morada: x.morada);
      try {
        if (!Esboco.semRede(s, l)) await Esboco.comRede(s, l, ProcuraWeb.eu);
      } on SemRede {
        rede = false;
        return;
      } catch (_) {
        if (++falhas > 3) return;
      }
      if (s.estado == Estado.certo && s.coord != null) achados.add((x, s.coord!));
    }
  });
  if (!context.mounted) return;
  final viva = casa.armazem.viagem(v.id);
  if (viva == null) return;
  if (achados.isEmpty) return avisar(context, rede ? 'Não encontrei nenhum com certeza. Marca-os no mapa.' : 'Sem ligação à internet. Tenta mais tarde.');
  final anular = casa.armazem.mudar(viva, () {
    for (final (x, c) in achados) {
      if (viva.porLocalizar.any((p) => p.id == x.id)) localizar(viva, x, c);
    }
  });
  avisar(context, '${conta(achados.length, 'sítio encontrado', 'sítios encontrados')} de ${faltam.length}', anular: anular);
}

/// O mapa com os sítios da viagem e a lista deles por baixo. Tocar num lado mostra-o no outro, e deslizar a lista leva o mapa.
class ParteMapa extends StatefulWidget {
  const ParteMapa(this.id, {super.key, this.desenha, this.sitio, required this.aoAcabar, this.painel, this.dia, this.pedidos = 0, this.aoSitio});

  /// O que fica ao lado do mapa, em vez da lista. O mapa acompanha-o.
  final Widget? painel;

  /// O dia que se está a ver ao lado, e quantas vezes se pediu para mostrar um sítio.
  final int? dia;
  final int pedidos;

  /// Tocou-se num sítio no mapa.
  final ValueChanged<String>? aoSitio;
  final String id;

  /// Troço a desenhar com o dedo: dia e posição.
  final (int, int)? desenha;

  /// O sítio que já vem escolhido.
  final String? sitio;
  final VoidCallback aoAcabar;

  @override
  State<ParteMapa> createState() => _ParteMapaState();
}

/// O que se mostra no mapa: tudo, os favoritos, os monumentos ou um dia.
sealed class _Filtro {
  const _Filtro();
}

class _Tudo extends _Filtro {
  const _Tudo();
}

class _Favoritos extends _Filtro {
  const _Favoritos();
}

class _Monumentos extends _Filtro {
  const _Monumentos();
}

/// Numa memória, o que ficou por ver ao pé de onde se esteve.
class _PorVer extends _Filtro {
  const _PorVer();
}

class _SoDia extends _Filtro {
  const _SoDia(this.dia);
  final int dia;
}

final _iconesDeMonumentos = {...gruposIcones[1].$2};

class _ParteMapaState extends State<ParteMapa> {
  final _mapa = GlobalKey<EstadoMapa>(), _linhas = <String, GlobalKey>{}, _caixa = GlobalKey(), _rolo = ScrollController();

  /// Os códigos do que está escolhido. São vários quando se toca numa cidade ao longe.
  late var _sel = <String>{if (widget.sitio != null) widget.sitio!};
  _Filtro _filtro = const _Tudo();

  /// Mostrar no mapa o que há para ver por perto.
  bool _sugere = false;

  /// Foi a app que mexeu na lista, e não o dedo.
  bool _aLevar = false, _porVer = false;

  /// A lista a correr depressa não puxa o mapa a cada linha: ele vai direto à última.
  Timer? _espera;
  VoidCallback? _ida;

  static const _margens = [40.0, 70.0, 44.0, 46.0];

  @override
  void initState() {
    super.initState();
    if (widget.painel != null && widget.dia != null) _filtro = _SoDia(widget.dia!);
    if (widget.desenha != null) quandoHouver(_haMapa, _aoTroco);
    if (widget.sitio != null) {
      quandoHouver(_haMapa, _aoSitio);
    } else if (_filtro is _SoDia) {
      quandoHouver(_haMapa, _aoDia);
    }
  }

  bool _haMapa() => !mounted || _mapa.currentState != null;

  /// Leva o mapa ao sítio que veio pedido de fora.
  void _aoSitio() {
    if (!mounted) return;
    final p = Casa.de(context).armazem.viagem(widget.id)?.paragens.where((p) => p.id == widget.sitio).firstOrNull;
    if (p == null) return;
    if (widget.painel == null) {
      _doMapa({p.id});
    } else {
      _filtro = const _Tudo();
    }
    _daLista(p.id, p.coord, p);
  }

  /// Ao lado mudou-se de dia.
  void _aoDia() {
    final casa = Casa.de(context), v = casa.armazem.viagem(widget.id);
    if (!mounted || v == null || widget.desenha != null) return;
    _filtra(casa, v, widget.dia == null ? const _Tudo() : _SoDia(widget.dia!));
  }

  @override
  void dispose() {
    _espera?.cancel();
    _rolo.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ParteMapa o) {
    super.didUpdateWidget(o);
    if (widget.desenha != null && o.desenha != widget.desenha) {
      _filtro = const _Tudo();
      WidgetsBinding.instance.addPostFrameCallback((_) => _aoTroco());
    }
    if (widget.painel == null) return;
    if (o.pedidos != widget.pedidos && widget.sitio != null && !_doProprio) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _aoSitio());
    } else if (o.dia != widget.dia && !_doProprio) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aoDia();
      });
    }
    _doProprio = false;
  }

  /// O pedido partiu daqui: não é preciso responder-lhe.
  bool _doProprio = false;

  /// Aproxima do troço que se vai desenhar.
  void _aoTroco() {
    if (!mounted) return;
    final casa = Casa.de(context), v = casa.armazem.viagem(widget.id);
    if (v == null) return;
    if (widget.desenha case (final i, final n)? when i < v.dias.length) {
      final l = casa.cartas.trocos(v.dias[i]);
      if (n < l.length) _mapa.currentState?.enquadrar(l[n].pontos, margens: _margens, perto: true);
    }
  }

  // ---------- filtros ----------

  bool _mostraDia(int i) => switch (_filtro) { _SoDia(:final dia) => dia == i, _ => true };

  bool _mostra(Viagem v, Paragem p, int dia, Lugares? l) => switch (_filtro) {
        _Tudo() => true,
        _Favoritos() => p.favorito,
        _Monumentos() => _monumento(especieDe(p, l)),
        _SoDia(dia: final d) => d == dia,
        _PorVer() => !ePonta(p) && visita(p, l),
      };

  static bool _monumento(Especie e) => !e.passagem && (e.mundial > 0 || _iconesDeMonumentos.contains(e.icone));

  bool _mostraPonto(Ponto p, Lugares? l) => switch (_filtro) {
        _Tudo() => true,
        _Favoritos() => p.favorito,
        _Monumentos() => especieDoPonto(p, l).mundial > 0 || _iconesDeMonumentos.contains(p.icone),
        _SoDia() || _PorVer() => false,
      };

  void _filtra(Casa casa, Viagem v, _Filtro f) {
    _ida = null;
    setState(() {
      _filtro = f;
      _sel = {};
    });
    if (_rolo.hasClients) _rolo.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (f is _Tudo) {
        _mapa.currentState?.recentrar();
        return;
      }
      if (f is _PorVer) {
        // Vai logo à cidade onde se viu mais, com os teus sítios e os mais conhecidos dos que faltam.
        final z = sugestoesDe(casa)?.porVer(v).firstOrNull;
        if (z != null) _mapa.currentState?.enquadrar([...z.onde, for (final s in z.sitios.take(8)) s.lugar.coord], margens: _margens, perto: true);
        return;
      }
      final l = casa.cartas.lugares, c = [
        for (final (i, d) in v.dias.indexed) for (final p in d.paragens) if (_mostra(v, p, i, l)) p.coord,
        for (final p in v.pontos) if (_mostraPonto(p, l)) p.coord,
      ];
      if (c.isNotEmpty) _mapa.currentState?.enquadrar(c, margens: _margens, perto: true);
    });
  }

  List<PorVer> _porVerDe(Casa casa, Viagem v) => _filtro is _PorVer ? sugestoesDe(casa)?.porVer(v) ?? const [] : const [];

  List<Lugar> _sugeridos(Casa casa, Viagem v) {
    final s = sugestoesDe(casa);
    if (_filtro is _PorVer) return [for (final z in _porVerDe(casa, v)) for (final x in z.sitios) x.lugar];
    if (!_sugere || s == null || !Sugestoes.pode(v)) return const [];
    final o = <Lugar>{};
    for (var i = 0; i < v.dias.length; i++) {
      if (!_mostraDia(i)) continue;
      final z = s.naZona(v, i);
      o
        ..addAll(z.principais.map((x) => x.lugar))
        ..addAll(z.outros.take(8).map((x) => x.lugar));
    }
    return o.toList();
  }

  Widget _filtros(Casa casa, Viagem v) {
    final l = casa.cartas.lugares, f = _filtro;
    final fav = v.paragens.any((p) => p.favorito) || v.pontos.any((p) => p.favorito);
    final mon = v.paragens.any((p) => _monumento(especieDe(p, l))) || v.pontos.any((p) => _iconesDeMonumentos.contains(p.icone));
    final sitios = v.paragens.any((p) => !p.casa), sug = Sugestoes.pode(v) && sitios, falta = v.memoria() && !v.exemplo && sitios;
    if (!fav && !mon && !sug && !falta && (v.dias.length < 2 || widget.painel != null)) return const SizedBox();
    if (widget.painel != null) {
      // Por cima do mapa. Os dias já estão ao lado.
      return Wrap(spacing: 7, runSpacing: 7, children: [
        for (final (nome, on, novo) in [
          ('Tudo', f is _Tudo || f is _SoDia, const _Tudo() as _Filtro),
          if (fav) ('Favoritos', f is _Favoritos, const _Favoritos()),
          if (mon) ('Monumentos', f is _Monumentos, const _Monumentos()),
          if (falta) ('Por ver', f is _PorVer, const _PorVer()),
        ])
          ColoredBox(
              color: context.tons.papel,
              child: Escolhido(nome, on, () => _filtra(casa, v, on && novo is! _Tudo ? const _Tudo() : novo is _Tudo && f is! _Tudo && f is! _SoDia && widget.dia != null ? _SoDia(widget.dia!) : novo))),
        if (sug) ColoredBox(color: context.tons.papel, child: Escolhido('Sugestões', _sugere, () => setState(() => _sugere = !_sugere))),
      ]);
    }
    return SizedBox(
      height: 48,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 0, 14, 6), children: [
        for (final (nome, on, novo) in [
          ('Tudo', f is _Tudo, const _Tudo() as _Filtro),
          if (fav) ('Favoritos', f is _Favoritos, const _Favoritos()),
          if (mon) ('Monumentos', f is _Monumentos, const _Monumentos()),
          if (v.dias.length > 1)
            for (var i = 0; i < v.dias.length; i++) ('Dia ${i + 1}', f is _SoDia && f.dia == i, _SoDia(i)),
          if (falta) ('Por ver', f is _PorVer, const _PorVer()),
        ])
          Padding(padding: const EdgeInsets.only(right: 7), child: Escolhido(nome, on, () => _filtra(casa, v, on && novo is _PorVer ? const _Tudo() : novo))),
        if (sug) Escolhido('Sugestões', _sugere, () => setState(() => _sugere = !_sugere)),
      ]),
    );
  }

  // ---------- a lista leva o mapa ----------

  /// O sítio que está no cimo da lista passa a ser o escolhido.
  void _seguir(Casa casa, Viagem v) {
    final caixa = _caixa.currentContext?.findRenderObject();
    if (_aLevar || caixa is! RenderBox || !_rolo.hasClients || widget.desenha != null || _filtro is _PorVer) return;
    if (_rolo.offset <= 4) {
      if (_sel.isEmpty) return;
      setState(() => _sel = {});
      _leva(() => _mapa.currentState?.recentrar());
      return;
    }
    final topo = caixa.localToGlobal(Offset.zero).dy + 34;
    for (final p in v.paragens) {
      final r = _linhas[p.id]?.currentContext?.findRenderObject();
      if (r is! RenderBox || !r.attached || r.localToGlobal(Offset(0, r.size.height)).dy <= topo) continue;
      if (_sel.length == 1 && _sel.first == p.id) return;
      _daLista(p.id, p.coord, p);
      return;
    }
  }

  void _guardarDesenho(Casa casa, Viagem v, List<Coord> p) {
    final (i, n) = widget.desenha!;
    final d = v.dias[i];
    widget.aoAcabar();
    if (n + 1 >= d.paragens.length) return;
    final a = d.paragens[n], b = d.paragens[n + 1], todos = [a.coord, ...p.where((c) => c.valida), b.coord];
    final anular = casa.armazem.mudar(v, () {
      if (a.seguinte == Transporte.aviao) a.seguinte = Transporte.pe;
      d.desenhos[Dia.chave(a, b)] = Desenho(todos, comprimento(todos), a.seguinte);
    });
    avisar(context, 'Troço desenhado', anular: anular);
  }

  /// Escolhido no mapa: a lista desliza até lá, ou o diário ao lado.
  void _doMapa(Set<String> ids) {
    setState(() => _sel = ids);
    if (ids.isEmpty) return;
    if (widget.painel != null) {
      _doProprio = true;
      widget.aoSitio?.call(ids.first);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final c = _linhas[ids.first]?.currentContext;
      if (!mounted || c == null) return;
      _aLevar = true;
      await Scrollable.ensureVisible(c,
          alignment: .15, duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 280), curve: Curves.easeOut);
      _aLevar = false;
    });
  }

  void _leva(VoidCallback f) {
    if (_espera != null) {
      _ida = f;
      return;
    }
    f();
    _espera = Timer(const Duration(milliseconds: 170), () {
      _espera = null;
      final g = _ida;
      _ida = null;
      if (g != null && mounted) _leva(g);
    });
  }

  /// Escolhido na lista: o mapa vai até lá.
  void _daLista(String id, Coord c, [Paragem? p]) {
    setState(() => _sel = {id});
    _leva(() {
      final m = _mapa.currentState;
      if (m == null) return;
      if (p != null && Passeio.de(p) != null) {
        m.enquadrar([for (final s in Passeio.de(p)!.passos) s.coord], margens: _margens, perto: true);
      } else {
        // Um sítio isolado e sem ruas mostra-se de mais longe, com a terra à volta.
        final v = Casa.de(context).armazem.viagem(widget.id), so = v != null && !v.paragens.any((q) => q.id != id && km(q.coord, c) < 3.5);
        m.irPara(Camara(c.lon, vert(c.lat), so ? m.ateOnde(c, 4000) : m.destino.k < 4000 ? 4000 : m.destino.k));
      }
    });
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id);
        if (v == null) return const SizedBox();
        final cartas = casa.cartas, lugares = cartas.lugares, t = context.tons, desenha = widget.desenha;
        final aoLado = widget.painel != null, todos = cartas.pontosDe(v);
        // Com muito mapa, abre-se no destino. O voo desde casa fica para quem afastar.
        final la = !aoLado ? const <Coord>[] : [for (final p in v.paragens) if (visita(p, lugares)) p.coord, for (final p in v.pontos) p.coord];
        final tudo = la.isEmpty ? todos : la, vazio = v.paragens.every((p) => p.casa) && v.pontos.isEmpty;
        final passeios = [for (final p in v.paragens) if (Passeio.de(p) case final x?) (p, x)];
        final dica = desenha != null
            ? 'Desenha com o ${Aparelho.pc ? 'rato' : 'dedo'} o caminho'
            : vazio
                ? '${Aparelho.pc ? 'Carrega' : 'Toca'} no + para juntar sítios'
                : '';
        final dia = {for (final (i, d) in v.dias.indexed) for (final p in d.paragens) p: i}, linhas = _filtro is _Tudo || _filtro is _SoDia;
        return MapaELista(
          mapa: _mapa,
          semFolga: aoLado,
          cima: desenha == null && !aoLado ? _filtros(casa, v) : null,
          filhos: [
            VistaMapa(
              cartas,
              CenaMapa(
                casa: casaNoMapa(v, lugares),
                agrupa: true,
                linhas: [
                  for (final (i, d) in v.dias.indexed) if (linhas && _mostraDia(i)) ...[
                    for (final e in [cartas.voltas(v, i).$1, cartas.voltas(v, i).$2])
                      if (e != null) LinhaMapa(e.pontos, e.modo),
                    for (final (n, e) in cartas.trocos(d).indexed) LinhaMapa(e.pontos, e.modo, apagada: desenha != null && desenha != (i, n)),
                  ],
                  for (final (p, x) in passeios)
                    if (linhas && _mostraDia(dia[p]!)) for (final e in cartas.doPasseio(p, x)) LinhaMapa(e.pontos, e.modo),
                ],
                paragens: marcasDaViagem(v, lugares, _sel, t, mostra: (p) => _mostra(v, p, dia[p]!, lugares)),
                passos: [
                  for (final (p, x) in passeios)
                    if (_mostra(v, p, dia[p]!, lugares)) for (final (i, n) in x.nomes(p, lugares).indexed) MarcaMapa(n, x.passos[i].coord),
                ],
                dormidas: linhas ? marcasDasCamas(v) : const [],
                pontos: [for (final p in v.pontos) if (!_sel.contains(p.id) && _mostraPonto(p, lugares)) p],
                destaque: v.pontos.where((p) => _sel.contains(p.id)).firstOrNull,
                folgada: true,
                apagaOpcionais: !v.memoria(),
                monumentos: desenha == null ? _sugeridos(casa, v) : const [],
                comNome: {for (final z in _porVerDe(casa, v)) for (final s in z.sitios.take(6)) s.lugar},
              ),
              key: _mapa,
              descricao: 'Mapa da viagem ${v.nome}',
              inicio: tudo,
              margens: _margens,
              ate: tudo.toSet().length < 2 ? 900 : 14000,
              escala: const Offset(16, 26),
              reservado: [
                (s) => Rect.fromLTWH(s.width - 66, s.height - 164, 66, 164),
                (s) => Rect.fromLTWH(s.width - 66, 0, 66, 116),
              ],
              aoDesenhar: desenha == null ? null : (p) => _guardarDesenho(casa, v, p),
              aoTocar: desenha != null ? null : (_, o) {
                if (o is GrupoDeMarcas) {
                  final l = [for (final m in o.marcas) if (m.origem case final Paragem p) p];
                  if (l.any((p) => km(p.coord, l.first.coord) > .03)) {
                    _mapa.currentState?.enquadrar([for (final p in l) p.coord], margens: _margens, perto: true);
                  }
                  _doMapa({for (final p in l) p.id});
                } else if (o is Lugar) {
                  abrirSugestaoDoMapa(context, v, o, switch (_filtro) { _SoDia(:final dia) => dia, _ => null });
                } else {
                  _doMapa(switch (o) { final Paragem p => {p.id}, final Ponto p => {p.id}, final Alojamento a => {a.id}, _ => {} });
                }
              },
            ),
            Positioned(
              right: 14,
              top: 12,
              child: BotaoIcone(Tracos.mais, 'Novo sítio', () {
                final m = _mapa.currentState;
                if (m != null) novoSitio(context, v, perto: tudo.isEmpty ? [m.centro] : [for (final p in v.paragens) if (!p.casa) p.coord, if (v.paragens.every((p) => p.casa)) m.centro], dia: switch (_filtro) { _SoDia(:final dia) => dia, _ => null });
              }, noMapa: true),
            ),
            if (dica.isNotEmpty)
              Positioned(
                left: 14,
                right: 76,
                bottom: 40,
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      color: t.papel,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      child: Text(dica, style: context.italico.copyWith(color: desenha != null ? t.destaque : t.tinta, height: 1.25)),
                    ),
                  ),
                ),
              ),
            if (desenha != null)
              Positioned(left: 14, top: 12, child: BotaoIcone(Tracos.fechar, 'Desistir do desenho', widget.aoAcabar, noMapa: true)),
            if (aoLado && desenha == null) Positioned(left: 14, top: 12, right: 76, child: _filtros(casa, v)),
            BotoesGps(_mapa, viagem: v.id, topo: 64),
            BotoesZoom(_mapa),
          ],
          lista: widget.painel ?? NotificationListener<ScrollUpdateNotification>(
            key: _caixa,
            onNotification: (_) {
              if (!_porVer) {
                _porVer = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _porVer = false;
                  if (mounted) _seguir(casa, v);
                });
              }
              return false;
            },
            child: ListView(
                controller: _rolo,
                // Todas as linhas ficam feitas, para a lista poder ir ter com qualquer sítio.
                cacheExtent: 60000,
                padding: EdgeInsets.fromLTRB(14, 0, 14, 24 + MediaQuery.viewPaddingOf(context).bottom),
                children: _lista(casa, v)),
          ),
        );
      });

  List<Widget> _lista(Casa casa, Viagem v) {
    final t = context.tons, l = casa.cartas.lugares, n = numerosDaViagem(v, l), tudo = _filtro is _Tudo;
    Widget linha(String id, Widget selo, String nome, String nota, VoidCallback f, {String? foto, VoidCallback? abre}) {
      final on = _sel.contains(id);
      return Semantics(
        key: _linhas[id] ??= GlobalKey(),
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: f,
          child: Container(
            // A altura não muda ao escolher, para a lista não saltar.
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.only(left: 8, top: 5, bottom: 5),
            color: on ? t.destaque.withOpacity(.13) : null,
            child: Row(children: [
              SizedBox(width: 30, child: Center(child: selo)),
              const SizedBox(width: 12),
              if (foto != null) ...[
                SizedBox(width: 46, height: 46, child: Foto(foto, descricao: 'Foto de $nome')),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nome, style: context.nome),
                  if (nota.isNotEmpty) Text(nota, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                ]),
              ),
              SizedBox(width: 46, child: on && abre != null ? BotaoIcone(Tracos.voltar, 'Abrir $nome', abre, virado: true, cor: t.suave) : null),
            ]),
          ),
        ),
      );
    }

    Widget cabeca(String a, String b) => Padding(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
          child: Text.rich(TextSpan(text: a, style: context.titulo(22), children: [TextSpan(text: b.isEmpty ? '' : '  $b', style: context.italico.copyWith(fontSize: 15))])),
        );
    if (_filtro is _PorVer) {
      final z = _porVerDe(casa, v);
      return [
        if (z.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(8, 16, 8, 0), child: Text('Não conheço mais monumentos ao pé de onde estiveste.', style: context.italico)),
        for (final x in z) ...[
          cabeca('Por ver', 'em ${x.cidade}, ao pé de onde estiveste'),
          for (final s in x.sitios)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LinhaDeSugestao(s,
                  nota: s.tipo,
                  aoAbrir: () => abrirSugestaoDoMapa(context, v, s.lugar, null),
                  fim: Padding(padding: const EdgeInsets.only(left: 8), child: Text(s.km < .95 ? '${math.max((s.km * 20).round() * 50, 50)} m' : quilometros(s.km), style: context.italico.copyWith(fontSize: 15)))),
            ),
        ],
      ];
    }
    return [
      for (final (i, d) in v.dias.indexed)
        if (d.paragens.any((p) => _mostra(v, p, i, l))) ...[
          if (v.dias.length > 1) cabeca('Dia ${i + 1}', v.semDatas ? '' : nomeDoDia(v, i).toLowerCase()),
          for (final p in d.paragens)
            if (_mostra(v, p, i, l)) if (especieDe(p, l) case final e)
              linha(
                  p.id,
                  e.passagem ? SeloDePassagem(e) : Numero(n[p] ?? 0, cheio: _sel.contains(p.id), favorito: p.favorito),
                  p.nome,
                  [
                    if (e.casa) papelDaCasa(v, p) else if (identical(p, partidaDe(v))) 'Partida' else if (identical(p, regressoDe(v))) 'Regresso' else p.hora,
                    if (e.mundial > 0) 'Património Mundial',
                  ].where((s) => s.isNotEmpty).join(', '),
                  () => _daLista(p.id, p.coord, p),
                  foto: p.rosto,
                  abre: () => abrirSitio(context, v, p, noMapa: (_) {})),
        ],
      if (tudo && v.alojamentos.any((a) => !a.bordo)) ...[
        cabeca(v.memoria() ? 'Onde dormiste' : 'Onde dormes', ''),
        for (final a in v.alojamentos)
          if (!a.bordo) linha(a.id, const SeloCama(), a.nome, a.morada, () => _daLista(a.id, a.coord)),
      ],
      if (v.pontos.any((p) => _mostraPonto(p, l))) ...[
        cabeca('Sem dia marcado', ''),
        for (final p in v.pontos)
          if (_mostraPonto(p, l)) linha(p.id, IconePonto(p.icone, cor: p.favorito ? t.favorito : t.tinta, tamanho: 22), p.nome, !v.memoria() && p.opcional ? 'Se der tempo' : '', () => _daLista(p.id, p.coord),
              abre: () => abrirPonto(context, v, p)),
      ],
      if (tudo) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: SeccaoAcerto(v)),
      // Espaço para o último sítio também poder chegar ao cimo.
      SizedBox(height: MediaQuery.sizeOf(context).height * .3),
    ];
  }
}

/// O número de um sítio, num círculo.
class Numero extends StatelessWidget {
  const Numero(this.n, {super.key, this.cheio = false, this.favorito = false});
  final int n;
  final bool cheio, favorito;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, cor = favorito ? t.favorito : t.destaque;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: cheio ? cor : t.papel, shape: BoxShape.circle, border: Border.all(color: cor, width: favorito ? 1.8 : 1.3)),
      child: Text('$n', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: n > 99 ? 12 : 15, height: 1.1, color: cheio ? t.papel : cor)),
    );
  }
}

/// A casa, um aeroporto ou uma estação. Sem ícone, é só um ponto.
class SeloDePassagem extends StatelessWidget {
  const SeloDePassagem(this.e, {super.key});
  final Especie e;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    if (e.icone >= 0) return IconePonto(e.icone, cor: e.casa ? t.tinta : t.suave, tamanho: 21);
    return Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: t.suave));
  }
}

/// O que se espera da viagem, antes de ela acontecer.
class Expetativas extends StatelessWidget {
  const Expetativas(this.v, {super.key});
  final Viagem v;

  @override
  Widget build(BuildContext context) => _expetativas(context, v);
  Widget _expetativas(BuildContext context, Viagem v) => Nota(
      v.espera,
      'O que esperas desta viagem?',
      () => escreverNaViagem(context, v, 'O que espero', v.espera, (x, s) => x.espera = s,
          dica: 'O que não queres perder, o que imaginas', ajuda: 'No fim da viagem, aparece ao lado do balanço.'),
      titulo: 'O que espero desta viagem');
}

/// Como correu, face ao que se esperava.
class Balanco extends StatelessWidget {
  const Balanco(this.v, {super.key});
  final Viagem v;

  @override
  Widget build(BuildContext context) {
    if (!v.temBalanco && v.espera.isEmpty) return Nota('', 'Como correu esta viagem?', () => folhaDoBalanco(context, v));
    Widget parte(String nome, String texto) => texto.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text.rich(TextSpan(
                text: '$nome  ', style: context.italico, children: [TextSpan(text: texto, style: context.corpo.copyWith(fontSize: 17))])));
    return Semantics(
      container: true,
      button: true,
      hint: 'Tocar para mudar o balanço',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => folhaDoBalanco(context, v),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tons.linha))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              SizedBox(width: 170, child: Pinos(v.balanco, altura: 40)),
              const SizedBox(width: 14),
              Expanded(
                  child: Text(v.balanco == 0 ? 'Como correu?' : balancos[v.balanco - 1], style: context.titulo(21))),
            ]),
            parte('Esperava', v.espera),
            parte('O melhor', v.melhor),
            parte('O pior', v.pior),
          ]),
        ),
      ),
    );
  }
}
