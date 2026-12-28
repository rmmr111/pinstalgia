import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dados/cabo.dart';
import '../dados/especie.dart';
import '../dados/fotos_por_dia.dart' show moverFoto;
import '../dados/modelos.dart';
import '../dados/opcoes_da_foto.dart';
import '../dados/palavras.dart';
import '../dados/passeio.dart';
import '../dados/resumo.dart';
import '../ui/casa.dart';
import '../ui/diario.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'ficheiros.dart' show juntarFotosPorDia;
import 'folhas.dart' show sinais;
import 'ruas.dart' show Interruptor;
import 'sitio.dart';

String _horaDaFoto(Paragem p, String f) => switch (p.tiradas[f]) {
      final t? => '${t.quando.hour.toString().padLeft(2, '0')}:${t.quando.minute.toString().padLeft(2, '0')}',
      _ => p.hora,
    };

String _diaDaFoto(Viagem v, int dia) => v.semDatas ? '' : 'dia ${dia + 1}';

/// O álbum: todas as fotos num carrossel e, por baixo, cada dia com uma foto, o texto e os sítios lado a lado.
class ParteAlbum extends StatefulWidget {
  const ParteAlbum(this.id, {super.key, this.foto, this.dia});
  final String id;

  /// Com as fotos ao lado, só se mostra este dia. Nulo mostra todos.
  final int? dia;

  /// A foto onde o carrossel abre. Sem ela, abre na capa.
  final String? foto;

  @override
  State<ParteAlbum> createState() => _ParteAlbumState();
}

class _ParteAlbumState extends State<ParteAlbum> {
  PageController? _paginas;
  int _qual = 0;
  static const _fracao = .91;

  /// Com dois dedos no ecrã, nada desliza: só se aproxima a foto.
  bool _aproxima = false;
  int _dedos = 0;

  /// A fila de fotos por baixo da grande, num computador.
  final _fila = ScrollController();
  static const _passo = 96.0;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_tecla);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_tecla);
    _paginas?.dispose();
    _fila.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ParteAlbum o) {
    super.didUpdateWidget(o);
    final d = widget.dia, v = Casa.de(context).armazem.viagem(widget.id);
    if (d == null || d == o.dia || v == null) return;
    final i = fotosPorOrdem(v).indexWhere((x) => x.$2 == d);
    if (i >= 0) _qual = i;
    _mostraNaFila();
  }

  /// As setas do teclado passam as fotos, se não houver nada aberto por cima.
  bool _tecla(KeyEvent e) {
    if (e is KeyUpEvent || !mounted || Palco.de(context) == null || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final d = e.logicalKey == LogicalKeyboardKey.arrowRight ? 1 : e.logicalKey == LogicalKeyboardKey.arrowLeft ? -1 : 0;
    if (d == 0) return false;
    _vaiA(_qual + d);
    return true;
  }

  void _vaiA(int i) {
    final v = Casa.de(context).armazem.viagem(widget.id), n = v == null ? 0 : fotosPorOrdem(v).length;
    if (i < 0 || i >= n || i == _qual) return;
    setState(() => _qual = i);
    _mostraNaFila();
  }

  void _mostraNaFila() => quandoHouver(() => !mounted || _fila.hasClients, () {
        if (!mounted) return;
        final p = _fila.position, onde = (_qual * _passo + _passo / 2 - p.viewportDimension / 2).clamp(p.minScrollExtent, p.maxScrollExtent);
        _fila.animateTo(onde, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  /// A foto em grande no lado esquerdo, com as outras numa fila.
  Widget _emGrande(Viagem v, List<(String, int, Paragem)> l) {
    final t = context.tons;
    if (l.isEmpty) return Center(child: Text('As fotos aparecem aqui.', style: context.italico.copyWith(fontSize: 18)));
    final (f, dia, p) = l[_qual];
    return Padding(
      padding: const EdgeInsets.fromLTRB(44, 34, 44, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: GestureDetector(
            onSecondaryTap: () => menuDaFoto(context, v, f),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 140),
              child: FotoInteira(f, 'Foto de ${nomeNaFoto(p)}', key: ValueKey(f)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                  TextSpan(text: nomeNaFoto(p), style: context.nome.copyWith(fontSize: 21), children: [
                    TextSpan(text: '   ${[if (!v.semDatas) nomeDoDia(v, dia).split(', ').last, _horaDaFoto(p, f)].where((s) => s.isNotEmpty).join(', ')}', style: context.italico),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              if (v.legendas[f] case final s?) Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.corpo.copyWith(fontSize: 17)),
            ]),
          ),
          const SizedBox(width: 14),
          BotaoIcone(Tracos.menu, 'Opções da foto', () => menuDaFoto(context, v, f)),
          BotaoIcone(Tracos.voltar, 'Foto anterior', _qual == 0 ? null : () => _vaiA(_qual - 1)),
          Text('${_qual + 1} de ${l.length}', style: context.italico),
          BotaoIcone(Tracos.voltar, 'Foto seguinte', _qual == l.length - 1 ? null : () => _vaiA(_qual + 1), virado: true),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 68,
          child: DeLado(
            _fila,
            child: ListView.builder(
              controller: _fila,
              scrollDirection: Axis.horizontal,
              itemExtent: _passo,
              itemCount: l.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Container(
                  foregroundDecoration: i == _qual ? BoxDecoration(border: Border.all(color: t.destaque, width: 2.5)) : null,
                  child: Foto(l[i].$1, corte: v.corteDe(l[i].$1), descricao: 'Foto ${i + 1}', aoTocar: () => _vaiA(i)),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// Um dia no painel: o que se escreveu e, sítio a sítio, as fotos todas.
  Widget? _diaAoLado(Casa casa, Viagem v, List<(String, int, Paragem)> l, int i) {
    final d = v.dias[i], sitios = [for (final p in d.paragens) if (p.fotos.isNotEmpty) p], t = context.tons;
    if (sitios.isEmpty && d.texto.isEmpty) return null;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 22),
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: t.linha))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(v.semDatas ? 'Momentos' : 'Dia ${i + 1}', style: context.titulo(30)),
        if (!v.semDatas) Text(nomeDoDia(v, i).toLowerCase(), style: context.italico),
        if (d.texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(d.texto, style: context.corpo)),
        _resumo(casa, v, i),
        for (final p in sitios) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 7),
            child: Text.rich(TextSpan(text: nomeNaFoto(p), style: context.nome, children: [TextSpan(text: p.hora.isEmpty ? '' : '  ${p.hora}', style: context.italico.copyWith(fontSize: 15))])),
          ),
          GridView.count(
            crossAxisCount: 3,
            crossAxisSpacing: 5,
            mainAxisSpacing: 5,
            childAspectRatio: 4 / 3,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final f in p.fotos)
                GestureDetector(
                  onSecondaryTap: () => menuDaFoto(context, v, f),
                  child: Container(
                    foregroundDecoration: l[_qual].$1 == f ? BoxDecoration(border: Border.all(color: t.destaque, width: 2.5)) : null,
                    child: Foto(f, corte: v.corteDe(f), descricao: 'Foto de ${nomeNaFoto(p)}', aoTocar: () => _vaiA(l.indexWhere((x) => x.$1 == f))),
                  ),
                ),
            ],
          ),
        ],
      ]),
    );
  }

  void _dedo(int n) {
    _dedos = (_dedos + n).clamp(0, 10);
    final a = _dedos > 1;
    if (a != _aproxima) setState(() => _aproxima = a);
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id);
        if (v == null) return const SizedBox();
        final l = fotosPorOrdem(v);
        if (_paginas == null) {
          // Abre na capa, se alguém a escolheu.
          final f = widget.foto ?? v.capa, i = f.isEmpty ? 0 : l.indexWhere((x) => x.$1 == f);
          _qual = i < 0 ? 0 : i;
          _paginas = PageController(viewportFraction: _fracao, initialPage: _qual);
          if (_qual > 0 && Palco.largo(context)) _mostraNaFila();
        }
        if (l.isNotEmpty && _qual >= l.length) _qual = l.length - 1;
        if (Palco.largo(context)) {
          return ComMais('Adicionar fotos', () => juntarFotosPorDia(context, v), child: Column(children: [NoPalco(_emGrande(v, l)), Expanded(child: ListView(
            key: ValueKey(widget.dia),
            padding: const EdgeInsets.only(top: 4, bottom: ComMais.espaco),
            children: [
              if (l.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
                  child: Text('Ainda não há fotos. Junta-as no +: cada uma vai para o dia e o sítio onde foi tirada.', style: context.nota),
                ),
              for (var i = 0; i < v.dias.length; i++)
                if (widget.dia == null || widget.dia == i)
                  _diaAoLado(casa, v, l, i) ??
                      (widget.dia == i ? Padding(padding: const EdgeInsets.all(22), child: Text('Sem fotos neste dia.', style: context.italico)) : const SizedBox()),
            ],
          ))]));
        }
        return ComMais('Adicionar fotos', () => juntarFotosPorDia(context, v), child: ListView(
          physics: _aproxima ? const NeverScrollableScrollPhysics() : null,
          padding: EdgeInsets.only(top: 14, bottom: ComMais.espaco + MediaQuery.viewPaddingOf(context).bottom),
          children: [
            if (l.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
                child: Text('Ainda não há fotos. Junta-as no +: cada uma vai para o dia e o sítio onde foi tirada.', style: context.nota),
              )
            else
              ..._carrossel(v, l),
            for (var i = 0; i < v.dias.length; i++)
              if (_dia(casa, v, i) case final w?) w,
          ],
        ));
      });

  List<Widget> _carrossel(Viagem v, List<(String, int, Paragem)> l) {
    final (f, dia, p) = l[_qual];
    final largo = MediaQuery.sizeOf(context).width;
    return [
      Listener(
        onPointerDown: (_) => _dedo(1),
        onPointerUp: (_) => _dedo(-1),
        onPointerCancel: (_) => _dedo(-1),
        child: SizedBox(
          // Sempre 4 por 3, deitada, com só uma ponta das vizinhas.
          height: (largo * _fracao - 6) * .75,
          child: PageView.builder(
            controller: _paginas,
            physics: _aproxima ? const NeverScrollableScrollPhysics() : null,
            itemCount: l.length,
            onPageChanged: (i) => setState(() => _qual = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => popupDaFoto(context, v, l[i].$1),
                onLongPress: () => menuDaFoto(context, v, l[i].$1),
                onSecondaryTap: () => menuDaFoto(context, v, l[i].$1),
                child: Aproximar(child: Foto(l[i].$1, proporcao: 4 / 3, corte: v.corteDe(l[i].$1), descricao: 'Foto de ${nomeNaFoto(l[i].$3)}')),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text([nomeNaFoto(p), _diaDaFoto(v, dia)].where((s) => s.isNotEmpty).join(', '), style: context.italico)),
            const SizedBox(width: 12),
            Ligacao('${_qual + 1} de ${l.length}', () => _grelha(v, l), icone: Tracos.grelha, corpo: 15),
          ]),
          if (v.legendas[f] case final t?) Text(t, style: context.corpo.copyWith(fontSize: 17)),
        ]),
      ),
    ];
  }

  /// Todas as fotos, dia a dia. Escolher uma leva o carrossel até ela.
  Future<void> _grelha(Viagem v, List<(String, int, Paragem)> l) async {
    final i = await abrirFolha<int>(
        context,
        'Todas as fotos',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              for (var d = 0; d < v.dias.length; d++)
                if (l.any((x) => x.$2 == d)) ...[
                  if (!v.semDatas) Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text('Dia ${d + 1}, ${nomeDoDia(v, d).toLowerCase()}', style: c.italico)),
                  GridView.count(
                    crossAxisCount: 4,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final (k, x) in l.indexed)
                        if (x.$2 == d)
                          Container(
                            foregroundDecoration: k == _qual ? BoxDecoration(border: Border.all(color: c.tons.destaque, width: 3)) : null,
                            child: Foto(x.$1, corte: v.corteDe(x.$1), descricao: 'Foto ${k + 1}, ${nomeNaFoto(x.$3)}', aoTocar: () => Navigator.pop(c, k)),
                          ),
                    ],
                  ),
                ],
            ]));
    if (i == null || !mounted) return;
    setState(() => _qual = i);
    if (_paginas!.hasClients) _paginas!.jumpToPage(i);
  }

  /// Só o que existe. Um dia sem fotos nem texto não aparece.
  Widget? _dia(Casa casa, Viagem v, int i) {
    final d = v.dias[i], foto = d.fotoDoDia;
    final sitios = [for (final p in d.paragens) if (p.fotos.isNotEmpty) p];
    if (foto == null && d.texto.isEmpty) return null;
    // Com um só sítio e uma só foto, a do dia já a mostra.
    final lista = sitios.length == 1 && sitios.first.fotos.length == 1 && visita(sitios.first, casa.cartas.lugares) ? const <Paragem>[] : sitios;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 22),
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tons.linha))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(v.semDatas ? 'Momentos' : 'Dia ${i + 1}', style: context.titulo(30)),
        if (!v.semDatas) Text(nomeDoDia(v, i).toLowerCase(), style: context.italico),
        if (foto != null) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onLongPress: () => escolherFotoDoDia(context, v, i),
            onSecondaryTap: () => escolherFotoDoDia(context, v, i),
            child: Foto(foto, proporcao: 16 / 9, corte: v.corteDe(foto), descricao: 'Foto do dia', aoTocar: () => popupDaFoto(context, v, foto)),
          ),
        ],
        if (d.texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(d.texto, style: context.corpo)),
        _resumo(casa, v, i),
        if (lista.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final p in lista)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: SizedBox(
                      width: 122,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: 122,
                          height: 122,
                          child: Foto(p.rosto!, corte: v.corteDe(p.rosto!), descricao: 'Fotos de ${nomeNaFoto(p)}', aoTocar: () => popupDaFoto(context, v, p.rosto!)),
                        ),
                        const SizedBox(height: 6),
                        Text(nomeNaFoto(p), maxLines: 3, overflow: TextOverflow.ellipsis, style: context.nome.copyWith(fontSize: 16)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }

  /// Quantos sítios, o que se andou de cada maneira, e o caminho para o diário desse dia.
  Widget _resumo(Casa casa, Viagem v, int i) {
    final t = context.tons, n = sitiosDoDia(v.dias[i], casa.cartas.lugares), ir = NaViagem.de(context);
    final por = andadoPorTransporte([
      ...casa.cartas.doDia(v, i),
      for (final p in v.dias[i].paragens)
        if (Passeio.de(p) case final x?) ...casa.cartas.doPasseio(p, x),
    ]);
    Widget um(String icone, String s) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icone(icone, cor: t.suave, tamanho: 19),
          const SizedBox(width: 6),
          Text(s, style: context.italico.copyWith(fontSize: 15)),
        ]);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 18, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (n > 0) um(Tracos.pino, conta(n, 'sítio', 'sítios')),
        for (final (modo, km, minutos) in por)
          um(sinais[modo]!, modo == Transporte.aviao ? distancia(km) : '${distancia(km)}, ${duracao(minutos)}'),
        if (ir != null) Ligacao('Ver no diário', () => ir.noDiario(i), corpo: 15, cor: t.destaque),
      ]),
    );
  }
}

/// Uma foto por inteiro, sem cortes.
class FotoInteira extends StatelessWidget {
  const FotoInteira(this.nome, this.descricao, {super.key});
  final String nome, descricao;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (c, l) => Center(
          child: Image.file(
            Casa.de(context).armazem.ficheiroDaFoto(nome),
            fit: BoxFit.contain,
            cacheWidth: l.maxWidth.isFinite ? (l.maxWidth * MediaQuery.devicePixelRatioOf(c) * 1.6).round() : null,
            semanticLabel: descricao,
            errorBuilder: (_, __, ___) => ColoredBox(color: context.tons.linha, child: Center(child: Icone(Tracos.camara, cor: context.tons.suave))),
          ),
        ),
      );
}

/// Aproxima com dois dedos. Ao largar, volta ao tamanho normal.
class Aproximar extends StatefulWidget {
  const Aproximar({super.key, required this.child});
  final Widget child;

  @override
  State<Aproximar> createState() => _AproximarState();
}

class _AproximarState extends State<Aproximar> with SingleTickerProviderStateMixin {
  final _onde = TransformationController();
  late final AnimationController _volta;
  Matrix4Tween? _caminho;

  @override
  void initState() {
    super.initState();
    _volta = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
      ..addListener(() {
        if (_caminho case final c?) _onde.value = c.transform(Curves.easeOut.transform(_volta.value));
      });
  }

  @override
  void dispose() {
    _volta.dispose();
    _onde.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: _onde,
        maxScale: 5,
        panEnabled: false,
        onInteractionStart: (_) => _volta.stop(),
        onInteractionEnd: (_) {
          if (_onde.value.getMaxScaleOnAxis() <= 1.001) return;
          _caminho = Matrix4Tween(begin: _onde.value.clone(), end: Matrix4.identity());
          _volta.forward(from: 0);
        },
        child: SizedBox.expand(child: widget.child),
      );
}

/// A foto um pouco maior, por cima da página, com o sítio, o dia e a hora. Deslizar mostra as outras do mesmo sítio.
/// [comSitio] acrescenta o caminho para o painel do sítio.
Future<void> popupDaFoto(BuildContext context, Viagem v, String f, {bool comSitio = true}) async {
  final ir = NaViagem.de(context)?.noMapa;
  final p = await showDialog<Paragem>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (_) => _Popup(v.id, f, comSitio),
  );
  if (p != null && context.mounted) await abrirSitio(context, v, p, noMapa: ir);
}

class _Popup extends StatefulWidget {
  const _Popup(this.viagem, this.foto, this.comSitio);
  final String viagem, foto;
  final bool comSitio;

  @override
  State<_Popup> createState() => _PopupState();
}

class _PopupState extends State<_Popup> {
  late String _foto = widget.foto;
  late final String? _sitio;
  PageController? _paginas;
  bool _comecou = false, _aproxima = false;
  int _dedos = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    final v = Casa.de(context).armazem.viagem(widget.viagem), e = v == null ? null : ondeEsta(v, _foto);
    _sitio = e?.$2.id;
    _paginas = PageController(initialPage: e == null ? 0 : e.$2.fotos.indexOf(_foto));
  }

  @override
  void dispose() {
    _paginas?.dispose();
    super.dispose();
  }

  /// Se a foto saiu daqui, o popup fecha, para se poder tocar em "Anular".
  Future<void> _menu(Viagem v, String f) async {
    if (await menuDaFoto(context, v, f) && mounted) Navigator.pop(context);
  }

  void _dedo(int n) {
    _dedos = (_dedos + n).clamp(0, 10);
    if ((_dedos > 1) != _aproxima) setState(() => _aproxima = _dedos > 1);
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.viagem), p = v?.paragens.where((p) => p.id == _sitio).firstOrNull;
        if (v == null || p == null || p.fotos.isEmpty) return const SizedBox();
        var i = p.fotos.indexOf(_foto);
        if (i < 0) i = (_paginas!.hasClients ? _paginas!.page?.round() ?? 0 : 0).clamp(0, p.fotos.length - 1);
        final f = p.fotos[i], dia = v.dias.indexWhere((d) => d.paragens.contains(p)), s = MediaQuery.sizeOf(context);
        return Dialog(
          backgroundColor: context.tons.papel,
          elevation: 0,
          shape: const RoundedRectangleBorder(),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Listener(
                onPointerDown: (_) => _dedo(1),
                onPointerUp: (_) => _dedo(-1),
                onPointerCancel: (_) => _dedo(-1),
                child: SizedBox(
                  height: (s.width - 48).clamp(180, s.height * .56),
                  child: PageView.builder(
                    controller: _paginas,
                    physics: _aproxima ? const NeverScrollableScrollPhysics() : null,
                    itemCount: p.fotos.length,
                    onPageChanged: (n) => setState(() => _foto = p.fotos[n]),
                    itemBuilder: (_, n) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPress: () => _menu(v, p.fotos[n]),
                        onSecondaryTap: () => _menu(v, p.fotos[n]),
                        child: Aproximar(child: FotoInteira(p.fotos[n], 'Foto de ${p.nome}'))),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(nomeNaFoto(p), style: context.nome),
                        Text([_diaDaFoto(v, dia), _horaDaFoto(p, f), if (p.fotos.length > 1) '${i + 1} de ${p.fotos.length}'].where((s) => s.isNotEmpty).join(', '),
                            style: context.italico.copyWith(fontSize: 15)),
                        if (v.legendas[f] case final t?) Padding(padding: const EdgeInsets.only(top: 6), child: Text(t, style: context.corpo.copyWith(fontSize: 17))),
                        if (widget.comSitio) Ligacao('Ver sítio', () => Navigator.pop(context, p), corpo: 16, cor: context.tons.destaque),
                      ]),
                    ),
                  ),
                  BotaoIcone(Tracos.menu, 'Opções da foto', () => _menu(v, f)),
                ]),
              ),
            ]),
          ),
        );
      });
}

/// Uma ação numa folha, com um risco fino por cima.
class _Acao extends StatelessWidget {
  const _Acao(this.icone, this.nome, this.aoTocar, {this.nota = '', this.perigo = false});
  final String icone, nome, nota;
  final VoidCallback aoTocar;
  final bool perigo;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, cor = perigo ? t.perigo : t.tinta;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            Icone(icone, cor: cor, tamanho: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.nome.copyWith(color: cor)),
                if (nota.isNotEmpty) Text(nota, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.italico.copyWith(fontSize: 15)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Tudo o que se pode fazer a uma foto já guardada. Verdadeiro se ela saiu do sítio onde estava.
Future<bool> menuDaFoto(BuildContext context, Viagem viagem, String f) async =>
    await abrirFolha<bool>(
    context,
    'Foto',
    (_) => Atento((c, casa) {
          final v = casa.armazem.viagem(viagem.id), e = v == null ? null : ondeEsta(v, f);
          if (v == null || e == null) return const SizedBox();
          final (d, p) = e;
          void muda(VoidCallback x) => casa.armazem.mudar(v, x);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Interruptor('Capa do sítio', p.nome, p.rosto == f, p.rosto == f && p.capa != f ? null : (on) => muda(() => p.capa = on ? f : '')),
            if (!v.semDatas) Interruptor('Foto do dia', 'Dia ${v.dias.indexOf(d) + 1}, no álbum', d.fotoDoDia == f, d.fotoDoDia == f && d.foto != f ? null : (on) => muda(() => d.foto = on ? f : '')),
            Interruptor('Capa da viagem', 'Onde o álbum abre', v.capa == f, (on) => muda(() => v.capa = on ? f : '')),
            _Acao(Tracos.corte, 'Ajustar corte', () => _ajustarCorte(c, v, f), nota: 'Que parte se vê no álbum e no diário'),
            _Acao(Tracos.lapis, 'Descrição', () async {
              final t = await escrever(c, 'Descrição', v.legendas[f] ?? '', dica: 'Opcional. Aparece por baixo da foto');
              if (t != null) muda(() => t.isEmpty ? v.legendas.remove(f) : v.legendas[f] = t);
            }, nota: v.legendas[f] ?? 'Opcional'),
            if (v.paragens.length > 1)
              _Acao(Tracos.pino, 'Mudar de sítio', () async {
                final para = await _escolherSitio(c, v, p);
                if (para == null || !c.mounted) return;
                Navigator.pop(c, true);
                if (context.mounted) avisar(context, 'A foto passou para ${para.nome}', anular: casa.armazem.mudar(v, () => moverFoto(v, f, para)));
              }),
            _Acao(Tracos.lixo, 'Apagar foto', () {
              Navigator.pop(c, true);
              final anular = casa.armazem.mudar(v, () => tirarFoto(p, f));
              if (context.mounted) avisar(context, 'Foto apagada da viagem', anular: anular);
            }, perigo: true),
          ]);
        })) ??
    false;

/// Arrastar a foto para cima ou para baixo dentro da moldura do carrossel.
Future<void> _ajustarCorte(BuildContext context, Viagem v, String f) async {
  final casa = Casa.de(context);
  final y = await abrirFolha<double>(context, 'Ajustar corte', (_) => _Corte(casa.armazem.ficheiroDaFoto(f), v.corteDe(f)));
  if (y != null) casa.armazem.mudar(v, () => (y - Viagem.corteNormal).abs() < .01 ? v.cortes.remove(f) : v.cortes[f] = (y * 100).round() / 100);
}

class _Corte extends StatefulWidget {
  const _Corte(this.ficheiro, this.y);
  final File ficheiro;
  final double y;

  @override
  State<_Corte> createState() => _CorteState();
}

class _CorteState extends State<_Corte> {
  late double _y = widget.y;

  /// Altura a dividir pela largura.
  double? _forma;
  ImageStream? _vem;
  late final _ouve = ImageStreamListener((i, _) {
    if (mounted) setState(() => _forma = i.image.height / i.image.width);
    i.dispose();
  }, onError: (_, __) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _vem ??= ResizeImage(FileImage(widget.ficheiro), width: 900).resolve(createLocalImageConfiguration(context))..addListener(_ouve);
  }

  @override
  void dispose() {
    _vem?.removeListener(_ouve);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, q) {
        final largo = q.maxWidth, alto = largo * .75, sobra = _forma == null ? 0.0 : largo * _forma! - alto;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            label: 'Foto. Arrasta para cima ou para baixo',
            value: 'Corte',
            increasedValue: 'Mais abaixo',
            decreasedValue: 'Mais acima',
            onIncrease: sobra > 1 ? () => setState(() => _y = (_y + .2).clamp(-1, 1)) : null,
            onDecrease: sobra > 1 ? () => setState(() => _y = (_y - .2).clamp(-1, 1)) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: sobra > 1 ? (d) => setState(() => _y = (_y - d.delta.dy / (sobra / 2)).clamp(-1, 1)) : null,
              child: SizedBox(
                height: alto,
                child: Image(
                    image: ResizeImage(FileImage(widget.ficheiro), width: 900),
                    fit: BoxFit.cover,
                    alignment: Alignment(0, _y),
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => ColoredBox(color: context.tons.linha)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(_forma != null && sobra <= 1 ? 'Esta foto já se vê de cima a baixo.' : 'Arrasta para cima ou para baixo. A foto inteira vê-se sempre ao tocar nela.', style: context.nota),
          const SizedBox(height: 14),
          Botao('Guardar', () => Navigator.pop(context, _y), cheio: true),
        ]);
      });
}

Future<Paragem?> _escolherSitio(BuildContext context, Viagem v, Paragem daqui) => abrirFolha<Paragem>(
    context,
    'Para que sítio?',
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          for (final (i, d) in v.dias.indexed)
            for (final p in d.paragens)
              if (!identical(p, daqui)) _Acao(Tracos.pino, p.nome, () => Navigator.pop(c, p), nota: _diaDaFoto(v, i)),
        ]));

/// Escolher, entre as fotos do dia, a que o representa no álbum.
Future<void> escolherFotoDoDia(BuildContext context, Viagem v, int i) => abrirFolha<void>(context, 'Foto do dia ${i + 1}', (c) {
      final casa = Casa.de(c), d = v.dias[i];
      return GridView.count(
        crossAxisCount: 3,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final p in d.paragens)
            for (final f in p.fotos)
              Container(
                foregroundDecoration: f == d.fotoDoDia ? BoxDecoration(border: Border.all(color: c.tons.destaque, width: 3)) : null,
                child: Foto(f, proporcao: 1, descricao: 'Foto de ${p.nome}', aoTocar: () {
                  casa.armazem.mudar(v, () => d.foto = f);
                  Navigator.pop(c);
                }),
              ),
        ],
      );
    });

/// As fotos que se vão juntar, numa fila. Tocar numa abre-a maior, com o que se pode escolher para ela.
class RevisaoDeFotos extends StatelessWidget {
  const RevisaoDeFotos(this.fotos, this.opcoes, this.aoMudar, {super.key, this.comDia = true});
  final List<File> fotos;
  final List<OpcoesDaFoto> opcoes;
  final VoidCallback aoMudar;
  final bool comDia;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: 86,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: fotos.length,
          itemBuilder: (_, i) {
            final o = opcoes[i];
            return Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Semantics(
                button: true,
                label: 'Foto ${i + 1}${o.fora ? ', fica de fora' : ''}',
                child: GestureDetector(
                  onTap: () async {
                    await _folha(context, i);
                    aoMudar();
                  },
                  child: Container(
                    width: 86,
                    height: 86,
                    foregroundDecoration: o.mexida && !o.fora ? BoxDecoration(border: Border.all(color: t.destaque, width: 2.5)) : null,
                    child: Opacity(
                      opacity: o.fora ? .22 : 1,
                      child: Image.file(fotos[i], fit: BoxFit.cover, cacheWidth: 260, excludeFromSemantics: true, errorBuilder: (_, __, ___) => ColoredBox(color: t.linha)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Text('Toca numa para escolher a capa, escrever uma descrição ou a deixar de fora.', style: context.italico.copyWith(fontSize: 15)),
      ),
    ]);
  }

  Future<void> _folha(BuildContext context, int i) => abrirFolha<void>(
      context,
      'Foto ${i + 1}',
      (_) => StatefulBuilder(builder: (c, muda) {
            final o = opcoes[i];
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                  height: MediaQuery.sizeOf(c).height * .34,
                  child: Image.file(fotos[i], fit: BoxFit.contain, cacheWidth: 1100, semanticLabel: 'Foto ${i + 1}', errorBuilder: (_, __, ___) => ColoredBox(color: c.tons.linha))),
              const SizedBox(height: 10),
              if (!o.fora) ...[
                Interruptor('Capa do sítio', '', o.sitio, (b) => muda(() => o.sitio = b)),
                if (comDia) Interruptor('Foto do dia', '', o.dia, (b) => muda(() => o.dia = b)),
                Interruptor('Capa da viagem', '', o.viagem, (b) => muda(() {
                      // Só há uma capa.
                      for (final x in opcoes) {
                        x.viagem = false;
                      }
                      o.viagem = b;
                    })),
                _Acao(Tracos.lapis, 'Descrição', () async {
                  final t = await escrever(c, 'Descrição', o.legenda, dica: 'Opcional. Aparece por baixo da foto');
                  if (t != null) muda(() => o.legenda = t);
                }, nota: o.legenda.isEmpty ? 'Opcional' : o.legenda),
              ],
              _Acao(o.fora ? Tracos.mais : Tracos.fechar, o.fora ? 'Juntar outra vez' : 'Não juntar', () {
                muda(() => o.fora = !o.fora);
                if (o.fora) Navigator.pop(c);
              }, perigo: !o.fora),
            ]);
          }));
}

/// Mostra as fotos escolhidas antes de as juntar. Falso se a pessoa desistir.
Future<bool> reverFotos(BuildContext context, List<File> fotos, List<OpcoesDaFoto> opcoes) async =>
    await abrirFolha<bool>(
        context,
        conta(fotos.length, 'foto', 'fotos'),
        (_) => StatefulBuilder(
            builder: (c, muda) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  RevisaoDeFotos(fotos, opcoes, () => muda(() {})),
                  Botao('Juntar', opcoes.every((o) => o.fora) ? null : () => Navigator.pop(c, true), cheio: true),
                ]))) ??
    false;
