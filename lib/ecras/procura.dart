import 'package:flutter/material.dart';

import '../dados/modelos.dart';
import '../dados/procura_geral.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'mundo.dart' show Bandeira;
import 'patrimonio.dart';
import 'viagem.dart';

/// Procura em tudo o que está no telemóvel. Devolve o código de um país, se for um país que se escolheu.
Future<String?> procurarEmTudo(BuildContext context) => abrirEcra<String>(context, const _Procura());

class _Procura extends StatefulWidget {
  const _Procura();

  @override
  State<_Procura> createState() => _ProcuraState();
}

class _ProcuraState extends State<_Procura> {
  final _c = TextEditingController();
  Indice? _indice;
  Object? _de;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _abre(Ficha f) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (f.tipo == Tipo.pais) return Navigator.pop(context, f.pais);
    if (f.patrimonio case final p?) {
      abrirEcra<void>(context, EcraPatrimonio(escolhido: p.lugar));
    } else if (f.viagem case final v?) {
      abrirEcra<void>(context, EcraViagem(v.id, dia: f.foto == null ? f.dia : null, foto: f.foto, vista: f.foto != null && v.memoria() ? Vista.album : null));
    }
  }

  Widget _selo(Casa casa, Ficha f) {
    final t = context.tons, v = f.viagem;
    final cor = v == null ? t.suave : _corDe(casa, v);
    return SizedBox(
      width: 34,
      child: Center(
        child: switch (f.tipo) {
          Tipo.viagem => Icone(Tracos.percurso, cor: cor),
          Tipo.pais => Bandeira(f.pais, largura: 28),
          Tipo.cidade => Icone(Tracos.pino, cor: cor),
          Tipo.nota => Icone(Tracos.lapis, cor: cor, tamanho: 20),
          Tipo.foto => SizedBox(width: 34, height: 34, child: Foto(f.foto!, descricao: 'Foto')),
          _ => f.icone < 0 ? Icone(Tracos.pino, cor: cor) : IconePonto(f.icone, cor: cor, tamanho: 22),
        },
      ),
    );
  }

  Color _corDe(Casa casa, Viagem v) {
    final d = casa.definicoes;
    return Tons.para(Theme.of(context).brightness, d.papel, v.cor ?? d.cor).destaque;
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final t = context.tons, l = casa.cartas.lugares;
        // Refaz-se só quando o mapa acaba de carregar ou há viagens novas.
        final de = (l, casa.armazem.viagens.length);
        if (_indice == null || _de != de) {
          _de = de;
          _indice = Indice(casa.armazem.viagens, l, casa.cartas.visitados(casa.armazem.viagens, nacoes: casa.definicoes.nacoes).codigos);
        }
        final q = _c.text.trim(), r = _indice!.procurar(q);
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 22, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  BotaoIcone(Tracos.voltar, 'Voltar', () => Navigator.pop(context)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _c,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.search,
                      style: TextStyle(fontSize: 20, height: 1.3, color: t.tinta),
                      decoration: InputDecoration(
                        hintText: 'Procurar em tudo',
                        hintStyle: TextStyle(fontStyle: FontStyle.italic, color: t.suave),
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: t.tinta)),
                        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: t.destaque, width: 1.5)),
                      ),
                    ),
                  ),
                  if (_c.text.isNotEmpty) BotaoIcone(Tracos.fechar, 'Limpar', () => setState(_c.clear)),
                ]),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(22, 8, 22, 30 + MediaQuery.viewPaddingOf(context).bottom),
                  children: [
                    if (q.length < 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text('Viagens, cidades, sítios, notas, descrições de fotos e Património Mundial. Também podes escrever um mês ou um ano.', style: context.nota),
                      )
                    else if (r.isEmpty)
                      Padding(padding: const EdgeInsets.only(top: 16), child: Text('Nada com essas palavras.', style: context.italico)),
                    for (final MapEntry(key: tipo, value: fichas) in r.entries) ...[
                      Seccao(tipo.nome),
                      for (final f in fichas)
                        Semantics(
                          button: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _abre(f),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
                              child: Row(children: [
                                _selo(casa, f),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(f.titulo,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: tipo == Tipo.nota || tipo == Tipo.foto ? context.corpo.copyWith(fontSize: 17, height: 1.3) : context.nome.copyWith(fontSize: 18)),
                                    if (f.nota.isNotEmpty) Text(f.nota, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.italico.copyWith(fontSize: 15, height: 1.2)),
                                  ]),
                                ),
                              ]),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ]),
          ),
        );
      });
}
