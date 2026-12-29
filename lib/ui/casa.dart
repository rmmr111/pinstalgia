import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../dados/armazem.dart';
import '../dados/cores.dart';
import '../dados/fotos_por_dia.dart';
import '../dados/lar.dart' show partidaDe, regressoDe;
import '../dados/modelos.dart';
import '../dados/opcoes_da_foto.dart';
import '../dados/procura_web.dart';
import '../dados/terras.dart';
import '../mapa/atlas.dart';
import '../mapa/cartografia.dart';
import '../mapa/cidades.dart' show SemRede;
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ecras/ficheiros.dart' show escolherFotos;
import '../ecras/percurso.dart' show casaNoMapa;
import 'escolha_cor.dart';
import 'estilo.dart';
import 'icones.dart';
import 'pecas.dart';
import 'tracos.dart';

/// O que a pessoa escolheu para toda a app.
class Definicoes {
  const Definicoes({this.aspeto = ThemeMode.system, this.cor = corDeOrigem, this.papel = 0, this.recentes = const [], this.lar, this.semLar = false, this.comeco = '', this.nacoes = true, this.ruasDaNet = true, this.dadosMoveis = false, this.nome = ''});
  final ThemeMode aspeto;

  /// Como se começou a última viagem, para abrir na mesma frase.
  final String comeco;

  /// Como a pessoa se chama, para o dizer nas viagens que manda.
  final String nome;

  /// Contar a Escócia, a Inglaterra, o País de Gales e a Irlanda do Norte cada uma por si.
  final bool nacoes;

  /// Ir buscar à internet as ruas do que se está a ver, e se também se gastam dados móveis.
  final bool ruasDaNet, dadosMoveis;
  final int cor, papel;

  /// Últimas cores escolhidas na roda.
  final List<int> recentes;

  /// Onde a pessoa vive, se o quis dizer.
  final (String, Coord)? lar;

  /// Não quer que a app volte a perguntar pela casa.
  final bool semLar;

  Definicoes com({ThemeMode? aspeto, int? cor, int? papel, List<int>? recentes, (String, Coord)? lar, bool? semLar, String? comeco, bool? nacoes, bool? ruasDaNet, bool? dadosMoveis, String? nome}) => Definicoes(
      aspeto: aspeto ?? this.aspeto,
      cor: cor ?? this.cor,
      papel: papel ?? this.papel,
      recentes: recentes ?? this.recentes,
      lar: lar ?? this.lar,
      semLar: semLar ?? this.semLar,
      comeco: comeco ?? this.comeco,
      nacoes: nacoes ?? this.nacoes,
      ruasDaNet: ruasDaNet ?? this.ruasDaNet,
      dadosMoveis: dadosMoveis ?? this.dadosMoveis,
      nome: nome ?? this.nome);

  Definicoes semCasa() =>
      Definicoes(aspeto: aspeto, cor: cor, papel: papel, recentes: recentes, semLar: true, comeco: comeco, nacoes: nacoes, ruasDaNet: ruasDaNet, dadosMoveis: dadosMoveis, nome: nome);

  Map<String, Object?> paraJson() => {'aspeto': aspeto.name, 'cor': cor, 'papel': papel, 'recentes': recentes, 'semLar': semLar, 'comeco': comeco, 'nacoes': nacoes, 'ruasDaNet': ruasDaNet, 'dadosMoveis': dadosMoveis, if (nome.isNotEmpty) 'nome': nome,
        if (lar case final l?) 'lar': {'nome': l.$1, 'lat': l.$2.lat, 'lon': l.$2.lon}, //
      };

  static Definicoes ler(Object? j) {
    if (j is! Map) return const Definicoes();
    int n(Object? v, int fim, int senao) => v is int && v >= 0 && v <= fim ? v : senao;
    final r = j['recentes'], h = j['lar'];
    final onde = h is Map && h['lat'] is num && h['lon'] is num
        ? Coord((h['lat'] as num).toDouble(), (h['lon'] as num).toDouble())
        : null;
    return Definicoes(
        aspeto: ThemeMode.values.firstWhere((m) => m.name == j['aspeto'], orElse: () => ThemeMode.system),
        cor: n(j['cor'], 0xFFFFFF, corDeOrigem),
        papel: n(j['papel'], 2, 0),
        semLar: j['semLar'] == true,
        comeco: j['comeco'] is String ? j['comeco'] as String : '',
        nacoes: j['nacoes'] != false,
        ruasDaNet: j['ruasDaNet'] != false,
        dadosMoveis: j['dadosMoveis'] == true,
        nome: j['nome'] is String ? j['nome'] as String : '',
        lar: onde != null && onde.valida ? ('${(h as Map)['nome'] ?? 'Casa'}', onde) : null,
        recentes: r is List ? r.whereType<int>().where((c) => c >= 0 && c <= 0xFFFFFF).take(6).toList() : const []);
  }
}

/// O que todos os ecrãs partilham: as viagens, o mapa e o aspeto.
class Casa extends InheritedWidget {
  const Casa({
    super.key, required this.armazem, required this.cartas, required this.definicoes, required this.aoMudar,
    required super.child, //
  });
  final Armazem armazem;
  final Cartografia cartas;
  final Definicoes definicoes;
  final ValueChanged<Definicoes> aoMudar;

  static Casa de(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Casa>()!;

  @override
  bool updateShouldNotify(Casa o) => !identical(o.definicoes, definicoes);
}

/// Ecrã de uma só viagem: aparece com a cor dela.
abstract interface class DaViagem {
  String get id;
}

/// Volta a desenhar quando as viagens ou o mapa mudam.
class Atento extends StatelessWidget {
  const Atento(this.construir, {super.key});
  final Widget Function(BuildContext, Casa) construir;

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context);
    return ListenableBuilder(
        listenable: Listenable.merge([casa.armazem, casa.cartas]), builder: (c, _) => construir(c, casa));
  }
}

Future<T?> abrirEcra<T>(BuildContext c, Widget w) => Navigator.push<T>(
    c,
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (_, __, ___) => switch (w) {
        DaViagem(:final id) => Atento((_, casa) => ComCor(casa.armazem.viagem(id), w)),
        _ => w,
      },
      transitionsBuilder: (_, a, __, f) => FadeTransition(opacity: a, child: f),
    ));

/// Fotografia guardada pela app.
class Foto extends StatelessWidget {
  const Foto(this.nome, {super.key, this.altura, this.proporcao, this.descricao = 'Fotografia', this.aoTocar, this.corte = Viagem.corteNormal});
  final String nome, descricao;
  final double? altura, proporcao;

  /// Que parte se vê: -1 o cimo, 1 o fundo.
  final double corte;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, f = Casa.de(context).armazem.ficheiroDaFoto(nome);
    Widget w = LayoutBuilder(
      builder: (c, l) => Image.file(
        f,
        fit: BoxFit.cover,
        alignment: Alignment(0, corte),
        width: double.infinity,
        height: double.infinity,
        cacheWidth: l.maxWidth.isFinite ? (l.maxWidth * MediaQuery.devicePixelRatioOf(c) * 1.3).round() : null,
        semanticLabel: descricao,
        errorBuilder: (_, __, ___) =>
            ColoredBox(color: t.linha, child: Center(child: Icone(Tracos.camara, cor: t.suave))),
      ),
    );
    if (proporcao != null) {
      w = AspectRatio(aspectRatio: proporcao!, child: w);
    } else {
      w = SizedBox(height: altura, width: double.infinity, child: w);
    }
    return aoTocar == null ? w : GestureDetector(onTap: aoTocar, child: w);
  }
}

/// A viagem inteira em miniatura: de onde se partiu, o caminho e um anel em cada cidade.
class CapaMapa extends StatelessWidget {
  const CapaMapa(this.viagem, {super.key, this.margem = 34, this.cima});
  final Viagem viagem;
  final double margem;

  /// Mais espaço em cima, quando lá há um botão.
  final double? cima;

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), v = viagem, l = casa.cartas.lugares;
    return ComCor(
      v,
      LayoutBuilder(
        builder: (context, q) => VistaMapa(
          casa.cartas,
          CenaMapa(
            linhas: [for (var i = 0; i < v.dias.length; i++) for (final t in casa.cartas.doDia(v, i)) LinhaMapa(t.pontos, t.modo)],
            paragens: [
              for (final t in terrasDe(v.paragens, l))
                if (!t.paragens.every((p) => p.casa)) MarcaMapa(t.nome, t.coord),
              for (final p in {partidaDe(v), regressoDe(v)})
                if (p != null && !p.casa) MarcaMapa(p.nome, p.coord, passagem: true),
            ],
            casa: casaNoMapa(v, l) ?? v.paragens.where((p) => p.casa).firstOrNull?.coord,
          ),
          miniatura: true,
          inicio: casa.cartas.pontosDe(v),
          // Sem partida, vê-se o país ou a região à volta, e não só a cidade.
          ate: q.maxWidth.isFinite ? math.max(q.maxWidth / (partidaDe(v) == null ? 5 : 1.2), 14) : 24,
          margens: [cima ?? margem, margem, margem, margem],
        ),
      ),
    );
  }
}

/// Escolhe fotos do telemóvel para um sítio. Se algumas foram tiradas longe dali, pergunta se são para separar.
/// [rever] mostra-as antes de as guardar.
Future<void> juntarFotos(BuildContext context, Viagem v, Paragem p, Future<bool> Function(BuildContext, List<File>, List<OpcoesDaFoto>) rever) async {
  final casa = Casa.de(context), armazem = casa.armazem, l = casa.cartas.lugares;
  try {
    final r = await escolherFotos(context, v: v);
    if (r == null) return;
    final aqui = <FotoLida>[], longe = <FotoLida>[], vistas = {...p.fotos};
    for (final f in r) {
      final n = await armazem.guardarFoto(await f.ficheiro.readAsBytes());
      // A mesma foto não entra duas vezes no mesmo sítio.
      if (!vistas.add(n)) continue;
      final c = f.coord, x = FotoLida(n, f.quando, c);
      l != null && c != null && km(c, p.coord) > (l.cidadeEm(c) == null ? 2 : .6) ? longe.add(x) : aqui.add(x);
    }
    if (!context.mounted) return;
    if (aqui.isEmpty && longe.isEmpty) return avisar(context, 'Estas fotos já cá estavam');
    final lidas = [...aqui, ...longe], opcoes = {for (final f in lidas) f.nome: OpcoesDaFoto()};
    final sim = await rever(context, [for (final f in lidas) armazem.ficheiroDaFoto(f.nome)], opcoes.values.toList());
    if (!sim || !context.mounted) return;
    for (final l in [aqui, longe]) {
      l.removeWhere((f) => opcoes[f.nome]!.fora);
    }
    if (aqui.isEmpty && longe.isEmpty) return;
    if (longe.isNotEmpty) {
      final separa = await abrirFolha<bool>(
          context,
          longe.length == 1 ? '1 foto é de outro sítio' : '${longe.length} fotos são de outros sítios',
          (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Text('Foram tiradas longe de ${p.nome}. Separadas, vão para o sítio e o dia delas.', style: c.nota),
                const SizedBox(height: 16),
                Botao('Separar', () => Navigator.pop(c, true), cheio: true),
                const SizedBox(height: 10),
                Botao('Juntar todas aqui', () => Navigator.pop(c, false)),
              ]));
      if (separa == null || !context.mounted) return;
      if (!separa) {
        aqui.addAll(longe);
        longe.clear();
      }
    }
    final viva = armazem.viagem(v.id), alvo = viva?.paragens.where((x) => x.id == p.id).firstOrNull;
    if (viva == null || alvo == null) return;
    var novos = 0;
    final anular = armazem.mudar(viva, () {
      for (final f in aqui) {
        alvo.fotos.add(f.nome);
        alvo.tiradas[f.nome] = Tirada(f.quando, f.coord);
      }
      if (longe.isNotEmpty) novos = aplicarFotos(viva, planearFotos(viva, longe, l!)).length;
      aplicarOpcoes(viva, opcoes);
    });
    final n = aqui.length + longe.length;
    avisar(context, [n == 1 ? 'Foto adicionada' : '$n fotos adicionadas', if (novos > 0) novos == 1 ? '1 sítio novo' : '$novos sítios novos'].join('. '), anular: anular);
  } catch (e) {
    debugPrint('[PINSTALGIA_FOTOS] $e');
    if (context.mounted) avisar(context, 'Não foi possível juntar as fotos');
  }
}

/// Resultado de uma procura.
class Achado {
  const Achado(this.nome, this.coord, {this.lugar, this.morada = '', this.web});
  final String nome, morada;
  final Coord coord;
  final Lugar? lugar;

  /// Veio da internet: a posição é a do próprio sítio.
  final AchadoWeb? web;
}

/// Procura no que a app já sabe e, com [rede], também na internet: moradas, hotéis, restaurantes.
class Procura extends StatefulWidget {
  const Procura(this.nome, this.aoEscolher,
      {super.key, this.dica, this.foco = false, this.moradas = false, this.limpar = true, this.rede = false, this.perto, this.texto = ''});
  final String nome;
  final String? dica;
  final bool foco, moradas, limpar, rede;

  /// O que já vem escrito.
  final String texto;

  /// Primeiro o que estiver por aqui.
  final Coord? perto;
  final ValueChanged<Achado> aoEscolher;

  @override
  State<Procura> createState() => _ProcuraState();
}

class _ProcuraState extends State<Procura> {
  late final _c = TextEditingController(text: widget.texto);
  bool _escolhido = false;

  Timer? _espera;
  List<AchadoWeb> _web = const [];

  /// A que procura respondem os resultados, e a que está a andar.
  String _webDe = '', _aProcurar = '', _aviso = '';

  @override
  void initState() {
    super.initState();
    if (widget.rede && widget.texto.length > 2) WidgetsBinding.instance.addPostFrameCallback((_) => _naInternet(false));
  }

  void _mudou() {
    _espera?.cancel();
    setState(() {
      _escolhido = false;
      _aviso = '';
    });
    // Só depois de uma pausa, para não perguntar letra a letra.
    if (widget.rede && _c.text.trim().length > 2) _espera = Timer(const Duration(milliseconds: 650), () => _naInternet(true));
  }

  Future<void> _naInternet(bool rapida) async {
    final q = _c.text.trim();
    if (!mounted || q.length < 3 || q == _aProcurar || q == _webDe || Lugares.coordenadas(q) != null) return;
    setState(() {
      _aProcurar = q;
      _aviso = '';
    });
    var l = const <AchadoWeb>[], aviso = '';
    try {
      l = await ProcuraWeb.eu.procurar(q, perto: widget.perto, rapida: rapida);
      if (l.isEmpty) aviso = 'A internet também não conhece este sítio.';
    } on SemRede {
      aviso = rapida ? 'tocar' : 'Sem ligação à internet.';
    } catch (e) {
      debugPrint('[PINSTALGIA_PROCURA] $e');
      aviso = rapida ? 'tocar' : 'A procura na internet não respondeu.';
    }
    if (!mounted || _aProcurar != q) return;
    setState(() {
      _aProcurar = '';
      _aviso = aviso;
      _web = l;
      _webDe = aviso == 'tocar' || l.isEmpty ? '' : q;
    });
  }

  @override
  void dispose() {
    _espera?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _escolhe(Achado a) {
    FocusManager.instance.primaryFocus?.unfocus();
    _espera?.cancel();
    setState(() {
      _c.text = widget.limpar ? '' : a.nome;
      _escolhido = true;
    });
    widget.aoEscolher(a);
  }

  Widget _linha(String nome, String nota, VoidCallback f, {String? icone, int? ponto}) {
    final t = context.tons;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: f,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            if (icone != null) ...[Icone(icone, cor: t.suave), const SizedBox(width: 12)],
            if (ponto != null) ...[IconePonto(ponto, cor: t.suave), const SizedBox(width: 12)],
            Expanded(
              child: Text.rich(TextSpan(
                  text: nome, style: context.nome, children: [TextSpan(text: '  $nota', style: context.italico)])),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _daInternet(String q) {
    Widget nota(String s) => Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(s, style: context.italico.copyWith(fontSize: 15)));
    // Enquanto se escreve, ficam os resultados de há pouco.
    final mostra = _web.isNotEmpty && (_webDe == q || _aProcurar.isNotEmpty || (_espera?.isActive ?? false));
    return [
      if (mostra) ...[
        for (final a in _web)
          _linha(a.nome, a.morada, () => _escolhe(Achado(a.nome, a.coord, morada: a.morada, web: a)), ponto: a.icone),
        nota('Da internet: OpenStreetMap'),
      ] else if (_aProcurar.isNotEmpty || (_espera?.isActive ?? false))
        nota('A procurar na internet…')
      else ...[
        if (_aviso.isNotEmpty && _aviso != 'tocar') nota(_aviso),
        _linha('Procurar na internet', q, () => _naInternet(false), icone: Tracos.mira),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cartas = Casa.de(context).cartas;
    return ListenableBuilder(
      listenable: cartas,
      builder: (context, _) {
        final l = cartas.lugares, q = _c.text.trim(), linhas = <Widget>[];
        if (!_escolhido && q.length > 1) {
          if (l == null) {
            linhas.add(Padding(
                padding: const EdgeInsets.only(bottom: 12), child: Text('A carregar as localidades…', style: context.italico)));
          } else {
            final c = Lugares.coordenadas(q);
            if (c != null) {
              linhas.add(_linha(l.nomeDe(c), 'Coordenadas', () => _escolhe(Achado(l.nomeDe(c), c)), icone: Tracos.pino));
            } else {
              for (final r in l.procurar(q, limite: widget.rede ? 4 : 7)) {
                final nota = r.mundial > 0
                    ? [r.tipo, l.paisDe(r.coord)].join(', ')
                    : r.monumento
                    ? [r.tipo.isEmpty ? 'Monumento ou sítio' : r.tipo, l.paisDe(r.coord)].join(', ')
                    : l.paisDe(r.coord);
                linhas.add(_linha(r.nome, nota, () => _escolhe(Achado(r.nome, r.coord, lugar: r)),
                    ponto: r.monumento ? r.icone : null));
              }
              if (widget.moradas && q.length > 5) {
                linhas.add(_linha('Usar como morada', q, () {
                  final terra = l.terraDaMorada(q);
                  _escolhe(Achado(q.split(',').first.trim(), terra?.coord ?? const Coord(0, 0), lugar: terra, morada: q));
                }, icone: Tracos.pino));
              }
              if (widget.rede && q.length > 2) linhas.addAll(_daInternet(q));
              if (linhas.isEmpty) {
                linhas.add(Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Sem resultados. Podes marcar o sítio no mapa.', style: context.italico)));
              }
            }
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Campo(widget.nome, _c, dica: widget.dica, foco: widget.foco, aoMudar: (_) => _mudou()),
          ...linhas,
          if (linhas.isNotEmpty) const SizedBox(height: 16),
        ]);
      },
    );
  }
}
