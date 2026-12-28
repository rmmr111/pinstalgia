import 'package:flutter/material.dart';

import '../dados/especie.dart';
import '../dados/modelos.dart';
import '../dados/esboco.dart';
import '../dados/palavras.dart';
import '../dados/procura_web.dart';
import '../mapa/geo.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'dormir.dart';
import 'escolher_sitio.dart';
import 'folhas.dart';

/// Um ficheiro com os sítios de cada dia: procura onde ficam, mostra o que achou e cria a viagem.
class EcraImportar extends StatefulWidget {
  const EcraImportar(this.esboco, {super.key, this.feita});
  final Esboco esboco;
  final bool? feita;

  @override
  State<EcraImportar> createState() => _EcraImportarState();
}

class _EcraImportarState extends State<EcraImportar> {
  Esboco get _e => widget.esboco;
  late final _nome = TextEditingController(text: _e.nome), _data = TextEditingController();
  late DateTime _inicio;
  late bool _feita;
  bool _procura = false, _comecou = false, _fim = false, _semRede = false, _todos = false;
  int _feitos = 0, _total = 0;

  @override
  void initState() {
    super.initState();
    final h = DateTime.now();
    _inicio = _e.inicio ?? DateTime(h.year, h.month, h.day);
    _data.text = dataCurta(_inicio);
    final acabou = _e.inicio != null && !DateTime(_inicio.year, _inicio.month, _inicio.day + _e.nDias).isAfter(h);
    _feita = widget.feita ?? acabou;
    if (acabou) _feita = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    // Depois do primeiro desenho, para o ecrã aparecer logo.
    WidgetsBinding.instance.addPostFrameCallback((_) => _encontrar());
  }

  @override
  void dispose() {
    _fim = true;
    _nome.dispose();
    _data.dispose();
    super.dispose();
  }

  Future<void> _encontrar() async {
    final l = Casa.de(context).cartas.lugares;
    if (l == null || _procura) return;
    setState(() {
      _procura = true;
      _semRede = false;
    });
    var bem = false;
    try {
      bem = await _e.encontrar(l, ProcuraWeb.eu, (a, b) {
        if (_fim) return;
        setState(() {
          _feitos = a;
          _total = b;
        });
      }, parar: () => _fim);
    } catch (e) {
      debugPrint('[PINSTALGIA_IMPORTAR] $e');
    }
    if (_fim) return;
    debugPrint('[PINSTALGIA_IMPORTAR] certos=${_e.com(Estado.certo).length} duvida=${_e.com(Estado.duvida).length} falta=${_e.com(Estado.falta).length} rede=$bem');
    setState(() {
      _procura = false;
      _semRede = !bem;
    });
  }

  void _criar() {
    final nome = _nome.text.trim(), casa = Casa.de(context);
    if (nome.isEmpty) {
      avisarNaFolha(context, 'Falta o nome da viagem');
      return;
    }
    _fim = true;
    final v = _e.criar(nome, _inicio, feita: _feita, paisDe: casa.cartas.lugares?.paisDe);
    casa.armazem.mudar(v, () {});
    Navigator.pop(context, v);
  }

  Iterable<Coord> _vizinhos(SitioLido s) => [for (final x in _e.sitios) if (x.dia == s.dia && x.coord != null && !identical(x, s)) x.coord!];

  Future<void> _mudar(SitioLido s) async {
    final fazer = await abrirFolha<String>(
        context,
        s.nome,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              if (s.morada.isNotEmpty) Text(s.morada, style: c.nota),
              if (s.marcado.isNotEmpty) Text('Marcado em ${s.marcado}', style: c.italico),
              const SizedBox(height: 8),
              if (s.candidatos.length > 1 || s.estado == Estado.duvida)
                for (final x in s.candidatos)
                  _Linha(x.nome, x.morada, selo: IconePonto(x.icone, cor: c.tons.suave), () {
                    s
                      ..coord = x.coord
                      ..marcado = [x.nome, x.morada].where((t) => t.isNotEmpty).join(', ')
                      ..estado = Estado.certo;
                    Navigator.pop(c, '');
                  }),
              const SizedBox(height: 10),
              if (s.estado == Estado.duvida) ...[
                Botao('Está certo assim', () {
                  s.estado = Estado.certo;
                  Navigator.pop(c, '');
                }, cheio: true),
                const SizedBox(height: 10),
              ],
              Botao(s.coord == null ? 'Marcar no mapa' : 'Ver e mudar no mapa', () => Navigator.pop(c, 'mapa'), icone: Tracos.pino),
              const SizedBox(height: 10),
              Botao(s.dormir ? 'Afinal é um sítio a visitar' : 'É onde se dorme', () {
                s.dormir = !s.dormir;
                Navigator.pop(c, '');
              }),
              if (s.coord != null)
                Align(
                    alignment: Alignment.centerLeft,
                    child: Ligacao('Deixar para localizar depois', () {
                      s
                        ..coord = null
                        ..marcado = ''
                        ..estado = Estado.falta;
                      Navigator.pop(c, '');
                    }, corpo: 15)),
            ]));
    if (!mounted || fazer == null) return;
    if (fazer == 'mapa') {
      final r = await escolherNoMapa(context, s.nome,
          onde: s.coord, perto: _vizinhos(s).toList(), procurar: s.coord == null ? (s.morada.isEmpty ? s.nome : s.morada) : '', icone: s.dormir ? 4 : 8);
      if (r == null || !mounted) return;
      s
        ..coord = r.coord
        ..marcado = r.nome.isEmpty ? 'marcado por ti' : r.nome
        ..estado = Estado.certo;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final t = context.tons, certos = _e.com(Estado.certo).toList(), duvida = _e.com(Estado.duvida).toList(), falta = _e.com(Estado.falta).toList();
        final ha = casa.cartas.lugares != null;
        if (ha && !_procura && _total == 0 && !_semRede && falta.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _fim ? null : _encontrar());
        final fim = DateTime(_inicio.year, _inicio.month, _inicio.day + _e.nDias - 1);
        List<Widget> grupo(String nome, List<SitioLido> l, {int? ate}) => l.isEmpty
            ? const []
            : [
                Seccao('$nome (${l.length})'),
                for (final s in ate == null ? l : l.take(ate))
                  _Linha(
                      s.nome,
                      [
                        if (_e.nDias > 1) 'dia ${s.dia + 1}',
                        if (s.estado == Estado.falta) s.morada else if (s.marcado.isNotEmpty) s.marcado,
                      ].where((x) => x.isNotEmpty).join(', '),
                      () => _mudar(s),
                      selo: s.dormir
                          ? const SeloCama()
                          : s.estado == Estado.certo && s.coord != null && especieDe(Paragem(s.nome, s.coord!), Casa.de(context).cartas.lugares).icone >= 0
                          ? IconePonto(especieDe(Paragem(s.nome, s.coord!), Casa.de(context).cartas.lugares).icone, cor: t.destaque)
                          : Icone(s.estado == Estado.certo ? Tracos.visto : s.estado == Estado.duvida ? Tracos.pino : Tracos.mira,
                              cor: s.estado == Estado.certo ? t.destaque : t.suave)),
              ];
        return Scaffold(
          bottomNavigationBar: Fundo([
            Botao(_procura ? 'Criar já, sem esperar' : 'Criar viagem', !ha ? null : _criar, cheio: !_procura),
          ]),
          body: SafeArea(
            bottom: false,
            child: ListView(padding: const EdgeInsets.fromLTRB(22, 4, 22, 24), children: [
              Row(children: [
                Expanded(child: Text('Importar mapa', style: context.titulo(30))),
                BotaoIcone(Tracos.fechar, 'Fechar sem criar', () => Navigator.pop(context)),
              ]),
              Text(
                  '${conta(_e.sitios.length, 'sítio', 'sítios')} em ${conta(_e.nDias, 'dia', 'dias')}, '
                  '${dataCurta(_inicio)}${_e.nDias > 1 ? ' a ${dataCurta(fim)}' : ''}',
                  style: context.italico),
              const SizedBox(height: 12),
              Separadores(const [(false, 'Vou fazer'), (true, 'Já aconteceu')], _feita, (b) => setState(() => _feita = b)),
              const SizedBox(height: 16),
              Campo('Nome da viagem', _nome),
              Campo('Primeiro dia', _data, aoTocar: () async {
                final d = await escolherData(context, _inicio);
                if (d == null || !mounted) return;
                setState(() {
                  _inicio = d;
                  _data.text = dataCurta(d);
                });
              }),
              if (!ha)
                Text('O mapa ainda está a carregar…', style: context.italico)
              else if (_procura) ...[
                Text('A procurar onde ficam: $_feitos de $_total', style: context.italico),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                    value: _total == 0 ? null : _feitos / _total, minHeight: 2, color: t.destaque, backgroundColor: t.linha),
              ] else if (_semRede) ...[
                Text('Sem ligação à internet só encontrei os sítios que a app já conhece. Os outros ficam guardados e podes procurá-los mais tarde.',
                    style: context.nota),
                Align(alignment: Alignment.centerLeft, child: Ligacao('Tentar outra vez', _encontrar)),
              ] else if (duvida.isNotEmpty || falta.isNotEmpty)
                Text('Toca num sítio para o confirmar ou marcar. Também podes fazê-lo depois, na viagem.', style: context.nota),
              if (!_procura) ...grupo('A confirmar', duvida),
              if (!_procura) ...grupo('Por localizar', falta),
              ...grupo('Encontrados', certos, ate: _todos ? null : 6),
              if (certos.length > 6 && !_todos)
                Align(alignment: Alignment.centerLeft, child: Ligacao('Ver os ${certos.length}', () => setState(() => _todos = true))),
              const SizedBox(height: 12),
              Text('Moradas procuradas no OpenStreetMap. Só vão o nome e a morada de cada sítio.', style: context.italico.copyWith(fontSize: 15)),
            ]),
          ),
        );
      });
}

class _Linha extends StatelessWidget {
  const _Linha(this.nome, this.nota, this.f, {required this.selo});
  final String nome, nota;
  final VoidCallback f;
  final Widget selo;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: f,
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
            child: Row(children: [
              SizedBox(width: 28, child: Center(child: selo)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nome, style: context.nome),
                  if (nota.isNotEmpty)
                    Text(nota, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.nota.copyWith(fontSize: 15, height: 1.2)),
                ]),
              ),
            ]),
          ),
        ),
      );
}
