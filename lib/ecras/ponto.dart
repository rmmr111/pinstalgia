import 'package:flutter/material.dart';

import '../dados/especie.dart';
import '../dados/marcar.dart';
import '../dados/modelos.dart';
import '../dados/pontos.dart';
import '../dados/trajeto.dart';
import '../mapa/geo.dart';
import '../ui/casa.dart';
import '../ui/diario.dart' show Nota, largar;
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'escolher_sitio.dart';
import 'folhas.dart';
import 'percurso.dart';

/// Liga um ponto ao percurso, no dia que lhe passa mais perto. Se nenhum passar, pergunta.
Future<void> ligarAoTrajeto(BuildContext context, Viagem v, Ponto p) async {
  final casa = Casa.de(context);
  var dia = diaMaisPerto(v, p.coord) ?? (v.dias.length == 1 ? 0 : null);
  if (dia == null) {
    dia = await escolherDia(context, v, semDia: false);
    if (dia == null || dia < 0 || !context.mounted) return;
  }
  Lugarzinho? x;
  final anular = casa.armazem.mudar(v, () => x = ligarPonto(v, p, dia: dia));
  if (x != null) avisar(context, '${p.nome} entrou ${ondeEntrou(v, x!)}', anular: anular);
}

/// Liga todos os que têm um dia por perto. Os outros ficam como estão.
void ligarTodos(BuildContext context, Viagem v) {
  final casa = Casa.de(context), l = [for (final p in v.pontos) if (diaMaisPerto(v, p.coord) != null || v.dias.length == 1) p], faltam = v.pontos.length - l.length;
  if (l.isEmpty) return avisar(context, 'Nenhum dia passa perto destes sítios. Escolhe o dia de cada um.');
  final anular = casa.armazem.mudar(v, () {
    for (final p in l) {
      ligarPonto(v, p);
    }
  });
  avisar(context, [l.length == 1 ? '1 sítio ligado ao trajeto' : '${l.length} sítios ligados ao trajeto', if (faltam > 0) '$faltam sem dia por perto'].join('. '), anular: anular);
}

/// Um sítio sem dia, num painel por cima da página.
Future<void> abrirPonto(BuildContext context, Viagem v, Ponto p) async {
  final f = await abrirFolha<VoidCallback>(
      context,
      p.nome,
      (_) => Atento((c, casa) {
            final viva = casa.armazem.viagem(v.id), q = viva?.pontos.where((x) => x.id == p.id).firstOrNull;
            if (viva == null || q == null) return const SizedBox();
            final t = c.tons, e = especieDoPonto(q, casa.cartas.lugares), mem = viva.memoria();
            Widget acao(String icone, String nome, VoidCallback f, {bool cheio = false, Color? cor}) => Expanded(
                  child: Semantics(
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: f,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 60),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icone(icone, cor: cor ?? t.tinta, cheio: cheio),
                          const SizedBox(height: 5),
                          Text(nome, style: TextStyle(fontSize: 14, height: 1.1, color: cor ?? t.tinta)),
                        ]),
                      ),
                    ),
                  ),
                );
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(
                  [
                    iconesPontos[q.icone].nome,
                    'sem dia marcado',
                    if (!mem && q.opcional) 'se der tempo',
                    if (mem && ficouPorVer(viva, q)) 'ficou para a próxima',
                    if (e.mundial > 0) 'Património Mundial',
                  ].join(', '),
                  style: c.italico),
              if (q.morada.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(q.morada, style: c.nota.copyWith(fontSize: 15))),
              const SizedBox(height: 6),
              Nota(q.nota, 'Escrever uma nota',
                  () => escreverNaViagem(c, viva, q.nome, q.nota, (x, s) => x.pontos.where((y) => y.id == q.id).firstOrNull?.nota = s)),
              const SizedBox(height: 14),
              Botao('Ligar ao trajeto', () => Navigator.pop(c, () => ligarAoTrajeto(context, viva, q)), icone: Tracos.percurso, cheio: true),
              const SizedBox(height: 8),
              Row(children: [
                acao(Tracos.coracao, 'Favorito', () => casa.armazem.mudar(viva, () => q.favorito = !q.favorito), cheio: q.favorito, cor: q.favorito ? t.favorito : null),
                acao(Tracos.lapis, 'Editar', () => Navigator.pop(c, () => folhaDoPonto(context, viva, ponto: q))),
                acao(Tracos.lixo, 'Apagar', () {
                  Navigator.pop(c, () {
                    final anular = casa.armazem.mudar(viva, () => viva.pontos.removeWhere((x) => x.id == q.id));
                    if (context.mounted) avisar(context, 'Sítio apagado', anular: anular);
                  });
                }, cor: t.perigo),
              ]),
            ]);
          }));
  if (context.mounted) f?.call();
}

/// Escolhe no mapa um sítio novo e depois diz-se o que é.
Future<void> novoSitio(BuildContext context, Viagem v, {List<Coord> perto = const [], int? dia}) async {
  final a = await escolherNoMapa(context, 'Novo sítio', perto: perto);
  if (a == null || !context.mounted) return;
  final nome = a.nome.isNotEmpty ? a.nome : Casa.de(context).cartas.lugares?.nomeDe(a.coord) ?? 'Sítio';
  await folhaDoPonto(context, v, novo: Achado(nome, a.coord, lugar: a.lugar, morada: a.morada, web: a.web), dia: dia);
}

/// Criar ou editar um sítio: nome, dia, ícone e nota.
Future<void> folhaDoPonto(BuildContext context, Viagem v, {Ponto? ponto, Achado? novo, int? dia}) =>
    abrirFolha<void>(context, ponto == null ? 'Novo sítio' : 'Editar sítio', (_) => _FolhaPonto(v.id, ponto, novo, dia, context));

class _FolhaPonto extends StatefulWidget {
  const _FolhaPonto(this.viagem, this.ponto, this.novo, this.dia, this.fora);
  final String viagem;
  final Ponto? ponto;
  final Achado? novo;
  final int? dia;
  final BuildContext fora;

  @override
  State<_FolhaPonto> createState() => _FolhaPontoState();
}

class _FolhaPontoState extends State<_FolhaPonto> {
  late final Ponto _p = widget.ponto?.copia() ?? () {
    final a = widget.novo!, l = a.lugar;
    return Ponto(a.nome, a.coord, a.web?.icone ?? ((l?.monumento ?? false) ? l!.icone : 8), morada: a.morada);
  }();
  late final _nome = TextEditingController(text: _p.nome), _nota = TextEditingController(text: _p.nota), _morada = TextEditingController(text: _p.morada);
  late int? _dia = widget.dia;

  /// O dia foi a app que o propôs, por passar perto.
  bool _proposto = false, _comecou = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    if (_dia != null || widget.ponto != null) return;
    final v = Casa.de(context).armazem.viagem(widget.viagem);
    if (v == null) return;
    _dia = diaMaisPerto(v, _p.coord);
    _proposto = _dia != null;
  }

  @override
  void dispose() {
    largar([_nome, _nota, _morada]);
    super.dispose();
  }

  void _guardar(Casa casa, Viagem v) {
    _p
      ..nome = _nome.text.trim().isEmpty ? _p.nome : _nome.text.trim()
      ..nota = _nota.text.trim()
      ..morada = _morada.text.trim();
    final dia = _dia, fora = widget.fora;
    Lugarzinho? x;
    final anular = casa.armazem.mudar(v, () {
      final i = v.pontos.indexWhere((p) => p.id == _p.id);
      if (dia != null && dia < v.dias.length) {
        x = ligarPonto(v, _p, dia: dia);
      } else {
        i < 0 ? v.pontos.add(_p) : v.pontos[i] = _p;
      }
      if (v.local.isEmpty || v.local == 'Destino por definir') v.local = casa.cartas.lugares?.paisDe(_p.coord) ?? v.local;
    });
    Navigator.pop(context);
    if (fora.mounted) avisar(fora, x != null ? '${_p.nome} entrou ${ondeEntrou(v, x!)}' : widget.ponto == null ? '${_p.nome}, sem dia marcado' : 'Sítio guardado', anular: anular);
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.viagem), t = context.tons;
        if (v == null) return const SizedBox();
        final usados = iconesMaisUsados(casa.armazem.viagens);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Campo('Nome', _nome),
          Text('Dia', style: context.italico),
          const SizedBox(height: 6),
          EscolhaDeDia(v, _dia, (i) => setState(() {
                _dia = i;
                _proposto = false;
              }), marcado: true),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 14),
            child: Text(
                _dia == null
                    ? 'Fica à parte, sem se ligar ao trajeto.'
                    : _proposto
                        ? 'É o dia que passa mais perto. Entra no trajeto sem dar voltas.'
                        : 'Entra no trajeto onde obriga a andar menos.',
                style: context.nota.copyWith(fontSize: 15)),
          ),
          if (!v.memoria() && _dia == null) ...[
            Separadores(const [(false, 'A ver'), (true, 'Se der tempo')], _p.opcional, (b) => setState(() => _p.opcional = b)),
            const SizedBox(height: 14),
          ],
          Row(children: [
            SeloPonto(_p.icone, favorito: _p.favorito),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Ligacao(iconesPontos[_p.icone].nome, () async {
                  final i = await escolherIcone(context, _p.icone);
                  if (i != null && mounted) setState(() => _p.icone = i < 0 ? 8 : i);
                }, corpo: 16),
              ),
            ),
            Ligacao('Favorito', () => setState(() => _p.favorito = !_p.favorito), icone: Tracos.coracao, cheio: _p.favorito, cor: _p.favorito ? t.favorito : null, corpo: 16),
          ]),
          if (usados.isNotEmpty) ...[
            const SizedBox(height: 10),
            GrelhaDeIcones(usados, _p.icone, (i) => setState(() => _p.icone = i)),
          ],
          const SizedBox(height: 16),
          Campo('Nota', _nota, linhas: 2, dica: 'Opcional'),
          Campo('Morada', _morada, dica: 'Opcional'),
          Align(
            alignment: Alignment.centerLeft,
            child: Ligacao('Mudar no mapa', () async {
              final a = await escolherNoMapa(context, _p.nome, onde: _p.coord, icone: _p.icone);
              if (a != null && mounted) setState(() => _p.coord = a.coord);
            }, icone: Tracos.pino, corpo: 16),
          ),
          const SizedBox(height: 10),
          Botao('Guardar', () => _guardar(casa, v), cheio: true),
        ]);
      });
}

/// Ícones de sítios, cinco por linha.
class GrelhaDeIcones extends StatelessWidget {
  const GrelhaDeIcones(this.l, this.atual, this.aoTocar, {super.key});
  final List<int> l;
  final int atual;
  final ValueChanged<int> aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    Widget um(int i) {
      final on = atual == i, cor = on ? t.destaque : t.tinta;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => aoTocar(i),
          child: Container(
            height: 68,
            decoration: BoxDecoration(
                border: on
                    ? Border.all(color: t.destaque, width: 1.4)
                    : Border(right: BorderSide(color: t.linha), bottom: BorderSide(color: t.linha))),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconePonto(i, cor: cor),
              const SizedBox(height: 4),
              FittedBox(child: Text(iconesPontos[i].nome, style: TextStyle(fontSize: 14, height: 1.1, color: cor))),
            ]),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: t.linha), left: BorderSide(color: t.linha))),
      child: Column(children: [
        for (var k = 0; k < l.length; k += 5)
          Row(children: [
            for (var i = k; i < k + 5; i++) Expanded(child: i < l.length ? um(l[i]) : const SizedBox(height: 68)),
          ]),
      ]),
    );
  }
}
