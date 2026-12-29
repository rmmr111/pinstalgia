import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dados/exemplo.dart';
import '../dados/marcar.dart';
import '../dados/modelos.dart';
import '../dados/ordem.dart';
import '../dados/pontos.dart';
import '../dados/palavras.dart';
import '../dados/visitados.dart';
import '../mapa/vista_mapa.dart' show EstadoMapa;
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/diario.dart' show Pinos;
import '../ui/escolha_cor.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'arrumar.dart';
import 'de_fora.dart';
import 'ficheiros.dart';
import 'folhas.dart';
import 'marcar.dart';
import 'mundo.dart';
import 'procura.dart';
import 'ruas.dart';
import 'sincronizar.dart';
import 'viagem.dart';

class Entrada extends StatefulWidget {
  const Entrada({super.key});

  @override
  State<Entrada> createState() => _EntradaState();
}

class _EntradaState extends State<Entrada> {
  int _aba = 0;

  /// O mapa do mundo do lado esquerdo, e a viagem por onde o rato passa.
  bool _semSitios = false;
  final _mundo = GlobalKey<EstadoMapa>(), _apontada = ValueNotifier<Viagem?>(null);
  bool _soFavoritas = false;

  /// Só as viagens feitas com esta companhia.
  Companhia? _com;

  /// O país que abre na lista, quando se vem da procura ou do mapa.
  String _pais = '';
  int _vez = 0;

  void _abrePais(String codigo) => setState(() {
        _aba = 2;
        _pais = codigo;
        _vez++;
      });

  Future<void> _procurar() async {
    final p = await procurarEmTudo(context);
    if (p != null && mounted) _abrePais(p);
  }

  @override
  void initState() {
    super.initState();
    Aparelho.recebido.addListener(_chegou);
    if (Aparelho.recebido.value != null) _chegou();
    Aparelho.pedirRecebido();
  }

  @override
  void dispose() {
    Aparelho.recebido.removeListener(_chegou);
    _apontada.dispose();
    super.dispose();
  }

  /// Outra app mandou um mapa ou um sítio.
  void _chegou() {
    final r = Aparelho.recebido.value;
    if (r == null || !mounted) return;
    Aparelho.recebido.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      if (r.ficheiro case final f?) {
        abrirRecebido(context, f, r.texto);
      } else if (r.texto.isNotEmpty) {
        juntarDeFora(context, r.texto);
      }
    });
    // Com o ecrã parado não havia próximo desenho, e só abria ao primeiro toque.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _nova(BuildContext context) async {
    final d = Casa.de(context).definicoes;
    // Pergunta-se uma vez de onde se costuma partir.
    if (d.lar == null && !d.semLar) await folhaDaCasa(context, primeira: true);
    if (!context.mounted) return;
    final v = await folhaDaViagem(context);
    if (v == null || !context.mounted) return;
    // Feita de fotos ou de um mapa, já há o que ver. A partir do nada, começa-se pelo percurso.
    final feita = v.fotos.isNotEmpty || v.paragens.where((p) => !p.casa).length > 1 || v.porLocalizar.isNotEmpty || v.pontos.isNotEmpty;
    abrirEcra<void>(context, EcraViagem(v.id, dia: feita ? null : 0));
    if (v.fotos.isNotEmpty) await perguntarRuas(context, v);
  }

  bool _aArrumar = false;

  /// Na primeira vez desta versão, as fotos antigas vão para os sítios onde foram tiradas.
  void _arrumar(Casa casa) {
    if (_aArrumar || casa.armazem.arrumou || casa.cartas.lugares == null) return;
    _aArrumar = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) arrumarTodas(context);
    });
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        _arrumar(casa);
        final todas = casa.armazem.viagens, exemplo = todas.where((v) => v.exemplo).firstOrNull;
        final haFavoritas = todas.any((v) => v.favorita && !v.exemplo), soFavoritas = _soFavoritas && haFavoritas;
        // Só se oferece o que há para ver.
        final companhias = [for (final c in Companhia.values) if (todas.any((v) => v.com == c && !v.exemplo && (!soFavoritas || v.favorita))) c];
        final com = companhias.contains(_com) ? _com : null, so = soFavoritas || com != null;
        final ordem = Ordem.de(so ? todas.where((v) => v.exemplo || (!soFavoritas || v.favorita) && (com == null || v.com == com)) : todas), primeira = ordem.destaque;
        final hoje = viagemDeHoje(todas, DateTime.now()), agora = hoje != null && aDecorrer(hoje) ? hoje : null;
        final seccoes = [('Planos', ordem.planeadas, true), for (final (ano, l) in ordem.memorias) ('Memórias de $ano', l, false)];
        // Com o mapa ao lado, o separador dele não faz falta.
        final largo = Palco.largo(context), aba = largo && _aba == 1 ? 0 : _aba;
        Visitados visitados({bool planos = false}) => casa.cartas.visitados(todas, nacoes: casa.definicoes.nacoes, planos: planos);
        if (largo) {
          // Ao abrir, o mapa ainda não sabe onde ficam os sítios. Quando souber, vai até eles.
          final vazio = visitados().sitios.isEmpty;
          if (_semSitios && !vazio) {
            quandoHouver(() => !mounted || _mundo.currentState?.widget.camara == null, () {
              if (mounted && !(_mundo.currentState?.mexido.value ?? true)) _mundo.currentState!.recentrar();
            });
          }
          _semSitios = vazio;
        }
        return Scaffold(
          bottomNavigationBar: Fundo([
            Botao('Nova viagem', () => _nova(context), icone: Tracos.mais, contorno: false),
            if (agora != null && !Aparelho.pc) Botao('Marcar aqui', () => marcarPelaPosicao(context, agora), icone: Tracos.mira, cheio: true),
          ]),
          body: SafeArea(
            bottom: false,
            child: _Apontar(_apontada, child: Column(children: [
              if (largo)
                NoPalco(MapaDoMundo(context, _mundo, visitados(), visitados(planos: true), aba == 2 ? _pais : '', (p) {
                  _abrePais(p.codigo);
                  enquadrarPais(_mundo, p);
                }, apontada: _apontada)),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Row(children: [
                  Expanded(
                      child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: Text('Pinstalgia', style: context.titulo(50)))),
                  if (haFavoritas && aba == 0)
                    BotaoIcone(Tracos.coracao, soFavoritas ? 'Mostrar todas as viagens' : 'Mostrar só as favoritas', () => setState(() => _soFavoritas = !soFavoritas),
                        cheio: soFavoritas, cor: soFavoritas ? context.tons.destaque : null),
                  BotaoIcone(Tracos.lupa, 'Procurar em tudo', _procurar),
                  BotaoIcone(Tracos.menu, 'Mais opções', () => _mais(context, todas)),
                ]),
              ),
              Separadores([(0, 'Viagens'), if (!largo) (1, 'Mapa'), (2, 'Países')], aba, (a) => setState(() {
                    _aba = a;
                    _pais = '';
                  }),
                  forte: true),
              Expanded(
                child: switch (aba) {
                  1 => AbaMapa(visitados(), visitados(planos: true), _abrePais),
                  2 => AbaPaises(visitados(),
                      key: ValueKey((_pais, _vez)),
                      aberto: _pais,
                      planos: largo ? visitados(planos: true) : null,
                      aoAbrir: !largo ? null : (p) => p == null ? _mundo.currentState?.recentrar() : enquadrarPais(_mundo, p)),
                  _ => ListView(padding: const EdgeInsets.fromLTRB(22, 18, 22, 24), children: [
              if (casa.armazem.estragados > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                      '${conta(casa.armazem.estragados, 'viagem não abriu', 'viagens não abriram')}. O ficheiro ficou guardado à parte.',
                      style: context.italico.copyWith(color: context.tons.perigo)),
                ),
              if (companhias.isNotEmpty) ...[
                Wrap(spacing: 18, children: [
                  for (final (x, nome) in [(null, 'Todas'), for (final c in companhias) (c, c.nome)])
                    Semantics(
                      selected: com == x,
                      child: Ligacao(nome, () => setState(() => _com = x), corpo: 16, cor: com == x ? context.tons.destaque : context.tons.suave),
                    ),
                ]),
                const SizedBox(height: 14),
              ],
              if (primeira == null && exemplo != null) ...[
                _rotuloDoExemplo(context, exemplo),
                _Destaque(exemplo),
              ] else if (primeira == null) ...[
                const SizedBox(height: 40),
                Text('Ainda não tens viagens.', style: context.titulo(32)),
                const SizedBox(height: 12),
                Text('Planeia a próxima ou guarda as memórias de uma que já fizeste.', style: context.corpo),
                const SizedBox(height: 8),
                Align(
                    alignment: Alignment.centerLeft,
                    child: Ligacao('Ver uma viagem de exemplo', () => casa.armazem.mudar(viagemDeExemplo(), () {}))),
              ] else ...[
                Text(ordem.legenda,
                    style: context.italico.copyWith(fontSize: 18, color: identical(primeira, agora) || porConfirmar(primeira) ? context.tons.destaque : null)),
                const SizedBox(height: 12),
                _Destaque(primeira),
              ],
              for (final (nome, l, ano) in seccoes)
                if (l.isNotEmpty) ...[Seccao(nome), for (final v in l) _Linha(v, ano: ano)],
              if (primeira != null && exemplo != null && !so) ...[_rotuloDoExemplo(context, exemplo), _Linha(exemplo)],
                    ]),
                },
              ),
            ])),
          ),
        );
      });

  Widget _rotuloDoExemplo(BuildContext context, Viagem v) =>
      Seccao('Exemplo', acao: Ligacao('Tirar', () => apagarViagem(context, v)));

  void _mais(BuildContext context, List<Viagem> todas) => menu(context, 'Pinstalgia', [
        (Tracos.lua, 'Aspeto', () => _aspeto(context), false),
        if (Palco.largo(context)) (Tracos.tudo, Moldura.inteiro.value ? 'Sair do ecrã inteiro (F11)' : 'Ecrã inteiro (F11)', Moldura.alternarInteiro, false),
        (Tracos.lar, 'Casa', () => folhaDaCasa(context), false),
        (Tracos.guardado, 'Mapas', () => folhaDosMapas(context), false),
        (Tracos.percurso, Aparelho.pc ? 'Sincronizar com o telemóvel' : 'Sincronizar com o PC', () => abrirEcra<void>(context, const EcraSincronizar()), false),
        (Tracos.pasta, 'Abrir viagem recebida', () => abrirDeFora(context), false),
        (Tracos.caixa, 'Cópias e ficheiros', () => folhaDeCopia(context, [...todas], abrir: true), false),
        (Tracos.sobre, 'Créditos e licenças', () => _creditos(context), false),
        (Tracos.cafe, 'Apoiar a Pinstalgia', () => _abre(context, 'https://ko-fi.com/rmmr111'), false),
      ]);

  void _aspeto(BuildContext context) => abrirFolha<void>(context, 'Aspeto', (_) => Builder(builder: (c) {
        final casa = Casa.de(c), d = casa.definicoes, escuro = Theme.of(c).brightness == Brightness.dark;
        final nomes = escuro ? Tons.papeisEscuros : Tons.papeisClaros;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Separadores(const [(ThemeMode.system, 'Automático'), (ThemeMode.light, 'Claro'), (ThemeMode.dark, 'Escuro')],
              d.aspeto, (m) => casa.aoMudar(d.com(aspeto: m))),
          const Seccao('Papel'),
          Separadores([for (final (i, n) in nomes.indexed) (i, n)], d.papel, (i) => casa.aoMudar(d.com(papel: i))),
          const Seccao('Cor da app'),
          const SizedBox(height: 12),
          EscolhaDeCor(d.cor, (x) => casa.aoMudar(casa.definicoes.com(cor: x))),
          const SizedBox(height: 8),
          Text('As viagens sem cor própria usam esta.', style: c.nota),
        ]);
      }));

  void _licencas(BuildContext context) => abrirFolha<void>(
      context,
      'Licenças',
      (c) => FutureBuilder(
          future: rootBundle.loadString('assets/licencas.txt'),
          builder: (c, s) => Text(s.data ?? '', style: c.nota.copyWith(fontSize: 14))));

  /// Abre uma página no browser. Sem browser, diz o endereço.
  Future<void> _abre(BuildContext c, String onde) async {
    final bem = await Aparelho.ver(onde, '').catchError((Object _) => false);
    if (!bem && c.mounted) await avisarNaFolha(c, 'Não consegui abrir o browser. O endereço é ${onde.replaceFirst('https://', '')}');
  }

  void _creditos(BuildContext context) => abrirFolha<void>(
      context,
      'Créditos e licenças',
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (o, quem, licenca) in const [
              ('Mapa, relevo, rios, estradas e ferrovias', 'Natural Earth', 'Domínio público'),
              ('Estradas, ruas e moradas', '© contribuidores do OpenStreetMap', 'Open Database License. Mapas pelo OpenFreeMap e OpenMapTiles, moradas pelo Photon e Nominatim.'),
              ('Aeroportos', 'OurAirports', 'Domínio público'),
              ('Costa, lagos e ribeiros ao pormenor', 'GSHHG, Wessel e Smith', 'LGPL 3'),
              ('Localidades', 'GeoNames', 'Creative Commons Atribuição 4.0'),
              ('Monumentos e sítios', 'Wikidata, em parte reunidos pela Detourmap', 'CC0, domínio público'),
              ('Património Mundial', 'Wikidata', 'CC0, domínio público'),
              ('Letra', 'Newsreader, Production Type', 'SIL Open Font License 1.1'),
              ('Ícones dos sítios', 'Maki, Temaki e Pinhead', 'CC0, domínio público'),
              ('Botões', 'Tabler Icons, Paweł Kuna', 'Licença MIT'),
              ('Bandeiras', 'flag-icons, Panayiotis Lipiridis', 'Licença MIT'),
              ('Ícone da app', 'Vaisakh Pradeep, Futicons, via SVG Repo', 'Domínio público'),
            ]) ...[
              Text(o, style: c.italico),
              Text(quem, style: c.nome),
              if (licenca.isNotEmpty) Text(licenca, style: c.nota),
              Divider(height: 24, thickness: 1, color: c.tons.linha),
            ],
            Text('A lista do Património Mundial vem da Wikidata e pode falhar algum sítio recente. A app não tem ligação à UNESCO.',
                style: c.nota),
            const SizedBox(height: 10),
            Text('As fotografias são sempre as tuas. A app não usa imagens geradas.', style: c.nota),
            const SizedBox(height: 10),
            Text('A internet só serve para procurar moradas e trazer mapas. Ao procurar, vai o texto que escreves. Ao ver ruas, o OpenFreeMap fica a saber que zonas do mapa se abriram, mas não recebe as tuas viagens. Notas, fotos e datas nunca vão para a internet.', style: c.nota),
            const SizedBox(height: 10),
            Text('A Pinstalgia é gratuita e o código é público, com a licença GPL 3.', style: c.nota),
            Wrap(spacing: 24, children: [
              Ligacao('Ver o código', () => _abre(c, 'https://github.com/rmmr111/pinstalgia')),
              Ligacao('Ler as licenças dos ícones', () => _licencas(c)),
            ]),
          ]));
}

/// Leva à lista o aviso de que o rato passou por uma viagem.
class _Apontar extends InheritedWidget {
  const _Apontar(this.qual, {required super.child});
  final ValueNotifier<Viagem?> qual;

  @override
  bool updateShouldNotify(_Apontar o) => !identical(o.qual, qual);
}

/// Com o mapa ao lado, passar o rato por uma viagem mostra onde ela é.
class _ComRato extends StatefulWidget {
  const _ComRato(this.v, this.child);
  final Viagem v;
  final Widget child;

  @override
  State<_ComRato> createState() => _ComRatoState();
}

class _ComRatoState extends State<_ComRato> {
  bool _em = false;

  @override
  Widget build(BuildContext context) {
    if (!Palco.largo(context)) return widget.child;
    final qual = context.dependOnInheritedWidgetOfExactType<_Apontar>()?.qual;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        qual?.value = widget.v;
        setState(() => _em = true);
      },
      onExit: (_) {
        if (identical(qual?.value, widget.v)) qual?.value = null;
        if (mounted) setState(() => _em = false);
      },
      child: ComCor(
        widget.v,
        Builder(
          builder: (c) => Stack(clipBehavior: Clip.none, children: [
            if (_em)
              Positioned(
                left: -22,
                right: -22,
                top: 0,
                bottom: 0,
                child: DecoratedBox(decoration: BoxDecoration(color: c.tons.destaque.withOpacity(.09), border: Border(left: BorderSide(color: c.tons.destaque, width: 3)))),
              ),
            Theme(data: Theme.of(context), child: widget.child),
          ]),
        ),
      ),
    );
  }
}

class _Destaque extends StatelessWidget {
  const _Destaque(this.v);
  final Viagem v;

  @override
  Widget build(BuildContext context) => _ComRato(v, Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => abrirEcra<void>(context, EcraViagem(v.id)),
          onLongPress: () => menuDaViagem(context, v),
          onSecondaryTap: () => menuDaViagem(context, v),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Ao lado do mapa do mundo, este repetia-o.
            if (!Palco.largo(context)) ...[
              LayoutBuilder(
                builder: (c, l) => SizedBox(
                  height: 262,
                  child: OverflowBox(maxWidth: l.maxWidth + 44, minWidth: l.maxWidth + 44, child: CapaMapa(v, margem: 40)),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Companhia(v, 18), _Nome(v, context.titulo(38), 24)]),
              ),
              BotaoIcone(Tracos.menu, 'Opções de ${v.nome}', () => menuDaViagem(context, v)),
            ]),
            const SizedBox(height: 7),
            Row(children: [
              Expanded(child: Text([Casa.de(context).cartas.ondeFoi(v), periodo(v)].where((s) => s.isNotEmpty).join(', '), style: context.italico.copyWith(fontSize: 18))),
              _Pontuacao(v, 104),
            ]),
          ]),
        ),
      ));
}

/// "Com amigos", ou "De Ricardo" numa viagem recebida, na cor da viagem, por cima do nome. Sem nada escolhido, não ocupa lugar.
class _Companhia extends StatelessWidget {
  const _Companhia(this.v, this.corpo);
  final Viagem v;
  final double corpo;
  String get _texto => v.recebida ?? v.com?.titulo ?? '';

  @override
  Widget build(BuildContext context) => _texto.isEmpty
      ? const SizedBox()
      : ComCor(v, Builder(builder: (c) => Text(_texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.italico.copyWith(fontSize: corpo, height: 1.2, color: c.tons.destaque))));
}

/// Os pinos de "Como correu", na cor da viagem. Sem balanço, não ocupa lugar.
class _Pontuacao extends StatelessWidget {
  const _Pontuacao(this.v, this.largo, {this.cima = 0});
  final Viagem v;
  final double largo, cima;

  @override
  Widget build(BuildContext context) => v.balanco == 0 || !v.memoria()
      ? const SizedBox()
      : Padding(padding: EdgeInsets.only(left: 12, top: cima), child: ComCor(v, SizedBox(width: largo, child: Pinos(v.balanco, altura: largo * .27))));
}

/// O nome da viagem, com um coração na cor dela quando é favorita.
class _Nome extends StatelessWidget {
  const _Nome(this.v, this.estilo, this.lado);
  final Viagem v;
  final TextStyle estilo;
  final double lado;

  @override
  Widget build(BuildContext context) => v.favorita
      ? ComCor(
          v,
          Builder(
              builder: (c) => Text.rich(TextSpan(text: v.nome, children: [
                    WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(padding: const EdgeInsets.only(left: 8), child: Icone(Tracos.coracao, cor: c.tons.destaque, tamanho: lado, cheio: true))),
                  ]), style: estilo, semanticsLabel: '${v.nome}, favorita')))
      : Text(v.nome, style: estilo);
}

class _Linha extends StatelessWidget {
  const _Linha(this.v, {this.ano = true});
  final Viagem v;

  /// Falso quando o ano já está escrito por cima da lista.
  final bool ano;

  @override
  Widget build(BuildContext context) => _ComRato(v, Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => abrirEcra<void>(context, EcraViagem(v.id)),
          onLongPress: () => menuDaViagem(context, v),
          onSecondaryTap: () => menuDaViagem(context, v),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _Companhia(v, 16),
                  _Nome(v, context.nome.copyWith(fontSize: 23), 16),
                  Text([Casa.de(context).cartas.ondeFoi(v), periodo(v, ano: ano)].where((s) => s.isNotEmpty).join(', '), style: context.italico),
                  if (!v.exemplo && !v.memoria() && v.passou()) Text('Já aconteceu?', style: context.italico.copyWith(color: context.tons.destaque)),
                ]),
              ),
              const SizedBox(width: 12),
              // O percurso fica um pouco abaixo do meio, para não passar por trás dos três pontos.
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                SizedBox(
                  width: 140,
                  height: 105,
                  child: Stack(children: [
                    Positioned.fill(child: CapaMapa(v, margem: 16, cima: 28)),
                    Positioned(right: 0, top: 0, child: BotaoIcone(Tracos.menu, 'Opções de ${v.nome}', () => menuDaViagem(context, v), noCanto: true)),
                  ]),
                ),
                _Pontuacao(v, 84, cima: 6),
              ]),
            ]),
          ),
        ),
      ));
}
