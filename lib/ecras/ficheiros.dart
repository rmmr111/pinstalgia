import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../dados/copia.dart';
import '../dados/copia_automatica.dart';
import '../dados/esboco.dart';
import '../dados/fotos_por_dia.dart';
import '../dados/linha_do_tempo.dart' show Momento;
import '../dados/mapas.dart';
import '../dados/modelos.dart';
import '../dados/opcoes_da_foto.dart';
import '../dados/palavras.dart';
import '../dados/viagem_partilhada.dart';
import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'album.dart';
import 'arrumar.dart';
import 'folhas.dart';
import 'partilhar.dart';
import 'reconhecer.dart';
import 'galeria.dart';
import 'importar.dart';
import 'ruas.dart';
import 'viagem.dart';

/// Mostra uma mensagem enquanto o trabalho decorre.
Future<T> comEspera<T>(BuildContext context, String texto, Future<T> Function() f) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final rota = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: c.tons.papel,
        shape: const RoundedRectangleBorder(),
        content: ValueListenableBuilder(
          valueListenable: Aparelho.progresso,
          builder: (c, p, _) => Text(p == null ? texto : 'Foto ${p.$1} de ${p.$2}…', style: c.corpo),
        ),
      ),
    ),
  );
  nav.push(rota);
  try {
    return await f();
  } finally {
    if (rota.isActive) nav.removeRoute(rota);
  }
}

String _tamanho(int n) => n < 1000000
    ? '${(n / 1000).ceil()} KB'
    : '${(n / 1000000).toStringAsFixed(n < 10000000 ? 1 : 0).replaceAll('.', ',')} MB';

/// Cópia de uma viagem ou, a partir da entrada, de todas. Na entrada também se abrem ficheiros.
Future<void> folhaDeCopia(BuildContext context, List<Viagem> viagens, {bool abrir = false}) => abrirFolha<void>(
    context, abrir ? 'Cópias e ficheiros' : 'Cópia de segurança', (_) => _FolhaDeCopia(context, viagens, abrir));

class _FolhaDeCopia extends StatefulWidget {
  const _FolhaDeCopia(this.fora, this.viagens, this.abrir);

  /// O ecrã por baixo, que continua aberto depois de a folha fechar.
  final BuildContext fora;
  final List<Viagem> viagens;
  final bool abrir;

  @override
  State<_FolhaDeCopia> createState() => _FolhaDeCopiaState();
}

class _FolhaDeCopiaState extends State<_FolhaDeCopia> {
  /// Fotos já comprimidas, quantas são e quanto se poupou.
  (int, int, int)? _aComprimir;
  String _poupou = '';

  Future<void> _comprimir() async {
    final a = Casa.de(context).armazem, l = a.fotosAntigas.toList();
    var poupado = 0;
    setState(() => _aComprimir = (0, l.length, 0));
    for (final (i, f) in l.indexed) {
      try {
        final antes = a.ficheiroDaFoto(f), n = await antes.length();
        final b = await Aparelho.comprimir(antes);
        // Só vale a pena se se notar.
        if (b != null && b.length < n * .92) {
          await a.trocarFoto(f, b);
          poupado += n - b.length;
        }
      } catch (e) {
        debugPrint('[PINSTALGIA_FOTOS] comprimir $f: $e');
      }
      if (!mounted) break;
      setState(() => _aComprimir = (i + 1, l.length, poupado));
    }
    a.fotosTrocadas();
    debugPrint('[PINSTALGIA_FOTOS] comprimidas=${l.length} poupado=$poupado');
    if (!mounted) return;
    final peso = await tamanhoDasFotos(a, _viagens);
    if (mounted) {
      setState(() {
        _aComprimir = null;
        _peso = peso;
        _poupou = poupado == 0 ? 'As fotos já estavam tão leves quanto possível.' : 'Poupaste ${_tamanho(poupado)}.';
      });
    }
  }

  /// Lidas outra vez: comprimir troca os nomes das fotos.
  List<Viagem> get _viagens => [for (final v in widget.viagens) Casa.de(context).armazem.viagem(v.id) ?? v];

  late final bool _ha = widget.viagens.any((v) => v.fotos.isNotEmpty);
  late bool _fotos = _ha;
  int? _peso;
  bool _comecou = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    tamanhoDasFotos(Casa.de(context).armazem, widget.viagens).then((n) {
      if (mounted) setState(() => _peso = n);
    });
  }

  Future<void> _guardar() async {
    final fora = widget.fora, a = Casa.de(context).armazem, fotos = _fotos, viagens = _viagens, definicoes = widget.abrir ? Casa.de(context).definicoes.paraJson() : null;
    Navigator.pop(context);
    try {
      final f = await Aparelho.temporario('copia.zip');
      final faltam = await comEspera(fora, 'A juntar as viagens…', () async {
        await a.esperar();
        return escreverCopia(f, a, viagens, fotos: fotos, definicoes: definicoes);
      });
      final h = DateTime.now().toIso8601String().substring(0, 10);
      final nome = widget.abrir ? 'Pinstalgia' : nomeDeFicheiro(widget.viagens.first.nome);
      final uri = await Aparelho.guardar(f, '$nome - copia $h.zip', 'application/zip');
      if (await f.exists()) await f.delete();
      if (!fora.mounted) return;
      avisar(
          fora,
          uri == null
              ? 'Cópia não guardada'
              : faltam == 0
                  ? 'Cópia guardada'
                  : 'Cópia guardada. ${conta(faltam, 'foto já não estava', 'fotos já não estavam')} no ${Aparelho.nome}');
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] $e');
      if (fora.mounted) avisar(fora, 'Não foi possível guardar a cópia');
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.viagens.length, peso = _fotos ? _peso : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (n > 0) ...[
        Text(
            '${!widget.abrir ? 'Guarda esta viagem' : n == 1 ? 'Guarda a tua viagem' : 'Guarda as tuas $n viagens'} num ficheiro, para mudares de telemóvel ou recuperares mais tarde.',
            style: context.nota),
        const SizedBox(height: 10),
        if (_ha) Separadores(const [(true, 'Com fotos'), (false, 'Sem fotos')], _fotos, (b) => setState(() => _fotos = b)),
        const SizedBox(height: 16),
        Botao(peso == null || peso == 0 ? 'Guardar cópia' : 'Guardar cópia, ${_tamanho(peso)}', _guardar, cheio: true),
      ],
      if (widget.abrir && CopiaAutomatica.eu != null) _CopiaSozinha(widget.fora, CopiaAutomatica.eu!, _ha ? _peso : 0),
      if (widget.abrir && (_poupou.isNotEmpty || _aComprimir != null || !Aparelho.pc && Casa.de(context).armazem.fotosAntigas.isNotEmpty)) ...[
        const Seccao('Espaço'),
        const SizedBox(height: 10),
        if (_aComprimir case final x?) ...[
          Text('A comprimir ${x.$1} de ${conta(x.$2, 'foto', 'fotos')}…', style: context.italico),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: x.$2 == 0 ? null : x.$1 / x.$2, minHeight: 2, color: context.tons.destaque, backgroundColor: context.tons.linha),
        ] else if (_poupou.isNotEmpty)
          Text(_poupou, style: context.nota)
        else ...[
          Botao('Comprimir fotos antigas', _comprimir),
          const SizedBox(height: 8),
          Text('As novas já entram mais leves. Nas antigas perde-se um nada de qualidade.', style: context.nota.copyWith(fontSize: 15)),
        ],
      ],
      if (widget.abrir && Casa.de(context).armazem.arrumadas.isNotEmpty)
        Align(alignment: Alignment.centerLeft, child: Ligacao('Viagens arrumadas', () => folhaDasArrumadas(context), corpo: 16)),
      if (widget.abrir) ...[
        const SizedBox(height: 16),
        Botao('Abrir um ficheiro', () {
          Navigator.pop(context);
          abrirDeFora(widget.fora);
        }),
        const SizedBox(height: 10),
        Text('Aceita viagens que te enviaram, as cópias desta app e mapas em KML, KMZ, GPX, GeoJSON ou CSV. Junta ao que já tens, sem apagar nada.',
            style: context.italico.copyWith(fontSize: 15)),
      ],
    ]);
  }
}

/// A cópia que se faz sozinha, numa pasta escolhida uma vez.
class _CopiaSozinha extends StatelessWidget {
  const _CopiaSozinha(this.fora, this.c, this.peso);
  final BuildContext fora;
  final CopiaAutomatica c;

  /// Quanto ocupam as fotos, quando já se sabe.
  final int? peso;

  static String _quando(DateTime d) {
    final h = DateTime.now(), dias = DateTime(h.year, h.month, h.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final hora = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
    return dias == 0 ? 'hoje, às $hora' : dias == 1 ? 'ontem, às $hora' : 'a ${dataLonga(d)}';
  }

  Future<void> _escolhe(BuildContext context) async {
    try {
      final r = await Aparelho.escolherPasta();
      if (r == null) return;
      final antigas = await Aparelho.pastaDaCopia(r.$1).lista('').then((l) => l.keys.where((n) => n.endsWith('.json')).isNotEmpty);
      await c.ligar(r.$1, r.$2);
      if (antigas && fora.mounted) {
        final que = await escolherPalavra<bool>(fora, 'Esta pasta já tem uma cópia', const [
          ('Recuperar as viagens de lá', 'Junta às que já tens, sem apagar nada', true),
          ('Continuar só com as de agora', 'As cópias dos dias anteriores ficam na pasta', false),
        ]);
        if (que == true && fora.mounted) await _repoe();
      }
      await c.guardar();
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] pasta: $e');
      if (fora.mounted) avisar(fora, 'Não consegui usar essa pasta. Escolhe ou cria outra.');
    }
  }

  /// Escolhe o dia e junta o que lá está ao que já se tem.
  Future<void> _repoe() async {
    try {
      final l = await c.copias();
      if (!fora.mounted) return;
      if (l.isEmpty) return avisar(fora, 'Ainda não há cópias nesta pasta');
      final n = l.length == 1 ? l.first : await escolherPalavra<String>(fora, 'De que dia?', [for (final x in l) (dataLonga(CopiaAutomatica.diaDe(x)), '', x)]);
      if (n == null || !fora.mounted) return;
      final a = Casa.de(fora).armazem, pasta = Directory.systemTemp;
      final r = await comEspera(fora, 'A recuperar as viagens…', () => recuperarDaPasta(c.pasta, n, a, (x) => File('${pasta.path}/$x'), galeria: Aparelho.galeriaDeOrigem()));
      if (fora.mounted) await _abrirLido(fora, (r, n));
    } on ErroDeLeitura catch (e) {
      if (fora.mounted) avisar(fora, e.texto);
    } catch (e) {
      debugPrint('[PINSTALGIA_COPIA] repor: $e');
      if (fora.mounted) avisar(fora, 'Não consegui ler a cópia desta pasta');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final t = context.tons;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          const Seccao('Cópia automática'),
          const SizedBox(height: 8),
          if (!c.ligada) ...[
            Text('Escolhe uma pasta uma vez e a app guarda lá as viagens sozinha, sempre que mudas alguma coisa.', style: context.nota),
            const SizedBox(height: 12),
            Botao('Escolher a pasta', () => _escolhe(context)),
          ] else ...[
            Text('Na pasta ${c.nome.isEmpty ? 'escolhida' : c.nome}', style: context.nome),
            Text(
                c.aGuardar
                    ? c.aLevar == null ? 'A guardar…' : 'A guardar as imagens, ${c.aLevar!.$1} de ${c.aLevar!.$2}…'
                    : c.erro.isNotEmpty
                        ? c.erro
                        : c.quando == null
                            ? 'Ainda sem cópia'
                            : 'Última alteração ${_quando(c.quando!)}',
                style: context.italico.copyWith(color: c.erro.isNotEmpty && !c.aGuardar ? t.perigo : null)),
            Wrap(spacing: 20, children: [
              Ligacao('Guardar agora', c.aGuardar ? null : () => c.guardar(sempre: true), corpo: 16),
              Ligacao('Recuperar', () {
                Navigator.pop(context);
                _repoe();
              }, corpo: 16),
              Ligacao('Mudar de pasta', () => _escolhe(context), corpo: 16),
              Ligacao('Desligar', c.desligar, corpo: 16, cor: t.suave),
            ]),
          ],
          if (c.ligada)
            Interruptor(
                'Incluir imagens',
                c.imagens
                    ? 'Vão as viagens e as fotografias, cada uma uma só vez'
                    : ['Vão só as viagens', if ((peso ?? 0) > 0) 'Com as imagens ocupa mais ${_tamanho(peso!)}'].join('. '),
                c.imagens,
                c.aGuardar ? null : c.comImagens),
          const SizedBox(height: 8),
          Text(
              [
                if (!c.ligada || !c.imagens) 'Sem as imagens, ${Aparelho.pc ? 'ao recuperar escolhes a pasta onde estão as fotografias' : 'ao recuperar a app volta a encontrá-las na Galeria'}.',
                Aparelho.pc ? 'Guarda de vez em quando uma cópia noutro disco.' : 'A pasta fica no telemóvel, por isso passa-a de vez em quando para o PC.',
              ].join(' '),
              style: context.nota.copyWith(fontSize: 15)),
        ]);
      });
}

/// Abre a cópia feita antes da última sincronização.
Future<void> recuperarDeAntes(BuildContext context, File f) async {
  try {
    final a = Casa.de(context).armazem, r = await abrirFicheiro(f, a, exato: true);
    if (context.mounted) await _abrirLido(context, (r, ''));
  } on ErroDeLeitura catch (e) {
    if (context.mounted) avisar(context, e.texto);
  } catch (e) {
    debugPrint('[PINSTALGIA_SINCRONIZAR] antes: $e');
    if (context.mounted) avisar(context, 'Não consegui ler a cópia de antes');
  }
}

/// Escolhe e lê um ficheiro. Explica à pessoa quando não consegue.
Future<(Object, String)?> _escolher(BuildContext context, {bool naFolha = false}) async {
  try {
    final r = await Aparelho.abrir();
    if (r == null || !context.mounted) return null;
    return await _ler(context, r.$1, r.$2, naFolha: naFolha);
  } catch (e) {
    debugPrint('[PINSTALGIA_ABRIR] escolher: $e');
    if (context.mounted) naFolha ? avisarNaFolha(context, 'Não consegui abrir os ficheiros.') : avisar(context, 'Não consegui abrir os ficheiros');
    return null;
  }
}

Future<(Object, String)?> _ler(BuildContext context, File f, String nome, {bool naFolha = false}) async {
  final a = Casa.de(context).armazem;
  void diz(String s) {
    if (context.mounted) naFolha ? avisarNaFolha(context, s) : avisar(context, s);
  }

  try {
    final r = await comEspera(context, 'A ler o ficheiro…', () => abrirFicheiro(f, a, galeria: Aparelho.galeriaDeOrigem()));
    // Uma viagem que chegou de alguém ainda se vai ler outra vez, se a pessoa a guardar.
    if (r is Partilhada) r.ficheiro = await f.rename((await Aparelho.temporario('partilhada${DateTime.now().microsecondsSinceEpoch}.tmp')).path);
    return (r, nome);
  } on ErroDeLeitura catch (e) {
    diz(e.texto);
  } catch (e) {
    debugPrint('[PINSTALGIA_ABRIR] ficheiro: $e');
    diz('Não consegui ler este ficheiro');
  } finally {
    if (await f.exists()) await f.delete();
  }
  return null;
}

Lugares? _lugares(BuildContext context) {
  final l = Casa.de(context).cartas.lugares;
  if (l == null) avisar(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
  return l;
}

/// Cópia de viagens ou mapa, a partir da entrada.
Future<void> abrirDeFora(BuildContext context) async {
  final r = await _escolher(context);
  if (r != null && context.mounted) await _abrirLido(context, r);
}

Future<void> _abrirLido(BuildContext context, (Object, String) r) async {
  if (r.$1 case final Partilhada p) return verPartilhada(context, p);
  final a = Casa.de(context).armazem;
  if (r.$1 case final Recuperado c) {
    final casa = Casa.de(context), vazia = a.viagens.every((v) => v.exemplo);
    var trocadas = 0;
    if (c.mudadas.isNotEmpty) {
      final que = await _mudaram(context, c.mudadas);
      if (que == null || !context.mounted) return;
      for (final v in c.mudadas) {
        if (que == 'trocar') {
          a.repor(jsonEncode(v.paraJson()));
          trocadas++;
        } else if (que == 'ambas') {
          c.viagens.add(comOutroCodigo(v));
        }
      }
    }
    for (final v in c.viagens) {
      a.mudar(v, () {});
    }
    // Num telemóvel novo volta tudo. Num que já se usa, só a casa, se faltar.
    if (c.definicoes case final d?) {
      final lidas = Definicoes.ler(d);
      if (vazia) {
        casa.aoMudar(lidas);
      } else if (casa.definicoes.lar == null && lidas.lar != null) {
        casa.aoMudar(casa.definicoes.com(lar: lidas.lar));
      }
    }
    if (c.fotosEmFalta > 0 && c.viagens.length + trocadas > 0) return _faltaram(context, c, c.viagens.length + trocadas);
    if (trocadas > 0 && c.viagens.isEmpty) {
      return avisar(context, '${conta(trocadas, 'viagem voltou', 'viagens voltaram')} a como ${trocadas == 1 ? 'estava' : 'estavam'} na cópia');
    }
    avisar(
        context,
        c.viagens.isEmpty
            ? (c.mudadas.isEmpty ? 'Já tens todas as viagens desta cópia' : 'Ficou tudo como está')
            : [
                conta(c.viagens.length, 'viagem recuperada', 'viagens recuperadas'),
                if (c.repetidas > 0) '${c.repetidas} já cá ${c.repetidas == 1 ? 'estava' : 'estavam'}',
              ].join('. '));
    return;
  }
  final nova = await _doMapa(context, r.$1 as MapaLido, r.$2);
  if (nova != null && context.mounted) abrirEcra<void>(context, EcraViagem(nova.id));
}

/// Que fotos não voltaram, e de que viagens.
Future<void> _faltaram(BuildContext context, Recuperado c, int quantas) => abrirFolha<void>(
    context,
    conta(quantas, 'viagem recuperada', 'viagens recuperadas'),
    (x) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(
              c.semAcesso
                  ? Aparelho.pc ? 'Não escolheste uma pasta, por isso não procurei as fotografias.' : 'Sem acesso às fotos do telemóvel, a app não as pôde procurar na Galeria.'
                  : '${conta(c.fotosEmFalta, 'foto não voltou', 'fotos não voltaram')}: já não ${c.fotosEmFalta == 1 ? 'está' : 'estão'} ${Aparelho.pc ? 'nessa pasta' : 'na Galeria'}, ou não ${c.fotosEmFalta == 1 ? 'a reconheci' : 'as reconheci'}.',
              style: x.nota),
          const SizedBox(height: 10),
          for (final (nome, n) in c.faltamEm.take(12)) Text('$nome, ${conta(n, 'foto', 'fotos')}', style: x.nome),
          if (c.faltamEm.length > 12) Text('E mais ${conta(c.faltamEm.length - 12, 'viagem', 'viagens')}', style: x.italico),
          const SizedBox(height: 10),
          Text(Aparelho.pc ? 'A cópia continua guardada. Podes trazê-la outra vez e escolher a pasta certa.' : 'A cópia continua guardada. ${c.semAcesso ? 'Dá acesso às fotos' : 'Põe as fotos na Galeria'} e volta a trazê-la.', style: x.nota),
          if (c.semAcesso && !Aparelho.pc) ...[const SizedBox(height: 14), Botao('Abrir as definições', () => Aparelho.definicoes('app'))],
        ]));

/// O que fazer às viagens que mudaram depois de a cópia ser feita. Nulo se a pessoa desistir.
Future<String?> _mudaram(BuildContext context, List<Viagem> l) => abrirFolha<String>(
    context,
    l.length == 1 ? 'Esta viagem mudou' : '${l.length} viagens mudaram',
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Estão diferentes do que estavam na cópia: ${[for (final v in l.take(4)) v.nome].join(', ')}${l.length > 4 ? ' e mais ${l.length - 4}' : ''}.', style: c.nota),
          const SizedBox(height: 16),
          Botao('Ficar com as de agora', () => Navigator.pop(c, 'agora'), cheio: true),
          const SizedBox(height: 10),
          Botao('Voltar às da cópia', () => Navigator.pop(c, 'trocar')),
          const SizedBox(height: 10),
          Botao('Manter as duas', () => Navigator.pop(c, 'ambas')),
          const SizedBox(height: 8),
          Text('Voltar às da cópia perde o que mudaste nelas desde então.', style: c.nota.copyWith(fontSize: 15)),
        ]));

/// Escolhe um mapa e faz dele uma viagem. Usa-se com a folha "Nova viagem" aberta.
Future<Viagem?> viagemDeUmMapa(BuildContext context, {bool? feita}) async {
  final r = await _escolher(context, naFolha: true);
  if (r == null || !context.mounted) return null;
  if (r.$1 case final Partilhada p) {
    await verPartilhada(context, p, naFolha: true);
    return null;
  }
  if (r.$1 is! MapaLido) {
    await avisarNaFolha(context, 'Esse ficheiro é uma cópia da app. Abre-a em “Cópias e ficheiros”, na página de entrada.');
    return null;
  }
  return _doMapa(context, r.$1 as MapaLido, r.$2, feita: feita);
}

/// Com os dias de cada sítio, abre o ecrã que os localiza. Senão, a folha simples.
Future<Viagem?> _doMapa(BuildContext context, MapaLido m, String ficheiro, {bool? feita}) async {
  final nome = _semExtensao(ficheiro), e = esbocoDe(m, nome);
  if (e != null) return abrirEcra<Viagem>(context, EcraImportar(e, feita: feita));
  if (m.tabela != null) {
    await avisarNaFolha(context, 'Não percebi as colunas desta tabela. É preciso o nome de cada sítio e a morada ou o dia.');
    return null;
  }
  final l = Casa.de(context).cartas.lugares;
  if (l == null) {
    await avisarNaFolha(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
    return null;
  }
  final x = emViagem(m, l), r = await abrirFolha<Object>(context, 'Importar mapa', (_) => _FolhaImportar(m, x, nome, l, feita));
  if (r is Esboco && context.mounted) return abrirEcra<Viagem>(context, EcraImportar(r, feita: feita));
  return r is Viagem ? r : null;
}

/// "Worldee_Italia_Google_My_Maps.csv" passa a "Worldee Italia Google My Maps".
String _semExtensao(String f) => f.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Um ficheiro que outra app mandou para aqui.
Future<void> abrirRecebido(BuildContext context, File f, String nome) async {
  final r = await _ler(context, f, nome);
  if (r != null && context.mounted) await _abrirLido(context, r);
}

/// Junta a uma viagem os pontos de um ficheiro.
Future<void> importarPontos(BuildContext context, Viagem v) async {
  final r = await _escolher(context);
  if (r == null || !context.mounted) return;
  if (r.$1 case final Partilhada p) return verPartilhada(context, p);
  if (r.$1 is! MapaLido) return avisar(context, 'Esse ficheiro é uma cópia. Abre-a na página de entrada.');
  final l = _lugares(context), a = Casa.de(context).armazem, viva = a.viagem(v.id);
  if (l == null || viva == null) return;
  final m = r.$1 as MapaLido;
  final novos = m.marcas
      .where((p) => !viva.pontos.any((q) => q.nome == p.nome && km(q.coord, p.coord) < .05))
      .take(2000)
      .map((p) => pontoDe(p, l))
      .toList();
  if (novos.isEmpty) return avisar(context, 'Não há sítios novos neste ficheiro');
  final anular = a.mudar(viva, () => viva.pontos.addAll(novos));
  avisar(
      context,
      '${conta(novos.length, 'sítio adicionado', 'sítios adicionados')} sem dia marcado${m.linhas.isEmpty ? '' : '. Os percursos ficaram de fora'}',
      anular: anular);
}

class _FolhaImportar extends StatefulWidget {
  const _FolhaImportar(this.mapa, this.lido, this.ficheiro, this.lugares, this.feita);
  final MapaLido mapa;
  final MapaEmViagem lido;
  final String ficheiro;
  final Lugares lugares;
  final bool? feita;

  @override
  State<_FolhaImportar> createState() => _FolhaImportarState();
}

class _FolhaImportarState extends State<_FolhaImportar> {
  late final _nome = TextEditingController(
      text: widget.mapa.nome.isNotEmpty ? widget.mapa.nome : widget.ficheiro);
  final _data = TextEditingController();
  late bool _feita = widget.mapa.mais['tipoviagem'] == 'mem' || (widget.feita ?? false);

  /// As datas do ficheiro já passaram.
  bool _passou() => !DateTime(_inicio.year, _inicio.month, _inicio.day + (widget.lido.dias.isEmpty ? 1 : widget.lido.dias.length)).isAfter(DateTime.now());

  /// No My Maps é costume fazer uma camada por dia.
  late final int _camadas = widget.mapa.camadas.values.where((c) => c.marcas.isNotEmpty).length;
  bool _porCamadas = false;
  late final bool _semDatas = widget.mapa.mais['semdatas'] == 'sim';
  late DateTime _inicio;

  @override
  void initState() {
    super.initState();
    final h = DateTime.now(), d = DateTime.tryParse(widget.mapa.mais['inicio'] ?? '') ?? h;
    _inicio = DateTime(d.year, d.month, d.day);
    _data.text = dataCurta(_inicio);
    if (widget.mapa.mais['inicio'] != null && widget.mapa.mais['tipoviagem'] == null && _passou()) _feita = true;
  }

  @override
  void dispose() {
    _nome.dispose();
    _data.dispose();
    super.dispose();
  }

  void _criar() {
    final nome = _nome.text.trim(), x = widget.lido;
    if (nome.isEmpty) {
      avisarNaFolha(context, 'Falta o nome da viagem');
      return;
    }
    if (_porCamadas) {
      final e = esbocoDe(widget.mapa, nome, camadas: true);
      if (e != null) return Navigator.pop(context, Esboco(nome, e.sitios, e.nDias, inicio: _inicio, percursos: e.percursos));
    }
    final onde = x.dias.expand((d) => d.paragens).firstOrNull?.coord ?? x.pontos.first.coord;
    final v = Viagem(nome, _inicio, x.dias.isEmpty ? [Dia()] : x.dias,
        local: widget.mapa.mais['local'] ?? widget.lugares.paisDe(onde),
        feita: _feita,
        semDatas: _feita && _semDatas,
        cor: int.tryParse(widget.mapa.mais['cor'] ?? '', radix: 16)?.clamp(0, 0xFFFFFF),
        centro: onde,
        pontos: x.pontos);
    Casa.de(context).armazem.mudar(v, () {});
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.lido, n = x.dias.fold(0, (n, d) => n + d.paragens.length), t = widget.mapa.linhas.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(
          [
            if (n > 0) '${conta(n, 'paragem', 'paragens')} em ${conta(x.dias.length, 'dia', 'dias')}',
            if (t > 0) conta(t, 'percurso', 'percursos'),
            if (x.pontos.isNotEmpty) conta(x.pontos.length, 'sítio sem dia', 'sítios sem dia'),
          ].join(', '),
          style: context.italico),
      const SizedBox(height: 10),
      Separadores(const [(false, 'Vou fazer'), (true, 'Já aconteceu')], _feita, (b) => setState(() => _feita = b)),
      const SizedBox(height: 16),
      Campo('Nome da viagem', _nome),
      Campo('Primeiro dia', _data, aoTocar: () async {
        final d = await escolherData(context, _inicio);
        if (d == null) return;
        setState(() {
          _inicio = d;
          _data.text = dataCurta(d);
          if (_passou()) _feita = true;
        });
      }),
      if (_camadas > 1 && x.dias.length < 2)
        CheckboxListTile(
          value: _porCamadas,
          onChanged: (b) => setState(() => _porCamadas = b ?? false),
          contentPadding: EdgeInsets.zero,
          checkboxShape: const RoundedRectangleBorder(),
          title: Text('Cada camada é um dia', style: context.nome),
          subtitle: Text('${conta(_camadas, 'camada', 'camadas')} neste mapa', style: context.nota.copyWith(fontSize: 15)),
        ),
      Botao(_porCamadas ? 'Continuar' : 'Criar viagem', _criar, cheio: true),
    ]);
  }
}

/// Abre a galeria da app, nos dias da viagem se já os houver. Devolve os números das fotos ou o nome de outra app.
/// Com um [dia], abre nesse dia.
Future<Object?> _naGaleria(BuildContext context, Viagem? v, [int? dia]) async => Aparelho.pc
    ? 'ficheiros'
    : abrirEcra<Object>(context, v == null || v.semDatas ? const EcraGaleria() : EcraGaleria(inicio: v.data(dia ?? 0), fim: v.data(dia ?? v.dias.length - 1)));

/// Escolhe fotos e lê-lhes a data e o local.
Future<List<FotoEscolhida>?> escolherFotos(BuildContext context, {Viagem? v, int? dia}) async {
  final e = await _naGaleria(context, v, dia);
  if (e == null || !context.mounted) return null;
  try {
    final r = await comEspera(context, 'A ler as fotos…', () => e is List<int> ? Aparelho.fotos(ids: e) : Aparelho.fotos(de: '$e'));
    if (r == null || !context.mounted) return null;
    if (r.$2 > 0) await avisarNaFolha(context, 'Não consegui abrir ${conta(r.$2, 'foto', 'fotos')}.');
    return r.$1.isEmpty ? null : r.$1;
  } catch (e) {
    debugPrint('[PINSTALGIA_FOTOS] $e');
    if (context.mounted) avisarNaFolha(context, 'Não foi possível ler as fotos.');
    return null;
  }
}

/// Escolhe fotos só para saber quando e onde se esteve. O número diz quantas não o trazem.
Future<(List<Momento>, int)?> escolherMomentos(BuildContext context, {Viagem? v, int? dia}) async {
  final e = await _naGaleria(context, v, dia);
  if (e == null || !context.mounted) return null;
  try {
    final r = await comEspera(context, 'A ler a hora e o local…', () => e is List<int> ? Aparelho.momentos(ids: e) : Aparelho.momentos(de: '$e'));
    if (r == null || !context.mounted) return null;
    if (r.$1.isEmpty) {
      await avisarNaFolha(context, 'Nenhuma destas fotos traz a hora e o local.');
      return null;
    }
    return (r.$1, r.$2 + r.$3);
  } catch (e) {
    debugPrint('[PINSTALGIA_FOTOS] $e');
    if (context.mounted) avisarNaFolha(context, 'Não foi possível ler as fotos.');
    return null;
  }
}

/// Junta fotos a uma viagem já feita, cada uma ao seu dia.
Future<void> juntarFotosPorDia(BuildContext context, Viagem v, [int? dia]) async {
  final l = _lugares(context), a = Casa.de(context).armazem;
  if (l == null) return;
  final f = await escolherFotos(context, v: v, dia: dia);
  if (f == null || !context.mounted) return;
  final viva = a.viagem(v.id);
  if (viva == null) return;
  final lidas = [for (final (i, x) in f.indexed) FotoLida('nova$i', x.quando, x.coord)], cidades = cidadesDasFotos([for (final x in f) (x.quando, x.coord)], l);
  final opcoes = [for (final _ in f) OpcoesDaFoto()];
  PlanoDeFotos planeia() => planearFotos(viva, [for (final (i, x) in lidas.indexed) if (!opcoes[i].fora) x], l, onde: viva.centro, cidades: cidades);
  var plano = planeia(), juntas = f.length;
  final sim = await abrirFolha<bool>(
      context,
      conta(f.length, 'foto', 'fotos'),
      (c) => StatefulBuilder(
          builder: (c, muda) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                RevisaoDeFotos([for (final x in f) x.ficheiro], opcoes, () {
                  // Só se refaz o plano se alguma foto entrou ou saiu.
                  final dentro = opcoes.where((o) => !o.fora).length;
                  if (dentro != juntas) plano = planeia();
                  juntas = dentro;
                  muda(() {});
                }, comDia: !viva.semDatas),
                ...resumoDoPlano(c, viva, plano, () => muda(() {})),
                Botao('Juntar à viagem', opcoes.every((o) => o.fora) ? null : () => Navigator.pop(c, true), cheio: true),
              ])));
  if (sim != true || !context.mounted) return;
  await comEspera(context, 'A guardar as fotos…', () async {
    for (final (i, x) in f.indexed) {
      if (opcoes[i].fora) continue;
      lidas[i].nome = await a.guardarFoto(await x.ficheiro.readAsBytes());
    }
  });
  final fora = plano.fora, feitas = <Paragem>[];
  final anular = a.mudar(viva, () {
    feitas.addAll(aplicarFotos(viva, plano));
    aplicarOpcoes(viva, {for (final (i, x) in lidas.indexed) x.nome: opcoes[i]});
  });
  if (!context.mounted) return;
  avisar(
      context,
      [
        conta(juntas - fora, 'foto adicionada', 'fotos adicionadas'),
        if (feitas.isNotEmpty) conta(feitas.length, 'sítio novo', 'sítios novos'),
        if (fora > 0) '${conta(fora, 'ficou', 'ficaram')} de fora, sem local',
      ].join('. '),
      anular: anular);
  await perguntarRuas(context, viva);
}

/// O que vai acontecer às fotos: os sítios novos, que se podem tirar ou mudar de nome, e os que já havia.
List<Widget> resumoDoPlano(BuildContext c, Viagem v, PlanoDeFotos o, VoidCallback muda, {bool soLocais = false}) => [
      if (o.ficam.isNotEmpty) ...[
        Text('${conta(o.ficam.length, 'foto', 'fotos')} em sítios que já tinhas', style: c.nota),
        const SizedBox(height: 12),
      ],
      if (o.novos.isNotEmpty) ...[
        Text(conta(o.novos.length, 'sítio novo', 'sítios novos'), style: c.italico.copyWith(fontSize: 16)),
        for (final s in o.novos)
          Container(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.tons.linha))),
            child: Row(children: [
              Semantics(
                label: 'Juntar ${s.nome}',
                child: Checkbox(
                    value: s.usar,
                    shape: const RoundedRectangleBorder(),
                    onChanged: (b) {
                      s.usar = b ?? true;
                      muda();
                    }),
              ),
              Expanded(
                child: Semantics(
                  button: true,
                  hint: 'Mudar o nome',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      final n = await escolherNome(c, s.nome, s.outros);
                      if (n == null || n.isEmpty) return;
                      // Escolher um monumento é diferente de escrever um nome: o ícone vem com ele.
                      final deLa = n == s.nome ? s.auto : s.outros.any((x) => x.nome == n) ? 2 : 0;
                      s
                        ..nome = n
                        ..duvida = false
                        ..auto = deLa;
                      muda();
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.nome, style: c.nome.copyWith(color: s.usar ? null : c.tons.suave)),
                        Text([if (!v.semDatas) 'dia ${v.data(s.dia).day}', conta(s.fotos.length, 'foto', 'fotos')].join(', '),
                            style: c.italico.copyWith(fontSize: 15, height: 1.2)),
                        if (s.usar)
                          if (talvez(s.nome, s.outros, s.duvida) case final n when n.isNotEmpty)
                            Text(n, style: c.italico.copyWith(fontSize: 15, height: 1.2, color: c.tons.destaque)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Toca num nome para o mudar.${soLocais ? '' : ' As fotos de um sítio que tirares vão para o mais próximo.'}', style: c.nota.copyWith(fontSize: 15)),
        ),
      ],
      if (o.soltas.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${conta(o.soltas.length, 'foto', 'fotos')} sem local. ${o.soltas.length == 1 ? 'Fica' : 'Ficam'} em “por arrumar”, no dia certo.', style: c.nota.copyWith(fontSize: 15)),
        ),
      if (o.fora > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${conta(o.fora, 'foto não entra', 'fotos não entram')}: não há nenhum sítio onde as pôr.', style: c.nota.copyWith(fontSize: 15)),
        ),
      const SizedBox(height: 16),
    ];
