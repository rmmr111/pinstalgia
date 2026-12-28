import 'package:flutter/material.dart';

import '../dados/cabo.dart';
import '../dados/especie.dart';
import '../dados/lar.dart';
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/passeio.dart';
import '../dados/pontos.dart';
import '../dados/trajeto.dart';
import '../ui/casa.dart';
import '../ui/diario.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'album.dart';
import 'folhas.dart';
import 'percurso.dart';

/// O que as vistas de uma viagem sabem fazer umas pelas outras.
class NaViagem extends InheritedWidget {
  const NaViagem({super.key, required this.noMapa, required this.noDiario, required super.child});

  /// Mostra um sítio no separador Mapa.
  final ValueChanged<String> noMapa;

  /// Abre o Diário num dia.
  final ValueChanged<int> noDiario;

  static NaViagem? de(BuildContext c) => c.getInheritedWidgetOfExactType<NaViagem>();

  @override
  bool updateShouldNotify(NaViagem o) => false;
}

/// O sítio num painel por cima da página: as fotos, o que se escreveu e o que se faz mais vezes.
Future<void> abrirSitio(BuildContext context, Viagem v, Paragem p, {ValueChanged<String>? noMapa}) async {
  final ir = noMapa ?? NaViagem.de(context)?.noMapa;
  // O que abre outra folha espera que esta feche.
  final f = await abrirFolha<VoidCallback>(context, p.nome, (_) => _Painel(v.id, p.id, context, ir));
  f?.call();
}

class _Painel extends StatefulWidget {
  const _Painel(this.viagem, this.paragem, this.fora, this.noMapa);
  final String viagem, paragem;
  final BuildContext fora;
  final ValueChanged<String>? noMapa;

  @override
  State<_Painel> createState() => _PainelState();
}

class _PainelState extends State<_Painel> {
  bool _aberto = false;

  void _escreve(Viagem v, Paragem p, bool plano) =>
      escreverNaViagem(context, v, p.nome, plano ? p.plano : p.texto, (x, s) {
        final alvo = x.paragens.where((q) => q.id == p.id).firstOrNull;
        if (alvo != null) plano ? alvo.plano = s : alvo.texto = s;
      }, dica: plano ? 'O que queres fazer aqui' : 'Um cheiro, uma conversa, um imprevisto');

  Future<void> _dia(Casa casa, Viagem v, Paragem p) async {
    final dia = await escolherDia(widget.fora, v, semDia: false);
    if (dia == null || !widget.fora.mounted || v.dias[dia].paragens.contains(p)) return;
    avisar(widget.fora, 'Passou para o dia ${v.data(dia).day}', anular: casa.armazem.mudar(v, () {
      for (final d in v.dias) {
        d.paragens.remove(p);
      }
      juntarAoTrajeto(v, p, dia);
    }));
  }

  void _mais(Casa casa, Viagem v, Paragem p, bool eCasa) {
    final fora = widget.fora;
    Navigator.pop(context, () {
      if (!fora.mounted) return;
      menu(fora, p.nome, [
        (Tracos.lapis, 'Editar nome, hora e ícone', () => folhaDaParagem(fora, v, p), false),
        (Tracos.pino, 'Mudar sítio no mapa', () => mudarNoMapa(fora, v, p), false),
        if (v.dias.length > 1) (Tracos.relogio, 'Mudar de dia', () => _dia(casa, v, p), false),
        if (!v.semDatas && !eCasa) (Tracos.lua, v.memoria() ? 'Dormi aqui' : 'Durmo aqui', () => dormirAqui(fora, v, p), false),
        (Tracos.lixo, 'Apagar sítio', () => apagarParagem(fora, v, p), true),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final v = casa.armazem.viagem(widget.viagem), p = v?.paragens.where((p) => p.id == widget.paragem).firstOrNull;
        if (v == null || p == null) return const SizedBox();
        final t = context.tons, l = casa.cartas.lugares, e = especieDe(p, l), vivida = viveu(v);
        final i = v.dias.indexWhere((d) => d.paragens.contains(p)), m = patrimonioDe(e, l);
        final tipo = e.casa ? papelDaCasa(v, p) : e.icone >= 0 ? iconesPontos[e.icone].nome : '';
        Widget acao(String icone, String nome, VoidCallback f, {bool cheio = false, Color? cor}) => Expanded(
              child: Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: f,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icone(icone, cor: cor ?? t.tinta, cheio: cheio || icone == Tracos.menu),
                      const SizedBox(height: 5),
                      Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.1, color: cor ?? t.tinta)),
                    ]),
                  ),
                ),
              ),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text([if (!v.semDatas) nomeDoDia(v, i).toLowerCase(), if (p.hora.isNotEmpty) p.hora, if (tipo.isNotEmpty) tipo.toLowerCase()].join(', '), style: context.italico),
          if (m != null || e.dentro.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                MarcaMundial(cheio: m != null),
                const SizedBox(width: 9),
                Expanded(
                    child: Text(m == null ? 'Dentro de ${e.dentro}, Património Mundial' : m.nome == p.nome ? 'Património Mundial' : 'Património Mundial: ${m.nome}',
                        style: context.nota.copyWith(fontSize: 16))),
              ]),
            ),
          if (p.morada.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.morada, style: context.nota.copyWith(fontSize: 15))),
          if (p.fotos.isNotEmpty) ...[
            const SizedBox(height: 14),
            _fotos(v, p),
          ],
          const SizedBox(height: 6),
          if (!e.casa) ...[
            if (vivida && !eEstacao(p)) Nota(p.texto, 'O que recordas daqui?', () => _escreve(v, p, false)),
            if (!vivida || p.plano.isNotEmpty)
              Nota(p.plano, 'O que queres fazer aqui?', () => _escreve(v, p, true),
                  titulo: vivida ? 'Estava planeado' : '', corpo: Text(p.plano, style: context.corpo.copyWith(fontStyle: FontStyle.italic, color: vivida ? t.suave : null))),
          ],
          if (Passeio.de(p) case final x?) _passeio(casa, v, p, x),
          const SizedBox(height: 12),
          Row(children: [
            acao(Tracos.camara, 'Juntar fotos', () => juntarFotos(context, v, p, reverFotos)),
            acao(Tracos.coracao, 'Favorito', () => casa.armazem.mudar(v, () => p.favorito = !p.favorito), cheio: p.favorito, cor: p.favorito ? t.favorito : null),
            if (widget.noMapa case final f?) acao(Tracos.pino, 'No mapa', () => Navigator.pop(context, () => f(p.id))),
            acao(Tracos.menu, 'Mais', () => _mais(casa, v, p, e.casa)),
          ]),
        ]);
      });

  /// Uma ocupa a largura toda. Várias deslizam para o lado.
  Widget _fotos(Viagem v, Paragem p) {
    Widget uma(String f, [double? proporcao]) =>
        Foto(f, proporcao: proporcao, corte: v.corteDe(f), descricao: 'Foto de ${p.nome}', aoTocar: () => popupDaFoto(context, v, f, comSitio: false));
    if (p.fotos.length == 1) return uma(p.fotos.first, 3 / 2);
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: p.fotos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) => SizedBox(width: 176, child: uma(p.fotos[i])),
      ),
    );
  }

  /// Os sítios dentro da cidade, pelas horas das fotos.
  Widget _passeio(Casa casa, Viagem v, Paragem p, Passeio x) {
    final t = context.tons, on = _aberto, nomes = x.nomes(p, casa.cartas.lugares);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        button: true,
        expanded: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _aberto = !on),
          child: Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: t.linha), bottom: BorderSide(color: t.linha))),
            child: Row(children: [
              Icone(Tracos.percurso, cor: t.destaque, tamanho: 22),
              const SizedBox(width: 10),
              Expanded(child: Text('${horas(x.inicio)} às ${horas(x.fim)}, ${conta(x.passos.length, 'sítio', 'sítios')} na cidade', style: context.italico.copyWith(color: t.tinta))),
              Icone(on ? Tracos.cima : Tracos.baixo, cor: t.suave, tamanho: 20),
            ]),
          ),
        ),
      ),
      if (on)
        for (final (i, s) in x.passos.indexed) ...[
          Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => folhaDoPasso(context, v, p, s, nomes[i]),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(children: [
                  SizedBox(width: 58, child: Text(horas(s.inicio), style: context.italico)),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(nomes[i], style: context.nome.copyWith(fontSize: 18)),
                      Text(s.em(p.notas) ?? 'Escrever sobre este sítio',
                          style: s.em(p.notas) == null ? context.italico.copyWith(fontSize: 15) : context.corpo.copyWith(fontSize: 17)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(conta(s.fotos.length, 'foto', 'fotos'), style: context.italico.copyWith(fontSize: 15)),
                ]),
              ),
            ),
          ),
        ],
    ]);
  }
}
