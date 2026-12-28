import 'package:flutter/material.dart';

import '../dados/especie.dart' show visita;
import '../dados/paises.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/terras.dart' show semPerto;
import '../dados/texto.dart';
import '../dados/visitados.dart';
import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'marcar.dart';
import 'patrimonio.dart';
import 'ruas.dart' show Interruptor;
import 'viagem.dart';

/// Bandeira pequena, da coleção flag-icons.
class Bandeira extends StatelessWidget {
  const Bandeira(this.codigo, {super.key, this.largura = 32});
  final String codigo;
  final double largura;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: largura,
          height: largura * .75,
          foregroundDecoration: BoxDecoration(border: Border.all(color: context.tons.linha, width: .8)),
          child: Image.asset('assets/bandeiras/${codigo.toLowerCase()}.png',
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => ColoredBox(color: context.tons.mar)),
        ),
      );
}

Color _corDe(BuildContext context, Casa casa, Viagem v) {
  final d = casa.definicoes;
  return Tons.para(Theme.of(context).brightness, d.papel, v.cor ?? d.cor).destaque;
}

MarcaMapa _marca(BuildContext context, Casa casa, Sitio s) => MarcaMapa(s.p.nome, s.p.coord, origem: s, cor: _corDe(context, casa, s.v));

/// Os sítios visitados numa cidade. Ao longe, são um só ponto.
class CidadeVisitada {
  CidadeVisitada(this.nome, this.coord);
  final String nome;
  final Coord coord;
  final sitios = <Sitio>[];
}

/// Junta os sítios pela cidade onde ficam. No campo, vale o nome do sítio ou, se for uma rua, o da terra mais próxima.
List<CidadeVisitada> cidadesDe(Iterable<Sitio> l, Lugares? lugares) {
  final o = <Object, CidadeVisitada>{};
  for (final s in l) {
    var c = lugares?.cidadeEm(s.p.coord);
    if (c == null && s.p.auto > 0 && s.p.auto != 2) c = lugares?.maisPerto(s.p.coord)?.$1;
    (o[c ?? s] ??= CidadeVisitada(c?.nome ?? semPerto(s.p.nome), c == null ? s.p.coord : c.coord)).sitios.add(s);
  }
  return o.values.toList();
}

List<MarcaMapa> _marcasDasCidades(BuildContext context, Casa casa, Iterable<Sitio> l) => [
      for (final c in cidadesDe(l, casa.cartas.lugares)) MarcaMapa(c.nome, c.coord, origem: c, cor: _corDe(context, casa, c.sitios.first.v), cidade: c.nome),
    ];

/// O mundo com os países visitados.
class AbaMapa extends StatefulWidget {
  const AbaMapa(this.l, this.planos, this.aoPais, {super.key});
  final Visitados l;

  /// Os países das viagens por fazer.
  final Visitados planos;

  /// Abre um país na lista de países.
  final ValueChanged<String> aoPais;

  @override
  State<AbaMapa> createState() => _AbaMapaState();
}

/// Uma cidade aproxima-se. Um sítio abre a viagem no dia em que lá se esteve.
void _abreMarca(BuildContext context, GlobalKey<EstadoMapa> mapa, Object? o) {
  final l = switch (o) {
    final CidadeVisitada x => [for (final s in x.sitios) s.p.coord],
    final GrupoDeMarcas g => [
        for (final m in g.marcas) ...switch (m.origem) { final CidadeVisitada x => [for (final s in x.sitios) s.p.coord], _ => [m.coord] }
      ],
    _ => const <Coord>[],
  };
  final m = mapa.currentState;
  if (l.isNotEmpty && m != null) {
    final longe = l.any((c) => km(c, l.first) > .2), antes = m.destino.k, ate = m.ateOnde(l.first, longe ? 60000 : 2500);
    // Já não há mais mapa para mostrar: o toque seguinte abre a viagem, se for só uma.
    if (o is CidadeVisitada && antes > ate * .95 && {for (final s in o.sitios) s.v.id}.length == 1) {
      abrirEcra<void>(context, EcraViagem(o.sitios.first.v.id, dia: o.sitios.first.dia));
      return;
    }
    if (longe) {
      m.enquadrar(l, margens: const [50, 70, 50, 50], perto: ate >= 60000, ate: ate >= 60000 ? null : ate);
    } else {
      m.irPara(Camara(l.first.lon, vert(l.first.lat), ate));
    }
  } else if (o is Sitio) {
    abrirEcra<void>(context, EcraViagem(o.v.id, dia: o.dia));
  }
}

void enquadrarPais(GlobalKey<EstadoMapa> mapa, PaisVisitado p) {
  final c = [
    for (final s in p.sitios) s.p.coord,
    if (p.sitios.isEmpty) for (final v in p.viagens) if (v.centro != null) v.centro!,
  ];
  if (c.isNotEmpty) mapa.currentState?.enquadrar(c, margens: const [50, 70, 50, 60]);
}

/// O mapa do mundo com as viagens todas. Tocar num país chama [aoPais]. De mais perto, as cidades aproximam-se e os sítios abrem.
class MapaDoMundo extends StatelessWidget {
  const MapaDoMundo(this.fora, this.mapa, this.l, this.planos, this.pais, this.aoPais, {super.key, this.apontada});

  /// A página de onde se abrem as viagens. O mapa pode estar do outro lado do ecrã.
  final BuildContext fora;
  final GlobalKey<EstadoMapa> mapa;
  final Visitados l, planos;

  /// O país já aberto.
  final String pais;
  final ValueChanged<PaisVisitado> aoPais;

  /// A viagem por onde o rato passa, na lista.
  final ValueNotifier<Viagem?>? apontada;

  void _toca(Casa casa, Coord c, Object? o) {
    // Visto de longe, o dedo tapa várias cidades: abre o país.
    if ((mapa.currentState?.camara.k ?? 0) < 14) {
      final s = switch (o) {
        final CidadeVisitada x => x.sitios.first,
        final GrupoDeMarcas g => (g.marcas.first.origem as CidadeVisitada?)?.sitios.first,
        _ => null,
      };
      final onde = s?.pais ?? casa.cartas.base?.paisEm(c) ?? '';
      final nacao = casa.cartas.lugares?.nacaoDe(c) ?? '';
      final p = l.pais(onde) ?? l.pais(nacao) ?? planos.pais(onde) ?? planos.pais(nacao);
      if (p != null && p.codigo != pais) return aoPais(p);
    }
    _abreMarca(fora, mapa, o);
  }

  Widget _desenha(BuildContext context, Casa casa, Viagem? v) => VistaMapa(
        casa.cartas,
        CenaMapa(
            paragens: _marcasDasCidades(context, casa, l.sitios),
            perto: [for (final s in l.sitios) _marca(context, casa, s)],
            paises: l.codigos,
            planeados: {for (final p in planos.paisesPorOrdem) if (l.pais(p.codigo) == null) p.codigo},
            agrupa: true,
            realce: v == null ? const [] : [for (final p in v.paragens) if (visita(p, casa.cartas.lugares)) p.coord],
            corDoRealce: v == null ? null : _corDe(context, casa, v),
            casa: casa.definicoes.lar?.$2),
        key: mapa,
        descricao: 'Mapa do mundo com os países visitados e, mais claros, os planeados',
        // Abre nos países onde já se esteve. Com "−" vê-se o resto.
        camara: l.sitios.isEmpty ? Camara(0, vert(32), Palco.larguraDoMapa(fora) / 360) : null,
        inicio: [for (final s in l.sitios) s.p.coord],
        margens: const [44, 60, 44, 70],
        ate: 26,
        reservado: [
          (s) => Rect.fromLTWH(s.width - 66, s.height - 164, 66, 164),
          (s) => Rect.fromLTWH(s.width - 66, 0, 66, 66),
        ],
        aoTocar: (c, o) => _toca(casa, c, o),
      );

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context);
    return Stack(fit: StackFit.expand, children: [
      apontada == null ? _desenha(context, casa, null) : ValueListenableBuilder(valueListenable: apontada!, builder: (c, v, _) => _desenha(c, casa, v)),
      BotoesGps(mapa, topo: 12),
      BotoesZoom(mapa),
    ]);
  }
}

class _AbaMapaState extends State<AbaMapa> {
  final _mapa = GlobalKey<EstadoMapa>();

  /// O país que se tocou: o mapa aproxima-se e em baixo ficam as viagens de lá.
  String _pais = '';

  void _aoPais(PaisVisitado p) {
    setState(() => _pais = p.codigo);
    enquadrarPais(_mapa, p);
  }

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), l = widget.l, d = casa.definicoes, lar = d.lar;
    final longe = lar == null ? null : l.maisLonge(lar.$2);
    final ultima = l.viagens.firstOrNull, mais = l.paisesPorOrdem.firstOrNull;
    Widget linha(String nome, String valor, VoidCallback f) => Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: f,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.italico.copyWith(fontSize: 15)),
                Text(valor, style: context.nome),
              ]),
            ),
          ),
        );
    final planeado = widget.planos.pais(_pais), aqui = l.pais(_pais) ?? planeado;
    final porVisitar = [for (final p in widget.planos.paisesPorOrdem) if (l.pais(p.codigo) == null) p];
    return Column(children: [
      Container(
        height: MediaQuery.sizeOf(context).height * .38,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.tinta))),
        child: MapaDoMundo(context, _mapa, l, widget.planos, _pais, _aoPais),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 24), children: [
          EntradaDoPatrimonio(pais: aqui?.codigo),
          const SizedBox(height: 16),
          if (aqui != null) ...[
            Row(children: [
              Bandeira(aqui.codigo, largura: 40),
              const SizedBox(width: 14),
              Expanded(child: Text(aqui.nome, style: context.titulo(32))),
            ]),
            const SizedBox(height: 8),
            if (!identical(aqui, planeado)) for (final v in aqui.viagens) LinhaDeViagem(v),
            if (planeado != null) ...[const Seccao('Planeado'), for (final v in planeado.viagens) LinhaDeViagem(v)],
            Ligacao('Ver todos os países', () {
              setState(() => _pais = '');
              _mapa.currentState?.recentrar();
            }),
          ] else if (l.paisesPorOrdem.isEmpty) ...[
            Text('Ainda sem países', style: context.titulo(34)),
            const SizedBox(height: 8),
            Text(
                casa.cartas.lugares == null
                    ? 'A carregar o mapa…'
                    : 'Quando disseres que uma viagem aconteceu, o país aparece aqui pintado.',
                style: context.nota),
          ] else ...[
            Text(conta(l.paisesPorOrdem.length, 'país', 'países'), style: context.titulo(36)),
            const SizedBox(height: 4),
            Text(
                [
                  conta(l.viagens.length, 'viagem', 'viagens'),
                  conta(l.sitios.length, 'sítio', 'sítios'),
                  conta(l.continentes, 'continente', 'continentes'),
                ].join(', '),
                style: context.italico.copyWith(fontSize: 18)),
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: context.tons.linha),
            if (ultima != null)
              linha('Última', '${ultima.nome}, ${mes(ultima.data(ultima.dias.length - 1))} de ${ultima.data(ultima.dias.length - 1).year}',
                  () => abrirEcra<void>(context, EcraViagem(ultima.id))),
            if (mais != null)
              linha('Mais visitado', '${mais.nome}, ${conta(mais.viagens.length, 'viagem', 'viagens')}',
                  () => widget.aoPais(mais.codigo)),
            if (longe != null && longe.$2 >= 1)
              linha('Mais longe de casa', '${longe.$1.p.nome}, a ${quilometros(longe.$2 >= 100 ? (longe.$2 / 10).round() * 10.0 : longe.$2)}',
                  () => abrirEcra<void>(context, EcraViagem(longe.$1.v.id, dia: longe.$1.dia))),
          ],
          // No mapa, estes ficam com a cor mais apagada.
          if (aqui == null && porVisitar.isNotEmpty) ...[
            const Seccao('Planeados'),
            for (final p in porVisitar)
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _aoPais(p),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 50),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
                    child: Row(children: [
                      Bandeira(p.codigo, largura: 28),
                      const SizedBox(width: 14),
                      Expanded(child: Text(p.nome, style: context.nome.copyWith(fontSize: 18))),
                    ]),
                  ),
                ),
              ),
          ],
          if (lar == null && !d.semLar && l.sitios.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Se disseres onde vives, partir de lá e voltar deixa de contar como visita.', style: context.nota),
            Wrap(spacing: 26, children: [
              Ligacao('Definir casa', () => folhaDaCasa(context)),
              Ligacao('Não mostrar', () => casa.aoMudar(casa.definicoes.com(semLar: true)), cor: context.tons.suave),
            ]),
          ],
        ]),
      ),
    ]);
  }
}

/// Escolher, mudar ou tirar a casa.
Future<void> folhaDaCasa(BuildContext context, {bool primeira = false}) => abrirFolha<void>(context, primeira ? 'De onde partes?' : 'Definir casa', (c) {
      final casa = Casa.de(c), lar = casa.definicoes.lar;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(
            lar == null
                ? 'Basta a cidade onde vives. Passa a ser o ponto de partida e de regresso, e não conta como sítio visitado. Fica só neste ${Aparelho.nome}.'
                : 'Agora: ${lar.$1}. Fica só neste ${Aparelho.nome}.',
            style: c.nota),
        const SizedBox(height: 14),
        Procura('Cidade ou morada', (a) async {
          final nav = Navigator.of(c), novo = (a.nome, a.coord), antigas = [for (final v in casa.armazem.viagens) if (v.casa == null && !v.semCasa && v.memoria()) v];
          if (lar != null && antigas.isNotEmpty && km(lar.$2, novo.$2) > 1) {
            final mudei = await abrirFolha<bool>(
                c,
                'Mudaste de casa?',
                (f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      Text('Se mudaste, as viagens já feitas continuam a partir de ${lar.$1}.', style: f.nota),
                      const SizedBox(height: 16),
                      Botao('Sim, mudei', () => Navigator.pop(f, true), cheio: true),
                      const SizedBox(height: 10),
                      Botao('Não, estou a corrigir', () => Navigator.pop(f, false)),
                    ]));
            if (mudei == null) return;
            if (mudei) {
              for (final v in antigas) {
                casa.armazem.mudar(v, () => v.casa = lar);
              }
            }
          }
          casa.aoMudar(casa.definicoes.com(lar: novo, semLar: false));
          if (nav.canPop()) nav.pop();
        }, foco: true, dica: 'Por exemplo, Lisboa'),
        if (primeira)
          Botao('Agora não', () {
            casa.aoMudar(casa.definicoes.com(semLar: true));
            Navigator.pop(c);
          }),
        if (lar != null)
          Botao('Tirar a casa', () {
            casa.aoMudar(casa.definicoes.semCasa());
            Navigator.pop(c);
          }, perigo: true),
      ]);
    });

/// Uma viagem numa lista de um país: o nome, as datas e o mapa em ponto pequeno.
class LinhaDeViagem extends StatelessWidget {
  const LinhaDeViagem(this.v, {super.key});
  final Viagem v;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => abrirEcra<void>(context, EcraViagem(v.id)),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v.nome, style: context.nome),
                  Text(periodo(v), style: context.italico.copyWith(fontSize: 15)),
                ]),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 72, height: 54, child: CapaMapa(v, margem: 11)),
            ]),
          ),
        ),
      );
}

/// Os países com bandeira e número de viagens. Tocar num abre-o ali, com as viagens e o património.
class AbaPaises extends StatefulWidget {
  const AbaPaises(this.l, {super.key, this.aberto = '', this.planos, this.aoAbrir});

  /// Com o mapa ao lado, esta lista tem também o que estava por baixo dele: o património e os países planeados.
  final Visitados? planos;

  /// Abriu-se um país, ou fechou-se o que estava aberto.
  final ValueChanged<PaisVisitado?>? aoAbrir;
  final Visitados l;
  final String aberto;

  @override
  State<AbaPaises> createState() => _AbaPaisesState();
}

class _AbaPaisesState extends State<AbaPaises> {
  late String _aberto = widget.aberto;
  final _este = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (_aberto.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_este.currentContext case final c?) Scrollable.ensureVisible(c, alignment: .1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l, t = context.tons, casa = Casa.de(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.paisesPorOrdem.isEmpty ? 'Ainda sem países' : conta(l.paisesPorOrdem.length, 'país', 'países'), style: context.titulo(36)),
        const SizedBox(height: 4),
        Text(l.paisesPorOrdem.isEmpty ? 'Contam as viagens já feitas.' : 'em ${conta(l.continentes, 'continente', 'continentes')}',
            style: context.italico.copyWith(fontSize: 18)),
        const SizedBox(height: 12),
        Divider(height: 1, thickness: 1, color: t.tinta),
        if (widget.planos != null) const EntradaDoPatrimonio(),
        for (final p in l.paisesPorOrdem) ...[
          Semantics(
            key: p.codigo == widget.aberto ? _este : null,
            button: true,
            expanded: p.codigo == _aberto,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() => _aberto = _aberto == p.codigo ? '' : p.codigo);
                widget.aoAbrir?.call(_aberto.isEmpty ? null : p);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.codigo == _aberto ? t.tinta : t.linha))),
                child: Row(children: [
                  Bandeira(p.codigo),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.nome, style: context.nome),
                      Text(
                          [
                            conta(p.viagens.length, 'viagem', 'viagens'),
                            if (p.sitios.isNotEmpty) conta(p.sitios.length, 'sítio', 'sítios'),
                          ].join(', '),
                          style: context.italico.copyWith(fontSize: 15)),
                      if (p.partes.isNotEmpty) Text([for (final x in p.partes) x.nome].join(', '), style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                    ]),
                  ),
                  Icone(p.codigo == _aberto ? Tracos.cima : Tracos.baixo, cor: t.suave, tamanho: 20),
                ]),
              ),
            ),
          ),
          if (p.codigo == _aberto)
            Padding(
              padding: const EdgeInsets.only(left: 18, bottom: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final x in p.partes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(children: [
                      Bandeira(x.codigo, largura: 26),
                      const SizedBox(width: 12),
                      Expanded(child: Text(x.nome, style: context.nome.copyWith(fontSize: 18))),
                      Text(conta(x.sitios.length, 'sítio', 'sítios'), style: context.italico.copyWith(fontSize: 15)),
                    ]),
                  ),
                for (final v in p.viagens) LinhaDeViagem(v),
                EntradaDoPatrimonio(pais: p.codigo),
              ]),
            ),
        ],
        if (widget.planos case final x? when x.paisesPorOrdem.any((p) => l.pais(p.codigo) == null)) ...[
          const Seccao('Planeados'),
          for (final p in x.paisesPorOrdem)
            if (l.pais(p.codigo) == null) ...[
              Padding(
                key: p.codigo == widget.aberto ? _este : null,
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(children: [
                  Bandeira(p.codigo),
                  const SizedBox(width: 14),
                  Expanded(child: Text(p.nome, style: context.nome)),
                ]),
              ),
              Padding(padding: const EdgeInsets.only(left: 18), child: Column(children: [for (final v in p.viagens) LinhaDeViagem(v)])),
            ],
        ],
        if (l.codigos.any((c) => c.startsWith('GB'))) ...[
          const SizedBox(height: 14),
          Interruptor('Separar o Reino Unido', 'Inglaterra, Escócia, País de Gales e Irlanda do Norte contam cada uma como um país',
              casa.definicoes.nacoes, (b) => casa.aoMudar(casa.definicoes.com(nacoes: b))),
        ],
        if (l.paisesPorOrdem.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('País errado? Abre o sítio na viagem, escolhe “Mais”, “Editar” e muda-o.', style: context.nota.copyWith(fontSize: 15)),
        ],
      ]),
    );
  }
}

/// Escolher um país da lista. Devolve o código, ou vazio para voltar ao automático.
Future<String?> escolherPais(BuildContext context, String automatico) =>
    abrirFolha<String>(context, 'País', (_) => _ListaDePaises(automatico));

class _ListaDePaises extends StatefulWidget {
  const _ListaDePaises(this.automatico);
  final String automatico;

  @override
  State<_ListaDePaises> createState() => _ListaDePaisesState();
}

class _ListaDePaisesState extends State<_ListaDePaises> {
  final _c = TextEditingController();
  late final _todos = paises.entries.toList()..sort((a, b) => simplificar(a.value).compareTo(simplificar(b.value)));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = simplificar(_c.text), l = _todos.where((p) => simplificar(p.value).contains(q)).take(q.isEmpty ? 8 : 12);
    Widget linha(String codigo, String nome, String devolve) => Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context, devolve),
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
              child: Row(children: [
                if (codigo.isNotEmpty) ...[Bandeira(codigo, largura: 28), const SizedBox(width: 14)],
                Expanded(child: Text(nome, style: context.nome)),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Campo('Procurar', _c, dica: 'Nome do país', aoMudar: (_) => setState(() {})),
      if (q.isEmpty && widget.automatico.isNotEmpty)
        linha(widget.automatico, 'Automático: ${paises[widget.automatico] ?? ''}', ''),
      for (final p in l) linha(p.key, p.value, p.key),
    ]);
  }
}
