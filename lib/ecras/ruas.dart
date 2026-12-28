import 'package:flutter/material.dart';

import '../dados/cabo.dart';
import '../dados/fotos_por_dia.dart' show darNomes;
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../mapa/cartografia.dart';
import '../mapa/cidades.dart';
import '../mapa/geo.dart';
import '../ui/aparelho.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/icones.dart';
import '../ui/pecas.dart';
import '../ui/tracos.dart';
import 'mapas_dos_paises.dart';

String emMB(num n) => n < 950000 ? '${(n / 1000).ceil()} KB' : '${(n / 1000000).toStringAsFixed(n < 9500000 ? 1 : 0).replaceAll('.', ',')} MB';

/// Põe na viagem as estações que o mapa conhece.
AoPartir aoPartirEm(Casa casa, String id) => (de, para, linha) {
      final v = casa.armazem.viagem(id);
      if (v == null) return null;
      (Coord, Coord)? r;
      casa.armazem.mudar(v, () => r = porEstacoes(v, de, para, linha));
      return r;
    };

/// Descarrega, calcula e apaga. Só corre quando a pessoa toca. Falso se ficou a meio.
Future<bool> acertarMapa(BuildContext context, Viagem v, {bool avisa = true}) async {
  final casa = Casa.de(context);
  var texto = '', bem = false;
  try {
    await casa.cartas.acertar(v, casa.armazem.viagens, aoNomear: (n) {
      final viva = casa.armazem.viagem(v.id);
      if (viva != null) casa.armazem.mudar(viva, () => darNomes(viva, n));
    }, aoPartir: aoPartirEm(casa, v.id));
    bem = true;
    texto = 'Percursos de ${v.nome} acertados';
  } on SemRede {
    texto = 'A ligação falhou. O que já estava feito ficou guardado.';
  } catch (e) {
    debugPrint('[PINSTALGIA_CIDADES] acertar: $e');
    texto = 'Não foi possível acertar tudo. O que já estava feito ficou guardado.';
  }
  if (context.mounted && (avisa || !bem)) avisar(context, texto);
  return bem;
}

/// Liga ou desliga ter as ruas desta viagem no telemóvel.
Future<void> manterRuas(BuildContext context, Viagem v, bool sim) async {
  final casa = Casa.de(context), viva = casa.armazem.viagem(v.id);
  if (viva == null || casa.cartas.aAcertar != null) return;
  casa.armazem.mudar(viva, () => viva.ruas = sim);
  if (sim) {
    if (await acertarMapa(context, viva) && context.mounted) await oferecerPais(context, viva);
    return;
  }
  await casa.cartas.largarRuas(viva, casa.armazem.viagens);
  if (context.mounted) avisar(context, 'Ruas apagadas. Os percursos certos ficam.');
}

class _Progresso extends StatelessWidget {
  const _Progresso(this.x);
  final (String, String, int, int) x;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Casa.de(context).cartas.cidades!,
      builder: (context, _) {
        final (_, nome, n, total) = x;
        final c = Casa.de(context).cartas.cidades!.emCurso;
        final dentro = c == null || c.$3 == 0 ? 0.0 : c.$2 / c.$3;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(nome.isEmpty ? 'A calcular os percursos…' : '$nome, ${n + 1} de ${conta(total, 'cidade', 'cidades')}', style: context.italico),
          const SizedBox(height: 8),
          LinearProgressIndicator(
              value: nome.isEmpty || total == 0 ? null : (n + dentro) / total, minHeight: 2, color: context.tons.destaque, backgroundColor: context.tons.linha),
          const SizedBox(height: 10),
        ]);
      });
}

/// "Acertar mapa": as rotas verdadeiras dentro das cidades, sem ficar com as ruas.
class SeccaoAcerto extends StatelessWidget {
  const SeccaoAcerto(this.v, {super.key});
  final Viagem v;

  @override
  Widget build(BuildContext context) {
    final cartas = Casa.de(context).cartas, c = cartas.cidades, l = cartas.lugares;
    if (c == null || l == null || v.paragens.isEmpty) return const SizedBox();
    final x = cartas.aAcertar, faltam = cartas.porAcertar(v).length, ruas = cartas.porNomear(v), tenho = c.daViagem(Cidades.zonas(v, l));
    final comRuas = v.ruas || tenho.any((m) => !m.leve);
    if (faltam == 0 && ruas == 0 && tenho.isEmpty && !v.ruas && x == null) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Seccao('Percursos nas cidades'),
      const SizedBox(height: 12),
      if (x != null)
        x.$1 == v.id ? _Progresso(x) : Text('A acertar outra viagem…', style: context.italico)
      else if (faltam > 0 || ruas > 0) ...[
        Botao(tenho.isEmpty ? 'Acertar mapa' : ruas > 0 ? 'Acertar o que falta' : 'Acertar ${conta(faltam, 'percurso novo', 'percursos novos')}', () => acertarMapa(context, v), icone: Tracos.percurso),
        const SizedBox(height: 8),
        Text('Descarrega cerca de ${emMB(cartas.aDescarregar(v))}, corrige os percursos${ruas > 0 ? ', dá o nome da rua a ${conta(ruas, 'sítio', 'sítios')}' : ''} e apaga as ruas a seguir.', style: context.nota.copyWith(fontSize: 15)),
      ] else
        Row(children: [
          Icone(Tracos.visto, cor: context.tons.destaque),
          const SizedBox(width: 10),
          Expanded(child: Text('Os percursos seguem as ruas verdadeiras.', style: context.nota)),
        ]),
      Interruptor('Manter as ruas no ${Aparelho.nome}', comRuas ? 'Ocupam ${emMB(tenho.fold(0, (n, m) => n + m.bytes))}' : 'Para ver o mapa detalhado sem internet', comRuas,
          x != null ? null : (b) => manterRuas(context, v, b)),
    ]);
  }
}

/// Uma opção que se liga e desliga.
class Interruptor extends StatelessWidget {
  const Interruptor(this.nome, this.nota, this.valor, this.aoMudar, {super.key});
  final String nome, nota;
  final bool valor;
  final ValueChanged<bool>? aoMudar;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aoMudar == null ? null : () => aoMudar!(!valor),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.linha))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nome, style: context.nome),
                if (nota.isNotEmpty) Text(nota, style: context.nota.copyWith(fontSize: 15, height: 1.2)),
              ]),
            ),
            Switch(
              value: valor,
              onChanged: aoMudar,
              activeColor: t.papel,
              activeTrackColor: t.destaque,
              inactiveThumbColor: t.suave,
              inactiveTrackColor: t.papel,
              trackOutlineColor: WidgetStatePropertyAll(valor ? t.destaque : t.suave),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Todos os mapas guardados, a partir da entrada.
Future<void> folhaDosMapas(BuildContext context) => abrirFolha<void>(context, 'Mapas', (_) => _FolhaDosMapas(context));

class _FolhaDosMapas extends StatefulWidget {
  const _FolhaDosMapas(this.fora);
  final BuildContext fora;

  @override
  State<_FolhaDosMapas> createState() => _FolhaDosMapasState();
}

class _FolhaDosMapasState extends State<_FolhaDosMapas> {
  bool _todas = false, _certeza = false;

  Future<void> _acertarTodas(Casa casa) async {
    setState(() => _todas = true);
    final l = [for (final v in casa.armazem.viagens) if (!v.exemplo && (casa.cartas.porAcertar(v).isNotEmpty || casa.cartas.porNomear(v) > 0)) v];
    for (final v in l) {
      if (!mounted) return;
      if (!await acertarMapa(widget.fora.mounted ? widget.fora : context, v, avisa: false)) break;
    }
    if (mounted) setState(() => _todas = false);
  }

  Future<void> _apagarTudo(Casa casa) async {
    for (final v in [...casa.armazem.viagens]) {
      if (v.ruas) casa.armazem.mudar(v, () => v.ruas = false);
    }
    await casa.cartas.cidades!.apagarTudo();
    await casa.cartas.chao?.apagarTudo();
    if (mounted) setState(() => _certeza = false);
  }

  @override
  Widget build(BuildContext context) => Atento((context, casa) {
        final cartas = casa.cartas, c = cartas.cidades, l = cartas.lugares, x = cartas.aAcertar;
        if (c == null || l == null) return Text('O mapa ainda está a carregar.', style: context.nota);
        final viagens = [for (final v in casa.armazem.viagens) if (!v.exemplo && v.paragens.isNotEmpty) v]..sort((a, b) => b.inicio.compareTo(a.inicio));
        final faltam = [for (final v in viagens) if (cartas.porAcertar(v).isNotEmpty || cartas.porNomear(v) > 0) v];
        bool comRuas(Viagem v) => v.ruas || c.daViagem(Cidades.zonas(v, l)).any((m) => !m.leve);
        String estado(Viagem v) {
          if (x?.$1 == v.id) return 'A acertar…';
          final m = c.daViagem(Cidades.zonas(v, l)), n = m.fold(0, (n, m) => n + m.bytes);
          if (faltam.contains(v)) return 'Por acertar';
          return m.isEmpty ? 'Sem cidades para acertar' : comRuas(v) ? 'Com ruas, ${emMB(n)}' : 'Percursos certos, ${emMB(n)}';
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Ocupam ${emMB(c.ocupado + (cartas.chao?.dosPaises ?? 0) + (cartas.chao?.visto ?? 0))} no ${Aparelho.nome}.', style: context.nota),
          if (cartas.chao case final chao?) ...[SeccaoDaNet(chao), SeccaoDosPaises(chao)],
          const Seccao('Ruas das cidades'),
          const SizedBox(height: 10),
          Text('Liga uma viagem para teres todas as ruas das cidades dela sem internet.', style: context.nota),
          const SizedBox(height: 10),
          if (x != null)
            _Progresso(x)
          else if (faltam.isNotEmpty) ...[
            Botao(faltam.length == 1 ? 'Acertar ${faltam.first.nome}' : 'Acertar todas as viagens', _todas ? null : () => _acertarTodas(casa),
                icone: Tracos.percurso),
            const SizedBox(height: 8),
          ],
          for (final v in viagens)
            Interruptor(v.nome, estado(v), comRuas(v), x != null || _todas ? null : (b) => manterRuas(widget.fora.mounted ? widget.fora : context, v, b)),
          if (c.guardados.isNotEmpty || (cartas.chao?.paises.isNotEmpty ?? false)) ...[
            const SizedBox(height: 16),
            if (_certeza) ...[
              Text('Os percursos certos também se perdem. Podes acertá-los outra vez quando quiseres.', style: context.nota),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: Botao('Não', () => setState(() => _certeza = false))),
                const SizedBox(width: 12),
                Expanded(child: Botao('Apagar', () => _apagarTudo(casa), perigo: true)),
              ]),
            ] else
              Botao('Apagar todos os mapas', x != null || _todas ? null : () => setState(() => _certeza = true), perigo: true),
          ],
          const SizedBox(height: 12),
          Text('Mapas do OpenStreetMap, através do OpenFreeMap.', style: context.italico.copyWith(fontSize: 15)),
        ]);
      });
}

/// Depois de juntar fotos: com o mapa da cidade, os sítios ficam com o nome da rua.
Future<void> perguntarRuas(BuildContext context, Viagem v) async {
  final casa = Casa.de(context), viva = casa.armazem.viagem(v.id);
  if (viva == null || casa.cartas.aAcertar != null) return;
  // Com as ruas já no telemóvel não é preciso perguntar nada.
  await casa.cartas.nomear(viva, (n) => casa.armazem.mudar(viva, () => darNomes(viva, n)));
  final n = casa.cartas.porNomear(viva);
  if (n == 0 || !context.mounted) return;
  final sim = await abrirFolha<bool>(
      context,
      'Em que ruas foi?',
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(
                'Com o mapa da cidade, a app dá o nome da rua a ${conta(n, 'sítio', 'sítios')} e acerta os percursos. Descarrega cerca de ${emMB(casa.cartas.aDescarregar(viva))} e apaga as ruas a seguir. As fotos não saem do ${Aparelho.nome}.',
                style: c.nota),
            const SizedBox(height: 16),
            Botao('Acertar mapa', () => Navigator.pop(c, true), cheio: true),
            const SizedBox(height: 10),
            Botao('Agora não', () => Navigator.pop(c, false)),
          ]));
  if (sim == true && context.mounted) await acertarMapa(context, viva);
}
