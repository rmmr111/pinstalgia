import 'dart:io';

import 'package:flutter/material.dart';

import '../dados/especie.dart';
import '../dados/fotos_por_dia.dart';
import '../dados/lar.dart';
import '../dados/linha_do_tempo.dart' show esquecerFotos;
import '../dados/modelos.dart';
import '../dados/opcoes_da_foto.dart';
import '../dados/paises.dart';
import '../dados/ordem.dart';
import '../dados/palavras.dart';
import '../dados/reconhecer.dart';
import '../dados/passeio.dart';
import '../dados/pontos.dart';
import '../dados/viagem_partilhada.dart' show limpo;
import '../mapa/troco.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/diario.dart';
import '../ui/escolha_cor.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'escolher_sitio.dart';
import 'exportar.dart';
import 'ficheiros.dart';
import 'album.dart';
import 'viagem.dart';
import 'partilhar.dart';
import 'percurso.dart';
import 'arrumar.dart';
import 'ponto.dart' show GrelhaDeIcones;
import 'mundo.dart';
import 'reconhecer.dart';

const sinais = {
  Transporte.pe: Tracos.pe,
  Transporte.carro: Tracos.carro,
  Transporte.autocarro: Tracos.autocarro,
  Transporte.comboio: Tracos.comboio,
  Transporte.aviao: Tracos.aviao,
  Transporte.barco: Tracos.barco,
  Transporte.cruzeiro: Tracos.cruzeiro,
  Transporte.funicular: Tracos.funicular,
};

/// Como se vai de um sítio ao seguinte. O segundo valor diz se a pessoa quer desenhar o caminho.
Future<(Transporte, bool)?> escolherTransporte(BuildContext context, Viagem v, Troco x, {bool desenhar = false, VoidCallback? naoLigar}) => abrirFolha<(Transporte, bool)>(
    context,
    v.memoria() ? 'Como foste?' : 'Como vais?',
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('De ${x.a.nome} a ${x.b.nome}', style: c.italico),
          const SizedBox(height: 10),
          for (final m in Transporte.values)
            Semantics(
              button: true,
              selected: x.modo == m,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(c, (m, false)),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 54),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: c.tons.linha))),
                  child: Row(children: [
                    Icone(sinais[m]!, cor: x.modo == m ? c.tons.destaque : c.tons.tinta),
                    const SizedBox(width: 14),
                    Expanded(child: Text(m.nome, style: c.nome)),
                    if (x.modo == m) Text('escolhido', style: c.italico.copyWith(color: c.tons.destaque)),
                  ]),
                ),
              ),
            ),
          if (naoLigar != null)
            Align(
                alignment: Alignment.centerLeft,
                child: Ligacao('Não ligar', () {
                  Navigator.pop(c);
                  naoLigar();
                }, corpo: 16)),
          if (desenhar)
            Align(
                alignment: Alignment.centerLeft,
                child: Ligacao('Desenhar o caminho à mão', () => Navigator.pop(c, (x.modo, true)), icone: Tracos.lapis, corpo: 16)),
        ]));

/// Editar, exportar ou apagar uma viagem.
/// O que se faz à viagem inteira. O que se adiciona está no "+". [favorita] só onde não há coração à vista.
Future<void> menuDaViagem(BuildContext context, Viagem v, {bool favorita = true}) async {
  final lugares = Casa.de(context).cartas.lugares, aRever = lugares == null || !viveu(v) ? 0 : nomesARever(v, lugares).length;
  final que = await escolherPalavra<String>(
      context,
      v.nome,
      [
        ('Editar viagem', 'Nome, datas, com quem e cor', 'editar'),
        if (favorita) (v.favorita ? 'Tirar das favoritas' : 'Marcar como favorita', '', 'favorita'),
        if (porConfirmar(v)) ('Já aconteceu', '', 'aconteceu'),
        if (v.memoria() && !v.semDatas && !v.exemplo) ('Voltar a plano', '', 'plano'),
        if (aRever > 0) ('Reconhecer monumentos', '${conta(aRever, 'sítio', 'sítios')} com nome de rua ao pé de um', 'reconhecer'),
        if (v.fotos.isNotEmpty && (v.de == null || v.paragens.any((p) => p.tiradas.isNotEmpty))) ('Rearrumar as fotos do álbum', 'Põe cada uma no sítio onde foi tirada', 'arrumar'),
        ('Partilhar viagem', 'Com quem também usa a Pinstalgia', 'partilhar'),
        ('Exportar', '', 'exportar'),
        ('Apagar viagem', '', 'apagar'),
      ],
      perigo: 'apagar');
  if (que == null || !context.mounted) return;
  switch (que) {
    case 'editar':
      folhaDaViagem(context, v);
    case 'favorita':
      Casa.de(context).armazem.mudar(v, () => v.favorita = !v.favorita);
    case 'aconteceu':
      confirmarViagem(context, v);
    case 'plano':
      voltarAPlano(context, v);
    case 'reconhecer':
      reconhecerMonumentos(context, v);
    case 'arrumar':
      arrumarUma(context, v);
    case 'partilhar':
      partilharViagem(context, v);
    case 'exportar':
      abrirEcra<void>(context, EcraExportar(v.id));
    case 'apagar':
      apagarViagem(context, v);
  }
}

void apagarViagem(BuildContext context, Viagem v) {
  final a = Casa.de(context).armazem, viva = a.viagem(v.id), nav = Navigator.of(context);
  if (viva == null) return;
  avisar(context, viva.exemplo ? 'Exemplo tirado' : 'Viagem apagada', anular: a.apagar(viva));
  nav.popUntil((r) => r.isFirst);
}

/// Nome e nota de um sítio dentro da cidade. Fica guardado ao fechar.
Future<void> folhaDoPasso(BuildContext context, Viagem v, Paragem p, Passo x, String nome) async {
  final n = TextEditingController(text: nome), nota = TextEditingController(text: x.em(p.notas) ?? '');
  await abrirFolha<void>(
      context,
      nome,
      (f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Campo('Nome', n),
            Campo('O que recordas', nota, linhas: 5, dica: 'O que viste, o que provaste, quem lá estava'),
            Botao('Guardar', () => Navigator.pop(f), cheio: true),
          ]));
  final novoNome = n.text.trim(), novaNota = nota.text.trim();
  largar([n, nota]);
  if (!context.mounted || novoNome == nome && novaNota == (x.em(p.notas) ?? '')) return;
  final a = Casa.de(context).armazem, viva = a.viagem(v.id);
  final alvo = viva?.paragens.where((q) => q.id == p.id).firstOrNull;
  if (viva == null || alvo == null) return;
  a.mudar(viva, () {
    if (novoNome != nome) x.poe(alvo.nomes, novoNome);
    x.poe(alvo.notas, novaNota);
  });
}

/// Escreve um texto da viagem e guarda-o, com hipótese de anular.
Future<void> escreverNaViagem(BuildContext context, Viagem v, String titulo, String texto, void Function(Viagem, String) guarda,
    {String dica = '', String ajuda = ''}) async {
  final novo = await escrever(context, titulo, texto, dica: dica, ajuda: ajuda);
  if (novo == null || !context.mounted) return;
  final a = Casa.de(context).armazem, viva = a.viagem(v.id);
  if (viva == null) return;
  avisar(context, novo.isEmpty ? 'Nota apagada' : 'Nota guardada', anular: a.mudar(viva, () => guarda(viva, novo)));
}

/// Como correu, face ao que se esperava. Fica guardado ao fechar.
Future<void> folhaDoBalanco(BuildContext context, Viagem v) async {
  final melhor = TextEditingController(text: v.melhor), pior = TextEditingController(text: v.pior);
  var n = v.balanco;
  await abrirFolha<void>(
      context,
      'Balanço',
      (_) => StatefulBuilder(
          builder: (f, muda) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                if (v.espera.isNotEmpty) ...[
                  Text('O que esperavas', style: f.italico),
                  Text(v.espera, style: f.corpo),
                  const SizedBox(height: 16),
                ],
                Pinos(n, altura: 68, aoMudar: (x) => muda(() => n = x)),
                const SizedBox(height: 8),
                Text(n == 0 ? 'Toca num pino' : balancos[n - 1], textAlign: TextAlign.center, style: f.titulo(24)),
                const SizedBox(height: 20),
                Campo('O melhor', melhor, linhas: 2, dica: 'O que repetias já amanhã'),
                Campo('O pior', pior, linhas: 2, dica: 'O que farias de outra forma'),
                Botao('Guardar', () => Navigator.pop(f), cheio: true),
              ])));
  final m = melhor.text.trim(), p = pior.text.trim();
  largar([melhor, pior]);
  if (!context.mounted || n == v.balanco && m == v.melhor && p == v.pior) return;
  final a = Casa.de(context).armazem, viva = a.viagem(v.id);
  if (viva == null) return;
  avisar(context, 'Balanço guardado',
      anular: a.mudar(viva, () => viva
        ..balanco = n
        ..melhor = m
        ..pior = p));
}

/// Pede um nome numa folha. Nulo se a pessoa desistir.
Future<String?> pedirNome(BuildContext context, String titulo, String nome) async {
  final c = TextEditingController(text: nome);
  final novo = await abrirFolha<String>(
      context,
      titulo,
      (f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Campo('Nome', c, foco: true),
            Botao('Guardar', () => Navigator.pop(f, c.text.trim()), cheio: true),
          ]));
  largar([c]);
  return novo;
}

Future<DateTime?> escolherData(BuildContext c, DateTime d) => showDatePicker(
    context: c, initialDate: d, firstDate: DateTime(1950), lastDate: DateTime(2100), locale: const Locale('pt', 'PT'));

/// Criar ou editar uma viagem. Devolve a viagem criada.
Future<Viagem?> folhaDaViagem(BuildContext context, [Viagem? v]) =>
    abrirFolha<Viagem>(context, v == null ? 'Nova viagem' : 'Editar viagem', (_) => _FolhaViagem(v));

class _FolhaViagem extends StatefulWidget {
  const _FolhaViagem(this.v);
  final Viagem? v;

  @override
  State<_FolhaViagem> createState() => _FolhaViagemState();
}

class _FolhaViagemState extends State<_FolhaViagem> {
  late final _nome = TextEditingController(text: widget.v?.nome);
  late final _dias = TextEditingController(text: '${widget.v?.dias.length ?? 3}');
  final _data = TextEditingController(), _espera = TextEditingController();
  late bool _feita = widget.v?.memoria() ?? false;
  late bool _semDatas = widget.v?.semDatas ?? false;
  late int? _cor = widget.v?.cor;
  late Companhia? _com = widget.v?.com;
  late final _quem = TextEditingController(text: widget.v?.quem ?? '');
  late DateTime _inicio;
  Achado? _onde;

  /// Como se começa: "zero", "fotos", "mapa" ou "locais".
  String _comeco = 'zero';
  static const _frases = {
    'zero': ('Começar do zero', 'Escreves o nome, o sítio e as datas.'),
    'fotos': ('Criar a partir de fotos', 'Os dias e os sítios saem das fotos, que ficam no diário.'),
    'mapa': ('Criar a partir de um mapa', 'Do Google My Maps ou de outra app: KML, KMZ, GPX ou CSV.'),
    'locais': ('Criar a partir de localizações', 'Lê a hora e o local das tuas fotos. As fotos não ficam na app.'),
  };
  List<String> get _comecos => _feita ? const ['zero', 'fotos', 'mapa', 'locais'] : const ['zero', 'mapa'];
  bool get _soLocais => _comeco == 'locais';
  bool get _porFotos => _comeco == 'fotos' || _soLocais;

  /// O que se leu das fotos: uma por foto, com o ficheiro só quando elas ficam na app.
  List<FotoEscolhida>? _fotos;
  int _semLocal = 0;
  List<FotoLida> _lidas = const [];

  /// Os dias, ainda vazios, e o que lá vai entrar.
  Viagem? _rascunho;
  PlanoDeFotos? _plano;

  /// Nome que a app sugeriu, para o trocar se ninguém lhe mexeu.
  String _sugerido = '';
  bool _ocupado = false, _comecou = false;

  /// Pôr a casa no princípio e no fim.
  bool _deCasa = true, _aCasa = true;

  /// O que se escolheu para cada foto, pela mesma ordem.
  List<OpcoesDaFoto> _opcoes = [];
  int _fora = 0;

  @override
  void initState() {
    super.initState();
    final h = DateTime.now();
    _inicio = widget.v?.inicio ?? DateTime(h.year, h.month, h.day);
    _escreveData();
  }

  Listenable? _cartas;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final casa = Casa.de(context), c = casa.cartas;
    if (!_comecou) {
      _comecou = true;
      // Abre como da última vez, também no separador certo.
      final antes = casa.definicoes.comeco;
      if (widget.v == null && _frases.containsKey(antes)) {
        _comeco = antes;
        _feita = _porFotos;
      }
    }
    if (identical(c, _cartas)) return;
    _cartas?.removeListener(_planeia);
    _cartas = c..addListener(_planeia);
  }

  @override
  void dispose() {
    _cartas?.removeListener(_planeia);
    _nome.dispose();
    _dias.dispose();
    _data.dispose();
    _espera.dispose();
    _quem.dispose();
    super.dispose();
  }

  /// Com as datas já passadas, o mais certo é a viagem ter sido feita.
  void _verSePassou() {
    final n = (int.tryParse(_dias.text) ?? 1).clamp(1, 90);
    if (widget.v == null && !DateTime(_inicio.year, _inicio.month, _inicio.day + n).isAfter(DateTime.now())) _feita = true;
  }

  void _escreveData() => _data.text = _semDatas ? '${mes(_inicio)} de ${_inicio.year}' : dataCurta(_inicio);

  // ---------- a partir de fotos ----------

  Future<void> _escolherFotos() async {
    if (_soLocais) {
      final m = await escolherMomentos(context);
      if (m == null || !mounted) return;
      _fotos = [for (final x in m.$1) FotoEscolhida(File(''), x.quando, x.coord)];
      _semLocal = m.$2;
    } else {
      final f = await escolherFotos(context);
      if (f == null || !mounted) return;
      _fotos = f;
      _semLocal = f.where((x) => x.coord == null).length;
    }
    _opcoes = [for (final _ in _fotos!) OpcoesDaFoto()];
    _lidas = [for (final (i, x) in _fotos!.indexed) FotoLida('nova$i', x.quando, x.coord)];
    setState(() => _plano = null);
    _planeia();
  }

  void _semFotos() {
    _fotos = null;
    _plano = null;
    _rascunho = null;
    _lidas = const [];
  }

  bool get _semNenhum => _fotos?.every((f) => f.coord == null) ?? false;

  /// Arruma as fotos por dias e sítios. Se o mapa ainda não abriu, volta a tentar quando abrir.
  void _planeia([bool outraVez = false]) {
    final l = Casa.de(context).cartas.lugares;
    if (!mounted || l == null || _fotos == null || _plano != null && !outraVez) return;
    final f = [for (final (i, x) in _lidas.indexed) if (!_opcoes[i].fora) x], o = _onde;
    if (f.isEmpty) {
      setState(() {
        _plano = PlanoDeFotos();
        _fora = _lidas.length;
      });
      return;
    }
    final d = f.first.quando, cidades = cidadesDasFotos([for (final x in f) (x.quando, x.coord)], l);
    final v = Viagem('', DateTime(d.year, d.month, d.day), List.generate(diasDasFotos(f), (_) => Dia()), feita: true, centro: o?.coord);
    setState(() {
      _rascunho = v;
      _fora = _lidas.length - f.length;
      _plano = planearFotos(v, f, l, onde: o?.coord, nomeDeOnde: o?.nome ?? '', cidades: cidades);
    });
    final n = nomePelasCidades(cidades);
    if (n.isNotEmpty && (_nome.text.isEmpty || _nome.text == _sugerido)) _nome.text = _sugerido = n;
  }

  /// Os sítios que vão entrar, para tirar ou mudar de nome. Com fotos, também se veem e se tiram.
  Future<void> _rever() => abrirFolha<void>(
      context,
      _soLocais ? 'Os sítios' : 'Fotos e sítios',
      (_) => StatefulBuilder(
          builder: (c, muda) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                if (!_soLocais)
                  RevisaoDeFotos([for (final x in _fotos!) x.ficheiro], _opcoes, () {
                    // Os nomes já corrigidos só se perdem se alguma foto entrou ou saiu.
                    if (_opcoes.where((o) => o.fora).length != _fora) _planeia(true);
                    muda(() {});
                  }),
                ...resumoDoPlano(c, _rascunho!, _plano!, () {
                  muda(() {});
                  setState(() {});
                }, soLocais: _soLocais),
                Botao('Está bem', () => Navigator.pop(c), cheio: true),
              ])));

  /// Memória feita a partir das fotos: os dias e os sítios saem delas.
  Future<void> _guardarComFotos(String nome) async {
    final casa = Casa.de(context), l = casa.cartas.lugares;
    if (l == null) {
      avisarNaFolha(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
      return;
    }
    if (_fora == _lidas.length) {
      avisarNaFolha(context, 'Deixaste todas as fotos de fora.');
      return;
    }
    if (_semNenhum) {
      if (_onde == null) {
        avisarNaFolha(context, 'Estas fotos não trazem o local. Indica onde foi a viagem.');
        return;
      }
      _planeia(true);
    }
    final r = _rascunho, plano = _plano;
    if (r == null || plano == null) return;
    // Sem fotos para arrumar, um sítio que se tirou sai mesmo.
    if (_soLocais) plano.novos.removeWhere((s) => !s.usar);
    if (plano.novos.isEmpty) {
      avisarNaFolha(context, 'Deixaste todos os sítios de fora.');
      return;
    }
    setState(() => _ocupado = true);
    try {
      if (!_soLocais) {
        for (final (i, x) in _fotos!.indexed) {
          if (!_opcoes[i].fora) _lidas[i].nome = await casa.armazem.guardarFoto(await x.ficheiro.readAsBytes());
        }
      }
      final v = Viagem(nome, r.inicio, List.generate(r.dias.length, (_) => Dia()), feita: true, cor: _cor, centro: r.centro)
        ..com = _com
        ..quem = _nomes;
      aplicarFotos(v, plano);
      marcarCasa(v, casa.definicoes.lar, l);
      final visitas = [for (final p in v.paragens) if (visita(p, l)) p];
      v.local = juntarPaises([for (final p in visitas.isEmpty ? v.paragens : visitas) l.paisDe(p.coord)]);
      if (_soLocais) {
        esquecerFotos(v, {for (final x in _lidas) x.nome});
      } else {
        aplicarOpcoes(v, {for (final (i, x) in _lidas.indexed) if (!_opcoes[i].fora) x.nome: _opcoes[i]});
      }
      _lembra();
      casa.armazem.mudar(v, () {});
      if (mounted) Navigator.pop(context, v);
    } catch (e) {
      debugPrint('[PINSTALGIA_FOTOS] $e');
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisarNaFolha(context, 'Não foi possível guardar as fotos.');
    }
  }

  void _lembra() {
    final casa = Casa.de(context);
    if (casa.definicoes.comeco != _comeco) casa.aoMudar(casa.definicoes.com(comeco: _comeco));
  }

  void _outraFrase(int passo) => setState(() {
        final l = _comecos;
        _comeco = l[(l.indexOf(_comeco) + passo) % l.length];
        _semFotos();
        if (_nome.text == _sugerido) _nome.clear();
        _sugerido = '';
      });

  void _guardar() {
    final nome = _nome.text.trim(), casa = Casa.de(context), v = widget.v;
    if (nome.isEmpty) {
      avisarNaFolha(context, 'Falta o nome da viagem');
      return;
    }
    if (v == null && _porFotos) {
      _guardarComFotos(nome);
      return;
    }
    final n = _semDatas ? 1 : (int.tryParse(_dias.text) ?? 1).clamp(1, 90);
    final inicio = _semDatas ? DateTime(_inicio.year, _inicio.month) : _inicio;
    if (v == null) {
      final o = _onde;
      final nova = Viagem(nome, inicio, List.generate(n, (_) => Dia()),
          local: o == null ? 'Destino por definir' : casa.cartas.lugares?.paisDe(o.coord) ?? '',
          feita: _feita,
          semDatas: _feita && _semDatas,
          cor: _cor,
          centro: o?.coord)
        ..com = _com
        ..quem = _nomes;
      if (!_feita) nova.espera = _espera.text.trim();
      if (o != null) nova.dias.first.paragens.add(Paragem(o.nome, o.coord));
      if (casa.definicoes.lar case final lar? when !nova.semDatas) partirDeCasa(nova, lar, ida: _deCasa, volta: _aCasa);
      _lembra();
      casa.armazem.mudar(nova, () {});
      Navigator.pop(context, nova);
      return;
    }
    final viva = casa.armazem.viagem(v.id) ?? v, antes = viva.dias.length;
    final anular = casa.armazem.mudar(viva, () {
      viva
        ..nome = nome
        ..inicio = inicio
        ..com = _com
        ..quem = _nomes
        ..cor = _cor;
      // Um plano que aconteceu continua a lembrar-se do que ficou por ver.
      if (_feita && !viva.memoria()) viva.aconteceu = true;
      if (!_feita) {
        viva
          ..feita = false
          ..aconteceu = false;
      }
      while (viva.dias.length < n) {
        viva.dias.add(Dia());
      }
      if (viva.dias.length > n) viva.dias.removeRange(n, viva.dias.length);
    });
    Navigator.pop(context, viva);
    avisar(
        context,
        n < antes
            ? 'Viagem encurtada'
            : 'Viagem guardada',
        anular: anular);
  }

  /// Quem vai a solo não leva nomes.
  String get _nomes => _com == Companhia.solo ? '' : limpo(_quem.text, 200);

  void _apagar() => apagarViagem(context, widget.v!);

  @override
  Widget build(BuildContext context) {
    final nova = widget.v == null, comFotos = nova && _porFotos, semNenhum = _semNenhum, plano = _plano, r = _rascunho;
    final cabeca = [
      Separadores(const [(false, 'Vou fazer'), (true, 'Já aconteceu')], _feita, (f) => setState(() {
            _feita = f;
            if (!f && nova) _semDatas = false;
            if (!_comecos.contains(_comeco)) {
              _comeco = 'zero';
              _semFotos();
            }
            _escreveData();
          })),
      const SizedBox(height: 12),
      if (nova) ...[
        Row(children: [
          Transform.translate(offset: const Offset(-12, 0), child: BotaoIcone(Tracos.voltar, 'Outra forma de começar', _ocupado ? null : () => _outraFrase(-1), cor: context.tons.suave)),
          Expanded(
              child: Semantics(
                  liveRegion: true, child: Text(_frases[_comeco]!.$1, textAlign: TextAlign.center, style: context.titulo(25).copyWith(height: 1.15)))),
          Transform.translate(
              offset: const Offset(12, 0), child: BotaoIcone(Tracos.voltar, 'Seguinte forma de começar', _ocupado ? null : () => _outraFrase(1), virado: true, cor: context.tons.suave)),
        ]),
        Text(_frases[_comeco]!.$2, textAlign: TextAlign.center, style: context.italico),
        const SizedBox(height: 18),
      ],
    ];
    // Até haver fotos ou um mapa, só interessa escolhê-los.
    if (nova && _comeco == 'mapa' || comFotos && _fotos == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        ...cabeca,
        if (_comeco == 'mapa')
          Botao('Escolher ficheiro', () async {
            final v = await viagemDeUmMapa(context, feita: _feita);
            if (v == null || !mounted) return;
            _lembra();
            Navigator.pop(context, v);
          }, cheio: true)
        else
          Botao('Escolher fotos', _escolherFotos, cheio: true),
        const SizedBox(height: 8),
      ]);
    }
    Widget resumo(String texto, String acao, VoidCallback f) => Container(
          constraints: const BoxConstraints(minHeight: 50),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
          child: Row(children: [Expanded(child: Text(texto, style: context.nome.copyWith(fontSize: 18))), const SizedBox(width: 10), Ligacao(acao, _ocupado ? null : f, corpo: 16)]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ...cabeca,
      if (comFotos) ...[
        resumo([conta(_lidas.length - _fora, 'foto', 'fotos'), if (r != null) periodo(r)].join(', '), 'Mudar', _escolherFotos),
        if (plano == null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('A carregar o mapa, para reconhecer os sítios…', style: context.italico))
        else if (!semNenhum && r != null)
          resumo('${conta(plano.novos.where((s) => s.usar).length, 'sítio', 'sítios')} em ${conta({for (final s in plano.novos) if (s.usar) s.dia}.length, 'dia', 'dias')}', 'Rever', _rever),
        if (_semLocal > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                semNenhum
                    ? 'Não trazem o local. Indica em baixo onde foi.'
                    : '${conta(_semLocal, 'foto', 'fotos')} sem local. ${_soLocais ? (_semLocal == 1 ? 'Fica' : 'Ficam') + ' de fora' : (_semLocal == 1 ? 'Fica' : 'Ficam') + ' junto das tiradas à mesma hora'}.',
                style: context.nota.copyWith(fontSize: 15)),
          ),
        const SizedBox(height: 18),
      ],
      Campo('Nome da viagem', _nome, dica: _feita ? 'Por exemplo, Verão na Galiza' : 'Por exemplo, Minho de comboio'),
      if (nova && (!comFotos || semNenhum))
        Procura(_feita ? 'Onde foi' : 'Onde começa', (a) => _onde = a, dica: 'Procurar localidade', limpar: false),
      if (!comFotos) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Campo(_semDatas ? 'Mês (escolhe um dia qualquer)' : 'Primeiro dia', _data, aoTocar: () async {
            final d = await escolherData(context, _inicio);
            if (d != null) {
              setState(() {
                _inicio = d;
                _verSePassou();
                _escreveData();
              });
            }
          }),
        ),
        if (!_semDatas) ...[
          const SizedBox(width: 18),
          SizedBox(width: 86, child: Campo('Dias', _dias, teclado: TextInputType.number)),
        ],
      ]),
      if (nova && _feita && !comFotos)
        CheckboxListTile(
          value: _semDatas,
          onChanged: (b) => setState(() {
            _semDatas = b ?? false;
            _escreveData();
          }),
          contentPadding: EdgeInsets.zero,
          checkboxShape: const RoundedRectangleBorder(),
          title: Text('Não me lembro dos dias certos', style: context.nome),
        ),
      if (nova && !comFotos && !_semDatas)
        if (Casa.de(context).definicoes.lar case final lar?)
          CheckboxListTile(
            value: _deCasa,
            onChanged: (b) => setState(() => _deCasa = b ?? false),
            contentPadding: EdgeInsets.zero,
            checkboxShape: const RoundedRectangleBorder(),
            title: Text('Sair de casa, ${lar.$1}', style: context.nome),
          ),
      if (nova && !comFotos && !_semDatas)
        if (Casa.de(context).definicoes.lar case final lar?)
          CheckboxListTile(
            value: _aCasa,
            onChanged: (b) => setState(() => _aCasa = b ?? false),
            contentPadding: EdgeInsets.zero,
            checkboxShape: const RoundedRectangleBorder(),
            title: Text('Voltar a casa, ${lar.$1}', style: context.nome),
            subtitle: Text('A casa não conta como sítio visitado', style: context.nota.copyWith(fontSize: 15)),
          ),
      if (nova && !_feita) Campo('O que esperas desta viagem', _espera, linhas: 2, dica: 'Opcional. No fim comparas com o que foi'),
      Seccao('Com quem',
          acao: Text(_com?.titulo ?? 'Opcional', style: context.italico.copyWith(fontSize: 17, color: _com == null ? context.tons.suave : context.tons.destaque))),
      Row(children: [
        for (final (x, desenho) in const [
          (Companhia.solo, Tracos.solo),
          (Companhia.dois, Tracos.dois),
          (Companhia.familia, Tracos.familia),
          (Companhia.amigos, Tracos.amigos),
          (Companhia.grupo, Tracos.grupo),
        ])
          Expanded(
            child: Semantics(
              button: true,
              selected: _com == x,
              label: x.titulo,
              // Tocar outra vez tira a escolha.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _com = _com == x ? null : x),
                child: Container(
                  height: 54,
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _com == x ? context.tons.destaque : const Color(0x00000000), width: 2))),
                  child: Center(child: Icone(desenho, cor: _com == x ? context.tons.destaque : context.tons.suave, tamanho: 27)),
                ),
              ),
            ),
          ),
      ]),
      if (_com != null && _com != Companhia.solo || _com == null && _quem.text.isNotEmpty) ...[
        const SizedBox(height: 18),
        Campo('Nomes, se quiseres', _quem, dica: 'Por exemplo, Marta e João'),
      ],
      const Seccao('Cor da viagem'),
      const SizedBox(height: 12),
      EscolhaDeCor(_cor, (c) => setState(() => _cor = c), comPadrao: true),
      const SizedBox(height: 18),
      Row(children: [
        if (!nova) ...[Expanded(child: Botao('Apagar', _apagar, perigo: true)), const SizedBox(width: 12)],
        Expanded(child: Botao(_ocupado ? 'A guardar…' : nova ? 'Criar viagem' : 'Guardar', _ocupado ? null : _guardar, cheio: true)),
      ]),
    ]);
  }
}

/// Escolher o ícone de um sítio. Devolve -1 para voltar ao automático.
Future<int?> escolherIcone(BuildContext context, int atual) => abrirFolha<int>(
    context,
    'Ícone',
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Align(alignment: Alignment.centerLeft, child: Ligacao('Deixar a app escolher', () => Navigator.pop(c, -1), corpo: 16)),
          for (final (nome, l) in gruposIcones) ...[
            Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(nome, style: c.italico)),
            GrelhaDeIcones(l, atual, (i) => Navigator.pop(c, i)),
          ],
        ]));

/// Aviso que se vê mesmo com uma folha aberta.
Future<void> avisarNaFolha(BuildContext context, String texto) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: c.tons.papel,
        shape: const RoundedRectangleBorder(),
        content: Text(texto, style: c.corpo),
        actions: [Ligacao('Está bem', () => Navigator.pop(c))],
      ),
    );

/// Mudar o nome, a hora, o ícone, o dia e o país de uma paragem.
Future<void> folhaDaParagem(BuildContext context, Viagem v, Paragem p) =>
    abrirFolha<void>(context, p.nome, (_) => _FolhaParagem(v, p));

/// Escolhe outra vez no mapa onde fica um sítio.
Future<void> mudarNoMapa(BuildContext context, Viagem v, Paragem p) async {
  final r = await escolherNoMapa(context, p.nome, onde: p.coord);
  if (r == null || !context.mounted) return;
  final a = Casa.de(context).armazem, viva = a.viagem(v.id), alvo = viva?.paragens.where((x) => x.id == p.id).firstOrNull;
  if (viva == null || alvo == null) return;
  avisar(context, 'Sítio mudado', anular: a.mudar(viva, () {
    alvo
      ..coord = r.coord
      ..pais = '';
    // O que se desenhou à mão acabava no sítio antigo.
    for (final d in viva.dias) {
      d.desenhos.removeWhere((k, _) => k.contains(alvo.id));
    }
  }));
}

/// A paragem passa a ser o alojamento dessa noite.
void dormirAqui(BuildContext context, Viagem v, Paragem p) {
  final a = Casa.de(context).armazem, d = v.dias.where((d) => d.paragens.contains(p)).firstOrNull;
  if (d == null) return;
  final dia = v.dias.indexOf(d), noite = dia.clamp(0, v.dias.length < 2 ? 0 : v.dias.length - 2), sai = p.fotos.isEmpty && p.texto.isEmpty;
  avisar(context, 'Alojamento da noite de ${v.data(noite).day}. As outras noites marcam-se em “${v.memoria() ? 'Onde dormiste' : 'Onde dormes'}”.', anular: a.mudar(v, () {
    final ja = v.alojamentos.where((y) => y.coord == p.coord).firstOrNull ?? Alojamento(p.nome, p.coord, morada: p.morada);
    v.dormirEm(ja, {...ja.noites, noite});
    if (sai) d.paragens.remove(p);
  }));
}

void apagarParagem(BuildContext context, Viagem v, Paragem p) {
  final a = Casa.de(context).armazem, anular = a.mudar(v, () {
    for (final d in v.dias) {
      d.paragens.remove(p);
    }
  });
  avisar(context, 'Sítio apagado', anular: anular);
}

class _FolhaParagem extends StatefulWidget {
  const _FolhaParagem(this.v, this.p);
  final Viagem v;
  final Paragem p;

  @override
  State<_FolhaParagem> createState() => _FolhaParagemState();
}

class _FolhaParagemState extends State<_FolhaParagem> {
  late final _nome = TextEditingController(text: widget.p.nome), _hora = TextEditingController(text: widget.p.hora);
  late String _pais = widget.p.pais;
  late int? _icone = widget.p.icone;
  late bool _favorito = widget.p.favorito;
  late bool? _passagem = widget.p.passagem;
  late int _dia = widget.v.dias.indexWhere((d) => d.paragens.any((p) => p.id == widget.p.id));

  @override
  void dispose() {
    for (final c in [_nome, _hora]) {
      c.dispose();
    }
    super.dispose();
  }

  (Viagem, Dia, Paragem)? _viva() {
    final v = Casa.de(context).armazem.viagem(widget.v.id);
    for (final d in v?.dias ?? const <Dia>[]) {
      for (final p in d.paragens) {
        if (p.id == widget.p.id) return (v!, d, p);
      }
    }
    return null;
  }

  void _guardar() {
    final a = Casa.de(context).armazem, x = _viva();
    Navigator.pop(context);
    if (x == null) return;
    a.mudar(x.$1, () {
      final p = x.$3;
      final novo = _nome.text.trim();
      if (novo.isNotEmpty && novo != p.nome) {
        p.nome = novo;
        p.auto = 0;
      }
      p
        ..hora = _hora.text
        ..pais = _pais
        ..icone = _icone
        ..favorito = _favorito
        ..passagem = _passagem;
      if (_dia >= 0 && _dia < x.$1.dias.length && !identical(x.$1.dias[_dia], x.$2)) {
        x.$2.paragens.remove(p);
        juntarAoDia(x.$1, _dia, p);
      }
    });
  }

  Future<void> _escolherHora() async {
    final h = _hora.text.split(':').map(int.tryParse).toList();
    final r = await showTimePicker(
      context: context,
      initialTime: h.length == 2 && h[0] != null && h[1] != null
          ? TimeOfDay(hour: h[0]!, minute: h[1]!)
          : const TimeOfDay(hour: 9, minute: 0),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
    );
    if (r != null) {
      _hora.text = '${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartas = Casa.de(context).cartas, automatico = cartas.codigoDe(widget.p.coord), t = context.tons;
    final e = especieDe(Paragem(widget.p.nome, widget.p.coord, icone: _icone, passagem: _passagem)
      ..casa = widget.p.casa
      ..transito = widget.p.transito, cartas.lugares);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: Campo('Nome', _nome)),
        const SizedBox(width: 18),
        SizedBox(width: 86, child: Campo('Hora', _hora, aoTocar: _escolherHora)),
      ]),
      Row(children: [
        SeloPonto(e.icone, passagem: e.passagem, mundial: e.mundial > 0, favorito: _favorito),
        const SizedBox(width: 12),
        Expanded(
          child: Ligacao(e.icone < 0 ? 'Escolher ícone' : iconesPontos[e.icone].nome, () async {
            final i = await escolherIcone(context, e.icone);
            if (i != null && mounted) setState(() => _icone = i < 0 ? null : i);
          }, corpo: 16),
        ),
        BotaoIcone(Tracos.coracao, _favorito ? 'Tirar dos favoritos' : 'Pôr nos favoritos', () => setState(() => _favorito = !_favorito),
            cheio: _favorito, cor: _favorito ? t.favorito : t.suave),
      ]),
      if (patrimonioDe(e, cartas.lugares) case final m?)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(m.nome == widget.p.nome ? 'Património Mundial' : 'Património Mundial: ${m.nome}', style: context.nota))
      else if (e.dentro.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Dentro de ${e.dentro}, Património Mundial', style: context.nota)),
      if (e.passagem || _passagem == false)
        CheckboxListTile(
          value: _passagem == false,
          onChanged: (b) => setState(() => _passagem = b ?? false ? false : null),
          contentPadding: EdgeInsets.zero,
          checkboxShape: const RoundedRectangleBorder(),
          title: Text('Conta como visita', style: context.nome),
          subtitle: Text(widget.p.casa ? 'A casa é só o ponto de partida' : widget.p.transito ? 'Aqui só apanhaste o transporte' : 'Aeroportos, portos e estações são só de passagem', style: context.nota.copyWith(fontSize: 15)),
        )
      else
        const SizedBox(height: 10),
      if (widget.v.dias.length > 1) ...[
        Text('Dia', style: context.italico),
        const SizedBox(height: 6),
        EscolhaDeDia(widget.v, _dia, (i) => setState(() => _dia = i ?? _dia), semDia: false),
        const SizedBox(height: 16),
      ],
      if (_pais.isNotEmpty || automatico.isNotEmpty) ...[
        Row(children: [
          Bandeira(_pais.isEmpty ? automatico : _pais, largura: 28),
          const SizedBox(width: 12),
          Expanded(child: Text(paises[_pais.isEmpty ? automatico : _pais] ?? 'País', style: context.nome)),
          Ligacao('Mudar', () async {
            final c = await escolherPais(context, automatico);
            if (c != null && mounted) setState(() => _pais = c);
          }),
        ]),
        const SizedBox(height: 12),
      ],
      Row(children: [
        Expanded(
            child: Botao('Guardar', _guardar, cheio: true)),
      ]),
    ]);
  }
}
