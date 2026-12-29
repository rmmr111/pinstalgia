import 'package:flutter/material.dart';

import '../dados/cabo.dart';
import '../dados/especie.dart';
import '../dados/lar.dart';
import '../dados/modelos.dart';
import '../dados/ordem_do_dia.dart';
import '../dados/palavras.dart';
import '../dados/pontos.dart';
import '../dados/resumo.dart';
import '../dados/sugestoes.dart' show Sugestoes;
import '../dados/terras.dart';
import '../dados/trajeto.dart';
import '../mapa/cartografia.dart';
import '../mapa/geo.dart';
import '../ui/casa.dart';
import '../ui/diario.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/palco.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'album.dart' show popupDaFoto;
import 'arrumar.dart';
import 'dormir.dart';
import 'escolher_sitio.dart';
import 'ficheiros.dart';
import 'folhas.dart';
import 'linha.dart';
import 'mundo.dart';
import 'percurso.dart';
import 'ponto.dart';
import 'ruas.dart';
import 'sitio.dart';
import 'sugeridos.dart';
import 'viagem.dart';

enum _Que { cabeca, partida, regresso, dia, passagem, nota, ida, sitio, volta, vazio, arrumar, dormir, porLocalizar, ordem, sugere, fora, semDia, ponto, fim }

/// Uma linha da página: o que é, de que dia e a sua ordem.
class _Linha {
  const _Linha(this.que, this.dia, [this.n = 0]);
  final _Que que;
  final int dia, n;
}

/// O diário numa só página: o balanço e os dias, abertos uns a seguir aos outros.
class ParteViagem extends StatefulWidget {
  const ParteViagem(this.id, this.dia, this.aoDia, {super.key, required this.aoDesenhar, required this.aoConfirmar, this.mostra});

  /// Um sítio escolhido no mapa ao lado, e a vez em que foi pedido.
  final (String, int)? mostra;
  final String id;
  final int? dia;
  final ValueChanged<int?> aoDia;

  /// Desenhar à mão um troço: passa para o mapa. Dia e posição.
  final void Function(int, int) aoDesenhar;

  /// A pessoa disse que a viagem aconteceu.
  final VoidCallback aoConfirmar;

  @override
  State<ParteViagem> createState() => _ParteViagemState();
}

class _ParteViagemState extends State<ParteViagem> {
  final _lista = GlobalKey(), _dias = <int, GlobalKey>{};
  final _rolo = ScrollController();

  bool _comecou = false;

  /// Os mesmos números do mapa, seguidos na viagem toda.
  Map<Paragem, int> _numeros = const {};

  /// Abre ou fecha dias. Fica guardado na viagem.
  void _fechar(Viagem v, Iterable<int> dias, bool fecha) {
    final l = [for (final i in dias) if (i < v.dias.length && v.dias[i].fechado != fecha) i];
    if (l.isEmpty) return;
    Casa.de(context).armazem.mudar(v, () {
      for (final i in l) {
        v.dias[i].fechado = fecha;
      }
    });
  }

  /// O dia mudou porque a pessoa andou na página: não é preciso voltar a andar com ela.
  bool _peloRolo = false, _aRolar = false;

  static const _lado = EdgeInsets.symmetric(horizontal: 22);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comecou) return;
    _comecou = true;
    final v = Casa.de(context).armazem.viagem(widget.id);
    if (v == null) return;
    if (widget.dia != null) WidgetsBinding.instance.addPostFrameCallback((_) => _vaiAoDia(widget.dia, Duration.zero));
  }

  @override
  void dispose() {
    _rolo.dispose();
    super.dispose();
  }

  /// O lugar de cada sítio na página, para o mapa ao lado a poder levar até ele.
  final _sitios = <String, GlobalKey>{};

  Future<void> _vaiAoSitio(String id) async {
    final v = Casa.de(context).armazem.viagem(widget.id), i = v?.dias.indexWhere((d) => d.paragens.any((p) => p.id == id)) ?? -1;
    if (v == null || i < 0) return;
    if (v.dias[i].fechado) {
      _fechar(v, [i], false);
      await WidgetsBinding.instance.endOfFrame;
    }
    final c = _sitios[id]?.currentContext;
    if (!mounted || c == null || !c.mounted) return;
    _aRolar = true;
    await Scrollable.ensureVisible(c, alignment: .3, duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260), curve: Curves.easeOut);
    // O fim deste movimento ainda está a ser contado, e não é da pessoa.
    WidgetsBinding.instance.addPostFrameCallback((_) => _aRolar = false);
  }

  @override
  void didUpdateWidget(ParteViagem o) {
    super.didUpdateWidget(o);
    if (widget.mostra case final m? when m != o.mostra) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _vaiAoSitio(m.$1);
      });
    }
    if (o.dia == widget.dia) return;
    final rolar = !_peloRolo;
    _peloRolo = false;
    if (!rolar) return;
    final v = Casa.de(context).armazem.viagem(widget.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && v != null && widget.dia != null) _fechar(v, [widget.dia!], false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _vaiAoDia(widget.dia, const Duration(milliseconds: 260)));
  }

  Future<void> _vaiAoDia(int? i, Duration d) async {
    if (!mounted || !_rolo.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) d = Duration.zero;
    _aRolar = true;
    final c = i == null ? null : _dias[i]?.currentContext;
    if (i == null) {
      d == Duration.zero ? _rolo.jumpTo(0) : await _rolo.animateTo(0, duration: d, curve: Curves.easeOut);
    } else if (c != null) {
      await Scrollable.ensureVisible(c, duration: d, curve: Curves.easeOut);
    }
    _aRolar = false;
  }

  /// O dia que está no topo da página passa a ser o dia escolhido.
  void _seguir() {
    final caixa = _lista.currentContext?.findRenderObject();
    if (_aRolar || caixa is! RenderBox || !_rolo.hasClients) return;
    int? dia;
    if (_rolo.offset > 4) {
      final topo = caixa.localToGlobal(Offset.zero).dy + 90;
      for (final e in _dias.entries.toList()..sort((a, b) => a.key - b.key)) {
        final r = e.value.currentContext?.findRenderObject();
        if (r is RenderBox && r.attached && r.localToGlobal(Offset.zero).dy < topo) dia = e.key;
      }
    }
    if (dia == widget.dia) return;
    _peloRolo = true;
    widget.aoDia(dia);
  }

  // ---------- juntar ----------

  /// Põe um sítio num dia, ou à parte quando não tem dia.
  /// Com [semVoltas], entra onde obriga a andar menos. Senão, no fim do dia.
  void _juntar(Casa casa, Viagem v, Paragem p, int? dia, {Ponto? de, bool semVoltas = false}) {
    Lugarzinho? x;
    final anular = casa.armazem.mudar(v, () {
      if (de != null) v.pontos.removeWhere((x) => x.id == de.id);
      if (dia == null) {
        v.pontos.add(Ponto(p.nome, p.coord, p.icone ?? 8, morada: p.morada));
      } else if (semVoltas) {
        x = juntarAoTrajeto(v, p, dia);
      } else {
        juntarAoDia(v, dia, p);
      }
      if (v.local.isEmpty || v.local == 'Destino por definir') v.local = casa.cartas.lugares?.paisDe(p.coord) ?? v.local;
    });
    if (dia != null) _fechar(v, [dia], false);
    avisar(context, x != null ? '${p.nome} entrou ${ondeEntrou(v, x!)}' : dia == null ? '${p.nome}, sem dia marcado' : v.semDatas ? '${p.nome} adicionado' : '${p.nome}, dia ${v.data(dia).day}', anular: anular);
  }

  Coord? _perto(Viagem v, int dia) =>
      v.dias[dia].paragens.where((p) => !p.casa).lastOrNull?.coord ??
      v.dias.take(dia).expand((d) => d.paragens).where((p) => !p.casa).lastOrNull?.coord ??
      v.paragens.where((p) => !p.casa).firstOrNull?.coord ??
      v.centro ??
      v.paragens.firstOrNull?.coord;

  Future<void> _procurar(Casa casa, Viagem v, int dia) async {
    final a = await abrirFolha<Object>(
        context,
        v.semDatas ? 'Um sítio' : 'Um sítio no dia ${v.data(dia).day}',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              // Por cima da procura, para o teclado não a tapar.
              Align(alignment: Alignment.centerLeft, child: Ligacao('Marcar no mapa', () => Navigator.pop(c, 'mapa'))),
              const SizedBox(height: 10),
              Procura('Nome, morada ou localidade', (a) => Navigator.pop(c, a),
                  foco: true, rede: true, dica: 'Por exemplo, Museu do Louvre', perto: _perto(v, dia)),
            ]));
    if (!mounted) return;
    if (a == 'mapa') return _marcar(casa, casa.armazem.viagem(v.id) ?? v, dia);
    if (a is Achado) _juntar(casa, casa.armazem.viagem(v.id) ?? v, paragemDoAchado(a), dia);
  }

  /// O que o "+" adiciona. Vai para o dia que está à vista. No topo, em "Tudo", é para a viagem toda.
  Future<void> _mais(Casa casa, String id, int? dia) async {
    final v = casa.armazem.viagem(id);
    if (v == null) return;
    // Só com um dia não há nada que perguntar.
    if (v.dias.length < 2) dia = 0;
    final que = await escolherPalavra<String>(
        context,
        'Adicionar',
        [
          if (viveu(v)) ('Fotos', '', 'fotos'),
          if (viveu(v)) ('Localizações das fotos', 'Cria os sítios, sem guardar as fotos', 'locais'),
          ('Um sítio', 'Procurar ou marcar no mapa', 'procurar'),
          ('Monumentos por perto', '', 'perto'),
          ('Sítios de um ficheiro', 'KML, KMZ, GPX ou CSV. Entram sem dia marcado', 'ficheiro'),
          ('Alojamento', 'Adicionar ou mudar', 'dormir'),
        ],
        cabeca: v.dias.length < 2
            ? null
            : (c) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Expanded(child: Text(dia == null ? 'A toda a viagem' : nomeDoDia(v, dia), style: c.italico.copyWith(fontSize: 17))),
                    Ligacao(dia == null ? 'Escolher o dia' : 'Outro dia', () => Navigator.pop(c, 'dia'), corpo: 15),
                  ]),
                ));
    if (que == null || !mounted) return;
    if (que == 'dia') {
      final d = await _queDia(v);
      if (d != null && mounted) await _mais(casa, id, d);
      return;
    }
    if (que == 'fotos') return juntarFotosPorDia(context, v, v.semDatas ? null : dia);
    if (que == 'locais') return acertarPelasFotos(context, v, v.semDatas ? null : dia);
    if (que == 'ficheiro') return importarPontos(context, v);
    if (que == 'dormir') return alojamentoDoDia(context, v, dia);
    final i = dia ?? await _queDia(v);
    if (i == null || !mounted) return;
    switch (que) {
      case 'procurar':
        await _procurar(casa, v, i);
      case 'perto':
        await verSugestoes(context, v, i);
    }
  }

  Future<int?> _queDia(Viagem v) => escolherPalavra<int>(context, 'Em que dia?', [
        for (final (i, d) in v.dias.indexed) (nomeDoDia(v, i), d.paragens.isEmpty ? '' : tituloPorTerras(v, d, Casa.de(context).cartas.lugares), i),
      ]);

  Future<void> _marcar(Casa casa, Viagem v, int i) async {
    final d = v.dias[i];
    final a = await escolherNoMapa(context, 'Onde é', perto: [for (final p in d.paragens) p.coord, if (d.paragens.isEmpty) if (_perto(v, i) case final c?) c]);
    if (a == null || !mounted) return;
    final nome = a.nome.isNotEmpty ? a.nome : casa.cartas.lugares?.nomeDe(a.coord) ?? 'Sítio';
    _juntar(casa, casa.armazem.viagem(v.id) ?? v, paragemDoAchado(Achado(nome, a.coord, lugar: a.lugar, morada: a.morada, web: a.web)), i);
  }

  static String _perguntaDaPonta(Viagem v, bool ida) => viveu(v) ? (ida ? 'De onde partiste?' : 'Aonde voltaste?') : (ida ? 'De onde partes?' : 'Aonde voltas?');

  /// De onde se parte ou aonde se volta: a casa, outro sítio ou nada.
  Future<void> _ponta(Casa casa, Viagem v, bool ida) async {
    final antes = ida ? partidaDe(v) : regressoDe(v), lar = v.casa ?? casa.definicoes.lar;
    void poe(Paragem? nova, String texto) {
      final viva = casa.armazem.viagem(v.id);
      if (viva == null || !mounted) return;
      avisar(context, texto, anular: casa.armazem.mudar(viva, () {
        if (nova?.casa ?? false) viva.semCasa = false;
        porPonta(viva, nova, ida: ida);
      }));
    }

    Future<void> outro() async {
      final a = await abrirFolha<Achado>(context, _perguntaDaPonta(v, ida),
          (c) => Procura('Cidade, estação ou morada', (a) => Navigator.pop(c, a), foco: true, rede: true, dica: 'Por exemplo, Porto'));
      if (a != null) poe(Paragem(a.nome, a.coord, passagem: true, morada: a.morada), ida ? 'Partida de ${a.nome}' : 'Regresso a ${a.nome}');
    }

    await menu(context, ida ? 'Partida' : 'Regresso', [
      (Tracos.lar, lar == null ? 'Casa' : 'Casa, ${lar.$1}', () async {
        var l = lar;
        if (l == null) {
          await folhaDaCasa(context);
          if (!mounted) return;
          l = Casa.de(context).definicoes.lar;
        }
        if (l != null) poe(Paragem(l.$1, l.$2)..casa = true, ida ? 'Partida de ${l.$1}' : 'Regresso a ${l.$1}');
      }, false),
      (Tracos.pino, 'Outro sítio', outro, false),
      if (antes != null) ...[
        if (antes.fotos.isNotEmpty || antes.texto.isNotEmpty) (Tracos.imagem, 'Ver o que guardaste daqui', () => abrirSitio(context, v, antes), false)
        else (Tracos.fechar, 'Nenhum', () => poe(null, ida ? 'Sem partida' : 'Sem regresso'), false),
      ],
    ]);
  }

  // ---------- mudar ----------

  void _mover(Casa casa, Viagem v, List<_Linha> linhas, int de, int para) {
    if (para > de) para--;
    if (de == para) return;
    final x = linhas[de];
    if (x.que != _Que.sitio && x.que != _Que.ponto) return;
    final resto = [...linhas]..removeAt(de);
    // A partida e o regresso têm linha própria: ninguém passa para antes nem para depois deles.
    final antes = partidaDe(v) == null ? 0 : 1, fim = regressoDe(v) == null ? 0 : 1;
    var dia = 0, n = antes, semDia = false;
    for (final l in resto.take(para)) {
      if (l.que == _Que.dia) {
        dia = l.dia;
        // Num dia fechado, fica no fim.
        n = v.dias[dia].fechado ? v.dias[dia].paragens.length - (dia == v.dias.length - 1 ? fim : 0) : dia == 0 ? antes : 0;
      } else if (l.que == _Que.sitio || l.que == _Que.ponto) {
        n++;
      } else if (l.que == _Que.semDia) {
        semDia = true;
        n = 0;
      }
    }
    if (x.que == _Que.sitio) {
      final d = v.dias[x.dia], p = d.paragens[x.n];
      if (semDia) {
        if (p.fotos.isNotEmpty || p.texto.isNotEmpty) return avisar(context, 'Este sítio tem fotos ou notas, por isso fica num dia');
        avisar(context, '${p.nome}, sem dia marcado', anular: casa.armazem.mudar(v, () {
          d.paragens.removeAt(x.n);
          v.pontos.insert(n.clamp(0, v.pontos.length), Ponto(p.nome, p.coord, p.icone ?? 8, favorito: p.favorito, morada: p.morada, nota: p.plano));
        }));
        return;
      }
      if (dia == x.dia) {
        n = n.clamp(0, d.paragens.length - 1);
        if (n == x.n) return;
        avisar(context, 'Ordem alterada', anular: casa.armazem.mudar(v, () => d.mover(x.n, n)));
        return;
      }
      avisar(context, v.semDatas ? 'Ordem alterada' : '${p.nome} passou para o dia ${v.data(dia).day}', anular: casa.armazem.mudar(v, () {
        d.paragens.removeAt(x.n);
        juntarAoDia(v, dia, p, onde: n);
      }));
      return;
    }
    final q = v.pontos[x.n];
    if (semDia) {
      casa.armazem.mudar(v, () => v.pontos.insert(n.clamp(0, v.pontos.length - 1), v.pontos.removeAt(x.n)));
      return;
    }
    avisar(context, v.semDatas ? '${q.nome} no percurso' : '${q.nome} passou para o dia ${v.data(dia).day}', anular: casa.armazem.mudar(v, () {
      v.pontos.removeAt(x.n);
      juntarAoDia(v, dia, paragemDoPonto(q, memoria: v.memoria()), onde: n);
    }));
  }

  Future<void> _transporte(Casa casa, Viagem v, int i, int n, Troco x) async {
    final p = v.dias[i].paragens[n];
    final r = await escolherTransporte(context, v, x, desenhar: true);
    if (r == null || !mounted) return;
    final viva = casa.armazem.viagem(v.id), alvo = viva?.paragens.where((q) => q.id == p.id).firstOrNull;
    if (viva == null || alvo == null) return;
    if (r.$2) return widget.aoDesenhar(i, n);
    if (r.$1 == alvo.seguinte) return;
    casa.armazem.mudar(viva, () => alvo.seguinte = r.$1);
    // Com o mapa da cidade no telemóvel, acha-se logo a linha e as estações.
    if (r.$1 == Transporte.funicular) await casa.cartas.estacoes(viva, aoPartirEm(casa, viva.id));
  }

  /// A ordem em que se anda menos. Só muda se a pessoa quiser.
  Future<void> _verOrdem(Casa casa, Viagem v, int i, OrdemMelhor o) async {
    final l = casa.cartas.lugares;
    final r = await abrirFolha<bool>(context, 'Andar menos', (c) {
      var n = 0;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Por esta ordem poupas cerca de ${quilometros(o.poupa)}.${o.paragens.any((p) => p.hora.isNotEmpty) ? ' O que tem hora marcada fica no lugar.' : ''}', style: c.nota),
        const SizedBox(height: 10),
        for (final p in o.paragens)
          Container(
            constraints: const BoxConstraints(minHeight: 44),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.tons.linha))),
            child: Row(children: [
              SizedBox(width: 34, child: Text(visita(p, l) ? '${++n}' : '', style: c.nome.copyWith(color: c.tons.destaque))),
              Expanded(child: Text(p.nome, style: visita(p, l) ? c.nome.copyWith(fontSize: 18) : c.nota)),
              if (p.hora.isNotEmpty) Text(p.hora, style: c.italico),
            ]),
          ),
        const SizedBox(height: 16),
        Botao('Usar esta ordem', () => Navigator.pop(c, true), cheio: true),
        const SizedBox(height: 10),
        Botao('Deixar como está', () => Navigator.pop(c, false)),
      ]);
    });
    final viva = casa.armazem.viagem(v.id);
    if (r == null || !mounted || viva == null || i >= viva.dias.length) return;
    if (!r) {
      casa.armazem.mudar(viva, () => viva.escondidos.add(chaveDaOrdem(viva.dias[i])));
      return;
    }
    final por = {for (final p in viva.dias[i].paragens) p.id: p}, nova = [for (final p in o.paragens) if (por[p.id] case final x?) x];
    avisar(context, 'Ordem alterada', anular: casa.armazem.mudar(viva, () => porOrdem(viva, i, nova)));
  }

  Future<void> _transporteDaCama(Casa casa, Viagem v, int i, Troco x, bool ida) async {
    final r = await escolherTransporte(context, v, x);
    final viva = casa.armazem.viagem(v.id);
    if (r == null || viva == null || i >= viva.dias.length) return;
    casa.armazem.mudar(viva, () => ida ? viva.dias[i].ida = r.$1 : viva.dias[i].volta = r.$1);
  }

  /// Sai-se de um alojamento em terra. O que vem de outra cidade fica entre os dois dias.
  static bool _daCama(Casa casa, Viagem v, int i) => casa.cartas.passagem(v, i) == null && casa.cartas.voltas(v, i).$1 != null;

  /// De uma cidade para a outra, entre dois dias.
  Widget _passagem(Casa casa, Viagem v, int i) {
    final (a, b) = casa.cartas.passagem(v, i)!;
    final l = casa.cartas.lugares, e = casa.cartas.voltas(v, i).$1;
    final terras = nomesDasTerras(v, l);
    // O mesmo nome que se dá ao dia, para um bairro não passar por cidade.
    String nome(Paragem p) => p.transito || p.casa ? p.nome : (terras[p] ?? l?.cidadeEm(p.coord)?.nome ?? p.nome).replaceFirst(RegExp(r', sítio \d+$'), '');
    final igual = nome(a) == nome(b), de = igual ? a.nome : nome(a), para = igual ? b.nome : nome(b);
    void muda(void Function(Dia) f) {
      final viva = casa.armazem.viagem(v.id);
      if (viva != null && i < viva.dias.length) casa.armazem.mudar(viva, () => f(viva.dias[i]));
    }

    if (e == null) {
      return Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: Align(
              alignment: Alignment.centerLeft,
              child: Ligacao('Ligar $de a $para', () => muda((d) => d
                ..semPassagem = false
                ..semVolta = false), corpo: 16)));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _perna(v, e, () async {
        final r = await escolherTransporte(context, v, e, naoLigar: () => muda((d) => d.semPassagem = true));
        if (r != null) muda((d) => d.ida = r.$1);
      }, titulo: 'De $de para $para'),
    );
  }

  void _escreveDia(Viagem v, int i, bool vivida) => escreverNaViagem(context, v, nomeDoDia(v, i), v.dias[i].texto, (x, s) {
        if (i < x.dias.length) x.dias[i].texto = s;
      }, dica: vivida ? 'Um cheiro, uma conversa, um imprevisto' : 'Horários, reservas, ideias');

  // ---------- ecrã ----------

  static bool _eDasPontas(Viagem v, Paragem p) => !v.semDatas && (identical(p, partidaDe(v)) || identical(p, regressoDe(v)));

  List<_Linha> _linhas(Casa casa, Viagem v) => [
        const _Linha(_Que.cabeca, -1),
        if (!v.semDatas) const _Linha(_Que.partida, 0),
        for (final (i, d) in v.dias.indexed) ...[
          if (casa.cartas.passagem(v, i) != null && !(d.fechado && v.dias[i - 1].fechado)) _Linha(_Que.passagem, i),
          _Linha(_Que.dia, i),
          if (!d.fechado) ...[
            _Linha(_Que.nota, i),
            if (d.porArrumar.isNotEmpty) _Linha(_Que.arrumar, i),
            if (_daCama(casa, v, i)) _Linha(_Que.ida, i),
            for (var n = 0; n < d.paragens.length; n++)
              if (!_eDasPontas(v, d.paragens[n])) _Linha(_Que.sitio, i, n),
            if (d.paragens.every((p) => _eDasPontas(v, p))) _Linha(_Que.vazio, i),
            if (casa.cartas.voltas(v, i).$2 != null) _Linha(_Que.volta, i),
            if (v.dormida(i) != null) _Linha(_Que.dormir, i),
            if (v.porLocalizar.any((x) => x.dia == i)) _Linha(_Que.porLocalizar, i),
            if (melhorOrdem(v, i, casa.cartas.lugares) != null) _Linha(_Que.ordem, i),
            if (Sugestoes.pode(v) && !noMar(v, i)) _Linha(_Que.sugere, i),
          ],
        ],
        if (!v.semDatas) _Linha(_Que.regresso, v.dias.length - 1),
        if (Sugestoes.pode(v)) const _Linha(_Que.fora, 999),
        if (v.pontos.isNotEmpty) const _Linha(_Que.semDia, 999),
        for (var n = 0; n < v.pontos.length; n++) _Linha(_Que.ponto, 999, n),
        const _Linha(_Que.fim, 999),
      ];

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.id), dia = widget.dia;
        if (v == null || dia != null && dia >= v.dias.length) return const SizedBox();
        final l = _linhas(casa, v);
        _numeros = numerosDaViagem(v, casa.cartas.lugares);
        _dias.removeWhere((k, _) => k >= v.dias.length);
        return SizedBox.expand(
          key: _lista,
          child: ComMais('Adicionar', () => _mais(casa, v.id, widget.dia), child: Desliza(
            dia,
            v.dias.length,
            widget.aoDia,
            child: NotificationListener<ScrollEndNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _seguir();
                });
                return false;
              },
              child: ReorderableListView.builder(
                scrollController: _rolo,
                // Todas as linhas ficam feitas, para se poder saltar para qualquer dia.
                cacheExtent: 60000,
                padding: EdgeInsets.only(bottom: ComMais.espaco + MediaQuery.viewPaddingOf(context).bottom),
                buildDefaultDragHandles: false,
                itemCount: l.length,
                proxyDecorator: (w, _, __) => Material(color: context.tons.papel, shape: Border.all(color: context.tons.tinta), child: w),
                onReorder: (de, para) => _mover(casa, v, l, de, para),
                itemBuilder: (context, k) => _linha(casa, v, l[k], k),
              ),
            ),
          )),
        );
      });

  Widget _cabeca(Casa casa, Viagem v) {
    final mem = v.memoria(), l = casa.cartas.lugares, onde = casa.cartas.ondeFoi(v);
    final total = totalDaViagem(v, [for (var i = 0; i < v.dias.length; i++) ...casa.cartas.doDia(v, i)], (d) => sitiosDoDia(d, l));
    final todos = v.dias.every((d) => !d.fechado);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (v.recebida case final r?)
            Text(v.deCom.isEmpty ? r : '$r (${v.deCom[0].toLowerCase()}${v.deCom.substring(1)})', style: context.italico.copyWith(fontSize: 18, color: context.tons.destaque)),
          if (v.companhia.isNotEmpty) Text(v.companhia, style: context.italico.copyWith(fontSize: 18, color: context.tons.destaque)),
          Text(v.nome, style: context.titulo(38)),
          const SizedBox(height: 4),
          Text([onde, periodo(v)].where((s) => s.isNotEmpty).join(', '),
              style: context.italico.copyWith(fontSize: 18)),
          const SizedBox(height: 10),
          if (porConfirmar(v)) ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tons.linha))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Já aconteceu?', style: context.titulo(24)),
                const SizedBox(height: 4),
                Text('Até confirmares, fica nos planos. Depois ganha o álbum e o balanço, e conta para o mapa do mundo.', style: context.nota),
                const SizedBox(height: 12),
                Botao('Sim, já aconteceu', widget.aoConfirmar, cheio: true),
              ]),
            ),
            const SizedBox(height: 6),
          ],
          mem ? Balanco(v) : Expetativas(v),
          Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(total, style: context.italico))),
            if (v.dias.length > 1)
              Ligacao(todos ? 'Fechar dias' : 'Abrir dias', () => _fechar(v, [for (var i = 0; i < v.dias.length; i++) i], todos), corpo: 15),
          ]),
        ]),
      ),
    ]);
  }

  Widget _linha(Casa casa, Viagem v, _Linha x, int k) {
    final t = context.tons, i = x.dia, cartas = casa.cartas, mem = v.memoria(), vivida = viveu(v);
    switch (x.que) {
      case _Que.cabeca:
        return KeyedSubtree(key: const ValueKey('cabeca'), child: _cabeca(casa, v));
      case _Que.partida:
        final p = partidaDe(v), legs = cartas.trocos(v.dias.first);
        return Column(key: const ValueKey('partida'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _linhaDaPonta(casa, v, p, true),
          if (p != null && legs.isNotEmpty) _perna(v, legs.first, () => _transporte(casa, v, 0, 0, legs.first)),
        ]);
      case _Que.regresso:
        return KeyedSubtree(key: const ValueKey('regresso'), child: _linhaDaPonta(casa, v, regressoDe(v), false));
      case _Que.passagem:
        return KeyedSubtree(key: ValueKey('passagem$i'), child: _passagem(casa, v, i));
      case _Que.dia:
        final d = v.dias[i], on = !d.fechado, n = sitiosDoDia(d, cartas.lugares), f = d.paragens.fold(0, (n, p) => n + p.fotos.length);
        final andado = percorrido(cartas.doDia(v, i));
        final resumo = on
            ? [andado, horasDoDia(d)].where((s) => s.isNotEmpty).join(', ')
            : [if (n > 0) conta(n, 'sítio', 'sítios'), if (f > 0) conta(f, 'foto', 'fotos') else if (andado.isNotEmpty) andado].join(', ');
        return KeyedSubtree(
          key: ValueKey('dia$i'),
          child: Container(
            key: _dias[i] ??= GlobalKey(),
            margin: EdgeInsets.fromLTRB(22, on ? 10 : 0, 14, 0),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: t.tinta))),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  button: true,
                  expanded: on,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _fechar(v, [i], on),
                    child: Row(children: [
                      if (!v.semDatas)
                        SizedBox(
                            width: 56,
                            child: Text('${v.data(i).day}', style: context.titulo(38).copyWith(color: t.destaque, height: 1))),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(d.paragens.isEmpty && v.semDatas ? 'Momentos' : tituloPorTerras(v, d, cartas.lugares), style: context.nome.copyWith(fontSize: 21)),
                          Text(
                              [if (!v.semDatas) nomeDoDia(v, i).split(',').first.toLowerCase(), if (resumo.isNotEmpty) resumo].join(', '),
                              style: context.italico.copyWith(fontSize: 15, height: 1.25)),
                        ]),
                      ),
                      Icone(on ? Tracos.cima : Tracos.baixo, cor: t.suave, tamanho: 20),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ]),
          ),
        );
      case _Que.nota:
        return Padding(
          key: ValueKey('nota$i'),
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
          child: Nota(v.dias[i].texto, vivida ? 'Como foi este dia?' : 'Notas para este dia', () => _escreveDia(v, i, vivida)),
        );
      case _Que.arrumar:
        final n = v.dias[i].porArrumar.length;
        return Padding(
          key: ValueKey('arrumar$i'),
          padding: _lado,
          child: Align(
              alignment: Alignment.centerLeft,
              child: Ligacao('${conta(n, 'foto', 'fotos')} por arrumar', () => folhaPorArrumar(context, v, i), icone: Tracos.imagem, corpo: 16)),
        );
      case _Que.ida:
        final e = cartas.voltas(v, i).$1!, a = v.dormida(i - 1);
        return KeyedSubtree(
            key: ValueKey('ida$i'),
            child: _perna(v, e, () => _transporteDaCama(casa, v, i, e, true), nota: a == null ? '' : 'de ${a.nome}'));
      case _Que.volta:
        final e = cartas.voltas(v, i).$2!;
        return KeyedSubtree(key: ValueKey('volta$i'), child: _perna(v, e, () => _transporteDaCama(casa, v, i, e, false)));
      case _Que.sitio:
        final d = v.dias[i], p = d.paragens[x.n], legs = cartas.trocos(d);
        final numero = _numeros[p] ?? 0;
        return Column(key: ValueKey(p.id), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          ReorderableDelayedDragStartListener(index: k, child: _achavel(p.id, _sitio(casa, v, p, numero, vivida,
                  cima: x.n > (partidaDe(v) != null && i == 0 ? 1 : 0) || _daCama(casa, v, i), baixo: x.n < legs.length || cartas.voltas(v, i).$2 != null))),
          if (x.n < legs.length) _perna(v, legs[x.n], () => _transporte(casa, v, i, x.n, legs[x.n])),
        ]);
      case _Que.vazio:
        return Padding(
          key: ValueKey('vazio$i'),
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: Text(noMar(v, i) ? 'Um dia inteiro a navegar.' : aCaminho(v, i) ? 'Um dia inteiro a caminho.' : 'Ainda sem sítios.', style: context.italico),
        );
      case _Que.dormir:
        final a = v.dormida(i)!;
        return Container(
          key: ValueKey('dorme$i'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: _Fio.fundo(t.linha, cima: cartas.voltas(v, i).$2 != null),
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => folhaDoAlojamento(context, v, a: a),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(children: [
                  ColoredBox(color: t.papel, child: const SeloCama(lado: 28)),
                  const SizedBox(width: 14),
                  Expanded(child: Text(a.nome, style: context.nota.copyWith(fontSize: 17))),
                ]),
              ),
            ),
          ),
        );
      case _Que.porLocalizar:
        return Padding(key: ValueKey('falta$i'), padding: _lado, child: SeccaoPorLocalizar(v, i, () => localizarTudo(context, v)));
      case _Que.ordem:
        final o = melhorOrdem(v, i, cartas.lugares);
        return Padding(
          key: ValueKey('ordem$i'),
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: o == null
              ? const SizedBox()
              : Align(alignment: Alignment.centerLeft, child: Ligacao('Outra ordem poupa-te ${quilometros(o.poupa)}', () => _verOrdem(casa, v, i, o), corpo: 16)),
        );
      case _Que.sugere:
        return KeyedSubtree(key: ValueKey('sugere$i'), child: SugeridoNaZona(v, i));
      case _Que.fora:
        return KeyedSubtree(key: const ValueKey('fora'), child: ParaUmDiaFora(v));
      case _Que.semDia:
        return Padding(
          key: const ValueKey('semdia'),
          padding: _lado,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Seccao('Sem dia marcado', acao: v.pontos.length > 1 ? Ligacao('Ligar todos', () => ligarTodos(context, v), corpo: 15) : null),
            Text('Liga-os ao trajeto e entram no dia que passa mais perto. Também podes arrastá-los.', style: context.nota.copyWith(fontSize: 15)),
          ]),
        );
      case _Que.ponto:
        final p = v.pontos[x.n], e = especieDoPonto(p, cartas.lugares);
        return Padding(
          key: ValueKey('ponto${p.id}'),
          padding: _lado,
          child: ReorderableDelayedDragStartListener(
            index: k,
            child: _LinhaSimples(
                SeloPonto(p.icone, favorito: p.favorito, mundial: e.mundial > 0),
                p.nome,
                [
                  if (!mem && p.opcional) 'Se der tempo',
                  if (mem && ficouPorVer(v, p)) 'Ficou para a próxima',
                  if (e.mundial > 0) 'Património Mundial',
                ].join(', '),
                () => abrirPonto(context, v, p),
                fim: Ligacao('Ligar ao trajeto', () => ligarAoTrajeto(context, v, p), corpo: 15)),
          ),
        );
      case _Que.fim:
        return Padding(
          key: const ValueKey('fim'),
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            SeccaoPorLocalizar(v, null, () => localizarTudo(context, v)),
            SeccaoAcerto(v),
          ]),
        );
    }
  }

  /// Com o mapa ao lado, cada sítio pode ser procurado a partir de lá, e o escolhido fica marcado.
  Widget _achavel(String id, Widget w) => !Palco.largo(context)
      ? w
      : DecoratedBox(
          key: _sitios[id] ??= GlobalKey(),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(color: widget.mostra?.$1 == id ? context.tons.destaque.withOpacity(.12) : null),
          child: w);

  /// "Partida de Lisboa" ou, por preencher, só "Partida".
  Widget _linhaDaPonta(Casa casa, Viagem v, Paragem? p, bool ida) {
    final t = context.tons, l = casa.cartas.lugares;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _ponta(casa, v, ida),
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: p == null ? null : _Fio.fundo(t.linha, cima: !ida && v.dias.last.paragens.length > 1, baixo: ida && v.dias.first.paragens.length > 1),
          child: Row(children: [
            Container(width: 28, height: 28, alignment: Alignment.center, color: t.papel, child: p == null ? Icone(Tracos.lar, cor: t.suave, tamanho: 20) : SeloDePassagem(especieDe(p, l))),
            const SizedBox(width: 14),
            Expanded(
              child: p == null
                  ? Text(_perguntaDaPonta(v, ida), style: context.italico.copyWith(fontSize: 17))
                  : Text(ida ? 'Partida de ${p.nome}' : 'Regresso a ${p.nome}', style: context.nome),
            ),
          ]),
        ),
      ),
    );
  }

  /// O transporte, a distância e o tempo, na linha que liga dois sítios. Tocar muda o transporte.
  Widget _perna(Viagem v, Troco x, VoidCallback f, {String nota = '', String titulo = ''}) {
    final t = context.tons, fotos = eEstacao(x.a) && x.modo == Transporte.funicular ? x.a.fotos : const <String>[];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: titulo.isEmpty ? _Fio.fundo(t.linha, cima: true, baixo: true) : null,
      child: Row(children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: '${titulo.isEmpty ? 'Transporte' : titulo}: ${x.modo.nome}. Mudar',
            onTap: f,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: f,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 42),
                child: Row(children: [
                  Container(
                      width: 28,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      color: t.papel,
                      child: Icone(sinais[x.modo]!, cor: t.suave, tamanho: 20)),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (titulo.isNotEmpty) Text(titulo, style: context.nome.copyWith(fontSize: 18)),
                    Text([if (titulo.isNotEmpty) x.modo.nome, distanciaETempo(x), if (nota.isNotEmpty) nota].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.italico.copyWith(fontSize: 15)),
                  ])),
                ]),
              ),
            ),
          ),
        ),
        // Tiradas pelo caminho: são da viagem de funicular, e não de um sítio.
        for (final f in fotos.take(3))
          Padding(
            padding: const EdgeInsets.only(left: 5, top: 4, bottom: 4),
            child: SizedBox(width: 44, height: 44, child: Foto(f, corte: v.corteDe(f), descricao: 'Foto do caminho', aoTocar: () => popupDaFoto(context, v, f))),
          ),
        if (fotos.length > 3) Padding(padding: const EdgeInsets.only(left: 6), child: Text('+${fotos.length - 3}', style: context.italico.copyWith(fontSize: 15))),
      ]),
    );
  }

  /// O número fica a meio da foto, e a linha vai de círculo em círculo. As notas ficam por baixo, com a linha a passar ao lado.
  Widget _sitio(Casa casa, Viagem v, Paragem p, int numero, bool vivida, {required bool cima, required bool baixo}) {
    final t = context.tons, e = especieDe(p, casa.cartas.lugares), cabine = eEstacao(p);
    final texto = vivida && p.texto.isNotEmpty ? p.texto : p.plano, plano = texto == p.plano && p.plano.isNotEmpty;
    final nota = e.casa
        ? papelDaCasa(v, p)
        : [
            if (p.hora.isNotEmpty) p.hora,
            if (e.mundial > 0) 'Património Mundial',
            if (p.fotos.isNotEmpty && !cabine) conta(p.fotos.length, 'foto', 'fotos'),
            if (!e.passagem && vivida && p.fotos.isEmpty && p.texto.isEmpty) 'Junta uma foto ou uma nota',
          ].join(', ');
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          // Com o mapa ao lado, ele vai também até lá.
          if (Palco.largo(context)) NaViagem.de(context)?.noMapa(p.id);
          abrirSitio(context, v, p);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
            decoration: _Fio.fundo(t.linha, cima: cima, baixo: baixo),
            child: Row(children: [
              e.passagem
                  ? Container(width: 28, height: 28, alignment: Alignment.center, color: t.papel, child: SeloDePassagem(e))
                  : e.mundial > 0
                      ? ContornoDuplo(Numero(numero, favorito: p.favorito), cor: p.favorito ? t.favorito : null)
                      : Numero(numero, favorito: p.favorito),
              const SizedBox(width: 14),
              if (p.fotos.isNotEmpty && !cabine) ...[
                SizedBox(width: 68, height: 68, child: Foto(p.rosto!, corte: v.corteDe(p.rosto!), descricao: 'Foto de ${p.nome}')),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: p.nome),
                    if (p.favorito)
                      WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(padding: const EdgeInsets.only(left: 7), child: Icone(Tracos.coracao, cor: t.favorito, tamanho: 16, cheio: true))),
                  ]), style: e.passagem ? context.nota.copyWith(fontSize: 18, height: 1.3) : context.nome.copyWith(height: 1.25)),
                  if (nota.isNotEmpty) Text(nota, style: context.italico.copyWith(fontSize: 15, height: 1.25)),
                ]),
              ),
            ]),
          ),
          if (texto.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(64, 2, 22, 8),
              decoration: _Fio.fundo(t.linha, cima: baixo, baixo: baixo),
              child: Text(texto,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: context.corpo.copyWith(fontSize: 17, height: 1.4, color: plano && vivida ? t.suave : null, fontStyle: plano ? FontStyle.italic : null)),
            ),
        ]),
      ),
    );
  }
}

/// A linha que liga os sítios, por trás de cada linha da página: a metade de cima, a de baixo ou as duas.
class _Fio extends Decoration {
  const _Fio(this.cor, this.cima, this.baixo);
  static Decoration fundo(Color cor, {bool cima = false, bool baixo = false}) => _Fio(cor, cima, baixo);
  final Color cor;
  final bool cima, baixo;

  /// O meio dos círculos: 22 de margem e metade de 28.
  static const eixo = 36.0;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _PintorDoFio(this);

  @override
  bool operator ==(Object o) => o is _Fio && o.cor == cor && o.cima == cima && o.baixo == baixo;
  @override
  int get hashCode => Object.hash(cor, cima, baixo);
}

class _PintorDoFio extends BoxPainter {
  _PintorDoFio(this.f);
  final _Fio f;

  @override
  void paint(Canvas c, Offset o, ImageConfiguration i) {
    final h = i.size?.height ?? 0, x = o.dx + _Fio.eixo;
    if (!f.cima && !f.baixo) return;
    c.drawRect(Rect.fromLTRB(x - .6, o.dy + (f.cima ? 0 : h / 2), x + .6, o.dy + (f.baixo ? h : h / 2)), Paint()..color = f.cor);
  }
}

/// Selo, nome e nota, com uma ação opcional no fim.
class _LinhaSimples extends StatelessWidget {
  const _LinhaSimples(this.selo, this.nome, this.nota, this.aoTocar, {this.fim});
  final Widget selo;
  final String nome, nota;
  final VoidCallback aoTocar;
  final Widget? fim;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: aoTocar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Row(children: [
                  selo,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(nome, style: context.nome),
                      if (nota.isNotEmpty) Text(nota, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
        if (fim != null) fim!,
      ]);
}
