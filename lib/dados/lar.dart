import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'aeroportos.dart';
import 'especie.dart';
import 'esboco.dart' show Esboco;
import 'modelos.dart';
import 'passeio.dart';
import 'texto.dart';

/// A casa de onde se parte: o nome e o sítio.
typedef Lar = (String, Coord);

/// Assinala as paragens que são a própria casa. Partir de lá e voltar não é visitar.
/// Um museu ou um restaurante na mesma cidade conta como outro sítio qualquer.
void marcarCasa(Viagem v, Lar? geral, Lugares? l) {
  final lar = v.semCasa ? null : v.casa ?? geral, todas = v.paragens.toList();
  for (final p in todas) {
    p.casa = p.transito = false;
  }
  if (lar != null) _daCasa(todas, lar, l);
  // Depois de saber o que é casa: onde só se apanhou o avião também não conta como visita.
  if (l == null || !_talvezDePassagem(todas, l)) return;
  for (final p in soDePassagem(v, l)) {
    if (visita(p, l)) p.transito = true;
  }
}

/// Uma pergunta rápida, só às pontas e a quem está ao lado de um voo, para não ter de reconhecer a viagem toda.
bool _talvezDePassagem(List<Paragem> todas, Lugares l) {
  final t = [for (final p in todas) if (!p.casa) p];
  for (final (i, p) in t.indexed) {
    if (i > 1 && i < t.length - 2 && p.seguinte != Transporte.aviao && t[i - 1].seguinte != Transporte.aviao) continue;
    if (p.passagem == null && p.texto.isEmpty && (p.fotos.isEmpty && soACidade(p, l) || _soNoAeroporto(p, l))) return true;
  }
  return false;
}

/// As fotos desta paragem são todas do aeroporto, tiradas à espera do avião. O nome foi a app que o deu.
bool _soNoAeroporto(Paragem p, Lugares l) {
  if (p.fotos.isEmpty) return false;
  final onde = [for (final f in p.fotos) if (p.tiradas[f]?.coord case final c?) c];
  return (onde.isEmpty ? noAeroporto(p.coord) : onde.every(noAeroporto)) && (p.auto > 0 || soACidade(p, l)) && p.icone == null;
}

void _daCasa(List<Paragem> todas, Lar lar, Lugares? l) {
  final (nome, onde) = lar;
  final cidade = l?.cidadeEm(onde), nomes = {simplificar(nome), if (cidade != null) ...[cidade.chave, ...cidade.outros.split('|')]}..remove('');
  // Só uma morada exata apanha o que está mesmo ao lado. O centro da cidade não.
  final morada = cidade == null || km(onde, cidade.coord) > .3;
  bool minha(Paragem p) {
    if (p.passagem == false) return false;
    final d = km(p.coord, onde), n = simplificar(p.nome.replaceFirst('Perto de ', ''));
    if (const {'casa', 'em casa', 'a minha casa', 'minha casa'}.contains(n)) return d < 30;
    if (morada && d < .12) return true;
    return nomes.contains(n) && d < (cidade == null ? 5 : l!.alcanceDe(cidade) + 3);
  }

  for (final p in todas) {
    p.casa = minha(p);
  }
  // O aeroporto ou a estação de onde se sai, e aonde se chega, também são a casa.
  for (final x in [todas, todas.reversed]) {
    for (final p in x) {
      if (p.casa) continue;
      if (p.passagem == false || !especieDe(p, l).passagem || km(p.coord, onde) > 35) break;
      p.casa = true;
    }
  }
}

/// "Partida de casa", "Regresso a casa" ou, pelo meio, só "Casa".
String papelDaCasa(Viagem v, Paragem p) {
  final l = v.paragens.toList(), i = l.indexWhere((x) => identical(x, p));
  if (i < 0) return 'Casa';
  if (l.take(i).every((x) => x.casa)) return 'Partida de casa';
  return l.skip(i + 1).every((x) => x.casa) ? 'Regresso a casa' : 'Casa';
}

/// Onde acaba o dia para quem junta sítios: antes do regresso a casa, se já estiver marcado.
int fimDoDia(Viagem v, int dia) {
  final l = v.dias[dia].paragens;
  var n = l.length;
  if (dia != v.dias.length - 1) return n;
  while (n > (v.dias.length > 1 ? 0 : 1) && ePonta(l[n - 1])) {
    n--;
  }
  return n;
}

/// Junta uma paragem a um dia e escolhe como se vai de uma para a outra.
void juntarAoDia(Viagem v, int dia, Paragem p, {int? onde}) {
  final d = v.dias[dia], l = d.paragens, i = (onde ?? fimDoDia(v, dia)).clamp(0, l.length);
  l.insert(i, p);
  for (final k in [i - 1, i]) {
    ligar(d, k);
  }
}

/// Escolhe o transporte entre a paragem [k] e a seguinte, se ninguém desenhou o caminho.
void ligar(Dia d, int k) {
  final l = d.paragens;
  if (k < 0 || k + 1 >= l.length || d.desenhos.containsKey(Dia.chave(l[k], l[k + 1]))) return;
  l[k].seguinte = Esboco.comoIr(l[k].coord, l[k + 1].coord, '${l[k].nome} ${l[k + 1].nome}');
}

/// Põe a casa no princípio e no fim da viagem.
void partirDeCasa(Viagem v, Lar lar, {bool ida = true, bool volta = true}) {
  Paragem nova() => Paragem(lar.$1, lar.$2)..casa = true;
  final todas = v.paragens;
  if (ida && !(todas.firstOrNull?.casa ?? false)) juntarAoDia(v, 0, nova(), onde: 0);
  if (volta && !(v.dias.last.paragens.length > (v.dias.length > 1 ? 0 : 1) && v.dias.last.paragens.last.casa)) {
    juntarAoDia(v, v.dias.length - 1, nova(), onde: v.dias.last.paragens.length);
  }
}

/// Só de passagem e sem ícone: o sítio de onde se partiu, ou aonde se chegou, quando não é a casa.
bool ePonta(Paragem p) => p.casa || p.passagem == true && p.icone == null;

/// De onde se partiu. Nulo quando a viagem começa logo num sítio visitado.
Paragem? partidaDe(Viagem v) => v.dias.first.paragens.take(1).where(ePonta).firstOrNull;

/// Aonde se voltou.
Paragem? regressoDe(Viagem v) {
  final l = v.dias.last.paragens;
  if (l.isEmpty || !ePonta(l.last)) return null;
  return v.dias.length == 1 && l.length == 1 ? null : l.last;
}

/// Põe, troca ou, com nulo, tira a partida ou o regresso.
void porPonta(Viagem v, Paragem? nova, {required bool ida}) {
  final antes = ida ? partidaDe(v) : regressoDe(v), l = ida ? v.dias.first.paragens : v.dias.last.paragens;
  if (antes != null) {
    if (nova == null) {
      l.remove(antes);
      return;
    }
    final i = l.indexOf(antes);
    // O transporte já escolhido fica, para quem está só a corrigir a cidade.
    nova.seguinte = antes.seguinte;
    // O que lá estava guardado passa para o novo.
    nova
      ..fotos.addAll(antes.fotos)
      ..texto = antes.texto
      ..plano = antes.plano
      ..hora = antes.hora
      ..tiradas.addAll(antes.tiradas);
    l[i] = nova;
    return;
  }
  if (nova != null) juntarAoDia(v, ida ? 0 : v.dias.length - 1, nova, onde: ida ? 0 : l.length);
}

/// As paragens que só serviram para apanhar ou largar um transporte: a casa, os aeroportos e a cidade de onde se
/// partiu sem lá ter visto nada. Aparecem no mapa da viagem, mas não pedem um mapa só para elas.
Set<Paragem> soDePassagem(Viagem v, Lugares? l) {
  final todas = v.paragens.toList(), dia = {for (final (i, d) in v.dias.indexed) for (final p in d.paragens) p: i};
  final o = {for (final p in todas) if (!visita(p, l)) p};
  if (l == null) return o;
  final contam = [for (final p in todas) if (!o.contains(p)) p];
  bool nada(Paragem p) =>
      p.passagem == null && (soACidade(p, l) && p.fotos.isEmpty && Passeio.de(p) == null || _soNoAeroporto(p, l)) && p.texto.isEmpty && p.plano.isEmpty && !p.favorito &&
      !v.alojamentos.any((a) => !a.bordo && km(a.coord, p.coord) < 15) &&
      !v.pontos.any((q) => km(q.coord, p.coord) < 15);
  // O transporte para a visita seguinte ou da anterior, contando com os aeroportos pelo meio.
  Set<Transporte> entre(Paragem a, Paragem b) => {for (final p in todas.sublist(todas.indexOf(a), todas.indexOf(b))) p.seguinte};
  final perto = [for (final p in contam) if (nada(p)) p];
  for (final p in perto) {
    // Se lá se viu mais alguma coisa, a cidade conta.
    if (contam.any((q) => !perto.contains(q) && km(q.coord, p.coord) < 15)) continue;
    final i = contam.indexOf(p), antes = i == 0 ? null : contam[i - 1], depois = i + 1 == contam.length ? null : contam[i + 1];
    final voltaCa = contam.length > 2 && km(contam.first.coord, contam.last.coord) < 15;
    bool voa(Paragem a, Paragem b) => entre(a, b).contains(Transporte.aviao);
    final parte = antes == null && depois != null && (voltaCa || voa(p, depois) && dia[p] == dia[depois]);
    final chega = depois == null && antes != null && voltaCa;
    final escala = antes != null && depois != null && voa(antes, p) && voa(p, depois) && dia[antes] == dia[depois];
    if (parte || chega || escala) o.add(p);
  }
  return o;
}
