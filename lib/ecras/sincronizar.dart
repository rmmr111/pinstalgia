import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dados/loja.dart';
import '../dados/palavras.dart';
import '../dados/rede.dart';
import '../dados/sincronia.dart';
import '../ui/aparelho.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'ficheiros.dart' show recuperarDeAntes;
import 'ruas.dart' show Interruptor;

/// Põe as viagens iguais no telemóvel e no PC, pelo Wi-Fi. O telemóvel mostra um código e espera. O PC conduz.
class EcraSincronizar extends StatelessWidget {
  const EcraSincronizar({super.key});

  static Loja? loja;

  /// Quem fala com o outro aparelho. Troca-se só para experimentar os ecrãs.
  static Emissor Function(Loja) emissor = Emissor.new;
  static Recetor Function(Loja, VoidCallback) recetor = Recetor.new;

  @override
  Widget build(BuildContext context) => Aparelho.pc ? const _NoPc() : const _NoTelemovel();
}

/// O esqueleto comum: título, o que se diz e um botão em baixo.
class _Folha extends StatelessWidget {
  const _Folha(this.filhos, {this.titulo = 'Sincronizar', this.botao, this.presa = false, this.aoVoltar});
  final List<Widget> filhos;
  final String titulo;
  final Botao? botao;

  /// Enquanto se grava não se sai.
  final bool presa;
  final VoidCallback? aoVoltar;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !presa && aoVoltar == null,
        onPopInvokedWithResult: (saiu, _) {
          if (!saiu && !presa) aoVoltar?.call();
        },
        child: Scaffold(
          bottomNavigationBar: botao == null ? null : Fundo([botao!]),
          body: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 22, 0),
                child: Row(children: [
                  BotaoIcone(Tracos.voltar, 'Voltar', presa ? null : () => Navigator.maybePop(context)),
                  Expanded(child: Text(titulo, style: context.titulo(30))),
                ]),
              ),
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(22, 10, 22, 28), children: filhos)),
            ]),
          ),
        ),
      );
}

class _Linha extends StatelessWidget {
  const _Linha(this.nome, this.nota);
  final String nome, nota;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.tons.linha))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(nome, style: context.nome),
          if (nota.isNotEmpty) Text(nota, style: context.italico),
        ]),
      );
}

/// Uma escolha entre várias.
class _Opcao extends StatelessWidget {
  const _Opcao(this.nome, this.valor, this.aoTocar, {this.nota = '', this.linha = false});
  final String nome, nota;
  final bool valor, linha;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: valor,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: linha ? BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))) : null,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(top: 3, right: 14),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: valor ? t.destaque : t.suave, width: 1.4)),
              child: valor ? DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: t.destaque)) : null,
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.corpo),
                if (nota.isNotEmpty) Text(nota, style: context.italico),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.titulo, this.feitas, this.total, {this.falta});
  final String titulo;
  final int feitas, total;
  final Duration? falta;

  @override
  Widget build(BuildContext context) {
    final t = context.tons, s = falta?.inSeconds;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(titulo, style: context.corpo),
      const SizedBox(height: 14),
      LinearProgressIndicator(value: total == 0 ? null : feitas / total, minHeight: 3, color: t.destaque, backgroundColor: t.linha, borderRadius: BorderRadius.zero),
      const SizedBox(height: 10),
      if (total > 0)
        Text(
            [
              '$feitas de $total.',
              if (s != null) s < 50 ? 'Falta menos de um minuto.' : 'Faltam cerca de ${conta((s / 60).ceil(), 'minuto', 'minutos')}.',
            ].join(' '),
            style: context.italico),
      const SizedBox(height: 22),
      Text('Deixa a app aberta nos dois. As tuas viagens só mudam depois de tudo chegar e ser conferido.', style: context.nota),
    ]);
  }
}

String _nomes(Iterable<String> l) {
  final x = l.toList();
  if (x.length > 4) return '${x.take(3).join(', ')} e mais ${x.length - 3}';
  return x.length < 2 ? x.join() : '${x.take(x.length - 1).join(', ')} e ${x.last}';
}

String _hora(DateTime d) {
  final a = DateTime.now(), dias = DateTime(a.year, a.month, a.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  final h = '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';
  return dias == 0 ? 'hoje às $h' : dias == 1 ? 'ontem às $h' : dataLonga(d);
}

/// O que mudou, depois de acabar.
List<Widget> _fim(BuildContext context, List<(String, String)> l) => [
      Text(l.isEmpty ? 'Está tudo igual nos dois' : 'Sincronização concluída', style: context.titulo(30)),
      const SizedBox(height: 4),
      Text(l.isEmpty ? 'Não havia nada para mudar.' : _maiuscula(_hora(DateTime.now())), style: context.italico),
      if (l.isNotEmpty) const Seccao('O que mudou'),
      for (final (a, b) in l) _Linha(a, b),
    ];
String _maiuscula(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Voltar atrás na última sincronização, ou abrir a cópia feita antes dela.
class _Atras extends StatefulWidget {
  const _Atras(this.loja, {this.comTitulo = false});
  final Loja loja;
  final bool comTitulo;

  @override
  State<_Atras> createState() => _AtrasState();
}

class _AtrasState extends State<_Atras> {
  bool _pode = false, _ha = false;
  DateTime? _quando;

  @override
  void initState() {
    super.initState();
    _ve();
  }

  Future<void> _ve() async {
    try {
      final ha = await widget.loja.antes.exists(), pode = ha && await widget.loja.podeDesfazer(), q = ha ? await widget.loja.antes.lastModified() : null;
      if (mounted) {
        setState(() {
          _ha = ha;
          _pode = pode;
          _quando = q;
        });
      }
    } catch (e) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] desfazer: $e');
    }
  }

  Future<void> _desfaz() async {
    final sim = await escolherPalavra<bool>(context, 'Desfazer a última sincronização', [
      ('Desfazer aqui', 'As viagens voltam a como estavam neste ${Aparelho.nome}. No outro aparelho não muda nada.', true),
      ('Deixar como está', '', false),
    ]);
    if (sim != true || !mounted) return;
    var bem = false;
    try {
      bem = await widget.loja.desfazer();
    } catch (e) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] desfazer: $e');
    }
    if (!mounted) return;
    avisar(context, bem ? 'As viagens voltaram a como estavam' : 'Não foi possível desfazer');
    if (!bem) {
      _ve();
    } else if (widget.comTitulo) {
      setState(() => _ha = false);
    } else {
      // O resumo do que mudou deixou de ser verdade: sai-se dele.
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => !_ha
      ? const SizedBox()
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.comTitulo) ...[
            const Seccao('Última sincronização'),
            const SizedBox(height: 8),
            if (_quando case final q?) Text(_maiuscula(_hora(q)), style: context.italico),
          ] else
            const SizedBox(height: 14),
          _pode ? Ligacao('Desfazer esta sincronização', _desfaz) : Ligacao('Recuperar a cópia de antes', () => recuperarDeAntes(context, widget.loja.antes)),
        ]);
}

// ---------- telemóvel ----------

class _NoTelemovel extends StatefulWidget {
  const _NoTelemovel();

  @override
  State<_NoTelemovel> createState() => _NoTelemovelState();
}

class _NoTelemovelState extends State<_NoTelemovel> with WidgetsBindingObserver {
  final _loja = EcraSincronizar.loja!;
  Recetor? _r;
  List<String>? _onde;
  bool _falhou = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Aparelho.acordado(true);
    _abre();
  }

  Future<void> _abre() async {
    setState(() => _falhou = false);
    await _r?.fechar();
    try {
      await _loja.abrir();
      final onde = await meusEnderecos(), r = EcraSincronizar.recetor(_loja, () {
        if (mounted) setState(() {});
      });
      if (!mounted) return;
      await r.abrir();
      if (!mounted) return await r.fechar();
      setState(() {
        _r = r;
        _onde = onde;
      });
    } catch (e) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] abrir: $e');
      if (mounted) setState(() => _falhou = true);
    }
  }

  /// Ao voltar à app a rede pode já ser outra.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    if (_falhou) {
      _abre();
      return;
    }
    meusEnderecos().then((l) {
      if (mounted) setState(() => _onde = l);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Aparelho.acordado(false);
    _r?.fechar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    void sair() => Navigator.pop(context);
    if (_falhou) {
      return _Folha([
        Text('Não consegui abrir a ligação', style: context.titulo(30)),
        const SizedBox(height: 10),
        Text('Fecha a app por completo, abre-a outra vez e tenta de novo.', style: context.corpo),
      ], botao: Botao('Tentar outra vez', _abre, cheio: true, contorno: false));
    }
    if (r == null) return const _Folha([]);
    switch (r.fase) {
      case Fase.espera:
        if (_onde!.isEmpty) {
          return _Folha([
            Text('Liga o telemóvel ao Wi-Fi', style: context.titulo(30)),
            const SizedBox(height: 10),
            Text('Tem de ser a mesma rede do PC. Não é preciso internet.', style: context.corpo),
            _Atras(_loja, comTitulo: true),
          ], botao: Botao('Tentar outra vez', _abre, cheio: true, contorno: false));
        }
        final conhecidos = _loja.pares.isNotEmpty;
        return _Folha([
          Text(conhecidos ? 'Abre a Pinstalgia no PC e escolhe Sincronizar.' : 'Abre a Pinstalgia no PC, escolhe Sincronizar e escreve lá este código.', style: context.corpo),
          const SizedBox(height: 22),
          Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 18),
            decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: context.tons.tinta))),
            child: Semantics(
              label: 'Código ${r.codigo.split('').join(' ')}',
              excludeSemantics: true,
              child: Text(r.codigo.split('').join('  '), style: context.titulo(conhecidos ? 40 : 56)),
            ),
          ),
          const SizedBox(height: 22),
          Text('À espera do PC', style: context.italico),
          const SizedBox(height: 14),
          Text('O código só é preciso na primeira vez. Se o PC não encontrar este telemóvel, escreve lá o endereço ${_onde!.first}', style: context.nota),
          _Atras(_loja, comTitulo: true),
        ]);
      case Fase.ligado:
        return _Folha([
          Text('Ligado a ${r.doPc}', style: context.titulo(30)),
          const SizedBox(height: 10),
          Text('Vê no PC o que vai mudar e carrega lá em Sincronizar.', style: context.corpo),
        ]);
      case Fase.passa:
        return _Folha([_Barra(r.aReceber == 0 ? 'A enviar as fotografias para o PC' : r.aReceber == r.total ? 'A receber as fotografias do PC' : 'A passar as fotografias', r.feitas, r.total)],
            botao: Botao('Cancelar', sair, contorno: false));
      case Fase.grava:
        return const _Folha([_Barra('A gravar', 0, 0)], presa: true);
      case Fase.fim:
        final l = [for (final x in (r.resumo['linhas'] as List? ?? const [])) if (x is List && x.length == 2) ('${x[0]}', '${x[1]}')];
        return _Folha([..._fim(context, l), if (l.isNotEmpty) _Atras(_loja)], botao: Botao('Fechar', sair, cheio: true, contorno: false));
      case Fase.caiu:
        return _Folha([
          Text('A ligação caiu', style: context.titulo(30)),
          const SizedBox(height: 10),
          Text('Se as viagens ainda não tinham sido gravadas, estão como estavam. Carrega em Sincronizar outra vez, no PC, para acabar.', style: context.corpo),
          _Atras(_loja, comTitulo: true),
        ], botao: Botao('Tentar outra vez', _abre, cheio: true, contorno: false));
    }
  }
}

/// Uma palavra que se escolhe, com um fio por baixo quando está escolhida.
class _Sentido extends StatelessWidget {
  const _Sentido(this.nome, this.sim, this.aoTocar);
  final String nome;
  final bool sim;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Semantics(
      button: true,
      selected: sim,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            padding: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: sim ? t.destaque : t.linha, width: sim ? 1.5 : 1))),
            child: Text(nome, style: context.italico.copyWith(color: sim ? t.destaque : t.suave)),
          ),
        ),
      ),
    );
  }
}

// ---------- PC ----------

enum _Passo { procura, codigo, resumo, duvidas, passa, grava, fim, erro }

class _NoPc extends StatefulWidget {
  const _NoPc();

  @override
  State<_NoPc> createState() => _NoPcState();
}

class _NoPcState extends State<_NoPc> {
  final _loja = EcraSincronizar.loja!;
  late Emissor _e = EcraSincronizar.emissor(_loja);
  final _codigo = TextEditingController(), _endereco = TextEditingController(), _foco = FocusNode();
  _Passo _passo = _Passo.procura;
  List<Achado> _achados = const [];
  Achado? _quem;
  Plano? _p;
  bool _aLigar = false, _escreveEndereco = false, _nenhum = false;
  String _aviso = '';

  bool _atualizar = true;

  /// Quem recebe: os dois ou só um.
  Lado _recebe = Lado.ambos;
  final _destinos = <Lado, Destino>{};
  final _escolhas = <String, Fica>{};

  int _feitas = 0, _total = 0;
  Duration? _falta;
  final _relogio = Stopwatch();
  List<(String, String)> _linhas = const [];
  ErroDeLigacao? _erro;

  @override
  void initState() {
    super.initState();
    _procura();
  }

  @override
  void dispose() {
    final e = _e;
    // O telemóvel volta a mostrar o código, em vez de ficar à espera.
    _passo == _Passo.resumo || _passo == _Passo.duvidas ? e.adeus().whenComplete(e.fechar) : e.fechar();
    _codigo.dispose();
    _endereco.dispose();
    _foco.dispose();
    super.dispose();
  }

  Future<void> _procura() async {
    if (_e.parou) _e = EcraSincronizar.emissor(_loja);
    final e = _e;
    setState(() {
      _passo = _Passo.procura;
      _achados = const [];
      _nenhum = false;
      _aviso = '';
    });
    await _loja.abrir();
    // Procura até encontrar, porque a pessoa pode abrir o telemóvel só depois.
    while (mounted && !e.parou && _passo == _Passo.procura) {
      List<Achado> l;
      try {
        l = await e.procurar();
      } catch (x) {
        debugPrint('[PINSTALGIA_SINCRONIZAR] procurar: $x');
        l = const [];
      }
      if (!mounted || e.parou || _passo != _Passo.procura) return;
      if (l.length == 1) return _escolhe(l.first);
      setState(() {
        _achados = l;
        _nenhum = l.isEmpty;
      });
      if (l.isNotEmpty) return;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  void _escolhe(Achado a) {
    _quem = a;
    if (_e.conhece(a)) {
      _resumo();
    } else {
      setState(() {
        _passo = _Passo.codigo;
        _codigo.clear();
      });
    }
  }

  Future<void> _vaiAoEndereco() async {
    setState(() {
      _aLigar = true;
      _aviso = '';
    });
    // À parte da procura, que anda a bater a outras portas ao mesmo tempo.
    final e = EcraSincronizar.emissor(_loja), a = await e.ver(_endereco.text), x = e.porque;
    e.fechar();
    final meus = a == null && x != null ? await meusEnderecos().catchError((Object _) => const <String>[]) : const <String>[];
    if (a == null) debugPrint('[PINSTALGIA_SINCRONIZAR] ${_endereco.text}: $x, este PC: $meus');
    if (!mounted) return;
    setState(() {
      _aLigar = false;
      if (a == null) _aviso = x == null ? 'Esse endereço não está bem escrito. É parecido com 192.168.1.24.' : porqueNao(x, _endereco.text, meus);
    });
    if (a != null) _escolhe(a);
  }

  Future<void> _liga() async {
    if (_aLigar || _codigo.text.length != 4) return;
    setState(() {
      _aLigar = true;
      _aviso = '';
    });
    try {
      final bem = await _e.ligar(_quem!, _codigo.text, await Aparelho.meuNome());
      if (!mounted) return;
      if (bem) {
        _aLigar = false;
        return await _resumo();
      }
      _codigo.clear();
      _aviso = 'O código não é esse. Vê o que está agora no telemóvel.';
      _foco.requestFocus();
    } on ErroDeLigacao catch (x) {
      _aviso = x.texto;
    }
    if (mounted) setState(() => _aLigar = false);
  }

  Future<void> _resumo() async {
    setState(() {
      _passo = _Passo.resumo;
      _p = null;
    });
    try {
      final p = await _e.resumo(_quem!);
      if (!mounted) return;
      if (p.igual) {
        await _e.igual(p);
        if (!mounted) return;
        return setState(() {
          _linhas = const [];
          _passo = _Passo.fim;
        });
      }
      setState(() {
        _p = p;
        _atualizar = true;
        _recebe = Lado.ambos;
        _destinos.clear();
        _escolhas.clear();
      });
    } on ErroDeLigacao catch (x) {
      _caiu(x);
    } catch (x) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] resumo: $x');
      _caiu(const ErroDeLigacao('Não consegui comparar as viagens. Atualiza a app nos dois aparelhos.'));
    }
  }

  void _caiu(ErroDeLigacao x) {
    if (!mounted) return;
    if (x.codigo && _quem != null) {
      return setState(() {
        _passo = _Passo.codigo;
        _codigo.clear();
      });
    }
    setState(() {
      _erro = x;
      _passo = _Passo.erro;
    });
  }

  List<Duvida> get _duvidas => [for (final a in _p!.alteradasPara(_recebe)) ...a.duvidas];
  Acordo get _acordo => _p!.resolver(atualizar: _atualizar, destinos: _destinos, escolhas: _escolhas, quem: _recebe);

  /// O que se pode fazer às apagadas em [onde], sem mexer no lado que não recebe.
  List<Destino> _podem(Lado onde) => [
        Destino.manter,
        if (_recebe == Lado.ambos || _recebe != onde) Destino.apagar,
        if (_recebe == Lado.ambos || _recebe == onde) Destino.repor,
      ];
  Destino _destino(Lado onde) => switch (_destinos[onde]) { final d? when _podem(onde).contains(d) => d, _ => Destino.manter };

  void _avanca() {
    if (_atualizar && _duvidas.isNotEmpty) {
      setState(() {
        for (final d in _duvidas) {
          final pc = _p!.pc.quando[d.viagem], tel = _p!.telemovel.quando[d.viagem];
          _escolhas[d.chave] ??= pc != null && tel != null && pc.isAfter(tel) ? Fica.doPc : Fica.doTelemovel;
        }
        _passo = _Passo.duvidas;
      });
    } else {
      _sincroniza();
    }
  }

  /// O que se diz no fim, em cada aparelho.
  List<(String, String)> _contas(bool noPc) {
    final p = _p!, aqui = noPc ? 'do telemóvel' : 'do PC', la = noPc ? 'telemóvel' : 'PC';
    String n(List<String> l) => _nomes(l.map(p.nomeDe));
    final novasPc = _recebe == Lado.telemovel ? const <String>[] : p.paraOPc, novasTel = _recebe == Lado.pc ? const <String>[] : p.paraOTelemovel;
    final vem = noPc ? novasPc : novasTel, vai = noPc ? novasTel : novasPc, mudadas = p.alteradasPara(_recebe), marcas = _marcas;
    final onde = switch (_recebe) { Lado.ambos => '', Lado.pc => ' no PC', Lado.telemovel => ' no telemóvel' };
    return [
      if (vem.isNotEmpty) (conta(vem.length, 'viagem nova $aqui', 'viagens novas $aqui'), n(vem)),
      if (vai.isNotEmpty) (conta(vai.length, 'viagem enviada para o $la', 'viagens enviadas para o $la'), n(vai)),
      if (mudadas.isNotEmpty)
        _atualizar
            ? (conta(mudadas.length, 'viagem atualizada$onde', 'viagens atualizadas$onde'), _nomes(mudadas.map((x) => x.nome)))
            : (conta(mudadas.length, 'viagem por atualizar', 'viagens por atualizar'), _nomes(mudadas.map((x) => x.nome))),
      for (final onde in [Lado.telemovel, Lado.pc])
        if (p.apagadas.where((x) => x.onde == onde).toList() case final l when l.isNotEmpty)
          (
            _nomes(l.map((x) => x.nome)),
            switch (_destino(onde)) {
              Destino.manter => '${l.length == 1 ? 'Continua' : 'Continuam'} só no ${onde == Lado.pc ? 'telemóvel' : 'PC'}',
              Destino.apagar => l.length == 1 ? 'Apagada nos dois' : 'Apagadas nos dois',
              Destino.repor => '${l.length == 1 ? 'Reposta' : 'Repostas'} no ${onde == Lado.pc ? 'PC' : 'telemóvel'}',
            },
          ),
      if (marcas > 0) (conta(marcas, 'monumento marcado', 'monumentos marcados'), _recebe == Lado.ambos ? 'Agora nos dois' : 'Só$onde'),
    ];
  }

  int get _marcas {
    if (_recebe == Lado.ambos) return _p!.marcas;
    final o = _recebe == Lado.pc ? _acordo.pc : _acordo.telemovel;
    return o.patrimonio.length + o.monumentos.length;
  }

  Future<void> _sincroniza() async {
    final p = _p!, o = _acordo;
    setState(() {
      _passo = _Passo.passa;
      _feitas = _total = 0;
      _falta = null;
    });
    _relogio
      ..reset()
      ..start();
    try {
      await _e.sincronizar(p, o, {'linhas': [for (final (a, b) in _contas(false)) [a, b]]}, (n, t, b, bytes) {
        if (!mounted) return;
        setState(() {
          _feitas = n;
          _total = t;
          final ms = _relogio.elapsedMilliseconds;
          _falta = n < t && b > 0 && ms > 1500 ? Duration(milliseconds: (bytes - b) * ms ~/ b) : null;
        });
      }, () {
        if (mounted) setState(() => _passo = _Passo.grava);
      });
      if (!mounted) return;
      setState(() {
        _linhas = _contas(true);
        _passo = _Passo.fim;
      });
    } on ErroDeLigacao catch (x) {
      _caiu(x);
    } catch (x) {
      debugPrint('[PINSTALGIA_SINCRONIZAR] $x');
      _caiu(const ErroDeLigacao('Alguma coisa falhou neste PC.', podeTerMudado: true));
    }
  }

  @override
  Widget build(BuildContext context) => switch (_passo) {
        _Passo.procura => _daProcura(context),
        _Passo.codigo => _doCodigo(context),
        _Passo.resumo => _doResumo(context),
        _Passo.duvidas => _dasDuvidas(context),
        _Passo.passa => _Folha([_Barra('A passar as fotografias', _feitas, _total, falta: _falta)],
            // Parar aqui não estraga nada: ainda não se gravou.
            aoVoltar: _para,
            botao: Botao('Cancelar', _para, contorno: false)),
        _Passo.grava => const _Folha([_Barra('A gravar', 0, 0)], presa: true),
        _Passo.fim => _Folha([..._fim(context, _linhas), if (_linhas.isNotEmpty) _Atras(_loja)],
            botao: Botao('Fechar', () => Navigator.pop(context), cheio: true, contorno: false)),
        _Passo.erro => _doErro(context),
      };

  void _para() {
    _e.fechar();
    _caiu(const ErroDeLigacao('Paraste a sincronização'));
  }

  Widget _daProcura(BuildContext context) => _Folha([
        if (_achados.isEmpty) ...[
          Text(_nenhum ? 'Ainda não encontrei o telemóvel' : 'À procura do telemóvel', style: context.titulo(28)),
          const SizedBox(height: 10),
          Text('No telemóvel, abre a Pinstalgia, toca em ••• e escolhe Sincronizar com o PC. Os dois têm de estar na mesma rede.', style: context.corpo),
          if (_nenhum) ...[
            const SizedBox(height: 10),
            Text('Se já lá está o código e nada acontece, desliga e volta a ligar o Wi-Fi do telemóvel.', style: context.nota),
          ],
          const SizedBox(height: 18),
          LinearProgressIndicator(minHeight: 2, color: context.tons.destaque, backgroundColor: context.tons.linha),
        ] else ...[
          const Seccao('Nesta rede'),
          for (final a in _achados) _Opcao(a.nome, false, () => _escolhe(a), nota: 'Pronto a sincronizar', linha: true),
        ],
        const SizedBox(height: 18),
        if (_escreveEndereco) ...[
          Campo('Endereço que o telemóvel mostra', _endereco, dica: '192.168.1.24', foco: true, teclado: TextInputType.number, aoMudar: (_) => setState(() => _aviso = '')),
          Botao(_aLigar ? 'A ligar…' : 'Ligar', _aLigar || _endereco.text.trim().isEmpty ? null : _vaiAoEndereco),
          if (_aviso.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_aviso, style: context.italico.copyWith(color: context.tons.perigo))),
        ] else
          Align(alignment: Alignment.centerLeft, child: Ligacao('Não aparece? Escrever o endereço', () => setState(() => _escreveEndereco = true))),
        _Atras(_loja, comTitulo: true),
      ]);

  Widget _doCodigo(BuildContext context) {
    final t = context.tons, c = _codigo.text;
    return _Folha([
      _Linha(_quem!.nome, 'Pronto a sincronizar'),
      const SizedBox(height: 22),
      Text('Escreve o código que o telemóvel mostra', style: context.corpo),
      const SizedBox(height: 12),
      SizedBox(
        height: 64,
        child: Stack(children: [
          Row(children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: 54,
                height: 64,
                margin: const EdgeInsets.only(right: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border.all(color: i == c.length ? t.destaque : t.suave, width: i == c.length ? 2 : 1)),
                child: Text(i < c.length ? c[i] : '', style: context.titulo(32)),
              ),
          ]),
          // O campo verdadeiro está por cima, sem se ver.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _codigo,
                focusNode: _foco,
                autofocus: true,
                showCursor: false,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                decoration: const InputDecoration(border: InputBorder.none, labelText: 'Código'),
                onChanged: (s) {
                  setState(() => _aviso = '');
                  if (s.length == 4) _liga();
                },
                onSubmitted: (_) => _liga(),
              ),
            ),
          ),
        ]),
      ),
      if (_aviso.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_aviso, style: context.italico.copyWith(color: t.perigo))),
      const SizedBox(height: 18),
      Align(alignment: Alignment.centerLeft, child: Ligacao('Procurar outro telemóvel', _procura)),
    ], botao: Botao(_aLigar ? 'A ligar…' : 'Ligar', _aLigar || c.length < 4 ? null : _liga, cheio: true, contorno: false));
  }

  Widget _doResumo(BuildContext context) {
    final p = _p;
    if (p == null) {
      return _Folha([
        Text('A comparar as viagens', style: context.corpo),
        const SizedBox(height: 14),
        LinearProgressIndicator(minHeight: 2, color: context.tons.destaque, backgroundColor: context.tons.linha),
      ]);
    }
    final mudadas = p.alteradasPara(_recebe), marcas = _marcas, juntas = [for (final a in mudadas) if (a.quem == Lado.ambos) a.nome], q = p.base?.quando;
    final vemPc = _recebe != Lado.telemovel && p.paraOPc.isNotEmpty, vaiTel = _recebe != Lado.pc && p.paraOTelemovel.isNotEmpty;
    final o = _acordo, nada = _recebe != Lado.ambos && o.pc.vazia && o.telemovel.vazia && p.apagadas.isEmpty;
    (String, String) novas(List<String> ids, Estado de, String frase) {
      final f = p.fotosNovas(ids, de);
      return (conta(ids.length, 'viagem', 'viagens'), '$frase${f > 0 ? ', com ${conta(f, 'foto', 'fotos')}' : ''}\n${_nomes(ids.map(p.nomeDe))}');
    }

    return _Folha([
      Text('Com ${p.telemovel.nome}.${q == null ? ' É a primeira vez: juntam-se as viagens dos dois e nada se apaga.' : ' Última vez: ${_hora(q)}.'}', style: context.italico),
      const SizedBox(height: 14),
      Wrap(spacing: 18, runSpacing: 4, children: [
        for (final (l, nome) in [(Lado.ambos, 'Nos dois sentidos'), (Lado.pc, 'Só para o PC'), (Lado.telemovel, 'Só para o telemóvel')])
          _Sentido(nome, _recebe == l, () => setState(() => _recebe = l)),
      ]),
      if (_recebe != Lado.ambos) ...[
        const SizedBox(height: 8),
        Text(_recebe == Lado.pc ? 'O telemóvel fica como está.' : 'O PC fica como está.', style: context.nota),
      ],
      if (nada) ...[const SizedBox(height: 22), Text(_recebe == Lado.pc ? 'O PC já tem tudo o que há no telemóvel.' : 'O telemóvel já tem tudo o que há no PC.', style: context.corpo)],
      if (vemPc || vaiTel) const Seccao('Novas'),
      if (vemPc) () {
        final (a, b) = novas(p.paraOPc, p.telemovel, 'Do telemóvel para o PC');
        return _Linha(a, b);
      }(),
      if (vaiTel) () {
        final (a, b) = novas(p.paraOTelemovel, p.pc, 'Do PC para o telemóvel');
        return _Linha(a, b);
      }(),
      if (mudadas.isNotEmpty) ...[
        const Seccao('Alteradas'),
        Interruptor(
            conta(mudadas.length, 'viagem', 'viagens'),
            [
              '${!_atualizar ? 'Ficam diferentes, e volto a perguntar' : switch (_recebe) { Lado.ambos => 'Atualizar nos dois', Lado.pc => 'Atualizar no PC', Lado.telemovel => 'Atualizar no telemóvel' }}: ${_nomes(mudadas.map((x) => x.nome))}.',
              if (_atualizar && juntas.isNotEmpty) 'Mexeste nos dois lados em ${_nomes(juntas)}: junta-se tudo.',
            ].join(' '),
            _atualizar,
            (b) => setState(() => _atualizar = b)),
      ],
      for (final (onde, aqui, la) in [(Lado.telemovel, 'PC', 'telemóvel'), (Lado.pc, 'telemóvel', 'PC')])
        if (p.apagadas.where((x) => x.onde == onde).toList() case final l when l.isNotEmpty) ...[
          Seccao('Apagadas no $la'),
          const SizedBox(height: 10),
          Text(_todos(l), style: context.nome),
          for (final (d, nome) in [(Destino.manter, 'Manter no $aqui'), (Destino.apagar, 'Apagar também no $aqui'), (Destino.repor, 'Repor no $la')])
            if (_podem(onde).contains(d)) _Opcao(nome, _destino(onde) == d, () => setState(() => _destinos[onde] = d)),
        ],
      if (marcas > 0) ...[
        const Seccao('Monumentos'),
        _Linha(conta(marcas, 'marcado ou desmarcado', 'marcados ou desmarcados'), switch (_recebe) { Lado.ambos => 'Fica igual nos dois', Lado.pc => 'Do telemóvel para o PC', Lado.telemovel => 'Do PC para o telemóvel' }),
      ],
      const SizedBox(height: 16),
      if (!nada) Text('Antes de mexer, a app guarda uma cópia${_recebe == Lado.ambos ? ' nos dois' : ''}.', style: context.nota),
    ], botao: Botao('Sincronizar', nada ? null : _avanca, cheio: true, contorno: false));
  }

  /// Antes de apagar, veem-se os nomes todos.
  String _todos(List<Apagada> l) => [for (final x in l) x.mudou ? '${x.nome} (com mudanças depois)' : x.nome].join(', ');

  Widget _dasDuvidas(BuildContext context) {
    final p = _p!, l = _duvidas;
    return _Folha([
      Text(l.length == 1 ? 'Mudaste isto de maneira diferente nos dois aparelhos.' : 'Mudaste estas ${l.length} coisas de maneira diferente nos dois aparelhos.', style: context.italico),
      for (final d in l) ...[
        Seccao([p.nomeDe(d.viagem), if (d.onde.isNotEmpty) d.onde].join(', ')),
        for (final (f, texto, nota) in [
          (Fica.doTelemovel, d.doTelemovel, 'Telemóvel${_quandoFoi(p.telemovel, d)}'),
          (Fica.doPc, d.doPc, 'PC${_quandoFoi(p.pc, d)}'),
          if (d.inteira) (Fica.ambos, 'Ficar com as duas viagens, lado a lado', '') else if (!d.nome) (Fica.ambos, 'Ficar com os dois textos, um a seguir ao outro', ''),
        ])
          _Opcao(texto, _escolhas[d.chave] == f, () => setState(() => _escolhas[d.chave] = f), nota: nota, linha: true),
      ],
    ],
        titulo: 'Qual fica?',
        aoVoltar: () => setState(() => _passo = _Passo.resumo),
        botao: Botao('Continuar', _sincroniza, cheio: true, contorno: false));
  }

  static String _quandoFoi(Estado e, Duvida d) => e.quando[d.viagem] == null ? '' : ', ${_hora(e.quando[d.viagem]!)}';

  Widget _doErro(BuildContext context) {
    final x = _erro!;
    return _Folha([
      Text(x.texto, style: context.titulo(28)),
      const SizedBox(height: 12),
      Text(
          x.podeTerMudado
              ? 'O telemóvel pode já ter as mudanças. Sincroniza outra vez para acabar aqui. Se for preciso, há uma cópia de antes nos dois.'
              : 'As tuas viagens estão como estavam. Nada foi alterado.',
          style: context.corpo),
      FutureBuilder(
          future: _loja.chegadas(),
          builder: (c, s) => (s.data?.length ?? 0) == 0
              ? const SizedBox()
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text('Já ${s.data!.length == 1 ? 'chegou 1 fotografia' : 'chegaram ${s.data!.length} fotografias'}. Ao tentar outra vez, continua a partir daí.', style: c.italico))),
    ], botao: Botao('Tentar outra vez', _procura, cheio: true, contorno: false));
  }
}
