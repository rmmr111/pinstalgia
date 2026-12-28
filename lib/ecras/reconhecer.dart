import 'package:flutter/material.dart';

import '../dados/fotos_por_dia.dart' show juntarIguais;
import '../dados/modelos.dart';
import '../dados/palavras.dart';
import '../dados/reconhecer.dart';
import '../ui/casa.dart';
import '../ui/estilo.dart';
import '../ui/pecas.dart';
import 'folhas.dart' show pedirNome;

/// "a 120 m"
String aQuanto(Candidato c) => 'a ${distancia(c.km)}';

/// O nome de um sítio novo: um dos monumentos ao pé ou outro que se escreva. Nulo quando fica como está.
Future<String?> escolherNome(BuildContext context, String nome, List<Candidato> outros) async {
  if (outros.isEmpty) return pedirNome(context, 'Nome do sítio', nome);
  final n = await escolherPalavra<String>(context, 'Que sítio é?', [
    (nome, 'Fica como está', nome),
    for (final c in outros) (c.nome, aQuanto(c), c.nome),
    ('Escrever outro nome', '', ''),
  ]);
  if (n == null || !context.mounted) return null;
  return n.isEmpty ? pedirNome(context, 'Nome do sítio', nome) : n;
}

/// "ou Museu do Louvre?", para quem ainda não escolheu.
String talvez(String nome, List<Candidato> outros, bool duvida) => duvida && outros.isNotEmpty && !outros.any((x) => x.nome == nome) ? 'ou ${outros.first.nome}?' : '';

/// Revê os sítios que ficaram com o nome da rua ou da cidade.
Future<void> reconhecerMonumentos(BuildContext context, Viagem v) async {
  final casa = Casa.de(context), l = casa.cartas.lugares, viva = casa.armazem.viagem(v.id);
  if (l == null || viva == null) return avisar(context, 'O mapa ainda está a carregar. Tenta daqui a nada.');
  final lista = nomesARever(viva, l);
  if (lista.isEmpty) return avisar(context, 'Não há monumentos ao pé dos sítios com nome de rua');
  final sim = await abrirFolha<bool>(
      context,
      'Que sítios eram?',
      (_) => StatefulBuilder(builder: (c, muda) {
            final n = lista.where((x) => x.escolha != null).length;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('Estes sítios têm um monumento ao pé. Escolhe onde estiveste. Os nomes que escreveste não mudam.', style: c.nota),
              for (final x in lista) ...[
                const SizedBox(height: 18),
                Text([x.p.nome, if (!viva.semDatas) 'dia ${viva.data(x.dia).day}', if (x.p.hora.isNotEmpty) x.p.hora].join(', '), style: c.italico),
                const SizedBox(height: 4),
                for (final o in x.opcoes)
                  _escolha(c, o.nome, aQuanto(o), identical(x.escolha, o), () => muda(() => x.escolha = o)),
                _escolha(c, 'Fica ${x.p.nome}', '', x.escolha == null, () => muda(() => x.escolha = null)),
              ],
              const SizedBox(height: 22),
              Botao(n == 0 ? 'Nada a mudar' : 'Mudar ${conta(n, 'nome', 'nomes')}', n == 0 ? null : () => Navigator.pop(c, true), cheio: true),
            ]);
          }));
  if (sim != true || !context.mounted) return;
  final agora = casa.armazem.viagem(v.id);
  if (agora == null) return;
  var n = 0;
  final anular = casa.armazem.mudar(agora, () {
    n = aplicarNomes(agora, lista);
    juntarIguais(agora);
  });
  avisar(context, conta(n, 'nome mudado', 'nomes mudados'), anular: anular);
}

Widget _escolha(BuildContext c, String nome, String nota, bool sim, VoidCallback f) => Semantics(
      button: true,
      selected: sim,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: f,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: sim ? c.tons.destaque : c.tons.linha, width: sim ? 3 : 1))),
          child: Row(children: [
            Expanded(child: Text(nome, style: c.nome.copyWith(fontSize: 18, color: sim ? null : c.tons.suave))),
            if (nota.isNotEmpty) Text(nota, style: c.italico.copyWith(fontSize: 15)),
          ]),
        ),
      ),
    );
