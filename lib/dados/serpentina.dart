import 'dart:math' as math;

import '../mapa/atlas.dart';
import '../mapa/troco.dart';
import '../ui/tracos.dart';
import 'album.dart' show Peca;
import 'desenho.dart';
import 'esboco.dart' show Esboco;
import 'especie.dart';
import 'lar.dart';
import 'modelos.dart';
import 'palavras.dart';
import 'passeio.dart';
import 'pdf.dart';
import 'terras.dart';
import 'texto.dart';

const _tinta = 0x17191A, _suave = 0x5B6062, _branco = 0xFFFFFF;
const _curtos = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// Uma cidade no percurso ou, quando a viagem é numa só, um sítio dela.
class Estacao {
  Estacao(this.nome, {this.ponta = false, this.casa = false});
  final String nome;

  /// De onde se partiu ou aonde se voltou: não é uma visita.
  final bool ponta, casa;
  final dias = <int>[];
  String hora = '';
  double aPe = 0;

  /// Uma terra pequena onde só se parou um instante, a caminho de outra.
  bool pequena = false;

  /// Como se vai daqui para a seguinte, e quanto.
  Transporte? modo;
  double km = 0, _maior = 0;
}

enum Curva { redonda, onda, cantos }

/// O percurso, cidade a cidade. Entre duas cidades manda o troço maior: o avião, e não o táxi até ao aeroporto.
List<Estacao> estacoesDe(Viagem v, List<List<Troco>> trocos, Lugares? l, {List<(Troco?, Troco?)> voltas = const []}) {
  final terra = nomesDasTerras(v, l), partida = partidaDe(v), regresso = regressoDe(v);
  final cidades = {for (final p in v.paragens) if (visita(p, l)) terra[p]!};
  // Numa só cidade, contam os sítios.
  final perto = cidades.length < 2;
  final e = <Estacao>[];
  void anda(Transporte modo, double km) {
    if (e.isEmpty) return;
    final q = e.last;
    if (km >= q._maior) {
      q
        ..modo = modo
        .._maior = km;
    }
    q.km += km;
  }

  for (final (i, d) in v.dias.indexed) {
    final (ida, volta) = i < voltas.length ? voltas[i] : (null, null);
    if (e.isNotEmpty && d.paragens.isNotEmpty && terra[d.paragens.first] != e.last.nome) {
      // De um dia para o outro, vai-se do alojamento, da cidade anterior ou, dormindo a bordo, no que se dormiu.
      if (v.dormida(i - 1)?.meio case final meio?) {
        final km = ida?.km ?? 0;
        e.last
          ..modo = ida?.modo ?? meio
          .._maior = double.infinity
          ..km = km;
      } else if (ida != null && ida.km > 2 && !perto) {
        anda(ida.modo, ida.km);
      }
    }
    for (final (j, p) in d.paragens.indexed) {
      final ponta = identical(p, partida) || identical(p, regresso) || p.transito, nome = (perto && !ponta ? p.nome : terra[p]!).replaceFirst(RegExp(r', sítio \d+$'), '');
      if (ponta) {
        // Do aeroporto de casa, diz-se a cidade.
        final embarque = pelasPalavras(p.nome).$2;
        final lar = p.casa && embarque ? v.paragens.where((q) => q.casa && !pelasPalavras(q.nome).$2).firstOrNull?.nome : null;
        e.add(Estacao(lar ?? (embarque ? l?.maisPerto(p.coord)?.$1.nome ?? nomeDePassagem(p.nome) : nomeDePassagem(p.nome)), ponta: true, casa: p.casa));
      } else if (visita(p, l)) {
        if (e.isEmpty || e.last.ponta || e.last.nome != nome) {
          e.add(Estacao(nome)
            ..hora = p.hora
            ..pequena = !perto && p.auto > 0 && p.texto.isEmpty && !p.favorito && p.fotos.length < 3 && (l?.cidadeEm(p.coord)?.gente ?? 0) < 10);
        } else {
          e.last.pequena = false;
        }
        if (!e.last.dias.contains(i)) e.last.dias.add(i);
        e.last.aPe += Passeio.de(p)?.km ?? 0;
      }
      if (j >= trocos[i].length || e.isEmpty) continue;
      final t = trocos[i][j];
      // Dentro da mesma cidade não se sai da estação.
      final dentro = !perto && !e.last.ponta && terra[t.b] == e.last.nome;
      if (!dentro) {
        anda(t.modo, t.km);
      } else if (t.modo == Transporte.pe) {
        e.last.aPe += t.km;
      }
    }
    // Sem alojamento não se sabe quanto se andou de um dia para o outro, mas vê-se como deve ter sido.
    if (volta == null && !perto && e.isNotEmpty && e.last.modo == null && d.paragens.isNotEmpty) {
      final a = d.paragens.last, b = v.dias.skip(i + 1).expand((x) => x.paragens).firstOrNull;
      if (b != null && terra[b] != terra[a]) e.last.modo = Esboco.comoIr(a.coord, b.coord, '${a.nome} ${b.nome}');
    }
    // O alojamento fica noutra terra.
    if (volta != null && volta.km > 5 && !perto && e.isNotEmpty) anda(volta.modo, volta.km);
  }
  return e;
}

/// Numa viagem comprida, as terras por onde só se passou juntam-se ao caminho, sem perder os quilómetros.
List<Estacao> resumidas(List<Estacao> todas, [int ate = 8]) {
  if (todas.length <= ate) return todas;
  final o = <Estacao>[];
  for (final (i, x) in todas.indexed) {
    final igual = o.isNotEmpty && !x.ponta && !o.last.ponta && o.last.nome == x.nome;
    if (o.isEmpty || x.ponta || i == todas.length - 1 || !(igual || x.pequena && x.aPe < .3)) {
      o.add(x);
      continue;
    }
    final q = o.last;
    if (igual) {
      for (final d in x.dias) {
        if (!q.dias.contains(d)) q.dias.add(d);
      }
      q.aPe += x.aPe;
    }
    if (x._maior > q._maior) {
      q
        ..modo = x.modo
        .._maior = x._maior;
    }
    q.km += x.km;
  }
  return o;
}

/// A curva vem do transporte com mais troços: solta pelo ar e pelo mar, geométrica nos carris, redonda na estrada.
Curva curvaDe(List<Estacao> e) {
  var ar = 0, carris = 0, chao = 0;
  for (final x in e.take(math.max(e.length - 1, 0))) {
    switch (x.modo) {
      case Transporte.aviao || Transporte.barco || Transporte.cruzeiro:
        ar++;
      case Transporte.comboio || Transporte.funicular:
        carris++;
      default:
        chao++;
    }
  }
  if (ar > carris && ar > chao) return Curva.onda;
  return carris > ar && carris > chao ? Curva.cantos : Curva.redonda;
}

String _dias(Viagem v, List<int> l) {
  if (v.semDatas || l.isEmpty) return '';
  final a = v.data(l.first), b = v.data(l.last);
  String m(DateTime d) => _curtos[d.month - 1];
  if (l.length == 1) return '${a.day} ${m(a)}';
  final liga = l.last - l.first == 1 ? 'e' : 'a';
  return a.month == b.month ? '${a.day} $liga ${b.day} ${m(b)}' : '${a.day} ${m(a)} $liga ${b.day} ${m(b)}';
}

/// Até aqui, ao alto, o percurso cabe numa linha direita.
const _aDireito = 6;

/// A tira do percurso, sempre numa só peça. Curta, é uma linha direita; comprida, vai e volta em serpentina.
/// Só se escolhe se fica ao alto ou deitada: o resto vem da viagem.
List<Peca> serpentinas(Letras4 l, Viagem v, List<List<Troco>> trocos, int cor, {bool deitada = false, Lugares? lugares, List<(Troco?, Troco?)> voltas = const []}) {
  final e = resumidas(estacoesDe(v, trocos, lugares, voltas: voltas));
  if (e.length < 2) return const [];
  final total = [
    for (final d in trocos) for (final t in d) t.km,
    for (final (a, b) in voltas) (a?.km ?? 0) + (b?.km ?? 0),
    for (final p in v.paragens) Passeio.de(p)?.km ?? 0,
  ].fold(0.0, (a, b) => a + b);
  return [!deitada && e.length <= _aDireito ? _aoAlto(l, v, e, cor, total) : _emFilas(l, v, e, cor, deitada, total)];
}

/// O troço, com o traço do transporte.
void _troco(Folha p, Transporte? modo, Linha o, int cor) {
  switch (modo) {
    case Transporte.comboio || Transporte.funicular:
      p
        ..traco([o], cor, 6)
        ..traco([o], _branco, 3.6);
      _travessas(p, o, cor);
    case Transporte.aviao:
      p.traco([o], cor, 1.9, const [8, 6]);
    case Transporte.barco || Transporte.cruzeiro:
      p.traco([_ondas(o)], cor, 1.7);
    case null:
      // Não se sabe como se foi: só a linha.
      p.traco([o], cor, 1.2);
    case Transporte.pe:
      p.traco([o], cor, 2.8, const [.1, 5.6]);
    case Transporte.carro || Transporte.autocarro:
      p.traco([o], cor, 2.4);
  }
}

/// A casa, um aeroporto ou uma cidade. Onde se andou a pé, um círculo dentro de outro.
void _marca(Folha p, Estacao x, double cx, double cy, int cor) {
  if (x.casa) return _casinha(p, cx, cy, 22);
  if (x.ponta) {
    p
      ..cheio([circulo(cx, cy, 8)], _branco)
      ..cheio([circulo(cx, cy, 4)], _tinta);
    return;
  }
  if (x.aPe < .1) {
    p
      ..cheio([circulo(cx, cy, 6.5)], _branco)
      ..traco([circulo(cx, cy, 5.3)], cor, 1.9);
    return;
  }
  p
    ..cheio([circulo(cx, cy, _raio(x) + 2)], _branco)
    ..traco([circulo(cx, cy, _raio(x))], cor, 1.6)
    ..cheio([circulo(cx, cy, _raio(x) - 3.8)], cor);
}

/// Quanto mais se andou numa cidade, maior o círculo.
double _raio(Estacao x) => x.aPe < .1 ? 6 : 7 + math.min(math.sqrt(x.aPe) * 1.9, 7.5);

bool _voa(Estacao x) => x.modo == Transporte.aviao;

/// O avião por cima do seu arco, virado para onde vai.
void _aviao(Folha p, double x, double y, double grau, double z, int cor) {
  final c = math.cos(grau), s = math.sin(grau);
  p
    ..cheio([circulo(x, y, z * .72)], _branco)
    ..cheio([
      for (final l in linhasDoIcone(iconesPontos[43].desenho))
        [for (final q in l) (x + ((q.$1 - 12) * c - (q.$2 - 12) * s) * z / 24, y + ((q.$1 - 12) * s + (q.$2 - 12) * c) * z / 24)]
    ], cor);
}

/// O ícone e a distância, lado a lado, com o meio em [x].
void _quanto(Folha p, Letras4 l, Estacao e, double x, double y, int cor, {double corpo = 13, Lado lado = Lado.centro}) {
  final modo = e.modo;
  if (modo == null) return;
  final s = e.km >= .05 ? distancia(e.km) : '', z = corpo * 1.35, largo = z + (s.isEmpty ? 0 : 5 + l.largura(s, corpo));
  final de = lado == Lado.centro ? x - largo / 2 : x;
  sinal(p, sinaisDeTransporte[modo]!, de + z / 2, y - corpo * .34, z, cor, z / 18);
  if (s.isNotEmpty) p.texto(s, de + z + 5, y, corpo, Letra.texto, _tinta);
}

/// O tamanho em que a palavra mais comprida cabe inteira: "Montepulciano" não se parte.
double _semPartir(Letras4 l, String s, double largo, double corpo) {
  final maior = [for (final w in s.split(' ')) l.largura(w, corpo, Letra.titulo)].reduce(math.max);
  return maior <= largo ? corpo : math.max(corpo * largo / maior * .99, 11);
}

/// O título, mais pequeno se for comprido. Nunca se corta uma palavra do nome da viagem sem necessidade.
(List<String>, double) _nome(Letras4 l, String s, double largo) {
  for (final (corpo, linhas) in const [(27.0, 2), (23.0, 2), (20.0, 3)]) {
    final t = l.linhas(s, largo, corpo, Letra.titulo);
    if (t.length <= linhas) return (t, corpo);
  }
  return (l.linhas(s, largo, 20, Letra.titulo).take(3).toList(), 20);
}

/// Uma viagem curta, ao alto: uma linha direita, com os nomes ao lado.
Peca _aoAlto(Letras4 l, Viagem v, List<Estacao> e, int cor, double total) {
  const w = 300.0, lado = 94.0;
  // A linha baloiça de um lado para o outro.
  double ox(int i) => i.isOdd ? 64 : 48;
  final (titulo, tz) = _nome(l, v.nome, w - 44);
  final y0 = 64 + (titulo.length - 1) * (tz + 1) + 52, passo = e.length < 4 ? 104.0 : 88.0, baixo = y0 + (e.length - 1) * passo + 54, h = baixo + 52;
  return Peca('Tira do percurso', w, h, math.min(7.0, 28 * w / h), (p) {
    p.cheio([caixa(0, 0, w, h)], _branco);
    for (final (i, t) in titulo.indexed) {
      p.texto(l.corta(t, w - 44, tz, Letra.titulo), 21, 40 + i * (tz + 1), tz, Letra.titulo, _tinta);
    }
    p.texto(periodo(v), 22, 60 + (titulo.length - 1) * (tz + 1), 13, Letra.italico, _suave);
    for (var i = 0; i + 1 < e.length; i++) {
      final y = y0 + i * passo;
      final a = ox(i), b = ox(i + 1);
      if (_voa(e[i])) {
        // Um voo sai da linha e volta a ela.
        final o = _c((a, y), (a - 34, y + passo * .3), (b - 34, y + passo * .7), (b, y + passo), 40);
        _troco(p, Transporte.aviao, o, cor);
        _aviao(p, o[20].$1, o[20].$2, math.pi, 21, cor);
        if (e[i].km >= .05) p.texto(distancia(e[i].km), lado, y + passo * .5 + (e[i].ponta ? 5 : 11), 13, Letra.texto, _tinta);
        continue;
      }
      _troco(p, e[i].modo, _c((a, y), (a, y + passo * .5), (b, y + passo * .5), (b, y + passo), 40), cor);
      _quanto(p, l, e[i], lado, y + passo * .5 + (e[i].ponta ? 5 : 11), cor, lado: Lado.esquerda);
    }
    for (final (i, a) in e.indexed) {
      final y = y0 + i * passo;
      _marca(p, a, ox(i), y, cor);
      if (a.ponta) {
        p.texto(l.corta(a.nome, w - lado - 22, 16, Letra.texto), lado, y + 5, 16, Letra.texto, _tinta);
        continue;
      }
      p.texto(l.corta(a.nome, w - lado - 22, 22, Letra.titulo), lado, y + 6, 22, Letra.titulo, _tinta);
      final nota = [_dias(v, a.dias), if (a.aPe >= .1) '${distancia(a.aPe)} a pé'].where((s) => s.isNotEmpty).join(', ');
      p.texto(l.corta(nota, w - lado - 22, 12.5, Letra.italico), lado, y + 22, 12.5, Letra.italico, _suave);
    }
    p
      ..traco([[(22, baixo), (w - 22, baixo)]], _tinta, .6)
      ..texto(quilometros(total), 21, baixo + 33, 26, Letra.titulo, cor);
    if (!v.semDatas) p.texto(conta(v.dias.length, 'dia', 'dias'), w - 22, baixo + 32, 13, Letra.italico, _suave, Lado.direita);
  });
}

/// Filas que vão e voltam. O nome fica por baixo de cada cidade e a distância por cima da linha.
Peca _emFilas(Letras4 l, Viagem v, List<Estacao> e, int cor, bool deitada, double total) {
  final n = e.length;
  final filas = !deitada ? (n / 3).ceil() : n < 6 ? 1 : n < 11 ? 2 : n < 19 ? 3 : (n / 7).ceil(), k = (n / filas).ceil();
  final cada = filas > 1 ? 122.0 : n < 3 ? 250.0 : n < 4 ? 176.0 : 132.0, corpo = 17.0;
  // Quando há voltas, sobra um bocado de linha de cada lado, para a curva e para a distância.
  final beira = filas > 1 ? 92.0 : 56.0, w = 44 + beira * 2 + cada * (k - 1);
  final corpos = [for (final x in e) x.ponta ? 14.0 : _semPartir(l, x.nome, cada - 6, corpo.toDouble())];
  final nomes = [for (final (i, x) in e.indexed) l.linhas(x.nome, cada - 6, corpos[i], x.ponta ? Letra.texto : Letra.titulo).take(2).toList()];
  final fundo = [for (final (i, x) in e.indexed) 26 + nomes[i].length * corpo + (x.dias.isEmpty ? 0 : 15) + (x.aPe < .1 ? 0 : 15)].reduce(math.max).toDouble();
  final km = quilometros(total), quilos = l.largura(km, 26, Letra.titulo);
  final (titulo, tz) = _nome(l, v.nome, deitada ? w - 64 - quilos : w - 44);
  final topo = 68 + (titulo.length - 1) * (tz + 1), y0 = topo + 74, passo = fundo + 58, fim = y0 + (filas - 1) * passo + fundo;
  final h = deitada ? fim + 14 : fim + 62, curvo = curvaDe(e) == Curva.cantos ? 14.0 : math.min(passo / 2, 58.0);
  double ux(int i) {
    final r = i ~/ k, c = i % k;
    return 22 + beira + cada * (r.isOdd ? k - 1 - c : c);
  }

  // Dentro de cada fila, a linha sobe e desce.
  double uy(int i) => y0 + (i ~/ k) * passo + (i.isOdd ? 9 : -9);
  // Deitada, cabe na largura de uma folha. Ao alto, na altura.
  final cm = deitada ? math.min(math.min(math.max(w * .032, 10.0), 21.0), 28 * w / h) : math.min(w * .024, 26 * w / h);
  return Peca('Tira do percurso', w, h, cm, (p) {
    p.cheio([caixa(0, 0, w, h)], _branco);
    for (final (i, t) in titulo.indexed) {
      p.texto(l.corta(t, deitada ? w - 64 - quilos : w - 44, tz, Letra.titulo), 21, 40 + i * (tz + 1), tz, Letra.titulo, _tinta);
    }
    final dias = v.semDatas ? '' : conta(v.dias.length, 'dia', 'dias');
    p.texto(periodo(v), 22, topo - 8, 13, Letra.italico, _suave);
    if (deitada) {
      p.texto(km, w - 22, 40, 26, Letra.titulo, cor, Lado.direita);
      if (dias.isNotEmpty) p.texto(dias, w - 22, topo - 8, 13, Letra.italico, _suave, Lado.direita);
    } else {
      p
        ..traco([[(22, h - 52), (w - 22, h - 52)]], _tinta, .6)
        ..texto(km, 21, h - 19, 26, Letra.titulo, cor);
      if (dias.isNotEmpty) p.texto(dias, w - 22, h - 20, 13, Letra.italico, _suave, Lado.direita);
    }
    for (var i = 0; i + 1 < n; i++) {
      final a = ux(i), b = ux(i + 1), y = uy(i), z = uy(i + 1);
      if (i ~/ k == (i + 1) ~/ k) {
        final m = (a + b) / 2;
        if (_voa(e[i])) {
          final o = _c((a, y), (a + (b - a) * .3, y - 46), (b - (b - a) * .3, z - 46), (b, z), 40);
          _troco(p, Transporte.aviao, o, cor);
          _aviao(p, o[20].$1, o[20].$2, (b > a ? .5 : -.5) * math.pi, 21, cor);
          if (e[i].km >= .05) p.texto(distancia(e[i].km), m, o[20].$2 + 27, 13, Letra.texto, _tinta, Lado.centro);
          continue;
        }
        _troco(p, e[i].modo, _c((a, y), (m, y), (m, z), (b, z), 40), cor);
        _quanto(p, l, e[i], m, (y + z) / 2 - 15, cor);
        continue;
      }
      final s = (i ~/ k).isOdd ? -1.0 : 1.0, borda = s > 0 ? w - 22.0 : 22.0, m = borda - s * curvo, f = curvo * .448;
      if (_voa(e[i])) _aviao(p, borda, (y + z) / 2, math.pi, 21, cor);
      _troco(p, e[i].modo, [
        (a, y),
        ..._c((m, y), (borda - s * f, y), (borda, y + f), (borda, y + curvo), 20),
        ..._c((borda, z - curvo), (borda, z - f), (borda - s * f, z), (m, z), 20),
        (b, z),
      ], cor);
      _quanto(p, l, e[i], (a + borda) / 2 - s * 4, y - 13, cor);
    }
    for (final (i, a) in e.indexed) {
      final x = ux(i), y = uy(i);
      _marca(p, a, x, y, cor);
      var q = y + (a.ponta ? 12.0 : 5 + _raio(a));
      for (final t in nomes[i]) {
        final z = corpos[i], letra = a.ponta ? Letra.texto : Letra.titulo;
        q += corpo;
        p.texto(l.corta(t, cada - 6, z, letra), x, q, z, letra, _tinta, Lado.centro);
      }
      for (final t in [if (!a.ponta) _dias(v, a.dias), if (a.aPe >= .1) '${distancia(a.aPe)} a pé']) {
        if (t.isEmpty) continue;
        q += 15;
        p.texto(t, x, q, 11.5, Letra.italico, _suave, Lado.centro);
      }
    }
  });
}

/// Um monumento onde se esteve, com a cidade e o dia.
class Visto {
  Visto(this.nome, this.icone, this.cidade, this.dia, {this.mundial = false});
  final String nome, cidade;
  final int icone, dia;
  final bool mundial;
}

const _deMonumento = {0, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 24, 25, 26, 27, 28, 29, 30, 31, 32, 45, 46, 47, 48, 49, 50, 51, 52, 53};

/// O templo da app é oriental. Os gregos e os romanos têm colunas e frontão.
final _comColunas = RegExp(r'\b(panteao|pantheon|partenon|parthenon)\b');

/// O ícone de um monumento da lista. Os mais conhecidos vêm às vezes sem género, e aí manda o nome.
/// Nulo quando não é coisa que se diga ter visto: uma loja, um restaurante.
int? _iconeDe(Lugar m) {
  if (_comColunas.hasMatch(m.chave)) return 12;
  if (_deMonumento.contains(m.icone)) return m.icone;
  if (m.icone != 8 || m.tipo == 'Praça ou rua') return null;
  final (i, passa) = pelasPalavras(m.nome);
  return passa ? null : _deMonumento.contains(i) ? i : 52;
}

/// Os monumentos da viagem, pela ordem em que se viram: as paragens com nome e os que se reconhecem nas fotografias de uma cidade.
List<Visto> monumentosDe(Viagem v, Lugares? l) {
  final o = <Visto>[], ja = <String>{}, terra = nomesDasTerras(v, l);
  for (final (i, d) in v.dias.indexed) {
    for (final p in d.paragens) {
      final a = especieDe(p, l);
      if (a.passagem) continue;
      if (!a.terra && (a.mundial > 0 || a.icone == 8) || _deMonumento.contains(a.icone)) {
        // Num centro histórico, o ícone é o do monumento e não o do conjunto.
        final chave = simplificar(p.nome);
        final m = p.icone != null || !const {-1, 48, 52}.contains(a.icone) ? null : l?.sitiosPerto(p.coord, 1).where((s) => _deMonumento.contains(s.icone) && (s.chave == chave || '|${s.outros}|'.contains('|$chave|'))).firstOrNull;
        if (ja.add(p.nome)) o.add(Visto(p.nome, _comColunas.hasMatch(chave) && p.icone == null ? 12 : m?.icone ?? (_deMonumento.contains(a.icone) ? a.icone : 52), terra[p]!, i, mundial: a.mundial > 0));
        continue;
      }
      // As fotografias, por sítios. Com um só, basta o local da primeira.
      final passos = Passeio.de(p)?.passos, so = p.fotos.map((f) => p.tiradas[f]?.coord).nonNulls.take(1);
      for (final (c, meu) in passos == null ? [for (final c in so) (c, null)] : [for (final x in passos) (x.coord, x.em(p.nomes))]) {
        final m = l?.monumentoPerto(c);
        if (m == null || Passeio.kmReta(m.coord, c) > .15 || _iconeDe(m) == null || !ja.add(m.nome)) continue;
        o.add(Visto(meu ?? m.nome, _iconeDe(m)!, terra[p]!, i, mundial: m.mundial > 0));
      }
    }
  }
  return o;
}

/// A tira dos monumentos: cada um de pé sobre a linha, que segue a ordem da viagem.
Peca? tiraDosMonumentos(Letras4 l, Viagem v, int cor, {bool deitada = false, Lugares? lugares}) {
  final e = monumentosDe(v, lugares), n = e.length;
  if (n < 2) return null;
  final k = math.min(n, deitada ? (n < 6 ? n : (n / (n / 6).ceil()).ceil()) : 3), filas = (n / k).ceil();
  final cada = n == 2 ? 160.0 : 122.0, beira = filas > 1 ? 88.0 : 66.0, w = math.max(44 + beira * 2 + cada * (k - 1), 330.0);
  final x0 = (w - cada * (k - 1)) / 2;
  final corpos = [for (final x in e) _semPartir(l, x.nome, cada - 12, 15)];
  final nomes = [for (final (i, x) in e.indexed) l.linhas(x.nome, cada - 12, corpos[i], Letra.titulo).take(3).toList()];
  final fundo = [for (final t in nomes) 22 + t.length * 15.5 + 15].reduce(math.max);
  final quantos = conta(n, 'monumento', 'monumentos'), lq = l.largura(quantos, 20, Letra.titulo);
  final (titulo, tz) = _nome(l, v.nome, deitada ? w - 64 - lq : w - 44);
  final topo = 68 + (titulo.length - 1) * (tz + 1), y0 = topo + 88, passo = fundo + 78, fim = y0 + (filas - 1) * passo + fundo, h = deitada ? fim + 18 : fim + 66;
  double ux(int i) => x0 + cada * ((i ~/ k).isOdd ? k - 1 - i % k : i % k);
  double uy(int i) => y0 + (i ~/ k) * passo + (i.isOdd ? 9 : -9);
  return Peca('Tira dos monumentos', w, h, deitada ? math.min(math.min(math.max(w * .032, 10.0), 21.0), 28 * w / h) : math.min(w * .024, 26 * w / h), (p) {
    p.cheio([caixa(0, 0, w, h)], _branco);
    for (final (i, t) in titulo.indexed) {
      p.texto(t, 21, 40 + i * (tz + 1), tz, Letra.titulo, _tinta);
    }
    p.texto(periodo(v), 22, topo - 8, 13, Letra.italico, _suave);
    if (deitada) {
      p.texto(quantos, w - 22, 40, 20, Letra.titulo, cor, Lado.direita);
    } else {
      p
        ..traco([[(22, h - 52), (w - 22, h - 52)]], _tinta, .6)
        ..texto(quantos, 21, h - 20, 23, Letra.titulo, cor);
    }
    // A linha, de seguida, com pontas que se esbatem para lá do primeiro e do último.
    final o = <Pt>[];
    for (var i = 0; i + 1 < n; i++) {
      final a = ux(i), b = ux(i + 1), y = uy(i), z = uy(i + 1);
      if (i ~/ k == (i + 1) ~/ k) {
        o.addAll(_c((a, y), ((a + b) / 2, y), ((a + b) / 2, z), (b, z), 30));
      } else {
        final s = (i ~/ k).isOdd ? -1.0 : 1.0, borda = s > 0 ? w - 22.0 : 22.0, r = 56.0, f = r * .448;
        o.addAll([
          (a, y),
          ..._c((borda - s * r, y), (borda - s * f, y), (borda, y + f), (borda, y + r), 20),
          ..._c((borda, z - r), (borda, z - f), (borda - s * f, z), (borda - s * r, z), 20),
          (b, z),
        ]);
      }
    }
    p.traco([o], cor, 1.6);
    for (final (i, a) in e.indexed) {
      final x = ux(i), y = uy(i);
      icone(p, a.icone, x, y - 28, 36, cor);
      p
        ..cheio([circulo(x, y, 6)], _branco)
        ..cheio([circulo(x, y, 3.6)], cor);
      if (a.mundial) contornoDuplo(p, x, y, 4.2, cor, _branco, 1.6);
      var q = y + 9.0;
      for (final t in nomes[i]) {
        q += 15.5;
        p.texto(l.corta(t, cada - 6, corpos[i], Letra.titulo), x, q, corpos[i], Letra.titulo, _tinta, Lado.centro);
      }
      final nota = [a.cidade, if (!v.semDatas) _dias(v, [a.dia])].join(', ');
      p.texto(l.corta(nota, cada - 4, 11.5, Letra.italico), x, q + 15, 11.5, Letra.italico, _suave, Lado.centro);
    }
  });
}

/// A casinha, sobre branco, para a linha não passar por trás.
void _casinha(Folha p, double x, double y, double z) {
  p.cheio([circulo(x, y, z * .56)], _branco);
  icone(p, 44, x, y, z, _tinta);
}

Linha _c(Pt a, Pt b, Pt c, Pt d, int n) => curva(a, b, c, d, n);

/// Pontos à mesma distância uns dos outros, com a direção da linha em cada um.
List<(Pt, double, double)> _aPasso(Linha l, double passo) {
  final o = <(Pt, double, double)>[];
  var falta = passo / 2;
  for (var i = 1; i < l.length; i++) {
    final dx = l[i].$1 - l[i - 1].$1, dy = l[i].$2 - l[i - 1].$2, n = math.sqrt(dx * dx + dy * dy);
    if (n == 0) continue;
    var t = falta;
    for (; t < n; t += passo) {
      o.add(((l[i - 1].$1 + dx * t / n, l[i - 1].$2 + dy * t / n), dx / n, dy / n));
    }
    falta = t - n;
  }
  return o;
}

void _travessas(Folha p, Linha l, int cor) => p.traco([
      for (final ((x, y), a, b) in _aPasso(l, 7.6)) [(x - b * 5.2, y + a * 5.2), (x + b * 5.2, y - a * 5.2)],
    ], cor, 1.4);

/// A mesma linha, com ondas pequenas.
Linha _ondas(Linha l) => [
      l.first,
      for (final (i, ((x, y), a, b)) in _aPasso(l, 1.5).indexed)
        if (math.sin(i * 1.5 / 13 * 2 * math.pi) * 2.6 case final d) (x - b * d, y + a * d),
      l.last,
    ];
