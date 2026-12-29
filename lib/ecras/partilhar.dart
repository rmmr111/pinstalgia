import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../dados/lar.dart' show marcarCasa;
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/viagem_partilhada.dart';
import '../dados/resumo.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/escolha_cor.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'ficheiros.dart' show comEspera;
import 'folhas.dart' show avisarNaFolha, escolherData;
import 'ruas.dart' show Interruptor, emMB;

/// Manda uma viagem a outra pessoa, num ficheiro que a Pinstalgia dela abre.
Future<void> partilharViagem(BuildContext context, Viagem v) => abrirFolha<void>(context, 'Partilhar viagem', (_) => _FolhaPartilhar(context, v));

class _FolhaPartilhar extends StatefulWidget {
  const _FolhaPartilhar(this.fora, this.v);

  /// O ecrã por baixo, que continua aberto depois de a folha fechar.
  final BuildContext fora;
  final Viagem v;

  @override
  State<_FolhaPartilhar> createState() => _FolhaPartilharState();
}

class _FolhaPartilharState extends State<_FolhaPartilhar> {
  late final _nome = TextEditingController(text: Casa.de(widget.fora).definicoes.nome);
  Leva _leva = Leva.plano;
  late final _quem = TextEditingController(text: widget.v.quem);
  bool _alojamentos = false, _partida = false;

  /// As fotos que existem e quanto ocupam, com e sem as da partida.
  final _pesos = <bool, (int, int)>{};

  Viagem get _v => widget.v;
  bool get _solo => _v.com == Companhia.solo;
  String get _nomes => _solo ? '' : limpo(_quem.text, 200);

  @override
  void initState() {
    super.initState();
    _pesa();
  }

  Future<void> _pesa() async {
    final a = Casa.de(widget.fora).armazem;
    for (final b in [false, true]) {
      final l = await fotosDaPartilha(_v, a, partida: b);
      var n = 0;
      for (final f in l) {
        n += await a.ficheiroDaFoto(f).length().catchError((_) => 0);
      }
      if (!mounted) return;
      setState(() => _pesos[b] = (l.length, n));
    }
  }

  @override
  void dispose() {
    _nome.dispose();
    _quem.dispose();
    super.dispose();
  }

  int get _peso {
    final j = jsonEncode(dadosDaPartilha(_v, leva: _leva == Leva.fotos ? Leva.diario : _leva, alojamentos: _alojamentos, partida: _partida, quem: _nomes));
    return gzip.encode(utf8.encode(j)).length + 400 + (_leva == Leva.fotos ? _pesos[_partida]?.$2 ?? 0 : 0);
  }

  Future<void> _enviar() async {
    final fora = widget.fora, casa = Casa.de(fora), a = casa.armazem, de = limpo(_nome.text), v = a.viagem(_v.id) ?? _v;
    final leva = _leva, alojamentos = _alojamentos, partida = _partida, quem = _nomes;
    Navigator.pop(context);
    if (de != casa.definicoes.nome) casa.aoMudar(casa.definicoes.com(nome: de));
    // Escritos aqui pela primeira vez, ficam na viagem. Se já lá havia nomes, o que se muda aqui vale só para este envio.
    if (quem.isNotEmpty && v.quem.isEmpty) a.mudar(v, () => v.quem = quem);
    try {
      final raiz = Directory((await Aparelho.temporario('partilha')).path);
      await _limpa(raiz);
      final pasta = await Directory('${raiz.path}/${DateTime.now().millisecondsSinceEpoch}').create(recursive: true);
      final nome = nomeDaPartilha(v), f = File('${pasta.path}/$nome');
      if (!fora.mounted) return;
      await comEspera(fora, 'A preparar a viagem…', () async {
        await a.esperar();
        try {
          await escreverPartilha(f, a, v, leva: leva, de: de, alojamentos: alojamentos, partida: partida, quem: quem, aoAndar: (n, t) => Aparelho.progresso.value = (n, t));
        } finally {
          Aparelho.progresso.value = null;
        }
      });
      if (Aparelho.pc) {
        final uri = await Aparelho.guardar(f, nome, tipoDaPartilha);
        await pasta.delete(recursive: true);
        if (fora.mounted) avisar(fora, uri == null ? 'Ficheiro não guardado' : 'Guardado. Envia-o como quiseres');
      } else {
        await Aparelho.partilhar(f, nome, tipoDaPartilha, '${v.nome}, uma viagem para abrir na Pinstalgia: https://rmmr111.github.io/pinstalgia/');
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_PARTILHAR] $e');
      if (fora.mounted) avisar(fora, 'Não foi possível preparar a viagem');
    }
  }

  /// O que se enviou há mais de um dia. O de hoje pode ainda ir a caminho.
  static Future<void> _limpa(Directory raiz) async {
    if (!await raiz.exists()) return;
    final ontem = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    await for (final d in raiz.list()) {
      final n = int.tryParse(d.uri.pathSegments.lastWhere((s) => s.isNotEmpty));
      if (n == null || n < ontem) await d.delete(recursive: true).catchError((_) => d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mem = _v.memoria(), fotos = _pesos[_partida]?.$1 ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Opcao('Só o plano', _leva == Leva.plano, () => setState(() => _leva = Leva.plano), nota: 'Dias, sítios, horas e percurso'),
      Opcao(mem ? 'Com o diário' : 'Com as notas', _leva == Leva.diario, () => setState(() => _leva = Leva.diario),
          nota: mem ? 'Mais as notas e a pontuação' : 'Mais o que escreveste em cada sítio'),
      if (fotos > 0) Opcao('Com fotografias', _leva == Leva.fotos, () => setState(() => _leva = Leva.fotos), nota: 'Tudo, com ${conta(fotos, 'fotografia', 'fotografias')}'),
      const SizedBox(height: 14),
      Campo('O teu nome', _nome, dica: 'Opcional, para saberem de quem veio'),
      if (!_solo) Campo(mem ? 'Viajou contigo' : 'Vai contigo', _quem, dica: 'Opcional, por exemplo Marta e João'),
      if (_v.alojamentos.isNotEmpty || _temPartida) ...[
        const Seccao('Incluir também'),
        if (_v.alojamentos.isNotEmpty) Interruptor('Alojamentos', 'Onde se dorme, com a morada', _alojamentos, (b) => setState(() => _alojamentos = b)),
        if (_temPartida) Interruptor('Partida e regresso', 'Pode mostrar onde vives', _partida, (b) => setState(() => _partida = b)),
      ],
      const SizedBox(height: 18),
      Botao('${Aparelho.pc ? 'Guardar ficheiro' : 'Enviar'}, cerca de ${emMB(_peso)}', _enviar, cheio: true),
      const SizedBox(height: 10),
      Text('Quem recebe fica com uma cópia só sua. As fotografias vão sem o local e a hora que trazem escondidos.', style: context.nota.copyWith(fontSize: 15)),
    ]);
  }

  /// Há casa ou partida para mostrar.
  late final bool _temPartida = temPartida(_v);
}

/// Mostra uma viagem que chegou, antes de a guardar. Apaga o ficheiro no fim.
Future<void> verPartilhada(BuildContext context, Partilhada p, {bool naFolha = false}) async {
  final casa = Casa.de(context);
  try {
    if (naFolha) {
      await avisarNaFolha(context, 'Esse ficheiro é uma viagem que te enviaram. Na página de entrada, abre o menu e escolhe “Abrir viagem recebida”.');
      return;
    }
    final v = await abrirEcra<Viagem>(context, _EcraRecebida(p));
    if (v == null || !context.mounted) return;
    final anular = casa.armazem.mudar(v, () {});
    avisar(context, v.memoria() ? 'Guardada nas memórias' : 'Guardada nos planos', anular: anular);
  } finally {
    if (await p.ficheiro.exists()) await p.ficheiro.delete();
  }
}

class _EcraRecebida extends StatefulWidget {
  const _EcraRecebida(this.p);
  final Partilhada p;

  @override
  State<_EcraRecebida> createState() => _EcraRecebidaState();
}

class _EcraRecebidaState extends State<_EcraRecebida> {
  bool _fui = false, _ocupado = false;
  late DateTime _inicio = proximaVez(widget.p.amostra.inicio);

  Future<void> _guarda() async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    final a = Casa.de(context).armazem;
    try {
      final v = await comEspera(context, 'A guardar…', () async {
        try {
          return await widget.p.guardar(a, fui: _fui, inicio: _inicio, aoAndar: (n, t) => Aparelho.progresso.value = (n, t));
        } finally {
          Aparelho.progresso.value = null;
        }
      });
      if (mounted) Navigator.pop(context, v);
    } catch (e) {
      debugPrint('[PINSTALGIA_RECEBER] $e');
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisar(context, 'Não consegui guardar esta viagem. Pode faltar espaço, ou o ficheiro chegou incompleto.');
    }
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        // Só o caminho e o que é passagem. A casa de quem recebe não tem nada a ver com isto.
        // Com a app acabada de abrir, o mapa ainda está a chegar.
        marcarCasa(widget.p.amostra, null, casa.cartas.lugares);
        return ComCor(widget.p.amostra, Builder(builder: _corpo));
      });

  Widget _corpo(BuildContext context) {
    final p = widget.p, v = p.amostra, casa = Casa.de(context), t = context.tons, l = casa.cartas.lugares, passou = v.passou();
    final sitios = v.dias.fold(0, (n, d) => n + sitiosDoDia(d, l));
    final partes = [
      conta(v.dias.length, 'dia', 'dias'),
      if (sitios > 0) conta(sitios, 'sítio', 'sítios'),
      if (p.fotos > 0) conta(p.fotos, 'fotografia', 'fotografias'),
      if (p.temDiario) p.leva == Leva.plano || !passou ? 'notas' : 'o diário',
      if (v.alojamentos.isNotEmpty) conta(v.alojamentos.length, 'alojamento', 'alojamentos'),
    ];
    final cabeca = Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 22, 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 16), child: BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.de.isEmpty ? 'Uma viagem partilhada contigo' : '${p.de} partilhou contigo', style: context.italico.copyWith(fontSize: 18, color: t.destaque)),
            Text(v.nome, style: context.titulo(32)),
            const SizedBox(height: 3),
            Text([casa.cartas.ondeFoi(v), periodo(v)].where((s) => s.isNotEmpty).join(', '), style: context.italico.copyWith(fontSize: 17)),
          ]),
        ),
      ]),
    );
    final opcoes = ListView(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(22, 14, 22, 14), children: [
      if (v.companhia.isNotEmpty) Text(v.companhia, style: context.italico.copyWith(fontSize: 17)),
      Text(partes.length == 1 ? partes.first : '${partes.sublist(0, partes.length - 1).join(', ')} e ${partes.last}', style: context.corpo),
      const SizedBox(height: 8),
      const Seccao('Esta viagem é'),
      Opcao('Uma ideia para mim', !_fui, () => setState(() => _fui = false), nota: 'Fica nos planos, com datas novas'),
      Opcao('Também fui', _fui, () => setState(() => _fui = true), nota: 'Fica nas memórias e conta como visitada'),
      if (!_fui)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: t.linha), bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Começa a', style: context.corpo),
                Text(dataLonga(_inicio), style: context.italico),
              ]),
            ),
            Ligacao('Mudar', () async {
              final d = await escolherData(context, _inicio);
              if (d != null && mounted) setState(() => _inicio = d);
            }, corpo: 17),
          ]),
        ),
    ]);
    final botao = Padding(padding: const EdgeInsets.fromLTRB(22, 6, 22, 18), child: Botao('Guardar nas minhas viagens', _ocupado ? null : _guarda, cheio: true));
    final mapa = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: t.tinta))),
      child: CapaMapa(v, margem: 40),
    );
    return Scaffold(
      backgroundColor: t.papel,
      body: SafeArea(
        child: LayoutBuilder(
                builder: (c, q) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        child: ListView(padding: EdgeInsets.zero, children: [
                          cabeca,
                          SizedBox(height: (q.maxHeight * .29).clamp(150, 300), child: mapa),
                          opcoes,
                        ]),
                      ),
                      botao,
                    ])),
      ),
    );
  }
}
