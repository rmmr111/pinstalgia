import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dados/album.dart';
import '../dados/armazem.dart';
import '../dados/cores.dart';
import '../dados/mapa_impresso.dart';
import '../dados/mapas.dart';
import '../dados/modelos.dart';
import '../dados/paginas.dart';
import '../dados/paises.dart';
import '../dados/palavras.dart';
import '../dados/pdf.dart';
import '../dados/plantas.dart';
import '../dados/serpentina.dart';
import '../mapa/cartografia.dart';
import '../mapa/geo.dart' show Coord;
import '../mapa/cidades.dart' show Cidades, SemRede;
import '../mapa/costa_fina.dart';
import '../mapa/mosaico.dart';
import '../mapa/quadro_costa.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/folha_ecra.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'ficheiros.dart';
import 'ruas.dart' show emMB;

Future<Letras4>? _letras;

Future<Letras4> lerLetras() => _letras ??= () async {
      Future<Fonte> f(String n) async {
        final d = await rootBundle.load('assets/letra/$n.ttf');
        return Fonte(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
      }

      return Letras4({
        Letra.texto: await f('Newsreader-Texto'),
        Letra.medio: await f('Newsreader-Medio'),
        Letra.italico: await f('Newsreader-Italico'),
        Letra.titulo: await f('Newsreader-Titulo'),
        Letra.outras: await f('Outras'),
        Letra.outrasItalico: await f('OutrasItalico'),
      });
    }();

Uint8List _semTransparencia(Uint8List b) {
  final o = Uint8List(b.length ~/ 4 * 3);
  for (var i = 0, j = 0; i + 3 < b.length; i += 4) {
    // Sobre branco, como no papel.
    final a = b[i + 3];
    for (var k = 0; k < 3; k++) {
      o[j++] = (b[i + k] + (255 - a)).clamp(0, 255);
    }
  }
  return Uint8List.fromList(zlib.encode(o));
}

/// O diário em PDF, o mapa e as peças em imagem, ou um ficheiro para outras apps.
class EcraExportar extends StatefulWidget implements DaViagem {
  const EcraExportar(this.id, {super.key});
  @override
  final String id;

  @override
  State<EcraExportar> createState() => _EcraExportarState();
}

const _dpi = 300.0, _pontosFundo = 200 / 72;

class _EcraExportarState extends State<EcraExportar> {
  final _o = Escolhas(), _em = EscolhasMapa(), _rolo = ScrollController();
  int _aba = 0;
  Formato _formato = Formato.kml;
  Letras4? _l;
  List<List<Troco>>? _trocos;
  List<(Troco?, Troco?)> _voltas = const [];
  List<MapaDeCidade> _cidades = const [];

  /// Zonas de costa pedidas, para esperar por elas antes de gravar.
  final _costas = <(double, double, double, double)>{};
  final _imagens = <String, Imagem>{}, _vistas = <String, ui.Image>{};
  bool _comecou = false, _falhou = false, _ocupado = false, _fotosLidas = false;

  // Fundos com relevo, pintados à medida que aparecem.
  final _fundos = <String, Imagem>{}, _aPintar = <String>{};

  /// O que se vê no separador Mapa: -1 a viagem, um número a cidade, -2 todos.
  int _qual = -1;
  List<Planta> _plantas = const [];

  /// A tira fica como da última vez.
  static bool _deitada = false;

  /// A tira mostra os monumentos em vez do percurso.
  bool _monumentos = false;

  /// Ruas que faltam para as molduras não ficarem em branco, por quadro, e a cidade de cada um.
  Map<(int, int), String> _falta = const {};
  (int, int)? _aTrazer;
  Cidades? _guarda;

  // As folhas só se refazem quando muda alguma coisa.
  String _chave = '', _chaveDasRuas = '';
  List<Pagina> _feitas = const [];
  Paginas? _livro;

  /// O dia de que se estão a escolher as fotografias. Nulo mostra o ecrã de exportar.
  int? _aEscolher;
  List<Peca> _mapasFeitos = const [], _tiras = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    _guarda = Casa.de(context).cartas.cidades?..aMao = {};
    _preparar(Casa.de(context));
  }

  @override
  void initState() {
    super.initState();
    CostaFina.eu.addListener(_novaCosta);
  }

  void _novaCosta() {
    _chave = '';
    if (mounted) setState(() {});
  }

  List<QuadroDeCosta>? _costa(double a, double b, double c, double d) {
    _costas.add((a, b, c, d));
    return CostaFina.eu.aVista(a, b, c, d);
  }

  Future<void> _esperarCosta() async {
    for (final (a, b, c, d) in _costas.toList()) {
      await CostaFina.eu.garantir(a, b, c, d);
    }
  }

  @override
  void dispose() {
    CostaFina.eu.removeListener(_novaCosta);
    // O que veio só para exportar apaga-se aqui.
    _guarda?.aMao = null;
    for (final i in _vistas.values) {
      i.dispose();
    }
    _rolo.dispose();
    super.dispose();
  }

  Future<void> _preparar(Casa casa) async {
    final v = casa.armazem.viagem(widget.id);
    if (v == null) return;
    try {
      final l = await lerLetras(), t = await casa.cartas.trocosProntos(v);
      final cidades = await casa.cartas.cidades?.garantir([
            for (final p in v.paragens) ...[p.coord, for (final x in p.tiradas.values) if (x.coord != null) x.coord!],
          ]) ??
          const <MapaDeCidade>[];
      if (!mounted) return;
      setState(() {
        _cidades = cidades;
        // Sem o país de onde se partiu.
        v.local = casa.cartas.ondeFoi(v);
        _voltas = [for (var i = 0; i < v.dias.length; i++) casa.cartas.voltas(v, i)];
        _l = l;
        _trocos = t;
        _plantas = plantasDe(v, t, casa.cartas.lugares, ruas: casa.cartas.doPasseio);
        _chave = _chaveDasRuas = '';
      });
      if (_fotosLidas) return;
      _fotosLidas = true;
      for (final (i, f) in v.fotos.indexed) {
        await _lerFoto(casa.armazem, f);
        if (!mounted) return;
        if (i % 6 == 5 || i == v.fotos.length - 1) setState(() {});
      }
    } catch (e, s) {
      debugPrint('[PINSTALGIA_EXPORTAR] $e\n$s');
      if (mounted) setState(() => _falhou = true);
    }
  }

  Future<void> _lerFoto(Armazem a, String nome) async {
    if (_imagens.containsKey(nome)) return;
    try {
      final b = await a.ficheiroDaFoto(nome).readAsBytes();
      final vista = (await (await ui.instantiateImageCodec(b, targetWidth: 420)).getNextFrame()).image;
      if (!mounted) return vista.dispose();
      _vistas[nome] = vista;
      var im = Imagem.deJpeg(nome, b);
      if (im == null) {
        try {
          final j = await Aparelho.emJpeg(a.ficheiroDaFoto(nome));
          if (j != null) im = Imagem.deJpeg(nome, j);
        } catch (e) {
          debugPrint('[PINSTALGIA_EXPORTAR] jpeg $nome: $e');
        }
      }
      if (im == null) {
        final g = (await (await ui.instantiateImageCodec(b)).getNextFrame()).image;
        final cru = await g.toByteData();
        im = Imagem(nome, g.width, g.height, await compute(_semTransparencia, cru!.buffer.asUint8List()), jpeg: false);
        g.dispose();
      }
      _imagens[nome] = im;
    } catch (e) {
      debugPrint('[PINSTALGIA_EXPORTAR] foto $nome: $e');
    }
  }

  // ---------- mapas ----------

  CoresMapa _coresDoMapa(Viagem v) => _em.papel == 2
      ? context.tons.mapa
      : CoresMapa.papelClaro(_em.papel == 1 ? 0xFAF5EA : 0xFFFFFF, v.cor ?? Casa.de(context).definicoes.cor, seCinza: Casa.de(context).definicoes.cor);

  CoresMapa _coresDoDiario(Viagem v) =>
      CoresMapa.papelClaro(0xFFFFFF, v.cor ?? Casa.de(context).definicoes.cor, poupar: _o.pouparTinta, seCinza: Casa.de(context).definicoes.cor);

  MapaImpresso _mapa(Cartografia c, CoresMapa cores, Map<String, Imagem> fundos, {bool relevo = true, void Function(Zona)? aoPedir}) =>
      MapaImpresso(_l!, cores,
          base: c.base, terreno: c.terreno, lugares: c.lugares, fundos: fundos, relevo: relevo, aoPedir: aoPedir, costa: _costa, cidades: _cidades, extras: _guarda?.aMao ?? const {});

  Paginas _paginas(Casa casa, Viagem v, MapaImpresso m) => Paginas(v, _trocos!, _l!, _o, m, imagens: _imagens, voltas: _voltas, ruas: casa.cartas.doPasseio);

  static String _paisDe(Cartografia c, Coord onde) {
    final p = paisPerto(c.base, onde);
    return nomeDoPais(p == 'GB' ? c.lugares?.nacoes?.de(onde) ?? p : p) ?? '';
  }

  Peca _umMapa(Casa casa, Viagem v, MapaImpresso m, int qual) => qual < 0
      ? mapaEmImagem(v, _trocos!, m, _em, voltas: _voltas, ruas: _cidades.isEmpty ? null : casa.cartas.doPasseio)
      : mapaEmImagem(v, _trocos!, m, _em,
          cidade: _plantas[qual], pais: _paisDe(casa.cartas, _plantas[qual].onde));

  /// Os mapas escolhidos: só o da viagem, só uma cidade ou todos.
  List<int> get _quais => _qual == -2 ? [-1, for (var i = 0; i < _plantas.length; i++) i] : [_qual < _plantas.length ? _qual : -1];

  /// Um mapa no ecrã pediu relevo: pinta-se e o ecrã volta a desenhar-se.
  void _pedir(MapaImpresso m, Zona f) {
    if (!_aPintar.add(f.chave)) return;
    Future<void>(() async {
      try {
        final i = await pintarFundo(m, f, 2);
        if (!mounted) return i.dispose();
        while (_fundos.length > 9) {
          final velho = _fundos.keys.first;
          _fundos.remove(velho);
          _vistas.remove(velho);
        }
        setState(() {
          _vistas[f.chave] = i;
          _fundos[f.chave] = Imagem(f.chave, i.width, i.height, Uint8List(0), jpeg: false);
          _chave = '';
        });
        _aPintar.remove(f.chave);
      } catch (e) {
        // Fica o mapa sem relevo, e não se volta a tentar.
        debugPrint('[PINSTALGIA_EXPORTAR] relevo: $e');
      }
    });
  }

  void _refaz(Casa casa, Viagem v) {
    final cores = _aba == 0 ? _coresDoDiario(v) : _coresDoMapa(v);
    final base = [
      _aba, _imagens.length, cores.papel, cores.destaque, cores.mar, casa.cartas.terreno != null, casa.cartas.lugares != null, //
      _guarda?.aMao?.length, _cidades.length,
      if (_aba == 0) ...[_o.fotos, _o.pouparTinta] else
        ...[_qual,_em.medida, _em.deitado, _em.titulo, _em.local, _em.datas, _em.pontos, _em.ateBorda],
    ].join(' ');
    final chave = _aba != 0 ? base : [base, ...v.foraDoPdf, '|', for (final d in v.dias) d.grande].join(' ');
    if (chave == _chave) return;
    _chave = chave;
    late final MapaImpresso m;
    m = _mapa(casa.cartas, cores, _fundos, relevo: _aba == 1 || !_o.pouparTinta, aoPedir: (f) => _pedir(m, f));
    // Uma passagem em branco, sem terreno, diz que ruas fazem falta. Não muda quando só chega o relevo.
    final ver = base != _chaveDasRuas;
    _chaveDasRuas = base;
    final r = MapaImpresso(_l!, cores, lugares: casa.cartas.lugares, cidades: _cidades, extras: _guarda?.aMao ?? const {});
    if (_aba == 0) {
      _feitas = (_livro = _paginas(casa, v, m)).compor();
      if (ver) for (final (i, p) in _paginas(casa, v, r).compor().indexed) {
        p(FolhaVazia(_o.papel.w, _o.papel.h), i + 1, 1);
      }
    } else {
      _mapasFeitos = [for (final q in _quais) _umMapa(casa, v, m, q)];
      if (ver) for (final q in _quais) {
        final p = _umMapa(casa, v, r, q);
        p.desenha(FolhaVazia(p.w, p.h));
      }
    }
    if (ver) _falta = r.emFalta;
  }

  // ---------- ruas ----------

  /// Traz as ruas que faltam. Se os percursos ainda não seguem as ruas, acerta-os primeiro.
  Future<void> _trazer(Casa casa, Viagem v) async {
    final c = _guarda;
    if (c == null || _aTrazer != null || casa.cartas.aAcertar != null) return;
    setState(() => _aTrazer = (0, _falta.length));
    var texto = '';
    try {
      if (casa.cartas.porAcertar(v).isNotEmpty) await casa.cartas.acertar(v, casa.armazem.viagens);
      if (!mounted) return;
      await _preparar(casa);
      if (!mounted) return;
      // Com os percursos certos, uma moldura pode mudar um pouco: vê-se outra vez o que falta.
      for (var volta = 0; volta < 2; volta++) {
        _chave = '';
        _refaz(casa, v);
        if (_falta.isEmpty) break;
        await c.trazer(_falta.keys.toList(), aoAndar: (n, total) {
          if (mounted) setState(() => _aTrazer = (n, total));
        });
        if (!mounted) return;
      }
    } on SemRede {
      texto = 'Sem ligação à internet. Podes exportar na mesma, só com o percurso.';
    } catch (e) {
      debugPrint('[PINSTALGIA_EXPORTAR] ruas: $e');
      texto = 'Não foi possível trazer as ruas todas. Tenta outra vez.';
    }
    if (!mounted) return;
    setState(() {
      _aTrazer = null;
      _chave = '';
    });
    if (texto.isNotEmpty) avisar(context, texto);
  }

  Widget _avisoDasRuas(Casa casa, Viagem v) {
    if (_guarda == null || _aTrazer == null && _falta.isEmpty) return const SizedBox();
    final t = context.tons, n = {for (final s in _falta.values) if (s.isNotEmpty) s}.toList();
    final onde = n.isEmpty ? '' : n.length > 3 ? ' em ${n.length} cidades' : ' em ${n.length == 1 ? n.first : '${n.take(n.length - 1).join(', ')} e ${n.last}'}';
    final peso = _falta.length * 150000 + casa.cartas.aDescarregar(v);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.tinta))),
      child: _aTrazer != null
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_aTrazer!.$1 == 0 ? 'A preparar as ruas…' : 'A trazer as ruas, ${_aTrazer!.$1} de ${_aTrazer!.$2}', style: context.italico),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                  value: _aTrazer!.$1 == 0 || _aTrazer!.$2 == 0 ? null : _aTrazer!.$1 / _aTrazer!.$2, minHeight: 2, color: t.destaque, backgroundColor: t.linha),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Faltam ruas$onde', style: context.nome),
              const SizedBox(height: 2),
              Text('Sem elas, o mapa da cidade mostra só o percurso.', style: context.italico.copyWith(fontSize: 15)),
              const SizedBox(height: 12),
              Botao('Descarregar, cerca de ${emMB(peso)}', _ocupado ? null : () => _trazer(casa, v), icone: Tracos.guardado),
              const SizedBox(height: 8),
              Text('Só para exportar: apagam-se quando saíres daqui.', style: context.nota.copyWith(fontSize: 15)),
            ]),
    );
  }

  // ---------- tira ----------

  List<Peca> _fazTiras(Casa casa, Viagem v) {
    final cor = legivel(v.cor ?? casa.definicoes.cor, 0xFFFFFF), l = casa.cartas.lugares;
    return _monumentos
        ? [if (tiraDosMonumentos(_l!, v, cor, deitada: _deitada, lugares: l) case final t?) t]
        : serpentinas(_l!, v, _trocos!, cor, deitada: _deitada, lugares: l, voltas: _voltas);
  }

  // ---------- guardar ----------

  Future<Uint8List> _png(Peca p, double cm, int? fundo, Map<String, ui.Image> imagens) async {
    final w = (cm / 2.54 * _dpi).round(), h = (cm * p.h / p.w / 2.54 * _dpi).round();
    final g = ui.PictureRecorder(), c = Canvas(g);
    if (fundo != null) c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Color(0xFF000000 | fundo));
    c.scale(w / p.w, h / p.h);
    p.desenha(FolhaEcra(c, p.w, p.h, imagens));
    final q = g.endRecording(), i = await q.toImage(w, h);
    q.dispose();
    final b = await i.toByteData(format: ui.ImageByteFormat.png);
    i.dispose();
    return comResolucao(b!.buffer.asUint8List(), _dpi);
  }

  Future<void> _guardar(File f, String nome, String tipo, String feito) async {
    final uri = await Aparelho.guardar(f, nome, tipo);
    if (!mounted) return;
    if (uri == null) return avisar(context, 'Ficheiro não guardado');
    avisar(context, feito, acao: 'Abrir', anular: () async {
      final abriu = await Aparelho.ver(uri, tipo);
      if (!abriu && mounted) avisar(context, 'Não tens uma app que abra este ficheiro');
    });
  }

  Future<void> _criarDiario(Casa casa, Viagem v, String nome) async {
    final cores = _coresDoDiario(v), relevo = !_o.pouparTinta;
    for (final f in v.fotos) {
      await _lerFoto(casa.armazem, f);
    }
    final w = _o.papel.w, h = _o.papel.h, fundos = <String, Imagem>{};
    // Uma passagem em branco diz que mapas é preciso pintar.
    final m = _mapa(casa.cartas, cores, fundos, relevo: relevo);
    for (final (i, p) in _paginas(casa, v, m).compor().indexed) {
      p(FolhaVazia(w, h), i + 1, 1);
    }
    await _esperarCosta();
    for (final f in m.pedidos.values.toList()) {
      final i = await pintarFundo(m, f, _pontosFundo), cru = await i.toByteData();
      fundos[f.chave] = Imagem(f.chave, i.width, i.height, await compute(_semTransparencia, cru!.buffer.asUint8List()), jpeg: false);
      i.dispose();
    }
    final p = _paginas(casa, v, m).compor(), livro = LivroPdf(_l!, titulo: v.nome);
    for (final (i, f) in p.indexed) {
      f(livro.folha(w, h), i + 1, p.length);
      await Future<void>.delayed(Duration.zero);
    }
    final f = await Aparelho.temporario('folhas.pdf');
    await f.writeAsBytes(livro.bytes(), flush: true);
    await _guardar(f, '$nome.pdf', 'application/pdf', 'PDF guardado');
  }

  Future<void> _criarMapa(Casa casa, Viagem v, String nome) async {
    final feitos = <(File, String)>[], medida = _em.medida.nome.replaceAll('×', 'x');
    for (final q in _quais) {
      final fundos = <String, Imagem>{}, vistas = <String, ui.Image>{}, m = _mapa(casa.cartas, _coresDoMapa(v), fundos);
      final p = _umMapa(casa, v, m, q);
      p.desenha(FolhaVazia(p.w, p.h));
      await _esperarCosta();
      for (final f in m.pedidos.values.toList()) {
        final i = vistas[f.chave] = await pintarFundo(m, f, _dpi / 72);
        fundos[f.chave] = Imagem(f.chave, i.width, i.height, Uint8List(0), jpeg: false);
      }
      final b = await _png(p, p.cm, m.cores.papel, vistas), f = await Aparelho.temporario('mapa_${q + 1}.png');
      for (final i in vistas.values) {
        i.dispose();
      }
      await f.writeAsBytes(b, flush: true);
      feitos.add((f, '$nome - ${q < 0 ? 'mapa' : nomeDeFicheiro(p.nome)} $medida.png'));
    }
    await _guardarImagens(feitos);
  }

  Future<void> _criarTira(Casa casa, Viagem v, String nome) async {
    final l = _fazTiras(casa, v), feitos = <(File, String)>[];
    for (final (i, p) in l.indexed) {
      final f = await Aparelho.temporario('tira_$i.png');
      await f.writeAsBytes(await _png(p, p.cm, 0xFFFFFF, const {}), flush: true);
      feitos.add((f, '$nome - ${_monumentos ? 'monumentos' : 'tira'}${l.length > 1 ? ' ${i + 1}' : ''}.png'));
    }
    await _guardarImagens(feitos);
  }

  Future<void> _guardarImagens(List<(File, String)> feitos) async {
    if (feitos.length == 1) {
      await _guardar(feitos.single.$1, feitos.single.$2, 'image/png', 'Imagem guardada');
    } else {
      final n = await Aparelho.guardarVarios(feitos, 'image/png');
      if (mounted) {
        avisar(
            context,
            n == null
                ? 'Imagens não guardadas'
                : n < feitos.length
                    ? 'Guardadas $n de ${feitos.length}'
                    : '$n imagens guardadas');
      }
    }
    for (final (f, _) in feitos) {
      if (f.existsSync()) f.deleteSync();
    }
  }

  Future<void> _criar(Casa casa, Viagem v) async {
    setState(() => _ocupado = true);
    try {
      final nome = nomeDeFicheiro(v.nome);
      switch (_aba) {
        case 0:
          await _criarDiario(casa, v, nome);
        case 1:
          await _criarMapa(casa, v, nome);
        case 2:
          await _criarTira(casa, v, nome);
        default:
          final texto = criarMapa(_formato, v, await casa.cartas.trocosProntos(v), corPadrao: casa.definicoes.cor), b = utf8.encode(texto);
          final f = await Aparelho.temporario('mapa.${_formato.name}');
          await f.writeAsBytes(b, flush: true);
          await _guardar(f, '$nome.${_formato.name}', _formato.tipo,
              _formato == Formato.kml && b.length > 4900000 ? 'Guardado, mas passa os 5 MB que o Google aceita' : '${_formato.nome} guardado');
      }
    } catch (e, s) {
      debugPrint('[PINSTALGIA_EXPORTAR] $e\n$s');
      if (mounted) avisar(context, 'Não foi possível criar o ficheiro');
    }
    if (mounted) setState(() => _ocupado = false);
  }

  // ---------- escolher as fotografias ----------

  static List<int> _comFotos(Viagem v) => [for (final (i, d) in v.dias.indexed) if (d.paragens.any((p) => p.fotos.isNotEmpty)) i];

  /// "todas" ou "18 de 24"
  static String _quantas(Viagem v) {
    final l = v.fotos.toSet(), n = l.where((f) => !v.foraDoPdf.contains(f)).length;
    return n == l.length ? 'todas' : '$n de ${l.length}';
  }

  void _tirar(Casa casa, Viagem v, int i, String f) => casa.armazem.mudar(v, () {
        if (v.foraDoPdf.remove(f)) return;
        v.foraDoPdf.add(f);
        if (v.dias[i].grande == f) v.dias[i].grande = '';
      });

  void _porGrande(Casa casa, Viagem v, int i, String f) => casa.armazem.mudar(v, () => v.dias[i].grande = v.dias[i].grande == f ? '' : f);

  Widget _escolher(Casa casa, Viagem v, bool pronto) {
    final t = context.tons, dias = _comFotos(v), i = dias.contains(_aEscolher) ? _aEscolher! : dias.firstOrNull ?? 0;
    final d = v.dias[i], fotos = {for (final p in d.paragens) ...p.fotos}.toList(), fora = fotos.where(v.foraDoPdf.contains).length;
    final livro = _livro, folhas = livro?.folhasDoDia[i] ?? const <int>[], w = _o.papel.w, h = _o.papel.h;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 22, 0),
            child: Row(children: [
              BotaoIcone(Tracos.voltar, 'Voltar', () => setState(() => _aEscolher = null)),
              Expanded(child: Text('Escolher as fotografias', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.titulo(25))),
            ]),
          ),
          if (dias.length > 1)
            SizedBox(
              height: 48,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 0, 14, 6), children: [
                for (final x in dias) Padding(padding: const EdgeInsets.only(right: 7), child: Escolhido('Dia ${x + 1}', x == i, () => setState(() => _aEscolher = x))),
              ]),
            ),
          Expanded(
            child: ListView(key: PageStorageKey('fotos$i'), padding: EdgeInsets.only(bottom: 24 + MediaQuery.viewPaddingOf(context).bottom), children: [
              _amostra(400, (grande) {
                if (!pronto || livro == null) return _espera();
                Widget uma(int k) {
                  final n = folhas[k];
                  return Semantics(
                    label: 'Folha ${n + 1} de ${_feitas.length}',
                    child: LayoutBuilder(
                      builder: (_, q) => GestureDetector(
                        onTapUp: (e) {
                          final x = e.localPosition.dx * w / q.maxWidth, y = e.localPosition.dy * w / q.maxWidth;
                          for (final (folha, f, a, b, c, d) in livro.fotosNasFolhas) {
                            if (folha == n && x >= a && x <= a + c && y >= b && y <= b + d) return _porGrande(casa, v, i, f);
                          }
                        },
                        child: RepaintBoundary(child: CustomPaint(size: q.biggest, painter: PintorDeFolha(_feitas[n], n + 1, _feitas.length, Size(w, h), _vistas))),
                      ),
                    ),
                  );
                }

                if (grande) return _empilhadas(folhas.length, w / h, uma);
                return LayoutBuilder(builder: (context, l) {
                  final largo = 360 * w / h, sobra = l.maxWidth - largo * folhas.length - 14 * (folhas.length - 1);
                  return ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: sobra > 44 ? sobra / 2 : 22, vertical: 20),
                    itemCount: folhas.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (c, k) => SizedBox(width: largo, child: uma(k)),
                  );
                });
              }),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(children: [
                    Expanded(child: Text(fora == 0 ? 'Entram as ${fotos.length} deste dia' : 'Entram ${fotos.length - fora} de ${fotos.length}', style: context.italico)),
                    if (fora > 0 || d.grande.isNotEmpty)
                      Ligacao('Repor', () => casa.armazem.mudar(v, () {
                            v.foraDoPdf.removeAll(fotos);
                            d.grande = '';
                          }), corpo: 16),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: LayoutBuilder(builder: (context, l) {
                  final lado = (l.maxWidth - 12) / 3;
                  return Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final f in fotos)
                      if ((v.foraDoPdf.contains(f), d.grande == f) case (final sai, final grande))
                        Semantics(
                          button: true,
                          label: sai ? 'Fotografia fora do PDF. Voltar a pôr' : 'Fotografia no PDF. Tirar',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _tirar(casa, v, i, f),
                            child: SizedBox(
                              width: lado,
                              height: lado * .78,
                              child: Stack(fit: StackFit.expand, children: [
                                ExcludeSemantics(child: Opacity(opacity: sai ? .28 : 1, child: Foto(f, corte: v.corteDe(f)))),
                                if (grande) DecoratedBox(decoration: BoxDecoration(border: Border.all(color: t.destaque, width: 2))),
                                if (sai || grande)
                                  Align(
                                    alignment: Alignment.bottomLeft,
                                    child: Container(
                                      color: t.papel,
                                      padding: const EdgeInsets.only(right: 8, left: 3),
                                      child: Text(sai ? 'fora' : 'grande', style: context.italico.copyWith(fontSize: 14, color: sai ? t.suave : t.destaque)),
                                    ),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                  ]);
                }),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: Text('Toca numa destas para a tirar ou voltar a pôr. Toca numa da folha para ficar grande. No diário e no álbum continuam todas.',
                    style: context.nota.copyWith(fontSize: 15)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  // ---------- ecrã ----------

  Widget _opcao(String nome, String nota, bool valor, ValueChanged<bool> f) => MergeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => f(!valor)),
          child: Container(
            constraints: BoxConstraints(minHeight: nota.isEmpty ? 50 : 58),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nome, style: context.nome),
                  if (nota.isNotEmpty) Text(nota, style: context.italico.copyWith(fontSize: 15)),
                ]),
              ),
              Checkbox(
                  value: valor,
                  shape: const RoundedRectangleBorder(),
                  side: BorderSide(color: context.tons.tinta),
                  onChanged: (b) => setState(() => f(b ?? false))),
            ]),
          ),
        ),
      );

  Widget _escolha<T>(String nome, List<(T, String)> l, T valor, ValueChanged<T> f) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(nome, style: context.italico.copyWith(fontSize: 15)),
          for (var i = 0; i < l.length; i += 3) Separadores(l.skip(i).take(3).toList(), valor, (T x) => setState(() => f(x))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id);
        if (v == null) return const Scaffold();
        final pronto = _l != null && _trocos != null && _trocos!.length == v.dias.length;
        if (pronto && _aba < 2) _refaz(casa, v);
        if (_aEscolher != null) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (saiu, _) {
              if (!saiu) setState(() => _aEscolher = null);
            },
            child: _escolher(casa, v, pronto),
          );
        }
        if (pronto && _aba == 2) _tiras = _fazTiras(casa, v);
        final n = _aba == 1 ? _mapasFeitos.length : _tiras.length;
        final botao = _falhou
            ? 'Não foi possível preparar'
            : _ocupado
                ? 'A criar…'
                : !pronto
                    ? 'A preparar…'
                    : switch (_aba) {
                        0 => 'Criar PDF, ${conta(_feitas.length, 'folha', 'folhas')}',
                        1 || 2 => n < 2 ? 'Guardar imagem' : 'Guardar $n imagens',
                        _ => 'Guardar ${_formato.nome}',
                      };
        final pode = pronto && !_ocupado && !_falhou && _aTrazer == null && (_aba != 2 || n > 0);
        return Scaffold(
          bottomNavigationBar: Fundo([Botao(botao, pode ? () => _criar(casa, v) : null, contorno: false)]),
          body: SafeArea(
            bottom: false,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 22, 0),
                child: Row(children: [
                  BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context)),
                  Expanded(child: Text('Exportar', style: context.titulo(30))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Separadores(const [(0, 'Diário'), (1, 'Mapa'), (2, 'Tira'), (3, 'Ficheiro')], _aba, (a) {
                  setState(() => _aba = a);
                  if (_rolo.hasClients) _rolo.jumpTo(0);
                }),
              ),
              ...switch (_aba) {
                0 => _diario(casa, v, pronto),
                1 => _imagemDoMapa(casa, v, pronto),
                2 => _tira(pronto),
                _ => _ficheiro(v),
              },
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Ligacao('Guardar cópia de segurança', () => folhaDeCopia(context, [v]), icone: Tracos.caixa)),
              ),
            ]),
          ),
        );
      });

  Widget _espera() => Center(child: Text(_falhou ? 'Não foi possível preparar.' : 'A preparar…', style: context.italico));

  /// O que se vai exportar: numa faixa por cima das opções ou, num computador, do lado esquerdo e em grande.
  Widget _amostra(double alto, Widget Function(bool grande) f, {EdgeInsets margem = EdgeInsets.zero}) => Palco.largo(context)
      ? NoPalco(ColoredBox(color: context.tons.linha.withOpacity(.45), child: f(true)))
      : Container(height: alto, color: context.tons.linha.withOpacity(.45), padding: margem, child: f(false));

  /// Folhas ou mapas em grande, uns por baixo dos outros, ou lado a lado quando cabem.
  Widget _empilhadas(int n, double forma, Widget Function(int) uma) => LayoutBuilder(builder: (context, q) {
        final h = math.min(q.maxHeight - 56, (q.maxWidth - 56) / forma), w = h * forma;
        final c = math.max(1, math.min(n, ((q.maxWidth - 56 + 18) / (w + 18)).floor()));
        return ListView.separated(
          padding: const EdgeInsets.all(28),
          itemCount: (n / c).ceil(),
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (_, k) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = k * c; i < math.min(n, (k + 1) * c); i++) ...[
              if (i > k * c) const SizedBox(width: 18),
              SizedBox(width: w, height: h, child: uma(i)),
            ],
          ]),
        );
      });

  List<Widget> _diario(Casa casa, Viagem v, bool pronto) {
    final w = _o.papel.w, h = _o.papel.h, p = _feitas;
    Widget uma(int i) => Semantics(
          label: 'Folha ${i + 1} de ${p.length}',
          child: AspectRatio(
            aspectRatio: w / h,
            child: RepaintBoundary(child: CustomPaint(painter: PintorDeFolha(p[i], i + 1, p.length, Size(w, h), _vistas))),
          ),
        );
    return [
      _amostra(
        400,
        (grande) => !pronto
            ? _espera()
            : grande
                ? _empilhadas(p.length, w / h, uma)
                : ListView.separated(
                    controller: _rolo,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                    itemCount: p.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (c, i) => uma(i),
                  ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _avisoDasRuas(casa, v),
          _opcao('Fotografias', 'As que juntaste ao diário', _o.fotos, (b) => _o.fotos = b),
          if (_o.fotos && v.fotos.isNotEmpty)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: pronto ? () => setState(() => _aEscolher = _comFotos(v).first) : null,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 50),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
                  child: Row(children: [
                    Expanded(child: Text('Escolher as fotografias', style: context.nome)),
                    Text(_quantas(v), style: context.italico.copyWith(color: context.tons.destaque)),
                  ]),
                ),
              ),
            ),
          _opcao('Poupar tinta', 'Mapas em branco, sem relevo', _o.pouparTinta, (b) => _o.pouparTinta = b),
        ]),
      ),
    ];
  }

  List<Widget> _imagemDoMapa(Casa casa, Viagem v, bool pronto) {
    final l = pronto ? _mapasFeitos : const <Peca>[], m = _em.medida;
    String cm(double x) => x == x.roundToDouble() ? '${x.round()}' : '$x'.replaceAll('.', ',');
    return [
      _amostra(
        420,
        margem: const EdgeInsets.all(20),
        (grande) => l.isEmpty
            ? _espera()
            : l.length == 1
                ? Padding(padding: EdgeInsets.all(grande ? 28 : 0), child: Center(child: _folhaDe(l.first)))
            : grande
                ? _empilhadas(l.length, l.first.w / l.first.h, (i) => _folhaDe(l[i]))
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: l.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (_, i) => _folhaDe(l[i]),
                  ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _avisoDasRuas(casa, v),
          if (_plantas.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Que mapa', style: context.italico.copyWith(fontSize: 15)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Escolhido('Viagem', _qual == -1, () => setState(() => _qual = -1)),
              for (final (i, p) in _plantas.indexed) Escolhido(p.nome, _qual == i, () => setState(() => _qual = i)),
              Escolhido('Todos', _qual == -2, () => setState(() => _qual = -2)),
            ]),
          ],
          _escolha('Tamanho, ${cm(_em.deitado ? m.h : m.w)} por ${cm(_em.deitado ? m.w : m.h)} cm',
              [for (final x in Medida.values) (x, x.nome)], m, (x) => _em.medida = x),
          if (!m.quadrada) _escolha('Posição', const [(false, 'Ao alto'), (true, 'Ao baixo')], _em.deitado, (x) => _em.deitado = x),
          _escolha('Papel', const [(0, 'Branco'), (1, 'Creme'), (2, 'Tom da app')], _em.papel, (x) => _em.papel = x),
          _escolha('Margem', const [(false, 'Com margem'), (true, 'Até à borda')], _em.ateBorda, (x) => _em.ateBorda = x),
          if (_em.ateBorda)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('A imagem leva mais 3 mm de cada lado, para cortar.', style: context.nota)),
          const SizedBox(height: 10),
          _opcao(_qual == -1 ? 'Nome da viagem' : 'Título', '', _em.titulo, (b) => _em.titulo = b),
          _opcao('Local', '', _em.local, (b) => _em.local = b),
          _opcao('Datas', '', _em.datas, (b) => _em.datas = b),
          if (_qual < 0) _opcao('Favoritos e Património Mundial', 'No mapa da viagem', _em.pontos, (b) => _em.pontos = b),
        ]),
      ),
    ];
  }

  final _pinturas = <Peca, Pagina>{};

  /// A mesma peça dá sempre a mesma função, para não se voltar a desenhar sem razão.
  Pagina _soDesenha(Peca p) {
    if (_pinturas.length > 60) _pinturas.clear();
    return _pinturas[p] ??= (f, _, __) => p.desenha(f);
  }

  Widget _folhaDe(Peca p) => Semantics(
        label: p.nome,
        image: true,
        child: AspectRatio(
          aspectRatio: p.w / p.h,
          child: RepaintBoundary(child: CustomPaint(painter: PintorDeFolha(_soDesenha(p), 1, 1, Size(p.w, p.h), _vistas, fundo: null))),
        ),
      );

  List<Widget> _tira(bool pronto) {
    final l = pronto ? _tiras : const <Peca>[];
    return [
      _amostra(
        _deitada ? 300 : 470,
        (grande) => !pronto
            ? _espera()
            : l.isEmpty
                ? Center(
                    child: Padding(
                        padding: const EdgeInsets.all(30),
                        child: Text(_monumentos ? 'Esta tira precisa de pelo menos dois monumentos visitados.' : 'A tira precisa de pelo menos dois sítios.', textAlign: TextAlign.center, style: context.italico)))
                : grande
                    ? Padding(padding: const EdgeInsets.all(28), child: Center(child: _folhaDe(l.first)))
                // Deslizar mostra as que são mais largas do que o ecrã.
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                    itemCount: l.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (_, i) => _folhaDe(l[i]),
                  ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _escolha('O que mostra', const [(false, 'Percurso'), (true, 'Monumentos')], _monumentos, (x) => _monumentos = x),
          _escolha('Posição', const [(false, 'Ao alto'), (true, 'Deitada')], _deitada, (x) => _deitada = x),
          if (l.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                  'Imprime com ${[l.first.cm, l.first.cm * l.first.h / l.first.w].map((x) => x.toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '')).join(' por ')} cm.${_monumentos ? ' Entram os monumentos da viagem e os que ficam mesmo ao lado das tuas fotografias.' : ''}',
                  style: context.nota),
            ),
        ]),
      ),
    ];
  }

  List<Widget> _ficheiro(Viagem v) {
    final n = v.paragens.length, t = _trocos?.fold(0, (n, l) => n + l.length) ?? 0;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Separadores([for (final f in Formato.values) (f, f.nome)], _formato, (f) => setState(() => _formato = f)),
          const SizedBox(height: 14),
          Text(_formato.nota, style: context.corpo),
          const SizedBox(height: 10),
          Text(
              [
                conta(n, 'paragem', 'paragens'),
                if (_formato != Formato.csv && t > 0) conta(t, 'percurso', 'percursos'),
                conta(v.pontos.length, 'sítio sem dia', 'sítios sem dia'),
              ].join(', '),
              style: context.italico),
          const SizedBox(height: 10),
          Text('O diário e as fotos não vão neste ficheiro.', style: context.nota),
          if (_formato != Formato.gpx) ...[
            const SizedBox(height: 10),
            Text('Para o veres no Google: num computador, abre mymaps.google.com, cria um mapa e escolhe Importar.',
                style: context.nota),
          ],
        ]),
      ),
    ];
  }
}
