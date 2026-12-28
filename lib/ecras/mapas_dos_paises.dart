import 'package:flutter/material.dart';

import '../dados/mapa_impresso.dart' show paisPerto;
import '../dados/modelos.dart';
import '../dados/paises.dart';
import '../dados/texto.dart';
import '../mapa/cartografia.dart';
import '../mapa/chao.dart';
import '../mapa/cidades.dart' show SemRede;
import '../mapa/geo.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'ruas.dart';

/// Um país por onde passam as viagens, com os sítios de cada uma.
class PaisDasViagens {
  PaisDasViagens(this.codigo, this.nome);
  final String codigo, nome;
  final percursos = <List<Coord>>[];
  Iterable<Coord> get sitios => percursos.expand((l) => l);
}

/// Os países das viagens, por ordem alfabética.
List<PaisDasViagens> paisesDe(Cartografia c, Iterable<Viagem> viagens) {
  final o = <String, PaisDasViagens>{};
  if (c.base == null) return const [];
  for (final v in viagens) {
    if (v.exemplo) continue;
    final dela = <String, List<Coord>>{};
    for (final p in v.paragens) {
      final n = paisPerto(c.base, p.coord);
      if (paises[n] != null) (dela[n] ??= []).add(p.coord);
    }
    dela.forEach((n, l) => (o[n] ??= PaisDasViagens(n, paises[n]!)).percursos.add(l));
  }
  return o.values.toList()..sort((a, b) => simplificar(a.nome).compareTo(simplificar(b.nome)));
}

/// Ruas de qualquer sítio enquanto há internet.
class SeccaoDaNet extends StatelessWidget {
  const SeccaoDaNet(this.chao, {super.key});
  final Chao chao;

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), d = casa.definicoes;
    return ListenableBuilder(
        listenable: chao,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              const Seccao('Com internet'),
              Interruptor('Ver ruas em qualquer sítio', 'Vêm só as do que estás a ver${chao.visto > 0 ? '. As que já viste ocupam ${emMB(chao.visto)}, até 300 MB' : ''}', d.ruasDaNet,
                  (b) => casa.aoMudar(d.com(ruasDaNet: b))),
              if (d.ruasDaNet && !Aparelho.pc)
                Interruptor('Usar também dados móveis', d.dadosMoveis ? 'Pode gastar dados do teu tarifário' : 'Só por Wi-Fi', d.dadosMoveis, (b) => casa.aoMudar(d.com(dadosMoveis: b))),
            ]));
  }
}

/// Os países das viagens, para ter sem internet.
class SeccaoDosPaises extends StatelessWidget {
  const SeccaoDosPaises(this.chao, {super.key});
  final Chao chao;

  @override
  Widget build(BuildContext context) {
    final casa = Casa.de(context), t = context.tons, l = paisesDe(casa.cartas, casa.armazem.viagens);
    return ListenableBuilder(
        listenable: chao,
        builder: (context, _) {
          final x = chao.emCurso;
          // Um país guardado continua na lista, mesmo que a viagem já não exista.
          final nomes = {for (final p in l) p.codigo: p.nome, for (final p in chao.paises) p.id: p.nome};
          if (nomes.isEmpty) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const Seccao('Países sem internet'),
            const SizedBox(height: 10),
            Text('Estradas, rios, matas, costa e localidades. As ruas pequenas não entram.', style: context.nota),
            const SizedBox(height: 6),
            for (final e in nomes.entries)
              () {
                final g = chao.paises.where((p) => p.id == e.key).firstOrNull, agora = x != null && g != null && x.$1 == g.nome;
                final doPais = l.where((p) => p.codigo == e.key).firstOrNull;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: x != null ? null : () => folhaDoPais(context, chao, e.key, e.value, doPais),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
                    child: agora
                        ? ADescarregar(chao)
                        : Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(e.value, style: context.nome),
                                if (g != null)
                                  Text('${!g.feito ? 'Ficou a meio, ' : g.zona ? 'A zona das viagens, ' : ''}${emMB(g.bytes)}', style: context.nota.copyWith(fontSize: 15, height: 1.2)),
                              ]),
                            ),
                            Text(g == null ? 'Descarregar' : g.feito ? 'Guardado' : 'Acabar', style: context.italico.copyWith(color: g != null && g.feito ? t.suave : t.destaque)),
                          ]),
                  ),
                );
              }(),
          ]);
        });
  }
}

/// O que falta de um país, com a maneira de parar.
class ADescarregar extends StatelessWidget {
  const ADescarregar(this.chao, {super.key});
  final Chao chao;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: chao,
      builder: (context, _) {
        final x = chao.emCurso;
        if (x == null) return const SizedBox();
        final (nome, n, total) = x;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: Text('$nome, ${total == 0 ? 0 : n * 100 ~/ total}%', style: context.nome)),
            Ligacao('Parar', chao.parar),
          ]),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: total == 0 ? null : n / total, minHeight: 2, color: context.tons.destaque, backgroundColor: context.tons.linha),
        ]);
      });
}

Future<void> folhaDoPais(BuildContext context, Chao chao, String codigo, String nome, PaisDasViagens? p) =>
    abrirFolha<void>(context, nome, (_) => _FolhaDoPais(context, chao, codigo, nome, p));

/// Depois de guardar as ruas de uma viagem: o resto do país também?
Future<void> oferecerPais(BuildContext context, Viagem v) async {
  final casa = Casa.de(context), chao = casa.cartas.chao;
  if (chao == null || chao.emCurso != null) return;
  final l = [for (final p in paisesDe(casa.cartas, [v])) if (!chao.paises.any((g) => g.id == p.codigo)) p];
  if (l.isEmpty) return;
  // Com os sítios das outras viagens ao mesmo país, para ficar tudo de uma vez.
  final p = paisesDe(casa.cartas, casa.armazem.viagens).where((x) => x.codigo == l.first.codigo).firstOrNull ?? l.first;
  await folhaDoPais(context, chao, p.codigo, p.nome, p);
}

class _FolhaDoPais extends StatefulWidget {
  const _FolhaDoPais(this.fora, this.chao, this.codigo, this.nome, this.p);
  final BuildContext fora;
  final Chao chao;
  final String codigo, nome;
  final PaisDasViagens? p;

  @override
  State<_FolhaDoPais> createState() => _FolhaDoPaisState();
}

class _FolhaDoPaisState extends State<_FolhaDoPais> {
  Set<(int, int)> _todo = const {}, _zona = const {};
  int? _pesoTodo, _pesoZona;
  bool _pronto = false, _semRede = false, _apagar = false;
  PaisGuardado? get _g => widget.chao.paises.where((p) => p.id == widget.codigo).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ve());
  }

  Future<void> _ve() async {
    final p = widget.p, formas = Casa.de(widget.fora).cartas.base?.paises[widget.codigo];
    if (p != null) {
      _zona = Chao.quadrosDaZona(p.percursos);
      if (formas != null) _todo = Chao.quadrosDoPais(formas, p.sitios);
    } else if (_g case final g?) {
      g.zona ? _zona = g.quadros : _todo = g.quadros;
    }
    setState(() {
      _pronto = true;
      _semRede = false;
    });
    try {
      final z = _zona.isEmpty ? 0 : await widget.chao.medir(_zona);
      if (mounted) setState(() => _pesoZona = z);
      if (_cabe) {
        final t = await widget.chao.medir(_todo);
        if (mounted) setState(() => _pesoTodo = t);
      }
    } on SemRede {
      if (mounted) setState(() => _semRede = true);
    } catch (e) {
      debugPrint('[PINSTALGIA_CHAO] medir: $e');
    }
  }

  bool get _cabe => _todo.isNotEmpty && _todo.length <= Chao.maximo;

  Future<void> _descarrega(bool zona) async {
    final fora = widget.fora, g = PaisGuardado(widget.codigo, widget.nome, {...zona ? _zona : _todo}, zona: zona);
    Navigator.pop(context);
    try {
      final bem = await widget.chao.descarregar(g);
      if (fora.mounted) avisar(fora, bem ? 'Mapa de ${widget.nome} guardado' : 'Parado. O que já veio ficou guardado.');
    } on SemRede {
      if (fora.mounted) avisar(fora, 'A ligação falhou. O que já veio ficou guardado.');
    } catch (_) {
      if (fora.mounted) avisar(fora, 'Não foi possível descarregar tudo. O que já veio ficou guardado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    String peso(int? n) => n == null ? (_semRede ? '' : 'A medir…') : n == 0 ? 'Já tens tudo' : 'Descarrega cerca de ${emMB(n)}';
    bool falta(Set<(int, int)> q) => g == null || !g.feito || !q.every(g.quadros.contains);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Para veres estradas, rios, matas, costa e localidades sem internet. As ruas pequenas só aparecem nas cidades das viagens.', style: context.nota),
      const SizedBox(height: 16),
      if (g != null) ...[
        Text('${!g.feito ? 'Ficou a meio. ' : ''}Ocupa ${emMB(g.bytes)} no ${Aparelho.nome}.', style: context.corpo),
        const SizedBox(height: 14),
      ],
      if (!_pronto)
        Text('A preparar…', style: context.italico)
      else ...[
        if (_cabe && falta(_todo)) ...[
          Botao(g != null && !g.feito && !g.zona ? 'Acabar o país inteiro' : 'País inteiro', _semRede || _pesoTodo == null ? null : () => _descarrega(false), cheio: true),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 14), child: Text(peso(_pesoTodo), style: context.italico)),
        ],
        if (_zona.isNotEmpty && falta(_zona) && !(g != null && !g.zona)) ...[
          Botao('Só a zona das viagens', _semRede || _pesoZona == null ? null : () => _descarrega(true), cheio: !_cabe),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 14), child: Text(peso(_pesoZona), style: context.italico)),
        ],
        if (!_cabe && _todo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('Este país é grande demais para trazer inteiro.', style: context.nota)),
        if (_semRede) ...[
          Text('Sem internet não dá para descarregar.', style: context.italico.copyWith(color: context.tons.perigo)),
          Align(alignment: Alignment.centerLeft, child: Ligacao('Tentar outra vez', _ve)),
          const SizedBox(height: 8),
        ],
      ],
      if (g != null)
        if (_apagar) ...[
          Text('Apagar o mapa de ${widget.nome}?', style: context.nota),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Botao('Não', () => setState(() => _apagar = false))),
            const SizedBox(width: 12),
            Expanded(
                child: Botao('Apagar', () {
              Navigator.pop(context);
              widget.chao.apagarPais(widget.codigo);
            }, perigo: true)),
          ]),
        ] else
          Botao('Apagar este mapa', () => setState(() => _apagar = true), perigo: true),
    ]);
  }
}
