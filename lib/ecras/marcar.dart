import 'package:flutter/material.dart';

import '../dados/marcar.dart';
import '../dados/lar.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/pontos.dart';
import '../mapa/geo.dart';
import '../mapa/vista_mapa.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/gps.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'ficheiros.dart';

/// "Onde estou" e, quando já se sabe, "Marcar aqui".
class BotoesGps extends StatefulWidget {
  const BotoesGps(this.mapa, {super.key, this.viagem, this.topo = 0, this.aoUsar});
  final GlobalKey<EstadoMapa> mapa;
  final String? viagem;
  final double topo;

  /// Em vez de marcar numa viagem, entrega a posição.
  final ValueChanged<Coord>? aoUsar;

  @override
  State<BotoesGps> createState() => _BotoesGpsState();
}

class _BotoesGpsState extends State<BotoesGps> {
  bool _centrar = false;

  @override
  void initState() {
    super.initState();
    Gps.eu.addListener(_mudou);
  }

  @override
  void dispose() {
    Gps.eu.removeListener(_mudou);
    // Só depois de o ecrã sair, para não mexer em quem ainda está a fechar.
    Future<void>.microtask(Aparelho.desligarGps);
    super.dispose();
  }

  void _mudou() {
    if (!mounted) return;
    setState(() {});
    final p = Gps.eu.posicao;
    if (_centrar && p != null) {
      _centrar = false;
      widget.mapa.currentState?.enquadrar([p.coord], perto: true);
    }
  }

  Future<void> _onde() async {
    final p = Gps.eu.posicao;
    if (p != null) {
      widget.mapa.currentState?.enquadrar([p.coord], perto: true);
      return;
    }
    _centrar = true;
    await Aparelho.ligarGps();
    if (mounted) _avisarGps(context);
  }

  static void _avisarGps(BuildContext context) {
    if (Gps.eu.estado == EstadoGps.recusado) {
      avisar(context, 'Sem autorização, a app não sabe onde estás.',
          acao: 'Definições', anular: () => Aparelho.definicoes('app'));
    } else if (Gps.eu.estado == EstadoGps.semServico) {
      avisar(context, 'A localização do telemóvel está desligada.', acao: 'Ligar', anular: () => Aparelho.definicoes('gps'));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Um computador não sabe onde está.
    if (Aparelho.pc) return const SizedBox();
    final e = Gps.eu.estado, p = Gps.eu.posicao;
    return Positioned(
      right: 14,
      top: widget.topo,
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        BotaoIcone(
            Tracos.mira,
            p == null ? 'Onde estou' : 'Voltar a onde estou',
            e == EstadoGps.procura ? null : _onde,
            noMapa: true,
            texto: e == EstadoGps.procura
                ? 'A procurar…'
                : p == null
                    ? null
                    : '± ${p.erro.round()} m'),
        if (p != null) ...[
          const SizedBox(height: 6),
          widget.aoUsar == null
              ? BotaoIcone(Tracos.pino, 'Marcar aqui', () => marcarAqui(context, p, widget.viagem), noMapa: true, texto: 'Marcar aqui')
              : BotaoIcone(Tracos.pino, 'Usar a minha posição', () => widget.aoUsar!(p.coord), noMapa: true, texto: 'É aqui'),
        ],
      ]),
    );
  }
}

/// Na viagem a decorrer: acha a posição e abre logo a folha para marcar.
Future<void> marcarPelaPosicao(BuildContext context, Viagem v) async {
  final p = await ondeEstou(context);
  if (p != null && context.mounted) await marcarAqui(context, p, v.id);
}

/// A posição do telemóvel, uma só vez. Explica à pessoa quando não consegue.
Future<Posicao?> ondeEstou(BuildContext context) async {
  try {
    await Aparelho.ligarGps();
    if (!context.mounted) return null;
    if (Gps.eu.estado == EstadoGps.recusado || Gps.eu.estado == EstadoGps.semServico) {
      _BotoesGpsState._avisarGps(context);
      return null;
    }
    final p = await comEspera(context, 'À procura da tua posição…', () async {
      // Serve logo uma leitura boa. Uma fraca só ao fim de seis segundos.
      for (var i = 0; i < 100; i++) {
        final p = Gps.eu.posicao, recente = p != null && DateTime.now().difference(p.hora).inSeconds < 90;
        if (recente && (p.erro < 40 || i > 24)) return p;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      return Gps.eu.posicao;
    });
    if (p == null && context.mounted) avisar(context, 'Sem sinal. Experimenta ao ar livre ou marca no mapa.');
    return p;
  } finally {
    await Aparelho.desligarGps();
  }
}

Future<void> marcarAqui(BuildContext context, Posicao p, String? viagem) =>
    abrirFolha<void>(context, 'Marcar aqui', (_) => _FolhaMarcar(context, p, viagem));

class _FolhaMarcar extends StatefulWidget {
  const _FolhaMarcar(this.fora, this.p, this.viagem);
  final BuildContext fora;
  final Posicao p;
  final String? viagem;

  @override
  State<_FolhaMarcar> createState() => _FolhaMarcarState();
}

class _FolhaMarcarState extends State<_FolhaMarcar> {
  final _nome = TextEditingController(), _nota = TextEditingController();
  bool _outras = false, _paragem = false, _comecou = false, _favorito = false;
  int _icone = 8;

  /// Nulo quer dizer uma viagem nova, a começar hoje.
  String? _viagem;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    final casa = Casa.de(context);
    final (nome, icone) = sitioAqui(widget.p.coord, casa.cartas.lugares);
    _nome.text = nome;
    _icone = icone;
    _viagem = widget.viagem ?? viagemDeHoje(casa.armazem.viagens, DateTime.now())?.id;
    final v = _viagem == null ? null : casa.armazem.viagem(_viagem!);
    // Durante a viagem, o mais natural é guardar por onde se passou.
    _paragem = v != null && aDecorrer(v);
    _outras = !_paragem;
  }

  @override
  void dispose() {
    _nome.dispose();
    _nota.dispose();
    super.dispose();
  }

  void _guardar() {
    final casa = Casa.de(context), a = casa.armazem, agora = DateTime.now(), c = widget.p.coord;
    final nome = _nome.text.trim().isEmpty ? sitioAqui(c, casa.cartas.lugares).$1 : _nome.text.trim();
    final ja = _viagem == null ? null : a.viagem(_viagem!);
    final v = ja ??
        Viagem('Viagem de ${agora.day} de ${mes(agora)}', DateTime(agora.year, agora.month, agora.day), [Dia()],
            local: casa.cartas.lugares?.paisDe(c) ?? '', centro: c);
    final hora = '${agora.hour.toString().padLeft(2, '0')}:${agora.minute.toString().padLeft(2, '0')}';
    final anular = a.mudar(v, () {
      if (_paragem) {
        final hoje = viagemDeHoje([v], agora) != null;
        juntarAoDia(v, diaMaisProximo(v, agora), Paragem(nome, c, hora: hoje ? hora : '', texto: _nota.text.trim()));
      } else {
        v.pontos.add(Ponto(nome, c, _icone, favorito: _favorito, nota: [_nota.text.trim(), 'Marcado a ${dataLonga(agora)}, às $hora'].where((s) => s.isNotEmpty).join('\n')));
      }
    });
    Navigator.pop(context);
    if (widget.fora.mounted) avisar(widget.fora, '$nome em ${v.nome}', anular: anular);
  }

  @override
  Widget build(BuildContext context) {
    final a = Casa.de(context).armazem, agora = DateTime.now(), t = context.tons;
    final l = [...a.viagens]..sort((x, y) => _distancia(x, agora).compareTo(_distancia(y, agora)));
    final v = _viagem == null ? null : a.viagem(_viagem!), dia = v == null ? 0 : diaMaisProximo(v, agora);
    Widget linha(String nome, String nota, bool on, VoidCallback f) => Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: f,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
              decoration: BoxDecoration(
                  border: Border(
                      left: BorderSide(color: on ? t.destaque : const Color(0x00000000), width: 2.5),
                      bottom: BorderSide(color: t.linha))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.nome),
                Text(nota, style: context.italico.copyWith(fontSize: 15)),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Separadores(const [(true, 'No dia'), (false, 'Sem dia')], _paragem, (b) => setState(() => _paragem = b)),
      const SizedBox(height: 16),
      Campo('Nome', _nome),
      Campo('Nota', _nota, linhas: 2, dica: 'Opcional'),
      Row(children: [
        Expanded(
            child: Text('Margem de erro: ${widget.p.erro.round()} metros', style: context.italico.copyWith(fontSize: 15))),
        if (!_paragem)
          Ligacao('Favorito', () => setState(() => _favorito = !_favorito),
              icone: Tracos.coracao, cheio: _favorito, cor: _favorito ? t.favorito : null),
      ]),
      if (!_outras && v != null)
        Row(children: [
          Expanded(child: Text('Em ${v.nome}, dia ${dia + 1}', style: context.nome)),
          Ligacao('Mudar', () => setState(() => _outras = true)),
        ])
      else ...[
      const Seccao('Em que viagem'),
      for (final x in l.take(4).followedBy([if (v != null && !l.take(4).contains(v)) v]))
        linha(x.nome, periodo(x), x.id == _viagem, () => setState(() => _viagem = x.id)),
      linha('Viagem nova', 'Começa hoje', _viagem == null, () => setState(() => _viagem = null)),
      ],
      const SizedBox(height: 12),
      if (_paragem && v != null) ...[
        Text(
            v.semDatas
                ? 'Junta-se ao fim do percurso.'
                : viagemDeHoje([v], agora) != null
                    ? 'Junta-se ao dia de hoje.'
                    : 'Hoje não faz parte desta viagem. Fica em ${nomeDoDia(v, dia)}.',
            style: context.nota),
        const SizedBox(height: 12),
      ],
      Botao('Guardar', _guardar, cheio: true),
    ]);
  }

  static int _distancia(Viagem v, DateTime h) {
    final a = v.data(0), b = v.data(v.dias.length - 1);
    return h.isBefore(a) ? a.difference(h).inDays : h.isAfter(b) ? h.difference(b).inDays : -1;
  }
}
