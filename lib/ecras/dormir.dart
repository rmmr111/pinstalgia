import 'package:flutter/material.dart';

import '../dados/esboco.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../mapa/geo.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'escolher_sitio.dart';
import 'marcar.dart';

/// Quantas noites tem a viagem. A última é a que antecede o último dia.
int noitesDe(Viagem v) => v.dias.length < 2 ? 1 : v.dias.length - 1;

List<int> noitesPorMarcar(Viagem v) => v.semDatas ? const [] : [for (var i = 0; i < noitesDe(v); i++) if (v.dormida(i) == null) i];

/// "12 a 15" e "18", com o mês quando muda.
String nomesDasNoites(Viagem v, Iterable<int> l) {
  final n = l.where((i) => i < noitesDe(v)).toList()..sort(), o = <String>[];
  String um(int i, bool comMes) => '${v.data(i).day}${comMes ? ' de ${mes(v.data(i))}' : ''}';
  final muitos = {for (final i in n) v.data(i).month}.length > 1;
  for (var i = 0; i < n.length;) {
    var j = i;
    while (j + 1 < n.length && n[j + 1] == n[j] + 1) {
      j++;
    }
    o.add(i == j ? um(n[i], muitos) : '${um(n[i], muitos)} a ${um(n[j], muitos)}');
    i = j + 1;
  }
  return o.length < 2 ? o.join() : '${o.sublist(0, o.length - 1).join(', ')} e ${o.last}';
}

/// O sinal do alojamento: uma cama num quadrado, como no mapa.
class SeloCama extends StatelessWidget {
  const SeloCama({super.key, this.lado = 27});
  final double lado;

  @override
  Widget build(BuildContext context) => Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(lado * .22), border: Border.all(color: context.tons.tinta, width: lado < 30 ? 1.6 : 2)),
      child: IconePonto(4, cor: context.tons.tinta, tamanho: lado * .66));
}

/// Os alojamentos a partir do "+". Com um [dia], o dessa noite. Sem ele, a lista da viagem e as noites que faltam.
Future<void> alojamentoDoDia(BuildContext context, Viagem v, int? dia) async {
  final armazem = Casa.de(context).armazem, i = v.semDatas ? null : dia;
  // Na última noite já se está em casa: aí só interessa a lista.
  final a = i == null ? null : v.dormida(i), noite = i != null && (i < noitesDe(v) || a != null) ? i : null;
  final volta = i != null && (a != null || v.dormida(i - 1) != null) ? v.dias[i] : null;
  final faltam = noitesPorMarcar(v), l = [...v.alojamentos];
  int primeira(Alojamento a) => a.noites.isEmpty ? 999 : a.noites.reduce((x, y) => x < y ? x : y);
  l.sort((a, b) => primeira(a) - primeira(b));
  // Sem nada para mostrar, passa-se logo a adicionar.
  if (volta == null && (noite != null || l.isEmpty)) return folhaDoAlojamento(context, v, noite: noite);
  final f = await escolherPalavra<void Function()>(context, noite == null ? 'Alojamento' : 'Noite de ${v.data(noite).day}', [
    if (noite != null && a != null) ...[
      (a.nome, 'Mudar o nome, o sítio ou as noites', () => folhaDoAlojamento(context, v, a: a)),
      ('Outro alojamento', '', () => folhaDoAlojamento(context, v, noite: noite)),
      ('Tirar desta noite', '', () => avisar(context, '${a.nome} saiu da noite de ${v.data(noite).day}', anular: armazem.mudar(v, () {
            a.noites.remove(noite);
            // Sem noite nenhuma, já não pertence à viagem.
            if (a.noites.isEmpty) v.alojamentos.remove(a);
          }))),
    ] else if (noite != null)
      ('Adicionar alojamento', '', () => folhaDoAlojamento(context, v, noite: noite))
    else ...[
      for (final x in l)
        (
          x.nome,
          v.semDatas ? '' : x.noites.isEmpty ? 'Sem noites marcadas' : '${conta(x.noites.length, 'noite', 'noites')}: ${nomesDasNoites(v, x.noites)}',
          () => folhaDoAlojamento(context, v, a: x)
        ),
      if (l.isNotEmpty && faltam.isNotEmpty)
        ('${faltam.length == 1 ? 'Falta a noite de' : 'Faltam as noites de'} ${nomesDasNoites(v, faltam)}', '', () => folhaDoAlojamento(context, v, noite: faltam.first)),
      ('Adicionar outro', '', () => folhaDoAlojamento(context, v)),
    ],
    if (volta != null)
      (volta.semVolta ? 'Contar ida e volta neste dia' : 'Não contar ida e volta neste dia', 'O caminho do alojamento e de regresso',
          () => armazem.mudar(v, () => volta.semVolta = !volta.semVolta)),
  ]);
  if (f != null && context.mounted) f();
}

/// Juntar ou mudar um alojamento.
Future<void> folhaDoAlojamento(BuildContext context, Viagem v, {Alojamento? a, int? noite, String procurar = ''}) =>
    abrirFolha<void>(context, a == null ? 'Alojamento' : a.nome, (_) => _FolhaAlojamento(context, v, a, noite, procurar));

class _FolhaAlojamento extends StatefulWidget {
  const _FolhaAlojamento(this.fora, this.v, this.a, this.noite, this.procurar);
  final BuildContext fora;
  final Viagem v;
  final Alojamento? a;
  final int? noite;
  final String procurar;

  @override
  State<_FolhaAlojamento> createState() => _FolhaAlojamentoState();
}

class _FolhaAlojamentoState extends State<_FolhaAlojamento> {
  late final _nome = TextEditingController(text: widget.a?.nome), _morada = TextEditingController(text: widget.a?.morada);
  late final _nota = TextEditingController(text: widget.a?.nota);
  late Coord? _c = widget.a?.coord;
  late Transporte? _meio = widget.a?.meio;
  bool get _bordo => _meio != null;

  /// O que se diz quando não se escreve nome.
  static String _semNome(Transporte? m) => switch (m) {
        null => 'Alojamento',
        Transporte.comboio => 'Comboio noturno',
        Transporte.aviao => 'Voo da noite',
        Transporte.autocarro => 'Autocarro noturno',
        _ => 'A bordo',
      };

  void _muda(Transporte? m) => setState(() {
        // Num comboio ou num voo é uma noite. Num hotel ou num navio podem ser várias.
        if (widget.a == null) {
          _noites
            ..clear()
            ..addAll(m == null || m.noMar ? _porMarcar() : _porMarcar().take(1));
        }
        _meio = m;
      });
  late final Set<int> _noites = widget.a == null ? _porMarcar() : {...widget.a!.noites};

  /// As noites livres. A partir de uma, só as seguidas.
  Set<int> _porMarcar() {
    if (widget.v.semDatas) return {0};
    final l = noitesPorMarcar(widget.v), de = widget.noite;
    if (de == null) return l.toSet();
    final o = {de};
    while (l.contains(o.last + 1)) {
      o.add(o.last + 1);
    }
    return o;
  }

  @override
  void dispose() {
    _nome.dispose();
    _morada.dispose();
    _nota.dispose();
    super.dispose();
  }

  void _achou(Achado a) => setState(() {
        if (a.nome.isNotEmpty) _nome.text = a.nome;
        if (a.morada.isNotEmpty) _morada.text = a.morada;
        _c = a.coord;
      });

  List<Coord> get _perto => [for (final (i, d) in widget.v.dias.indexed) if (_noites.isEmpty || _noites.contains(i)) for (final p in d.paragens) p.coord];

  Future<void> _noMapa() async {
    final perto = _perto, r = await escolherNoMapa(context, 'Onde fica', onde: _c, perto: perto.isEmpty ? [for (final p in widget.v.paragens) p.coord] : perto, icone: 4);
    if (r == null || !mounted) return;
    setState(() {
      _c = r.coord;
      if (_nome.text.trim().isEmpty) _nome.text = r.nome;
      if (_morada.text.trim().isEmpty) _morada.text = r.morada;
    });
  }

  Future<void> _aqui() async {
    final p = await ondeEstou(context);
    if (p != null && mounted) setState(() => _c = p.coord);
  }

  void _guardar() {
    final a = Casa.de(context).armazem, viva = a.viagem(widget.v.id);
    final c = _c ?? (_bordo ? viva?.paragens.firstOrNull?.coord ?? viva?.centro ?? const Coord(0, 0) : null);
    if (c == null || viva == null) return;
    final nome = _nome.text.trim().isEmpty ? _semNome(_meio) : _nome.text.trim();
    final anular = a.mudar(viva, () {
      final x = viva.alojamentos.where((x) => x.id == widget.a?.id).firstOrNull ?? Alojamento(nome, c);
      x
        ..nome = nome
        ..morada = _morada.text.trim()
        ..nota = _nota.text.trim()
        ..meio = _meio
        ..coord = c;
      viva.dormirEm(x, _noites);
      // A bordo, no dia seguinte chega-se no que se dormiu.
      if (_bordo && _meio != widget.a?.meio) {
        for (final n in _noites) {
          if (n + 1 < viva.dias.length) {
            viva.dias[n + 1]
              ..ida = null
              ..semPassagem = false
              ..semVolta = false;
          }
        }
      }
    });
    Navigator.pop(context);
    if (widget.fora.mounted) avisar(widget.fora, 'Alojamento guardado', anular: anular);
  }

  void _apagar() {
    final a = Casa.de(context).armazem, viva = a.viagem(widget.v.id);
    Navigator.pop(context);
    if (viva == null) return;
    final anular = a.mudar(viva, () => viva.alojamentos.removeWhere((x) => x.id == widget.a!.id));
    if (widget.fora.mounted) avisar(widget.fora, 'Alojamento tirado', anular: anular);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v, t = context.tons, l = Casa.de(context).cartas.lugares, c = _c;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _OndeSeDorme(_meio, _muda),
      if (_meio case final m?)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
              switch (m) {
                Transporte.comboio => 'Liga o último sítio deste dia ao primeiro do dia seguinte, pela linha do comboio',
                Transporte.aviao => 'Liga o último sítio deste dia ao primeiro do dia seguinte, pelo ar',
                Transporte.autocarro => 'Liga o último sítio deste dia ao primeiro do dia seguinte, pela estrada',
                _ => 'Os portos seguidos ficam ligados pela água',
              },
              style: context.nota.copyWith(fontSize: 15)),
        ),
      if (widget.a == null && !_bordo)
        Procura('Procurar', _achou,
            rede: true, perto: _perto.firstOrNull ?? v.paragens.firstOrNull?.coord ?? v.centro, texto: widget.procurar, dica: 'Nome do hotel ou morada'),
      if (!_bordo) Row(children: [
        Icone(c == null ? Tracos.pino : Tracos.visto, cor: c == null ? t.suave : t.destaque),
        const SizedBox(width: 10),
        Expanded(
            child: Text(c == null ? 'Ainda sem sítio no mapa' : l?.nomeDe(c) ?? '${c.lat.toStringAsFixed(4)}, ${c.lon.toStringAsFixed(4)}',
                style: context.nota)),
      ]),
      if (!_bordo) Wrap(spacing: 22, children: [
        Ligacao(c == null ? 'Marcar no mapa' : 'Acertar no mapa', _noMapa),
        if (!Aparelho.pc) Ligacao('Estou aqui', _aqui, icone: Tracos.mira),
      ]),
      const SizedBox(height: 14),
      Campo('Nome', _nome, dica: _meio == Transporte.cruzeiro ? 'Nome do navio' : _bordo ? _semNome(_meio) : 'Por exemplo, Casa da Ana'),
      if (!_bordo) Campo('Morada', _morada, dica: 'Opcional'),
      if (!v.semDatas) ...[
        Row(children: [
          Expanded(child: Text('Noites', style: context.italico)),
          if (noitesDe(v) > 2)
            Ligacao(_noites.length < noitesDe(v) ? 'Todas' : 'Nenhuma',
                () => setState(() => _noites.length < noitesDe(v) ? _noites.addAll([for (var i = 0; i < noitesDe(v); i++) i]) : _noites.clear()),
                corpo: 15),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < noitesDe(v); i++)
            Semantics(
              button: true,
              selected: _noites.contains(i),
              label: 'Noite de ${nomeDoDia(v, i)}',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => setState(() => _noites.contains(i) ? _noites.remove(i) : _noites.add(i)),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44, minWidth: 62),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                  decoration: BoxDecoration(
                      color: _noites.contains(i) ? t.tinta : null, border: Border.all(color: _noites.contains(i) ? t.tinta : t.linha)),
                  child: Text('${diaCurto(v.data(i))} ${v.data(i).day}',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: _noites.contains(i) ? t.papel : t.tinta)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 18),
      ],
      Campo('Nota', _nota, dica: _bordo ? 'Hora de partida, lugar' : 'Hora de entrada, código da porta'),
      Row(children: [
        if (widget.a != null) ...[Expanded(child: Botao('Apagar', _apagar, perigo: true)), const SizedBox(width: 12)],
        Expanded(child: Botao('Guardar', c == null && !_bordo ? null : _guardar, cheio: true)),
      ]),
    ]);
  }
}

/// Quanto falta até ao alojamento mais próximo, se for perto que se veja.
String aoAlojamento(Viagem v, Coord c, {int? dia}) {
  final l = (dia == null ? v.alojamentos : [v.dormida(dia - 1), v.dormida(dia)].nonNulls.toSet()).where((a) => !a.bordo).toList();
  if (l.isEmpty) return '';
  final d = l.map((a) => km(a.coord, c)).reduce((a, b) => a < b ? a : b);
  return d > 40 ? '' : 'a ${distancia(d)} do alojamento';
}

// ---------- por localizar ----------

/// Sítios que vieram de um ficheiro e ainda não têm lugar no mapa.
class SeccaoPorLocalizar extends StatelessWidget {
  const SeccaoPorLocalizar(this.v, this.dia, this.aoProcurarTodos, {super.key});
  final Viagem v;
  final int? dia;
  final VoidCallback aoProcurarTodos;

  @override
  Widget build(BuildContext context) {
    final l = [for (final x in v.porLocalizar) if (dia == null || x.dia == dia) x], t = context.tons;
    if (l.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Seccao('Por localizar (${l.length})'),
      for (final x in l.take(dia == null ? 8 : 60))
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _marcar(context, x),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.nome, style: context.nome),
                    Text([if (dia == null && !v.semDatas) 'dia ${x.dia + 1}', x.morada].where((s) => s.isNotEmpty).join(', '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: context.nota.copyWith(fontSize: 15)),
                  ]),
                ),
                Text('marcar', style: context.italico.copyWith(fontSize: 15)),
              ]),
            ),
          ),
        ),
      if (dia == null && l.length > 8)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('E mais ${l.length - 8}. Aparecem no seu dia.', style: context.nota.copyWith(fontSize: 15))),
      Align(alignment: Alignment.centerLeft, child: Ligacao('Procurar todos na internet', aoProcurarTodos, icone: Tracos.mira)),
    ]);
  }

  void _marcar(BuildContext context, PorLocalizar x) => menu(context, x.nome, [
        (Tracos.pino, 'Marcar no mapa', () => _noMapa(context, x), false),
        (Tracos.lixo, 'Tirar da lista', () {
          final a = Casa.de(context).armazem, viva = a.viagem(v.id);
          if (viva != null) avisar(context, 'Tirado da lista', anular: a.mudar(viva, () => viva.porLocalizar.removeWhere((p) => p.id == x.id)));
        }, true),
      ]);

  Future<void> _noMapa(BuildContext context, PorLocalizar x) async {
    final d = x.dia < v.dias.length ? v.dias[x.dia].paragens : const <Paragem>[];
    final r = await escolherNoMapa(context, x.nome,
        perto: [for (final p in d.isEmpty ? v.paragens : d) p.coord], procurar: x.morada.isEmpty ? x.nome : x.morada, icone: x.dormir ? 4 : 8);
    if (r == null || !context.mounted) return;
    final a = Casa.de(context).armazem, viva = a.viagem(v.id), y = viva?.porLocalizar.where((p) => p.id == x.id).firstOrNull;
    if (viva == null || y == null) return;
    avisar(context, '${x.nome} no mapa', anular: a.mudar(viva, () => localizar(viva, y, r.coord)));
  }
}

/// Em terra ou a andar. Palavras, com a escolhida sublinhada.
class _OndeSeDorme extends StatelessWidget {
  const _OndeSeDorme(this.meio, this.aoMudar);
  final Transporte? meio;
  final ValueChanged<Transporte?> aoMudar;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 13, children: [
        for (final (m, s) in const [(null, 'Em terra'), (Transporte.cruzeiro, 'Navio'), (Transporte.comboio, 'Comboio'), (Transporte.aviao, 'Avião'), (Transporte.autocarro, 'Autocarro')])
          Semantics(
            button: true,
            selected: m == meio,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: m == meio ? null : () => aoMudar(m),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.only(top: 9, bottom: 7),
                child: Container(
                  padding: const EdgeInsets.only(bottom: 2),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 1.6, color: m == meio ? context.tons.destaque : Colors.transparent))),
                  child: Text(s, style: m == meio ? context.nome.copyWith(fontSize: 16) : context.nota.copyWith(fontSize: 16)),
                ),
              ),
            ),
          ),
      ]);
}
