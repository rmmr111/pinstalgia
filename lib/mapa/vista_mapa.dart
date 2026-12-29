import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../dados/monumentos.dart';
import '../dados/paises.dart' as nomes show paises;
import '../dados/patrimonio.dart';
import '../ui/estilo.dart';
import '../ui/gps.dart';
import '../ui/icones.dart';
import '../ui/tracos.dart';
import 'atlas.dart';
import 'cartografia.dart';
import 'costa_fina.dart';
import 'desenho_cidade.dart';
import 'geo.dart';
import 'mosaico.dart';
import 'relevo.dart';
import 'rotas.dart';
import 'terreno.dart';

class LinhaMapa {
  const LinhaMapa(this.pontos, this.modo, {this.apagada = false, this.cor});
  final List<Coord> pontos;
  final Transporte modo;
  final bool apagada;

  /// Só quando o mapa junta viagens de cores diferentes.
  final Color? cor;
}

class MarcaMapa {
  const MarcaMapa(this.nome, this.coord, {this.numero = 0, this.origem, this.cor, this.icone = -1, this.mundial = false, this.passagem = false, this.favorito = false, this.cidade = ''});
  final String nome;

  /// Dá o nome às marcas que, ao longe, se juntam numa só.
  final String cidade;
  final Coord coord;
  final int numero;
  final Object? origem;
  final Color? cor;

  /// Posição em iconesPontos, ou -1 para um círculo simples.
  final int icone;
  final bool mundial;

  /// Aeroporto, porto ou estação: marca pequena.
  final bool passagem;

  /// Os favoritos levam a cor oposta à da viagem.
  final bool favorito;
}

/// Várias marcas que, vistas de longe, ficariam umas em cima das outras.
class GrupoDeMarcas {
  const GrupoDeMarcas(this.marcas);
  final List<MarcaMapa> marcas;
}

/// O que se desenha por cima do mapa.
class CenaMapa {
  const CenaMapa({
    this.linhas = const [], this.paragens = const [], this.pontos = const [], this.monumentos = const [],
    this.destaque, this.viajante, this.folgada = false, this.paises = const {}, this.planeados = const {}, this.passos = const [],
    this.apagaOpcionais = false, this.passeio = const [], this.aPe = const [], this.mundiais = const [], this.estive = const {},
    this.dormidas = const [], this.semCurvas = false, this.perto = const [], this.agrupa = false, this.casa, this.escolhido, this.comMonumentos = false, this.porFama = false,
    this.so, this.vistos = const {}, this.comNome = const {}, this.realce = const [], this.corDoRealce, //
  });

  /// Os sítios de uma viagem apontada na lista: ficam dentro de um círculo fino, na cor dela.
  final List<Coord> realce;
  final Color? corDoRealce;
  final List<LinhaMapa> linhas;
  final List<MarcaMapa> paragens;
  final List<Ponto> pontos;
  final List<Lugar> monumentos;

  /// Ponto que está a ser editado: aparece maior.
  final Ponto? destaque;
  final (Coord, Transporte)? viajante;

  /// Vista geral: esconde pontos que tapem paragens.
  final bool folgada;

  /// Num plano, os pontos opcionais ficam mais discretos.
  final bool apagaOpcionais;

  /// O passeio de um dia na cidade: sítios numerados e, entre eles, se se foi a pé.
  final List<MarcaMapa> passeio;
  final List<bool> aPe;

  /// De perto, em vez de [paragens]: cada sítio com o seu ícone.
  final List<MarcaMapa> perto;

  /// Junta as marcas que ficariam sobrepostas.
  final bool agrupa;

  /// A casa de onde se parte: uma casinha, sem número.
  final Coord? casa;

  /// O sítio do Património ou o monumento escolhido.
  final Lugar? escolhido;

  /// De perto, mostrar também os outros monumentos que a app conhece.
  final bool comMonumentos;

  /// Mostra os monumentos a qualquer distância: ao longe só os mais conhecidos, e mais à medida que se aproxima.
  final bool porFama;

  /// Só estes monumentos. Nulo é todos.
  final bool Function(Lugar)? so;

  /// Os monumentos onde já se esteve.
  final Set<Lugar> vistos;

  /// Destes [monumentos], os que levam o nome escrito, se couber. Todos ficam num círculo.
  final Set<Lugar> comNome;

  /// Onde se dorme.
  final List<MarcaMapa> dormidas;

  /// O passeio já vem desenhado pelas ruas.
  final bool semCurvas;

  /// Sítios dentro da cidade. Só se veem de perto.
  final List<MarcaMapa> passos;

  /// Património Mundial, e os números dos que já se visitou.
  final List<Patrimonio> mundiais;
  final Set<int> estive;

  /// Países a pintar, pelo código.
  final Set<String> paises;

  /// Países de viagens por fazer: a mesma cor, mais apagada.
  final Set<String> planeados;
}

class VistaMapa extends StatefulWidget {
  const VistaMapa(this.cartas, this.cena, {
    super.key, this.inicio = const [], this.margens = const [72, 70, 44, 60], this.camara, this.ate, this.escala, this.miniatura = false,
    this.aoTocar, this.aoParar, this.aoDesenhar, this.reservado = const [], this.descricao = 'Mapa', //
  });
  final Cartografia cartas;
  final CenaMapa cena;

  /// Sítios a mostrar ao abrir.
  final List<Coord> inicio;
  final List<double> margens;
  final Camara? camara;

  /// O mais perto que se chega ao enquadrar, para se ver sempre a região à volta.
  final double? ate;

  /// Onde pôr a escala: distância à esquerda e ao fundo.
  final Offset? escala;
  final bool miniatura;

  /// Recebe o sítio tocado e, se houver, o que lá está (Paragem, Ponto ou Lugar).
  final void Function(Coord, Object?)? aoTocar;

  /// Recebe a zona à vista, um instante depois de o mapa parar.
  final ValueChanged<Zona>? aoParar;

  /// Quando existe, um dedo desenha em vez de arrastar o mapa.
  final ValueChanged<List<Coord>>? aoDesenhar;

  /// Zonas com botões, onde não se escrevem nomes (relativas ao tamanho do mapa).
  final List<Rect Function(Size)> reservado;
  final String descricao;

  @override
  State<VistaMapa> createState() => EstadoMapa();
}

class EstadoMapa extends State<VistaMapa> with SingleTickerProviderStateMixin {
  late final _anima = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
  final _muda = ValueNotifier(0);
  Camara? _cam;

  /// O caminho que a câmara vai a fazer, e os mapas já desenhados para ele.
  Voo? _voo;
  List<(double, Camara)> _degraus = const [];
  final _feitos = <_Base>[];
  int _degrau = 0;

  /// O mapa anterior, enquanto o novo aparece por cima.
  _Base? _antigo;
  double _desde = 0;

  /// Chegaram dados novos a meio do caminho: desenham-se ao pousar.
  bool _sujo = false;
  Size _tam = Size.zero;
  Camara _inicioGesto = Camara.portugal;
  Offset _foco = Offset.zero;
  List<Offset> _tinta = const [];
  bool _aDesenhar = false;
  List<Coord>? _aEnquadrar;

  _Base? _fundo;
  List<Lugar> _candidatas = const [];
  List<NomeDeRua> _ruas = const [];
  bool _daRede = false;
  (int, List<(String, Offset)>)? _paises;
  MapaBase? _baseDosPaises;
  final _alvos = <(Offset, double, Object)>[];

  /// Já se saiu da vista com que o mapa abriu.
  final mexido = ValueNotifier(false);

  /// Volta à vista inicial.
  void recentrar() {
    if (_tam.isEmpty) return;
    irPara(widget.camara ?? _vista(widget.inicio, widget.margens, widget.ate));
    mexido.value = false;
  }

  Camara get camara => _cam ?? Camara.portugal;

  /// Para onde a câmara vai. Parada, é onde está.
  Camara get destino => _voo?.b ?? camara;
  Coord get centro => Coord(latDe(camara.y), camara.x);

  @override
  void initState() {
    super.initState();
    if (widget.aoParar != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pinta();
      });
    }
    _anima.addListener(() {
      if (_voo == null) return;
      _cam = _voo!.em(_anima.value);
      if (_anima.value >= 1) _pousa();
      _pinta();
    });
    widget.cartas.addListener(_mudou);
    if (!widget.miniatura) Gps.eu.addListener(_pinta);
    widget.cartas.estradasProntas.addListener(_novosDados);
    Relevo.eu.addListener(_novosDados);
    CostaFina.eu.addListener(_novosDados);
    widget.cartas.cidades?.addListener(_novosDados);
    if (!widget.miniatura) widget.cartas.chao?.novos.addListener(_novosDados);
  }

  @override
  void didUpdateWidget(VistaMapa v) {
    super.didUpdateWidget(v);
    if (!setEquals(v.cena.paises, widget.cena.paises) || !setEquals(v.cena.planeados, widget.cena.planeados)) {
      _larga();
      _fundo?.dispose();
      _fundo = null;
    }
    if (widget.miniatura && (!listEquals(v.inicio, widget.inicio) || v.ate != widget.ate || !listEquals(v.margens, widget.margens))) {
      _cam = null;
      _fundo?.dispose();
      _fundo = null;
    }
    if (widget.aoDesenhar == null) _tinta = const [];
  }

  /// O que o fundo mostra. As rotas desenham-se por cima, por isso não contam.
  (Object?, Object?, Object?)? _dados;
  void _mudou() {
    final c = widget.cartas, agora = (c.base, c.terreno, c.lugares);
    if (_dados == agora) {
      if (mounted) _pinta();
      return;
    }
    _dados = agora;
    _novosDados();
  }

  void _novosDados() {
    if (_voo != null && _fundo != null) {
      _sujo = true;
      return;
    }
    _fundo?.dispose();
    _fundo = null;
    if (mounted) _pinta();
  }

  void _pinta() {
    _muda.value++;
    if (widget.aoParar == null || identical(_cam, _dita)) return;
    _paragem?.cancel();
    _paragem = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || _tam.isEmpty) return;
      _dita = _cam;
      widget.aoParar?.call(zona);
    });
  }

  Timer? _paragem;
  Camara? _dita;

  /// O que se está a ver.
  Zona get zona {
    final a = _coord(Offset(0, _tam.height)), b = _coord(Offset(_tam.width, 0));
    return Zona(a.lat, a.lon, b.lat, b.lon);
  }

  @override
  void dispose() {
    widget.cartas.removeListener(_mudou);
    Gps.eu.removeListener(_pinta);
    widget.cartas.estradasProntas.removeListener(_novosDados);
    Relevo.eu.removeListener(_novosDados);
    CostaFina.eu.removeListener(_novosDados);
    widget.cartas.cidades?.removeListener(_novosDados);
    widget.cartas.chao?.novos.removeListener(_novosDados);
    _paragem?.cancel();
    _paraRoda?.cancel();
    _anima.dispose();
    mexido.dispose();
    _muda.dispose();
    _voo = null;
    _larga();
    _fundo?.dispose();
    super.dispose();
  }

  void irPara(Camara c, {bool salto = false}) {
    final ritmo = _voo?.ritmo(_anima.value) ?? (0.0, 0.0, 0.0);
    _anima.stop();
    _pousa();
    if (!salto) mexido.value = true;
    if (salto || _cam == null || _tam.isEmpty || MediaQuery.disableAnimationsOf(context)) {
      _cam = c;
      _pinta();
      return;
    }
    final v = _voo = Voo(_cam!, c, _tam.width, _tam.height, ritmo: ritmo);
    _degraus = v.degraus(_fundo?.cam, _tam.width, _tam.height, _folga);
    _anima.duration = Duration(milliseconds: v.ms);
    _anima.forward(from: 0);
  }

  static const _folga = .6;

  /// O mais perto que vale a pena chegar a um sítio: com ruas guardadas, [k]. Sem elas, até onde ainda se vê a terra à volta.
  double ateOnde(Coord c, double k) => (widget.cartas.cidades?.temRuas(c) ?? false) || (widget.cartas.chao?.temRuas(c) ?? false)
      ? k
      : (widget.cartas.chao?.temPais(c) ?? false)
          ? math.min(k, 3600)
          : math.min(k, semRuas);
  static const semRuas = 620.0;

  /// Deita fora os mapas do caminho. O que se está a ver fica.
  void _larga() {
    for (final b in {..._feitos, if (_antigo != null) _antigo!}) {
      if (!identical(b, _fundo)) b.dispose();
    }
    _antigo = null;
    _feitos.clear();
    _degraus = const [];
    _degrau = 0;
  }

  /// O caminho acabou, ou foi interrompido.
  void _pousa() {
    _voo = null;
    _larga();
    if (_sujo) {
      _sujo = false;
      _novosDados();
    }
  }

  /// Quanto se veem os nomes do mapa. Num caminho comprido saem no arranque e voltam à chegada, em vez de piscarem.
  double get _letras {
    if (_voo == null || !_voo!.longe) return 1;
    final t = _anima.value;
    return math.max(1 - t / .14, (t - .84) / .16).clamp(0.0, 1.0);
  }

  /// Com [perto], ignora o limite e chega-se ao pormenor.
  void enquadrar(List<Coord> p, {bool salto = false, List<double>? margens, bool perto = false, double? ate}) {
    if (_tam.isEmpty) {
      _aEnquadrar = p;
      return;
    }
    irPara(_vista(p, margens ?? widget.margens, ate ?? (perto ? null : widget.ate)), salto: salto);
  }

  Camara _vista(List<Coord> p, List<double> margens, double? ate) {
    final c = Camara.enquadrar(p, _tam.width, _tam.height, margens, minimo: ate == null ? .005 : null);
    if (ate == null || c.k <= ate) return c;
    // Afasta sem tirar os sítios do meio da parte livre do mapa.
    final sx = (margens[1] - margens[3]) / 2, sy = (margens[2] - margens[0]) / 2;
    return Camara(c.x - sx / c.k + sx / ate, c.y - sy / c.k + sy / ate, ate);
  }

  void zoom(double f) => irPara(destino.zoom(f, _tam.width / 2, _tam.height / 2, _tam.width, _tam.height));

  void _tamanho(Size s) {
    if (s == _tam && _cam != null) return;
    _tam = s;
    if (widget.aoParar != null) {
      _dita = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pinta();
      });
    }
    _larga();
    _fundo?.dispose();
    _fundo = null;
    _cam ??= widget.camara ?? _vista(_aEnquadrar ?? widget.inicio, widget.margens, widget.ate);
    _aEnquadrar = null;
  }

  Coord _coord(Offset o) => camara.coord(o.dx, o.dy, _tam.width, _tam.height);

  /// A roda do rato aproxima e afasta à volta da seta. O mapa fica com ela, e a página não anda.
  void _roda(PointerSignalEvent e) {
    if (e is! PointerScrollEvent && e is! PointerScaleEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (x) {
      final f = x is PointerScaleEvent ? x.scale : math.exp(-(x as PointerScrollEvent).scrollDelta.dy / 380);
      _anima.stop();
      _pousa();
      mexido.value = true;
      _cam = camara.zoom(f, e.localPosition.dx, e.localPosition.dy, _tam.width, _tam.height);
      _paraRoda?.cancel();
      // Os nomes e as estradas só se voltam a desenhar quando a roda para.
      _paraRoda = Timer(const Duration(milliseconds: 180), () {
        if (mounted) _acaba(ScaleEndDetails());
      });
      _pinta();
    });
  }

  Timer? _paraRoda;

  void _comeca(ScaleStartDetails d) {
    _anima.stop();
    _pousa();
    _aDesenhar = widget.aoDesenhar != null && d.pointerCount == 1;
    if (_aDesenhar) _tinta = [d.localFocalPoint];
    _inicioGesto = camara;
    _foco = d.localFocalPoint;
  }

  void _move(ScaleUpdateDetails d) {
    if (_aDesenhar && d.pointerCount == 1) {
      _tinta = [..._tinta, d.localFocalPoint];
      return _pinta();
    }
    if (_aDesenhar) {
      _aDesenhar = false;
      _tinta = const [];
      _inicioGesto = camara;
      _foco = d.localFocalPoint;
    }
    if (_voo != null) {
      _anima.stop();
      _pousa();
    }
    final w = _tam.width, h = _tam.height;
    final z = _inicioGesto.zoom(d.scale, _foco.dx, _foco.dy, w, h), m = d.localFocalPoint - _foco;
    mexido.value = true;
    _cam = Camara(z.x - m.dx / z.k, (z.y - m.dy / z.k).clamp(-160.0, 160.0), z.k);
    _pinta();
  }

  void _acaba(ScaleEndDetails d) {
    if (_aDesenhar && _tinta.length > 3) {
      final p = [for (var i = 0; i < _tinta.length; i += 3) _coord(_tinta[i])];
      _tinta = const [];
      _aDesenhar = false;
      widget.aoDesenhar?.call(p);
    }
    _tinta = const [];
    _aDesenhar = false;
    if (_fundo != null && _fundo!.cam.k != camara.k) {
      _fundo!.dispose();
      _fundo = null;
    }
    _pinta();
  }

  void _toca(TapUpDetails d) {
    Object? o;
    var melhor = 26.0;
    for (final (p, r, alvo) in _alvos) {
      final q = (p - d.localPosition).distance - r;
      if (q < melhor) {
        melhor = q;
        o = alvo;
      }
    }
    widget.aoTocar?.call(_coord(d.localPosition), o);
  }

  @override
  Widget build(BuildContext context) {
    final pintura = LayoutBuilder(builder: (c, l) {
      _tamanho(l.biggest);
      return RepaintBoundary(
          child: CustomPaint(size: l.biggest, painter: _PintorMapa(this, c.tons, _muda), child: const SizedBox.expand()));
    });
    if (widget.miniatura) return ExcludeSemantics(child: IgnorePointer(child: ClipRect(child: pintura)));
    return Semantics(
      label: widget.descricao,
      child: ClipRect(
        child: Listener(
          onPointerSignal: _roda,
          child: GestureDetector(
          onScaleStart: _comeca,
          onScaleUpdate: _move,
          onScaleEnd: _acaba,
          onTapUp: widget.aoTocar == null ? null : _toca,
          child: pintura,
          ),
        ),
      ),
    );
  }
}

/// O mapa sem as marcas, guardado para arrastar sem o voltar a desenhar.
class _Base {
  _Base(this.imagem, this.cam, this.tons, this.folga, this.candidatas, this.ruas, this.daRede);
  final ui.Picture imagem;
  final Camara cam;
  final Tons tons;
  final double folga;

  /// Os nomes que se podem escrever sobre este mapa.
  final List<Lugar> candidatas;
  final List<NomeDeRua> ruas;
  final bool daRede;
  void dispose() => imagem.dispose();
}

class _PintorMapa extends CustomPainter {
  _PintorMapa(this.e, this.t, Listenable r) : super(repaint: r);
  final EstadoMapa e;
  final Tons t;

  static final _textos = <(String, int, int), TextPainter>{};

  Paint _pincel(Color c, double w, {StrokeCap ponta = StrokeCap.round}) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = ponta
    ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(_PintorMapa o) => true;

  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    final cam = e.camara, mini = e.widget.miniatura;
    final folga = mini ? 0.0 : EstadoMapa._folga;
    _Base faz(Camara x) {
      final g = ui.PictureRecorder();
      _fundo(Canvas(g), s, x, folga, mini);
      return _Base(g.endRecording(), x, t, folga, e._candidatas, e._ruas, e._daRede);
    }

    if (!mini && e._voo == null) {
      // Um pouco mais do que se vê, para já lá estar quando se arrasta.
      final a = s.width * .58 / cam.k, b = s.height * .58 / cam.k;
      e.widget.cartas.chao?.pedir(cam.x - a, cam.y - b, cam.x + a, cam.y + b, cam.k, ruas: e.widget.cartas.cidades?.comRuasGuardadas ?? const {});
    }
    if (e._voo != null) _prepara(faz);
    var b = e._fundo;
    if (b != null) {
      final voa = e._voo != null;
      if (!identical(b.tons, t) || !Voo.serve(b.cam, cam, s.width, s.height, b.folga, menos: voa ? .45 : .7, mais: voa ? 2.1 : 1.5)) {
        if (!e._feitos.contains(b)) b.dispose();
        b = e._fundo = null;
      }
    }
    b ??= e._fundo = faz(cam);
    e
      .._candidatas = b.candidatas
      .._ruas = b.ruas
      .._daRede = b.daRede;
    final antes = e._antigo, surge = antes == null ? 1.0 : ((e._anima.value - e._desde) * (e._voo?.ms ?? 1) / 150).clamp(0.0, 1.0);
    if (antes != null && surge < 1) {
      _estende(c, s, cam, antes);
      c.saveLayer(Offset.zero & s, Paint()..color = Color.fromRGBO(0, 0, 0, surge));
      _estende(c, s, cam, b);
      c.restore();
    } else {
      _estende(c, s, cam, b);
    }
    _marcas(c, s, cam, mini);
    if (e.widget.cena.realce case final l when l.isNotEmpty) {
      var r = Rect.fromCircle(center: Offset(cam.px(l.first.lon, s.width), cam.py(vert(l.first.lat), s.height)), radius: 1);
      for (final q in l) {
        r = r.expandToInclude(Rect.fromCircle(center: Offset(cam.px(q.lon, s.width), cam.py(vert(q.lat), s.height)), radius: 1));
      }
      c.drawCircle(r.center, math.max(r.longestSide / 2 + 16, 24), _pincel(e.widget.cena.corDoRealce ?? t.destaque, 1.6));
    }
    if (e._tinta.length > 1) c.drawPath(Path()..addPolygon(e._tinta, false), _pincel(t.destaque, 2.4));
  }

  /// Desenha à frente os mapas do caminho, um por imagem, logo no arranque, quando a câmara ainda mal se mexe.
  void _prepara(_Base Function(Camara) faz) {
    final agora = e._anima.value;
    if (e._feitos.length < e._degraus.length) e._feitos.add(faz(e._degraus[e._feitos.length].$2));
    while (e._degrau < e._feitos.length && e._degraus[e._degrau].$1 <= agora) {
      if (!identical(e._antigo, e._fundo) && !e._feitos.contains(e._antigo)) e._antigo?.dispose();
      e
        .._antigo = e._fundo
        .._desde = agora
        .._fundo = e._feitos[e._degrau++];
    }
  }

  void _estende(Canvas c, Size s, Camara cam, _Base b) {
    c
      ..save()
      ..translate(s.width / 2 + (b.cam.x - cam.x) * cam.k, s.height / 2 + (b.cam.y - cam.y) * cam.k)
      ..scale(cam.k / b.cam.k)
      ..translate(-s.width / 2, -s.height / 2)
      ..drawPicture(b.imagem)
      ..restore();
  }

  // ---------- fundo ----------

  /// Passa um anel a píxeis e tira pontos que não se distinguem.
  static List<Offset> _pixeis(Float64List r, Camara cam, double cx, double cy) {
    final o = <Offset>[];
    var ux = double.infinity, uy = double.infinity;
    for (var i = 0; i < r.length; i += 2) {
      final x = (r[i] - cam.x) * cam.k + cx, y = (r[i + 1] - cam.y) * cam.k + cy;
      if ((x - ux).abs() + (y - uy).abs() < .8 && i + 2 < r.length) continue;
      o.add(Offset(x, y));
      ux = x;
      uy = y;
    }
    return o;
  }

  static List<Offset> _recorta(List<Offset> p, Rect r) {
    List<Offset> lado(List<Offset> p, bool Function(Offset) dentro, Offset Function(Offset, Offset) corta) {
      final o = <Offset>[];
      for (var i = 0; i < p.length; i++) {
        final a = p[i], b = p[(i + 1) % p.length], da = dentro(a);
        if (da) o.add(a);
        if (da != dentro(b)) o.add(corta(a, b));
      }
      return o;
    }

    Offset em(Offset a, Offset b, double f) => Offset(a.dx + (b.dx - a.dx) * f, a.dy + (b.dy - a.dy) * f);
    p = lado(p, (q) => q.dx >= r.left, (a, b) => em(a, b, (r.left - a.dx) / (b.dx - a.dx)));
    p = lado(p, (q) => q.dx <= r.right, (a, b) => em(a, b, (r.right - a.dx) / (b.dx - a.dx)));
    p = lado(p, (q) => q.dy >= r.top, (a, b) => em(a, b, (r.top - a.dy) / (b.dy - a.dy)));
    return lado(p, (q) => q.dy <= r.bottom, (a, b) => em(a, b, (r.bottom - a.dy) / (b.dy - a.dy)));
  }

  static double passoDaGrelha(double k) =>
      const [.1, .25, .5, 1.0, 2.0, 5.0, 10.0, 20.0, 30.0].firstWhere((v) => v * k >= 95, orElse: () => 30);

  void _fundo(Canvas c, Size s, Camara cam, double folga, bool mini) {
    final cx = s.width / 2, cy = s.height / 2, mx = cx * folga, my = cy * folga;
    final vista = Rect.fromLTRB(-mx, -my, s.width + mx, s.height + my), corte = vista.inflate(8);
    final x0 = cam.x - (cx + mx) / cam.k, x1 = cam.x + (cx + mx) / cam.k;
    final y0 = cam.y - (cy + my) / cam.k, y1 = cam.y + (cy + my) / cam.k;
    double px(double x) => (x - cam.x) * cam.k + cx;
    double py(double y) => (y - cam.y) * cam.k + cy;
    c.clipRect(vista);
    c.drawRect(vista, Paint()..color = t.mar);

    // Numa miniatura a grelha parecia um risco perdido.
    final passo = mini ? 1e9 : passoDaGrelha(cam.k), fina = _pincel(t.grelha, .6);
    for (var x = (x0 / passo).ceilToDouble() * passo; x < x1 && !mini; x += passo) {
      c.drawLine(Offset(px(x), vista.top), Offset(px(x), vista.bottom), fina);
    }
    for (var l = (math.max(latDe(y1), -84) / passo).ceil() * passo; l < math.min(latDe(y0), 84) && !mini; l += passo) {
      c.drawLine(Offset(vista.left, py(vert(l))), Offset(vista.right, py(vert(l))), fina);
    }

    final base = e.widget.cartas.base;
    if (base == null) return;
    final terra = Paint()..color = t.terra, costa = _pincel(t.costa, .8);
    void formas(List<Forma> l, {required bool detalhe}) {
      for (final f in l) {
        if (!f.toca(x0, y0, x1, y1)) continue;
        final p = Path()..fillType = PathFillType.evenOdd;
        final margem = <double>[];
        for (final r in f.aneis) {
          final q = _pixeis(r, cam, cx, cy), z = _recorta(q, corte);
          if (z.length > 2) p.addPolygon(z, true);
          if (!detalhe) continue;
          for (var i = 0; i < r.length; i += 2) {
            final j = (i + 2) % r.length;
            if (MapaBase.corte(r[i], r[i + 1], r[j], r[j + 1])) continue;
            margem.addAll([px(r[i]), py(r[i + 1]), px(r[j]), py(r[j + 1])]);
          }
        }
        c.drawPath(p, terra);
        if (detalhe) {
          c.drawRawPoints(ui.PointMode.lines, Float32List.fromList(margem), costa);
        } else {
          c.drawPath(p, costa);
        }
      }
    }

    final m = t.mapa, solo = e.widget.cartas.terreno, fino = solo != null && cam.k >= Terreno.fino;
    Color cor(int v) => Color(0xFF000000 | v);
    List<Offset> pontos(Float32List r) {
      final o = <Offset>[];
      var ux = double.infinity, uy = double.infinity;
      for (var i = 0; i < r.length; i += 2) {
        final x = px(r[i]), y = py(r[i + 1]);
        if ((x - ux).abs() + (y - uy).abs() < .7 && i + 2 < r.length) continue;
        o.add(Offset(x, y));
        ux = x;
        uy = y;
      }
      return o;
    }

    void riscos(Iterable<Risco> l, Paint q) {
      final o = <double>[];
      for (final r in l) {
        if (!r.toca(x0, y0, x1, y1)) continue;
        final p = pontos(r.p);
        for (var i = 1; i < p.length; i++) {
          o.addAll([p[i - 1].dx, p[i - 1].dy, p[i].dx, p[i].dy]);
        }
      }
      if (o.isNotEmpty) c.drawRawPoints(ui.PointMode.lines, Float32List.fromList(o), q);
    }

    void manchas(Iterable<List<Risco>> l, Paint q) {
      for (final a in l) {
        if (!a.first.toca(x0, y0, x1, y1)) continue;
        final p = Path()..fillType = PathFillType.evenOdd;
        for (final r in a) {
          final z = _recorta(pontos(r.p), corte);
          if (z.length > 2) p.addPolygon(z, true);
        }
        c.drawPath(p, q);
      }
    }

    // De perto usa-se a costa ao pormenor, assim que estiver aberta.
    final perto = mini || cam.k < CostaFina.desde ? null : CostaFina.eu.aVista(x0, y0, x1, y1);
    if (perto != null) {
      for (final q in perto) {
        manchas(q.terra.map((m) => m.aneis), terra);
      }
      for (final q in perto) {
        riscos(q.costa, costa);
      }
    } else if (fino) {
      manchas(solo.terra.map((m) => m.aneis), terra);
      riscos(solo.costa, costa);
    } else {
      formas(base.mundo, detalhe: false);
    }
    if (perto == null && (!fino || cam.k > 300) && MapaBase.cx0 < x1 && MapaBase.cx1 > x0 && MapaBase.cy0 < y1 && MapaBase.cy1 > y0) {
      c.drawRect(Rect.fromLTRB(px(MapaBase.cx0), py(MapaBase.cy0), px(MapaBase.cx1), py(MapaBase.cy1)).intersect(corte),
          Paint()..color = t.mar);
      formas(base.detalhe, detalhe: true);
    }

    // De muito perto o tom das cidades e o véu dos países vão saindo, para o chão ser todo igual ao dos quadros com ruas ou água.
    final deLonge = (1 - math.log(math.max(cam.k, 500) / 500) / math.log(ruasDesde / 500)).clamp(0.0, 1.0);
    if (solo != null) {
      Relevo.eu.desenha(c, solo, m, x0, y0, x1, y1, cam.k, px, py);
      final urbano = .75 * deLonge;
      if (cam.k >= (mini ? 20 : 30) && urbano > .01) manchas(solo.cidades.where((r) => cam.k > 90 || (r.x1 - r.x0) * cam.k > 5).map((r) => [r]), Paint()..color = cor(m.urbano).withOpacity(urbano));
      for (final (i, r) in solo.rios.indexed) {
        if (cam.k < (mini ? const [12, 60, 9999] : const [7, 15, 34])[i]) continue;
        riscos(r, _pincel(cor(m.rio), (i == 0 ? 1.6 : i == 1 ? 1.15 : .85) * (mini ? .6 : cam.k > 400 ? 1.4 : cam.k < 24 ? .75 : 1)));
      }
      final azul = Paint()..color = cor(m.agua), beira = _pincel(cor(m.rio), .6);
      var lagos = solo.lagos.where((l) => (l.aneis.first.x1 - l.aneis.first.x0) * cam.k > 1.6);
      if (perto != null) {
        // Os lagos ao pormenor mandam. Os outros só entram onde aqueles faltam.
        final finos = [for (final q in perto) ...q.lagos];
        lagos = lagos.where((l) {
          final a = l.aneis.first, x = (a.x0 + a.x1) / 2, y = (a.y0 + a.y1) / 2;
          return !finos.any((f) => f.aneis.first.x0 < x && f.aneis.first.x1 > x && f.aneis.first.y0 < y && f.aneis.first.y1 > y);
        });
        for (final q in perto) {
          riscos(q.ribeiros, _pincel(cor(m.rio), .8));
        }
        manchas(finos.map((l) => l.aneis), azul);
        for (final q in perto) {
          manchas(q.ilhas.map((l) => l.aneis), terra);
          riscos(q.margens, beira);
        }
      }
      if (cam.k >= 6) manchas(lagos.map((l) => l.aneis), azul);
      if (cam.k >= 30) riscos(lagos.where((l) => (l.aneis.first.x1 - l.aneis.first.x0) * cam.k > 14).expand((l) => l.aneis), beira);
    }

    // De longe os países vêm cheios. De perto ficam só com um véu, para se ler o mapa.
    if ((e.widget.cena.paises.isNotEmpty || e.widget.cena.planeados.isNotEmpty) && deLonge > .01) {
      final veu = (.95 - .78 * (math.log(math.max(cam.k, 4) / 4) / math.log(12))).clamp(.1, .85) * deLonge;
      // Os planeados, na mesma cor, muito mais apagada.
      final cor = Paint()..color = t.destaque.withOpacity(veu), plano = Paint()..color = t.destaque.withOpacity(math.max(veu * .32, .07 * deLonge));
      for (final (p, tinta) in [for (final x in e.widget.cena.planeados) (x, plano), for (final x in e.widget.cena.paises) (x, cor)]) {
        for (final f in base.paises[p] ?? e.widget.cartas.lugares?.nacoes?.formas[p] ?? const <Forma>[]) {
          if (!f.toca(x0, y0, x1, y1)) continue;
          final q = Path()..fillType = PathFillType.evenOdd;
          for (final r in f.aneis) {
            final z = _recorta(_pixeis(r, cam, cx, cy), corte);
            if (z.length > 2) q.addPolygon(z, true);
          }
          c.drawPath(q, tinta);
        }
      }
    }

    if (cam.k > 105 && !mini) {
      final grandes = <double>[], outras = <double>[];
      void junta(Float32List l, List<double> o) {
        for (var i = 0; i < l.length; i += 4) {
          final a = px(l[i]), b = py(l[i + 1]), d = px(l[i + 2]), f = py(l[i + 3]);
          if (math.max(a, d) < vista.left || math.min(a, d) > vista.right) continue;
          if (math.max(b, f) < vista.top || math.min(b, f) > vista.bottom) continue;
          o.addAll([a, b, d, f]);
        }
      }

      for (var i = (x0 / 2).floor(); i <= (x1 / 2).floor(); i++) {
        for (var j = (latDe(y1) / 2).floor(); j <= (latDe(y0) / 2).floor(); j++) {
          final q = e.widget.cartas.quadro(Rede.quadro(i, j));
          if (q == null) continue;
          junta(q.outras, outras);
          junta(q.grandes, grandes);
        }
      }
      c.drawRawPoints(ui.PointMode.lines, Float32List.fromList(outras), _pincel(t.estrada, .8));
      c.drawRawPoints(ui.PointMode.lines, Float32List.fromList(grandes), _pincel(t.estradaGrande, cam.k > 900 ? 1.6 : 1));
    }

    // Primeiro os contornos das cidades aliviadas, depois o chão do país ou da internet, e por cima as ruas guardadas.
    final chao = mini || cam.k < ruasDesde ? null : e.widget.cartas.chao;
    final ruas = mini || cam.k < ruasDesde ? const <MapaDeCidade>[] : e.widget.cartas.cidades?.aVista(x0, y0, x1, y1) ?? const <MapaDeCidade>[];
    final doChao = chao?.aVista(x0, y0, x1, y1, cam.k, ruas: e.widget.cartas.cidades?.comRuasGuardadas ?? const {}) ?? const <MapaDeCidade>[];
    for (final q in [...ruas.where((q) => q.leve), ...doChao, ...ruas.where((q) => !q.leve)]) {
      desenharCidade(c, q, m, x0, y0, x1, y1, cam.k, px, py);
    }
    if (!mini) {
      e
        .._daRede = ruas.isNotEmpty || doChao.isNotEmpty
        .._ruas = cam.k < 6000 ? const [] : [for (final q in [...ruas, ...doChao.reversed]) ...nomesDaCidade(q, x0, y0, x1, y1)];
    }

    final tracejado = _pincel(mini ? t.fronteira.withOpacity(.45) : t.fronteira, mini ? .6 : .8, ponta: StrokeCap.butt);
    final cheio = mini ? 1e9 : 3.0;
    if (fino) {
      for (final r in solo.fronteiras) {
        if (r.toca(x0, y0, x1, y1)) c.drawRawPoints(ui.PointMode.lines, _tracos(pontos(r.p), vista, cheio, 3), tracejado);
      }
    }
    for (final f in fino ? const <Forma>[] : base.fronteiras) {
      if (f.toca(x0, y0, x1, y1)) {
        c.drawRawPoints(ui.PointMode.lines, _tracos(_pixeis(f.aneis.first, cam, cx, cy), vista, cheio, 3), tracejado);
      }
    }

    if (!mini && cam.k < 5) e._candidatas = const [];
    if (!mini && cam.k >= 5) {
      final o = <Lugar>[];
      for (final l in e.widget.cartas.lugares?.terras ?? const <Lugar>[]) {
        if (l.coord.lon < x0 || l.coord.lon > x1 || l.v < y0 || l.v > y1) continue;
        final p = Offset(px(l.coord.lon), py(l.v));
        if (o.any((q) => (px(q.coord.lon) - p.dx).abs() < 60 && (py(q.v) - p.dy).abs() < 18)) continue;
        o.add(l);
        if (o.length > 60) break;
      }
      e._candidatas = o;
    }
  }

  /// Traços ou pontos ao longo de uma linha, só na parte que se vê.
  static Float32List _tracos(List<Offset> p, Rect v, double cheio, double vazio, [double avanco = 0]) {
    final o = <double>[], ciclo = cheio + vazio;
    var fase = avanco == 0 ? 0.0 : ciclo - avanco;
    for (var i = 1; i < p.length; i++) {
      final a = p[i - 1], b = p[i], d = b - a, n = d.distance;
      if (n == 0) continue;
      var t0 = 0.0, t1 = 1.0;
      bool aperta(double q, double r) {
        if (q == 0) return r >= 0;
        final f = r / q;
        if (q < 0) {
          if (f > t0) t0 = f;
        } else if (f < t1) {
          t1 = f;
        }
        return t0 < t1;
      }

      if (aperta(-d.dx, a.dx - v.left) &&
          aperta(d.dx, v.right - a.dx) &&
          aperta(-d.dy, a.dy - v.top) &&
          aperta(d.dy, v.bottom - a.dy)) {
        for (var s = ((fase + t0 * n) / ciclo).floor() * ciclo - fase; s < t1 * n; s += ciclo) {
          final x = math.max(s, t0 * n), y = math.min(s + cheio, t1 * n);
          if (y <= x) continue;
          o.addAll([a.dx + d.dx * x / n, a.dy + d.dy * x / n, a.dx + d.dx * y / n, a.dy + d.dy * y / n]);
        }
      }
      fase = (fase + n) % ciclo;
    }
    return Float32List.fromList(o);
  }

  // ---------- marcas ----------

  TextPainter _texto(String s, int estilo, Color cor, {Color? halo}) {
    if (_textos.length > 600) _textos.clear();
    final chave = (s, estilo, Object.hash(cor, halo));
    return _textos[chave] ??= TextPainter(
      textHeightBehavior: const TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even),
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Newsreader',
          fontFamilyFallback: const ['Outras'],
          fontSize: const [15.0, 14.5, 13.5, 13.0, 11.5, 11.0, 11.0, 9.5, 8.5][estilo],
          letterSpacing: estilo == 5 ? 2.6 : null,
          fontWeight: estilo == 0 || estilo == 3 || estilo == 8 ? FontWeight.w500 : FontWeight.w400,
          fontStyle: estilo == 1 || estilo == 4 || estilo == 7 ? FontStyle.italic : FontStyle.normal,
          height: 1.1,
          color: halo == null ? cor : null,
          foreground: halo == null ? null : _pincel(halo, estilo == 0 ? 4 : 3),
        ),
      ),
    )..layout();
  }

  /// Rios, serras, mares, lagos e países.
  void _nomes(Canvas c, Size s, Camara cam, Terreno solo, List<Rect> usado) {
    final m = t.mapa, cor = {'r': m.nomeAgua, 'm': m.nomeAgua, 'l': m.nomeAgua, 's': m.nomeSerra, 'i': m.nomeSerra};
    final ja = <String, List<Offset>>{}, quadro = Offset.zero & s;
    void poe(String nome, int estilo, Color x, Offset o, double ang) {
      final n = _texto(nome, estilo, x), w = n.width / 2 + 3, h = n.height / 2 + 2;
      final cx = (math.cos(ang).abs() * w + math.sin(ang).abs() * h), cy = (math.sin(ang).abs() * w + math.cos(ang).abs() * h);
      final r = Rect.fromCenter(center: o, width: cx * 2, height: cy * 2);
      if (!quadro.contains(r.topLeft) || !quadro.contains(r.bottomRight) || usado.any((u) => u.overlaps(r))) return;
      if (ja[nome]?.any((q) => (q - o).distance < 190) ?? false) return;
      (ja[nome] ??= []).add(o);
      usado.add(r);
      c
        ..save()
        ..translate(o.dx, o.dy)
        ..rotate(ang);
      final onde = Offset(-n.width / 2, -n.height / 2);
      _texto(nome, estilo, x, halo: t.terra).paint(c, onde);
      n.paint(c, onde);
      c.restore();
    }

    // Já entre ruas, o nome do país só atrapalha.
    if (cam.k >= 5 && cam.k < 2500) {
      for (final (p, o) in _paisesAVista(s, cam)) {
        poe(p.toUpperCase(), 5, Color(0xFF000000 | m.nomePais), o, 0);
      }
    }
    // Ruas, das mais compridas para as mais curtas, e bairros.
    final gente = [for (final n in e._ruas) if (n.bairro || cam.k >= 14000 || n.graus * cam.k > 150) n]
      ..sort((a, b) => a.bairro != b.bairro ? (a.bairro ? -1 : 1) : b.graus.compareTo(a.graus));
    final cinza = Color(0xFF000000 | m.localidade);
    var escritas = 0;
    for (final n in gente) {
      if (escritas > 34) break;
      final o = Offset((n.x - cam.x) * cam.k + s.width / 2, (n.y - cam.y) * cam.k + s.height / 2);
      if (!quadro.contains(o)) continue;
      if (!n.bairro && _texto(n.nome, 6, cinza).width > n.graus * cam.k + 6) continue;
      final antes = usado.length;
      poe(n.nome, n.bairro ? 5 : 6, n.bairro ? Color(0xFF000000 | m.nomePais) : cinza, o, n.angulo);
      if (usado.length > antes) escritas++;
    }
    var quantos = 0;
    for (final tipo in const ['m', 's', 'r', 'l', 'i']) {
      for (final n in solo.nomes) {
        if (n.tipo != tipo || cam.k < n.de || cam.k > n.ate || quantos > 14) continue;
        final o = Offset((n.x - cam.x) * cam.k + s.width / 2, (n.y - cam.y) * cam.k + s.height / 2);
        if (!quadro.contains(o)) continue;
        // O nome do rio anda um pouco ao lado da água.
        final lado = tipo == 'r' ? Offset(math.sin(n.angulo), -math.cos(n.angulo)) * 8 : Offset.zero;
        final antes = usado.length;
        poe(n.nome, 4, Color(0xFF000000 | cor[tipo]!), o + lado, n.angulo);
        if (usado.length > antes) quantos++;
      }
    }
  }

  /// Um sítio bom para escrever o nome de cada país que se vê.
  List<(String, Offset)> _paisesAVista(Size s, Camara cam) {
    final chave = (cam.x * cam.k / 40).round() * 100003 + (cam.y * cam.k / 40).round() * 17 + (math.log(cam.k) * 8).round() + Object.hash(s.width, s.height);
    if (e._paises case (final int k, final l) when k == chave && e._baseDosPaises == e.widget.cartas.base) return l;
    final base = e.widget.cartas.base;
    if (base == null) return const [];
    final por = <String, List<Offset>>{};
    for (var i = 1; i < 10; i++) {
      for (var j = 1; j < 9; j++) {
        final o = Offset(s.width * i / 10, s.height * j / 9), p = base.paisEm(cam.coord(o.dx, o.dy, s.width, s.height));
        if (p.isNotEmpty) (por[p] ??= []).add(o);
      }
    }
    final l = <(String, Offset)>[];
    for (final x in por.entries) {
      if (x.value.length < 4) continue;
      final centro = x.value.reduce((a, b) => a + b) / x.value.length.toDouble();
      final o = x.value.reduce((a, b) => (a - centro).distance <= (b - centro).distance ? a : b);
      final nome = nomes.paises[x.key];
      if (nome != null) l.add((nome, o));
    }
    e._baseDosPaises = base;
    e._paises = (chave, l);
    return l;
  }

  void _escala(Canvas c, Size s, Camara cam, Offset onde) {
    final metros = 111320 * math.cos(latDe(cam.y) * math.pi / 180) / cam.k;
    final n = const [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000, 200000, 500000]
        .lastWhere((v) => v / metros <= 82, orElse: () => 50);
    final w = n / metros, y = s.height - onde.dy, p = _pincel(t.tinta, 1.2);
    final nome = _texto(n < 1000 ? '$n m' : '${n ~/ 1000} km', 4, t.tinta), a = Offset(onde.dx + w / 2 - nome.width / 2, y - 19);
    c
      ..drawLine(Offset(onde.dx, y), Offset(onde.dx + w, y), p)
      ..drawLine(Offset(onde.dx, y - 3), Offset(onde.dx, y + 3), p)
      ..drawLine(Offset(onde.dx + w, y - 3), Offset(onde.dx + w, y + 3), p);
    _texto(n < 1000 ? '$n m' : '${n ~/ 1000} km', 4, t.tinta, halo: t.terra).paint(c, a);
    nome.paint(c, a);
  }

  void _marcas(Canvas c, Size s, Camara cam, bool mini) {
    final cena = e.widget.cena, tudo = (Offset.zero & s).inflate(30);
    Offset px(Coord q) => Offset(cam.px(q.lon, s.width), cam.py(vert(q.lat), s.height));

    for (final l in [...cena.linhas.where((l) => l.apagada), ...cena.linhas.where((l) => !l.apagada)]) {
      final p = <Offset>[];
      for (final q in l.pontos) {
        final o = px(q);
        if (p.isEmpty || (o - p.last).distanceSquared > .5) p.add(o);
      }
      if (p.length < 2) continue;
      final cor = l.apagada ? t.apagado : l.cor ?? t.destaque;
      if (mini || l.modo.via == Transporte.carro || l.modo == Transporte.comboio || l.modo == Transporte.funicular) {
        final cheia = _tracos(p, tudo, 1e9, 0);
        final comboio = (l.modo == Transporte.comboio || l.modo == Transporte.funicular) && !mini && !l.apagada;
        c.drawRawPoints(ui.PointMode.lines, cheia, _pincel(cor, mini ? 1.6 : l.apagada ? 1.2 : comboio ? 3.4 : 2));
        if (comboio) c.drawRawPoints(ui.PointMode.lines, _tracos(p, tudo, 6, 6), _pincel(t.papel, 1.8, ponta: StrokeCap.butt));
      } else if (l.modo == Transporte.pe) {
        c.drawRawPoints(ui.PointMode.lines, _tracos(p, tudo, .1, 5.5), _pincel(cor, l.apagada ? 1.6 : 2.6));
      } else if (l.modo.noMar) {
        // Traço e ponto.
        c.drawRawPoints(ui.PointMode.lines, _tracos(p, tudo, 9, 8), _pincel(cor, l.apagada ? 1.2 : 1.8));
        c.drawRawPoints(ui.PointMode.lines, _tracos([p.first, ...p], tudo, .1, 16.9, 13), _pincel(cor, l.apagada ? 1.4 : 2.2));
      } else {
        c.drawRawPoints(ui.PointMode.lines, _tracos(p, tudo, 6, 5), _pincel(cor, 1.4));
      }
    }
    // O passeio na cidade: uma linha suave pelos sítios, por ordem.
    for (var i = 1; i < cena.passeio.length && !mini && !cena.semCurvas; i++) {
      final a = px(cena.passeio[i - 1].coord), b = px(cena.passeio[i].coord), d = b - a, n = Offset(-d.dy, d.dx) * .1;
      final curva = <Offset>[
        for (var k = 0; k <= 24; k++)
          () {
            final u = k / 24, v = 1 - u, p = a + d * .3 + n, q = a + d * .7 + n;
            return a * (v * v * v) + p * (3 * v * v * u) + q * (3 * v * u * u) + b * (u * u * u);
          }()
      ];
      final foi = i - 1 < cena.aPe.length ? cena.aPe[i - 1] : true;
      c.drawRawPoints(ui.PointMode.lines, foi ? _tracos(curva, tudo, .1, 6) : _tracos(curva, tudo, 5, 6),
          _pincel(foi ? t.destaque : t.apagado, foi ? 3 : 1.2));
    }
    if (mini) {
      final grande = s.width > 200, so = cena.paragens.where((m) => !m.passagem).length == 1, r = grande ? 6.5 : so ? 5.0 : 3.6;
      final postas = <Offset>[];
      for (final m in cena.paragens) {
        final o = px(m.coord), cor = m.cor ?? t.destaque;
        // De onde se partiu, quando não foi de casa.
        if (m.passagem) {
          c
            ..drawCircle(o, grande ? 4 : 3, Paint()..color = t.terra)
            ..drawCircle(o, grande ? 3 : 2.2, Paint()..color = cor);
          continue;
        }
        // Cidades coladas ficam num só anel.
        if (postas.any((q) => (q - o).distance < r * 1.7)) continue;
        postas.add(o);
        c
          ..drawCircle(o, r + 1, Paint()..color = t.terra)
          ..drawCircle(o, r, _pincel(cor, so ? 2 : 1.7))
          ..drawCircle(o, r * .38, Paint()..color = cor);
      }
      if (cena.casa case final q?) {
        final o = px(q), lado = grande ? 17.0 : 11.5;
        // Se tapasse uma cidade, fica só um ponto.
        if (postas.any((p) => (p - o).distance < lado * .5 + r + 1)) {
          c
            ..drawCircle(o, grande ? 4 : 3, Paint()..color = t.terra)
            ..drawCircle(o, grande ? 3 : 2.2, Paint()..color = t.tinta);
        } else {
          c.drawCircle(o, lado * .62, Paint()..color = t.terra);
          desenharPonto(c, 44, o, lado, t.tinta);
        }
      }
      return;
    }

    final usado = [for (final f in e.widget.reservado) f(s)];
    // A escala e o crédito também precisam de lugar.
    if (e.widget.escala case final onde? when cam.k > 20) usado.add(Rect.fromLTWH(onde.dx - 6, s.height - onde.dy - 22, 100, 30));
    bool livre(Rect r) => !usado.any((u) => u.overlaps(r));
    final alvos = e._alvos..clear(), mundiais = <(Lugar, Offset)>[], passos = <(MarcaMapa, Offset)>[];
    final paragens = <(MarcaMapa, Offset)>[], pontos = <(Ponto, Offset, double)>[], sitios = <(Lugar, Offset)>[];
    final dormidas = <(MarcaMapa, Offset)>[];
    for (final m in cena.dormidas) {
      final o = px(m.coord);
      if (!tudo.contains(o)) continue;
      dormidas.add((m, o));
      usado.add(Rect.fromCircle(center: o, radius: 13));
      if (m.origem != null) alvos.add((o, 11, m.origem!));
    }
    // A casa tem o seu lugar: nenhum nome lhe encosta.
    if (cena.casa case final q? when tudo.contains(px(q))) usado.add(Rect.fromCircle(center: px(q), radius: 14));
    double raio(MarcaMapa m) => m.passagem ? 8 : m.numero > 0 ? (m.mundial ? 14 : 12) : m.icone >= 0 ? (m.mundial ? 15 : 12.5) : 7;
    final grupos = <(List<MarcaMapa>, Offset)>[];
    for (final m in cena.perto.isNotEmpty && cam.k > 1200 ? cena.perto : cena.paragens) {
      final o = px(m.coord);
      if (!tudo.contains(o)) continue;
      if (cena.agrupa && !m.passagem) {
        final perto = m.numero > 0 ? 19.0 : 9.0, k = grupos.indexWhere((g) => (g.$2 - o).distance < perto);
        if (k >= 0) {
          grupos[k].$1.add(m);
          continue;
        }
        grupos.add(([m], o));
        continue;
      }
      paragens.add((m, o));
      usado.add(Rect.fromCircle(center: o, radius: raio(m)));
      if (m.origem != null) alvos.add((o, raio(m) - 3, m.origem!));
    }
    for (final (l, o) in [...grupos]) {
      if (l.length > 1) {
        usado.add(Rect.fromCircle(center: o, radius: l.first.numero > 0 ? 9 : 7));
        alvos.add((o, 8, GrupoDeMarcas(l)));
        continue;
      }
      paragens.add((l.first, o));
      usado.add(Rect.fromCircle(center: o, radius: raio(l.first)));
      if (l.first.origem case final x?) alvos.add((o, l.first.numero > 0 ? 9 : 4, x));
    }
    grupos.removeWhere((g) => g.$1.length < 2);
    for (final p in [...cena.pontos, if (cena.destaque != null) cena.destaque!]) {
      final o = px(p.coord), r = identical(p, cena.destaque) ? 17.0 : 10.5;
      final caixa = Rect.fromLTRB(o.dx - r, o.dy - r * 2.7, o.dx + r, o.dy - 3);
      if (!tudo.contains(o) || cena.folgada && !livre(caixa)) continue;
      pontos.add((p, o, r));
      usado.add(caixa);
      alvos.add((o - Offset(0, r * 1.7), r, p));
    }
    for (final (i, m) in cena.passeio.indexed) {
      final o = px(m.coord);
      if (!tudo.contains(o)) continue;
      paragens.add((MarcaMapa(m.nome, m.coord, numero: i + 1, cor: t.destaque), o));
      usado.add(Rect.fromCircle(center: o, radius: 12));
    }
    if (cam.k > 2500 && cena.passeio.isEmpty) {
      for (final m in cena.passos) {
        final o = px(m.coord);
        if (!tudo.contains(o) || paragens.any((p) => (p.$2 - o).distance < 9)) continue;
        passos.add((m, o));
        usado.add(Rect.fromCircle(center: o, radius: 5));
      }
    }
    // Cada um com o seu ícone, mesmo ao longe. Onde não cabem todos, primeiro os visitados.
    if (cena.mundiais.isNotEmpty) {
      final perto = cam.k >= 60, vistos = <int>{};
      void poe(Lugar l, bool fui) {
        final o = Offset(cam.px(l.coord.lon, s.width), cam.py(l.v, s.height));
        if (o.dx < 8 || o.dy < 8 || o.dx > s.width - 8 || o.dy > s.height - 8) return;
        final este = identical(l, cena.escolhido), caixa = Rect.fromCircle(center: o, radius: 13);
        if (!este && !livre(caixa)) return;
        usado.add(caixa);
        alvos.add((o, 11, l));
        mundiais.add((l, o));
      }

      if (cena.escolhido case final l? when l.mundial > 0) {
        vistos.add(l.mundial);
        poe(l, cena.estive.contains(l.mundial));
      }
      for (final fui in const [true, false]) {
        for (final p in cena.mundiais) {
          if (cena.estive.contains(p.id) != fui || vistos.contains(p.id) && !perto) continue;
          for (final l in perto ? p.locais : [p.lugar]) {
            if (!identical(l, cena.escolhido)) poe(l, fui);
          }
        }
      }
    }
    if (cena.escolhido case final l? when l.mundial == 0) {
      sitios.add((l, px(l.coord)));
      usado.add(Rect.fromCircle(center: px(l.coord), radius: 13));
    }
    // Ao pé do Património Mundial, os outros monumentos só de perto, para não tapar o resto.
    if (cena.comMonumentos && (cena.porFama || cam.k >= 260)) {
      if (e.widget.cartas.lugares case final lugares?) {
        final todos = Monumentos.de(lugares);
        var olhados = 0;
        bool poe(Lugar l) {
          final o = px(l.coord), caixa = Rect.fromCircle(center: o, radius: 13.5);
          if (identical(l, cena.escolhido) || !(Offset.zero & s).deflate(8).contains(o) || !livre(caixa)) return false;
          sitios.add((l, o));
          usado.add(caixa);
          alvos.add((o, 11, l));
          return true;
        }

        // Primeiro onde já se esteve, depois os mais conhecidos.
        for (final l in cena.vistos) {
          if (cena.so?.call(l) ?? true) poe(l);
        }
        final no = cam.coord(0, 0, s.width, s.height), se = cam.coord(s.width, s.height, s.width, s.height);
        for (final l in todos.em(Zona(se.lat, no.lon, no.lat, se.lon), cena.so)) {
          if (cena.vistos.contains(l) || !cena.porFama && lugares.eMundial(l)) continue;
          poe(l);
          if (sitios.length > 60 || ++olhados > 500) break;
        }
      }
    }
    for (final l in cena.monumentos) {
      final o = px(l.coord), caixa = Rect.fromCircle(center: o, radius: cena.comNome.isEmpty ? 10 : 13);
      if (!tudo.contains(o) || !livre(caixa)) continue;
      sitios.add((l, o));
      usado.add(caixa);
      alvos.add((o, 8, l));
    }

    var ditos = 0;
    final letras = e._letras;
    var camada = false;
    void esbate() {
      c.saveLayer(Offset.zero & s, Paint()..color = Color.fromRGBO(0, 0, 0, letras));
      camada = true;
    }

    for (final (m, o) in cam.k < 5 ? const <(MarcaMapa, Offset)>[] : [
      // O escolhido diz sempre o nome. Depois os grupos, com o nome da cidade.
      ...paragens.where((p) => p.$1.numero > 0 && p.$1.cor != null),
      for (final (l, o) in grupos) (MarcaMapa(l.first.cidade.isEmpty ? l.first.nome : l.first.cidade, l.first.coord), o),
      ...paragens.where((p) => !p.$1.passagem && (p.$1.numero == 0 || p.$1.cor == null)), ...dormidas, ...passos, ...paragens.where((p) => p.$1.passagem), //
    ]) {
      if (m.nome.isEmpty) continue;
      if (letras < 1 && !camada && !(m.numero > 0 && m.cor != null)) {
        if (letras <= 0) break;
        esbate();
      }
      final n = _texto(m.nome, 0, t.tinta), d = m.numero != 0 || m.icone >= 0 && !m.passagem ? 16.0 : 11.0;
      for (final x in [o.dx + d, o.dx - d - n.width]) {
        final r = Rect.fromLTWH(x - 2, o.dy - 9, n.width + 4, 18);
        if (r.left < 0 || r.right > s.width || !livre(r)) continue;
        // Ao longe, poucos nomes, para se ver o mapa.
        if (cena.agrupa && m.numero == 0 && cam.k < 60) {
          if (ditos >= 9) break;
          ditos++;
        }
        usado.add(r);
        final onde = Offset(x, o.dy - n.height / 2);
        _texto(m.nome, 0, t.tinta, halo: t.papel).paint(c, onde);
        n.paint(c, onde);
        break;
      }
    }
    if (letras > 0 && letras < 1 && !camada) esbate();
    if (e.widget.cartas.terreno case final solo? when letras > 0) _nomes(c, s, cam, solo, usado);
    var quantos = 0;
    for (final l in letras > 0 ? e._candidatas : const <Lugar>[]) {
      if (quantos > 13) break;
      final o = Offset(cam.px(l.coord.lon, s.width), cam.py(l.v, s.height));
      if (!(Offset.zero & s).contains(o)) continue;
      final n = _texto(l.nome, 1, t.localidade), r = Rect.fromLTRB(o.dx - 12, o.dy - 14, o.dx + n.width + 14, o.dy + 14);
      if (r.right - 6 > s.width || !livre(r)) continue;
      usado.add(r.deflate(5));
      quantos++;
      final onde = Offset(o.dx + 6, o.dy - n.height / 2);
      _texto(l.nome, 1, t.localidade, halo: t.terra).paint(c, onde);
      n.paint(c, onde);
      c.drawCircle(o, 1.4, Paint()..color = t.localidade);
    }

    if (camada) c.restore();

    void coracao(Offset o) {
      c.drawCircle(o, 5.4, Paint()..color = t.papel);
      desenharTraco(c, Tracos.coracao, o, 9, Paint()..color = t.favorito);
    }

    /// O ícone num círculo: cheio onde já se esteve, só o contorno no resto. O Património Mundial tem uma segunda linha à volta.
    void selo(Lugar l, Offset o, {required bool fui}) {
      final mundial = l.mundial > 0 || e.widget.cartas.lugares?.mundialDoSitio(l) != null;
      final este = identical(l, cena.escolhido), r = (este ? 14.0 : 11.0) - (mundial ? 1 : 0), cor = mundial ? t.destaque : este ? t.tinta : t.localidade;
      c.drawCircle(o, r + (mundial ? 4 : 1.4), Paint()..color = t.papel);
      c.drawCircle(o, r, fui ? (Paint()..color = t.destaque) : _pincel(este || mundial ? cor : cor.withOpacity(.6), este ? 1.6 : mundial ? 1 : .8));
      if (mundial) c.drawCircle(o, r + 2.7, _pincel(t.destaque, este ? 1.2 : .8));
      desenharPonto(c, l.icone < 0 ? 8 : l.icone, o, r * 1.4, fui ? t.papel : cor);
    }

    // Os visitados por cima, e o escolhido por cima de todos.
    int ordem((Lugar, Offset) x) => identical(x.$1, cena.escolhido) ? 2 : cena.estive.contains(x.$1.mundial) ? 1 : 0;
    for (final (l, o) in mundiais..sort((a, b) => ordem(a) - ordem(b))) {
      selo(l, o, fui: cena.estive.contains(l.mundial));
    }
    for (final (l, o) in grupos) {
      final m = l.first, cor = m.cor ?? t.destaque;
      if (m.numero > 0) {
        // Vários sítios da mesma viagem: um anel, com o nome da cidade ao lado.
        c
          ..drawCircle(o, 10, Paint()..color = t.papel)
          ..drawCircle(o, 8.6, l.any((x) => x.cor != null) ? (Paint()..color = t.destaque) : _pincel(t.destaque, 2))
          ..drawCircle(o, 3, Paint()..color = l.any((x) => x.cor != null) ? t.papel : t.destaque);
        continue;
      }
      c
        ..drawCircle(o, 6.2, Paint()..color = t.papel)
        ..drawCircle(o, 5, Paint()..color = cor);
    }
    for (final (_, o) in passos) {
      c.drawCircle(o, 3, Paint()..color = t.papel);
      c.drawCircle(o, 3, _pincel(t.destaque, 1));
    }
    for (final (l, o) in sitios) {
      if (l.mundial > 0 || cena.comMonumentos || cena.comNome.isNotEmpty || identical(l, cena.escolhido)) {
        selo(l, o, fui: cena.vistos.contains(l));
        if (cena.comNome.contains(l)) {
          final n = _texto(l.parte.isEmpty ? l.nome : l.parte, 1, t.tinta);
          for (final y in [o.dy + 16, o.dy - 16 - n.height]) {
            final r = Rect.fromLTWH(o.dx - n.width / 2 - 3, y, n.width + 6, n.height);
            if (r.left < 0 || r.right > s.width || r.top < 0 || r.bottom > s.height || !livre(r)) continue;
            usado.add(r);
            _texto(l.parte.isEmpty ? l.nome : l.parte, 1, t.tinta, halo: t.papel).paint(c, r.topLeft + const Offset(3, 0));
            n.paint(c, r.topLeft + const Offset(3, 0));
            break;
          }
        }
        continue;
      }
      desenharPonto(c, l.icone, o, 18, t.localidade, aura: t.papel);
    }
    for (final (p, o, r) in pontos) {
      final cor = cena.apagaOpcionais && p.opcional ? t.suave : p.favorito ? t.favorito : t.tinta, centro = o - Offset(0, r * 1.7), pe = centro + Offset(0, r);
      c.drawLine(pe, o, _pincel(t.papel, 3));
      c.drawLine(pe, o, _pincel(cor, .9));
      c.drawCircle(o, 1.4, Paint()..color = cor);
      c.drawCircle(centro, r, Paint()..color = t.papel);
      c.drawCircle(centro, r, _pincel(cor, .9));
      desenharPonto(c, p.icone, centro, r * 1.34, cor);
      if (p.favorito) {
        final q = centro + Offset(r * .78, -r * .74), f = r * .82;
        c.drawCircle(q, r * .5, Paint()..color = t.papel);
        desenharTraco(c, Tracos.coracao, q, f, Paint()..color = cor);
      }
    }
    if (e.widget.escala case final onde? when cam.k > 20) _escala(c, s, cam, onde);
    if (e._daRede) {
      final n = _texto('© OpenStreetMap', 7, t.suave), onde = Offset(16, s.height - n.height - 4);
      _texto('© OpenStreetMap', 7, t.suave, halo: t.terra).paint(c, onde);
      n.paint(c, onde);
    }
    for (final (m, o) in paragens) {
      if (m.numero > 0 && m.cor != null) {
        c
          ..drawCircle(o, 11.5, Paint()..color = t.terra)
          ..drawCircle(o, 9.8, Paint()..color = m.cor!);
        final n = _texto('${m.numero}', 3, t.papel);
        n.paint(c, o - Offset(n.width / 2, n.height / 2));
        continue;
      }
      if (m.passagem) {
        c
          ..drawCircle(o, m.icone < 0 ? 5 : 8, Paint()..color = t.papel)
          ..drawCircle(o, m.icone < 0 ? 3.4 : 7.2, m.icone < 0 ? (Paint()..color = t.suave) : _pincel(t.suave, .8));
        if (m.icone >= 0) desenharPonto(c, m.icone, o, 10, t.suave);
        continue;
      }
      if (m.numero == 0 && m.icone >= 0) {
        final cor = m.favorito ? t.favorito : m.mundial ? t.destaque : t.tinta;
        c
          ..drawCircle(o, m.mundial ? 15.2 : 12.5, Paint()..color = t.papel)
          ..drawCircle(o, 11.5, _pincel(cor, .9));
        if (m.mundial) c.drawCircle(o, 14.2, _pincel(cor, .8));
        desenharPonto(c, m.icone, o, 15.5, cor);
        if (m.favorito) coracao(o + const Offset(8.8, -8.4));
        continue;
      }
      if (m.numero == 0 && m.cor == null && cam.k >= 5) {
        c
          ..drawCircle(o, 6, Paint()..color = t.papel)
          ..drawCircle(o, 5.4, _pincel(t.destaque, 1.8))
          ..drawCircle(o, 2, Paint()..color = t.destaque);
        continue;
      }
      if (cena.agrupa && m.numero == 0 && m.cor != null) {
        c
          ..drawCircle(o, 6.2, Paint()..color = t.papel)
          ..drawCircle(o, 5, Paint()..color = m.cor!);
        continue;
      }
      final r = m.numero > 0 ? 10.5 : cam.k < 5 ? 2.6 : 3.6;
      final cor = m.favorito ? t.favorito : m.numero > 0 ? t.destaque : t.tinta, dois = m.mundial && m.numero > 0;
      c.drawCircle(o, dois ? r + 3.8 : r, Paint()..color = t.papel);
      if (dois) c.drawCircle(o, r + 2.8, _pincel(cor, .8));
      c.drawCircle(o, r, _pincel(m.cor ?? cor, m.cor == null ? (m.favorito ? 1.7 : 1.3) : 1.5));
      if (m.numero > 0) {
        final n = _texto('${m.numero}', 2, cor);
        n.paint(c, o - Offset(n.width / 2, n.height / 2));
        if (m.favorito) coracao(o + const Offset(8, -8));
      }
    }
    // A cama leva as cores dos outros ícones, num quadrado de cantos suaves, e fica por cima de tudo.
    for (final (_, o) in dormidas) {
      final r = RRect.fromRectAndRadius(Rect.fromCircle(center: o, radius: 11), const Radius.circular(4.5));
      c
        ..drawRRect(r.inflate(2), Paint()..color = t.papel)
        ..drawRRect(r, _pincel(t.tinta, 2));
      desenharPonto(c, 4, o, 15.5, t.tinta);
    }
    if (cena.casa case final q?) {
      final o = px(q);
      if (tudo.contains(o)) {
        c.drawCircle(o, 10.5, Paint()..color = t.papel);
        c.drawCircle(o, 9.8, _pincel(t.tinta, 1));
        desenharPonto(c, 44, o, 13, t.tinta);
      }
    }
    if (Gps.eu.posicao case final aqui?) {
      const azul = Color(0xFF2F6FB3);
      final o = px(aqui.coord), r = aqui.erro / 111320 / math.cos(aqui.coord.lat * math.pi / 180) * cam.k;
      if (r > 12) {
        c
          ..drawCircle(o, r, Paint()..color = azul.withOpacity(.12))
          ..drawCircle(o, r, _pincel(azul, .8));
      }
      c
        ..drawCircle(o, 8.5, Paint()..color = const Color(0xFFFFFFFF))
        ..drawCircle(o, 6.2, Paint()..color = azul);
    }
    if (cena.viajante case (final q, final modo)?) {
      final o = px(q), d = switch (modo) {
        Transporte.pe => Tracos.pe,
        Transporte.carro => Tracos.carro,
        Transporte.autocarro => Tracos.autocarro,
        Transporte.comboio => Tracos.comboio,
        Transporte.aviao => Tracos.aviao,
        Transporte.barco => Tracos.barco,
        Transporte.cruzeiro => Tracos.cruzeiro,
        Transporte.funicular => Tracos.funicular,
      };
      c.drawCircle(o, 17, Paint()..color = t.papel);
      c.drawCircle(o, 17, _pincel(t.destaque, 1));
      desenharTraco(c, d, o, 24, _pincel(t.destaque, 1));
    }
  }
}
