import 'dart:math' as math;

import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/troco.dart';
import '../ui/tracos.dart';
import 'desenho.dart';
import 'enquadrar.dart';
import 'mapa_impresso.dart';
import 'especie.dart';
import 'modelos.dart';
import 'ordem.dart';
import 'palavras.dart';
import 'passeio.dart';
import 'pdf.dart';
import 'plantas.dart';
import 'pontos.dart';
import 'terras.dart';

enum Papel {
  a4('A4', 595, 842),
  a5('A5', 420, 595);

  const Papel(this.nome, this.w, this.h);
  final String nome;
  final double w, h;
}

/// O que a pessoa escolheu para o diário.
class Escolhas {
  bool fotos = true, pouparTinta = false;
  Papel papel = Papel.a4;
}

const _tinta = 0x17191A, _suave = 0x5B6062, _fina = 0xC3C8C9, _branco = 0xFFFFFF;

typedef Pagina = void Function(Folha p, int numero, int total);

/// "cerca de 58 km"
String kmDosTrocos(List<Troco> l) {
  final n = quilometros(l.fold(0.0, (n, t) => n + t.km));
  return l.any((t) => t.cerca) ? 'cerca de $n' : n;
}

List<Coord> coordenadasDe(Viagem v, List<List<Troco>> trocos) => [
      for (final l in trocos) for (final t in l) ...t.pontos,
      for (final p in v.paragens) p.coord,
      for (final a in v.alojamentos) if (!a.bordo) a.coord,
      if (v.paragens.isEmpty) for (final p in v.pontos) p.coord,
      if (v.paragens.isEmpty && v.pontos.isEmpty && v.centro != null) v.centro!,
    ];

/// A foto da capa do PDF. Se ficou de fora, vai a primeira das que entram.
String? capaDoPdf(Viagem v) {
  final c = v.fotoDeCapa();
  return c == null || !v.foraDoPdf.contains(c) ? c : v.fotos.where((f) => !v.foraDoPdf.contains(f)).firstOrNull;
}

/// As fotos de um dia, pela ordem em que aparecem: a grande ou a do dia vem à frente.
List<String> fotosDoDiaNoPdf(Dia d) {
  final todas = {for (final p in d.paragens) ...p.fotos};
  return <String>{if (todas.contains(d.grande)) d.grande, if (d.fotoDoDia case final f?) f, ...todas}.toList();
}

/// O que se mostra no mapa da viagem toda.
Enquadramento enquadrarViagem(Viagem v, List<List<Troco>> trocos, Lugares? l) => v.paragens.isEmpty
    ? Enquadramento(coordenadasDe(v, trocos), const [])
    : Enquadramento.de([for (final d in v.dias) d.paragens], trocos, [for (final a in v.alojamentos) if (!a.bordo) a.coord], l);

/// Uma linha da lista de um dia.
class _Item {
  _Item(this.numero, this.nome, {this.icone = -1, this.hora = '', this.favorito = false, this.mundial = false, this.nota = '', this.plano = false});
  final int numero, icone;
  final String nome, hora, nota;
  final bool favorito, mundial, plano;
}

/// Uma fotografia, o sítio dela e que parte se mostra.
class _Foto {
  _Foto(this.ficheiro, this.im, this.nome, this.legenda, this.corte);
  final Imagem im;
  final String ficheiro, nome, legenda;
  final double corte;
}

/// O diário em folhas: a capa, o percurso, os dias e, no fim, o que ficou.
class Paginas {
  Paginas(this.v, this.trocos, this.letras, this.o, this.mapa, {this.imagens = const {}, this.voltas = const [], this.ruas});
  final Viagem v;
  final List<List<Troco>> trocos;
  final Letras4 letras;
  final Escolhas o;
  final MapaImpresso mapa;
  final Map<String, Imagem> imagens;

  /// Ida e volta ao alojamento em cada dia.
  final List<(Troco?, Troco?)> voltas;

  /// O caminho pelas ruas de um passeio, se houver mapa da cidade.
  final List<Troco> Function(Paragem, Passeio)? ruas;

  /// Tudo o que se andou num dia.
  List<Troco> _todos(int i) {
    final (a, b) = i < voltas.length ? voltas[i] : (null, null);
    return [if (a != null) a, ...trocos[i], if (b != null) b];
  }

  /// Onde ficou cada fotografia: a folha, o ficheiro e o retângulo. Serve para lhe tocar no ecrã.
  final fotosNasFolhas = <(int, String, double, double, double, double)>[];

  /// As folhas de cada dia.
  final folhasDoDia = <int, List<int>>{};

  int get _cor => mapa.cores.destaque;
  late final bool _grande = o.papel == Papel.a4;
  late final double W = o.papel.w, H = o.papel.h, m = _grande ? 50 : 34, w = W - 2 * m, z = _grande ? 1 : .8;
  late final double _fundo = H - m - 14;
  late final double _corpo = _grande ? 11.4 : 10;

  var _ordens = <void Function(Folha)>[];
  final _folhas = <Pagina>[];
  double _y = 0;

  void _nova({bool capa = false}) {
    final minhas = _ordens = [];
    _folhas.add((p, n, total) {
      for (final f in minhas) {
        f(p);
      }
      if (capa) return;
      p
        ..texto(letras.corta(v.nome, w * .4, 8.5, Letra.italico), m, H - m * .54, 8.5, Letra.italico, _suave)
        ..texto('$n', W - m, H - m * .54, 9.5, Letra.texto, _tinta, Lado.direita);
      if (n == total) {
        p.texto('Natural Earth, GSHHG, © OpenStreetMap, GeoNames, Wikidata', W / 2, H - m * .54, 6.6 * z, Letra.italico, _suave, Lado.centro);
      }
    });
    _y = m;
  }

  void _precisa(double h) {
    if (_y + h > _fundo && _y > m + 1) _nova();
  }

  void _regua(double y, [int cor = _tinta, double g = .6]) => _ordens.add((p) => p.traco([
        [(m, y), (W - m, y)]
      ], cor, g));

  void _escreve(List<String> l, Letra letra, int cor, double corpo, [double x = 0, double entre = 1.42]) {
    for (final t in l) {
      _precisa(corpo);
      final q = _y + corpo;
      _ordens.add((p) => p.texto(t, m + x, q, corpo, letra, cor));
      _y += corpo * entre;
    }
  }

  void _paragrafo(String titulo, String texto, {double corpo = 0}) {
    if (texto.isEmpty) return;
    final c = corpo > 0 ? corpo : _corpo;
    _precisa(20 * z + c * 1.5);
    _escreve([titulo], Letra.italico, _suave, 11 * z);
    _y += 2 * z;
    _escreve(letras.linhas(texto, w, c), Letra.texto, _tinta, c);
    _y += 13 * z;
  }

  void _titulo(String s) {
    final q = _y + 25 * z;
    _ordens.add((p) => p.texto(s, m - 1, q, 32 * z, Letra.titulo));
    _y = q + 15 * z;
    _regua(_y);
    _y += 18 * z;
  }

  List<Pagina> compor() {
    _capa();
    _percurso();
    for (var i = 0; i < v.dias.length; i++) {
      _dia(i);
    }
    _fim();
    return _folhas;
  }

  // ---------- capa ----------

  void _capa() {
    _nova(capa: true);
    final capa = o.fotos ? capaDoPdf(v) : null, im = capa == null ? null : imagens[capa];
    final corpo = 60 * z;
    var l = letras.linhas(v.nome, w, corpo, Letra.titulo);
    if (l.length > 3) l = [l[0], l[1], letras.corta(l.skip(2).join(' '), w, corpo, Letra.titulo)];
    final texto = 78 * z + l.length * corpo * .98 + 70 * z, alto = math.min(H - texto, H * .74), vista = enquadrarViagem(v, trocos, mapa.lugares), tudo = vista.pontos;
    if (im != null) {
      final corte = v.corteDe(capa!);
      _ordens.add((p) => foto(p, im, 0, 0, W, alto, corte));
    } else if (tudo.isNotEmpty) {
      _ordens.add((p) {
        mapa.desenha(p, 0, 0, W, alto, enquadra: tudo, linhas: _linhas, paragens: v.paragens.toList(), esc: 1.15 * z, moldura: false, folga: 10 * z, fora: vista.fora);
        p.traco([
          [(0.0, alto), (W, alto)]
        ], _tinta, .6);
      });
    }
    var y = alto + 34 * z;
    final y0 = y;
    _ordens.add((p) => p.texto([v.memoria() ? 'Diário de viagem' : 'Plano de viagem', if (v.com case final c?) c.frase].join(' '), m, y0, 12 * z, Letra.italico, _suave));
    y += 12 * z + corpo * .78;
    for (final t in l) {
      final q = y;
      _ordens.add((p) => p.texto(t, m - 2, q, corpo, Letra.titulo));
      y += corpo * .98;
    }
    y += 22 * z - corpo * .98;
    _regua(y);
    final onde = destinoDe(v, mapa.lugares), q = y + 19 * z;
    _ordens.add((p) {
      p
        ..texto(letras.corta(onde, w * .55, 13 * z), m, q, 13 * z)
        ..texto(periodo(v), onde.isEmpty ? m : W - m, q, 13 * z, Letra.italico, _suave, onde.isEmpty ? Lado.esquerda : Lado.direita);
    });
  }

  List<Troco> get _linhas => [for (var i = 0; i < v.dias.length; i++) ..._todos(i)];

  // ---------- percurso ----------

  /// "a pé 6,1 km", por transporte, com o que mais se andou à frente.
  List<(Transporte, double)> _por(Iterable<Troco> l) {
    final por = <Transporte, double>{};
    for (final t in l) {
      por[t.modo] = (por[t.modo] ?? 0) + t.km;
    }
    return [for (final e in por.entries) if (e.value >= .1) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  void _percurso() {
    _nova();
    _titulo('O percurso');
    final vista = enquadrarViagem(v, trocos, mapa.lugares), tudo = vista.pontos, alto = (_fundo - _y - 80 * z - (v.semDatas ? 0 : v.dias.length) * 25 * z - (v.memoria() || v.espera.isEmpty ? 0 : 60 * z)).clamp(318 * z, 480 * z);
    if (tudo.isNotEmpty) {
      final y = _y;
      _ordens.add((p) => mapa.desenha(p, m, y, w, alto,
          enquadra: tudo, linhas: _linhas, paragens: v.paragens.toList(), pontos: destaquesDe(v, v.paragens, mapa.lugares), esc: z, fora: vista.fora));
      _y += alto + 20 * z;
    }
    if (!v.memoria()) _paragrafo('O que espero desta viagem', v.espera);
    if (!v.semDatas) {
      for (final (i, d) in v.dias.indexed) {
        _precisa(26 * z);
        final q = _y + 17 * z, data = v.data(i), novo = i == 0 || v.data(i - 1).month != data.month, km = _todos(i).fold(0.0, (n, t) => n + t.km);
        final nome = letras.corta(tituloPorTerras(v, d, mapa.lugares), w - 230 * z, 13 * z);
        _ordens.add((p) {
          p
            ..texto('${data.day}', m, q, 21 * z, Letra.titulo, _cor)
            ..texto([nomeDoDia(v, i).split(',').first.split('-').first.toLowerCase(), if (novo) mes(data)].join(', '), m + 34 * z, q, 10.5 * z, Letra.italico, _suave)
            ..texto(nome, m + 142 * z, q, 13 * z)
            ..texto(km < .1 ? '' : quilometros(km), W - m, q, 10.5 * z, Letra.italico, _suave, Lado.direita);
        });
        _y += 25 * z;
        _regua(_y, _fina, .5);
      }
    }
    _precisa(40 * z);
    final sitios = v.paragens.where((p) => visita(p, mapa.lugares)).length, q = _y + 22 * z;
    _ordens.add((p) {
      var x = m;
      void um(void Function(double) desenho, String s) {
        desenho(x + 8 * z);
        p.texto(s, x + 21 * z, q, 12 * z, Letra.texto, _cor);
        x += 21 * z + letras.largura(s, 12 * z) + 22 * z;
      }

      for (final (t, km) in _por(_linhas).take(4)) {
        um((x) => sinal(p, sinaisDeTransporte[t]!, x, q - 4 * z, 16 * z, _cor, 1), quilometros(km));
      }
      if (sitios > 0) um((x) => sinal(p, Tracos.pino, x, q - 4 * z, 16 * z, _cor, 1), conta(sitios, 'sítio', 'sítios'));
    });
    _y = q + 20 * z;
  }

  // ---------- dias ----------

  List<_Item> _itens(int i, Planta? planta) {
    final d = v.dias[i], o = <_Item>[], so = d.paragens.where((p) => visita(p, mapa.lugares)).length == 1;
    var n = 0;
    for (final p in d.paragens) {
      final e = especieDe(p, mapa.lugares), x = Passeio.de(p), feita = v.memoria();
      final nota = p.texto.isNotEmpty ? p.texto : p.plano;
      if (e.passagem) {
        o.add(_Item(0, nomeDePassagem(p.nome), icone: e.icone, hora: p.hora, nota: p.texto));
        continue;
      }
      n++;
      if (x == null) {
        o.add(_Item(n, p.nome, hora: p.hora, favorito: p.favorito, mundial: e.mundial > 0, nota: nota, plano: feita && p.texto.isEmpty));
        continue;
      }
      final nomes = x.nomes(p, mapa.lugares);
      if (so) {
        // Um dia numa só paragem: contam os sítios por onde se andou.
        if (nota.isNotEmpty) o.add(_Item(0, p.nome, favorito: p.favorito, mundial: e.mundial > 0, nota: nota, plano: feita && p.texto.isEmpty));
        for (final (k, s) in nomes.indexed) {
          o.add(_Item(k + 1, s, hora: horas(x.passos[k].inicio), nota: x.passos[k].em(p.notas) ?? ''));
        }
      } else {
        o.add(_Item(n, p.nome, hora: p.hora, favorito: p.favorito, mundial: e.mundial > 0, plano: feita && p.texto.isEmpty && nota.isNotEmpty, nota: [
          nota,
          for (final (k, s) in nomes.indexed)
            if (x.passos[k].em(p.notas) case final t? when t.isNotEmpty) Passeio.semNome(s) ? t : '$s. $t',
        ].where((s) => s.isNotEmpty).join('\n')));
      }
    }
    if (v.dormida(i) case final a?) {
      o.add(_Item(0, a.meio == Transporte.cruzeiro ? (a.nome == 'A bordo' ? 'Dormida a bordo' : 'Dormida a bordo: ${a.nome}') : a.nome, icone: 4));
    }
    return o;
  }

  late final double _recuo = 25 * z;
  List<String> _notaDe(_Item x, double largo) => x.nota.isEmpty ? const [] : letras.linhas(x.nota, largo - _recuo, _corpo * .94);
  double _alturaDe(_Item x, double largo) => 22 * z + _notaDe(x, largo).length * _corpo * .94 * 1.42 + (x.nota.isEmpty ? 0 : 4 * z);

  /// Desenha linhas a partir de (x, y). [segue] diz se a linha continua depois da última.
  void _lista(List<_Item> l, double x, double y, double largo, {bool segue = false}) {
    final eixo = x + 8 * z, r = 7.6 * z;
    for (final (k, e) in l.indexed) {
      final q = y, notas = _notaDe(e, largo), h = _alturaDe(e, largo), meio = q + 9 * z, ultimo = k == l.length - 1 && !segue;
      _ordens.add((p) {
        if (!ultimo) {
          p.traco([
            [(eixo, meio), (eixo, q + h + 9 * z)]
          ], _fina, .7);
        }
        final cor = e.favorito ? mapa.cores.favorito : _cor;
        p.cheio([circulo(eixo, meio, r + 1.4 * z)], _branco);
        if (e.numero > 0) {
          p
            ..traco([circulo(eixo, meio, r)], cor, e.favorito ? 1.2 : .8)
            ..texto('${e.numero}', eixo, meio + r * .42, r * 1.22, Letra.texto, cor, Lado.centro);
        } else if (e.icone >= 0) {
          icone(p, e.icone, eixo, meio, 13 * z, _suave);
        } else {
          p.cheio([circulo(eixo, meio, 2.2 * z)], _suave);
        }
        final letra = e.numero > 0 || e.icone < 0 ? Letra.texto : Letra.italico, base = meio + _corpo * .34;
        final hora = e.hora.isEmpty ? 0.0 : letras.largura(e.hora, _corpo * .86, Letra.italico) + 6 * z;
        final extra = (e.favorito ? 13 * z : 0) + (e.mundial ? 13 * z : 0);
        final nome = letras.corta(e.nome, largo - _recuo - hora - extra, _corpo, letra);
        p.texto(nome, x + _recuo, base, _corpo, letra, letra == Letra.italico ? _suave : _tinta);
        var fim = x + _recuo + letras.largura(nome, _corpo, letra) + 8 * z;
        if (e.favorito) {
          p.cheio([for (final a in linhasDoIcone(Tracos.coracao)) [for (final b in a) (fim + (b.$1 - 12) * .42 * z, meio + (b.$2 - 12) * .42 * z)]], cor);
          fim += 12 * z;
        }
        if (e.mundial) {
          p
            ..traco([circulo(fim, meio, 4.4 * z)], cor, .5 * z)
            ..traco([circulo(fim, meio, 2.7 * z)], cor, .7 * z);
        }
        if (e.hora.isNotEmpty) p.texto(e.hora, x + largo, base, _corpo * .86, Letra.italico, _suave, Lado.direita);
        for (final (j, t) in notas.indexed) {
          p.texto(t, x + _recuo, q + 20 * z + _corpo * .94 * (.75 + j * 1.42), _corpo * .94, e.plano ? Letra.italico : Letra.texto, e.plano ? _suave : _tinta);
        }
      });
      y += h;
    }
  }

  void _cabecaDoDia(int i, {bool resto = false}) {
    final data = v.data(i), y = _y, d = v.dias[i];
    final ja = folhasDoDia[i] ??= [];
    if (!ja.contains(_folhas.length - 1)) ja.add(_folhas.length - 1);
    final titulo = v.semDatas ? 'Momentos' : tituloPorTerras(v, d, mapa.lugares);
    if (resto) {
      _ordens.add((p) => p.texto([if (!v.semDatas) '${data.day} de ${mes(data)}', titulo].join(', '), m, y + 9 * z, 11 * z, Letra.italico, _suave));
      _y = y + 17 * z;
      _regua(_y);
      _y += 14 * z;
      return;
    }
    final por = _por(_todos(i)).take(3).toList(), x = v.semDatas ? m : m + (data.day > 9 ? 88 : 56) * z, corpo = 25 * z;
    final nome = letras.linhas(titulo, W - m - x - 92 * z, corpo, Letra.titulo).take(2).toList(), base = y + 52 * z;
    _ordens.add((p) {
      if (!v.semDatas) {
        p
          ..texto('${data.day}', m - 3, base, 74 * z, Letra.titulo, _cor)
          ..texto('${nomeDoDia(v, i).split(',').first.toLowerCase()}, ${mes(data)}', x, base - (nome.length > 1 ? corpo * 2.1 : corpo * 1.12), 11.5 * z, Letra.italico, _suave);
      }
      for (final (k, t) in nome.indexed) {
        p.texto(t, x, base - corpo * .02 - (nome.length - 1 - k) * corpo, corpo, Letra.titulo);
      }
      for (final (k, (t, km)) in por.indexed) {
        final q = base - (por.length - 1 - k) * 16 * z, s = quilometros(km);
        p.texto(s, W - m, q, 11 * z, Letra.italico, _suave, Lado.direita);
        sinal(p, sinaisDeTransporte[t]!, W - m - letras.largura(s, 11 * z, Letra.italico) - 12 * z, q - 4 * z, 14 * z, _suave, .9);
      }
    });
    _y = base + 12 * z;
    _regua(_y);
    _y += 14 * z;
  }

  /// Em quantas filas ficam melhor. As primeiras levam menos fotos, para serem maiores.
  static List<List<_Foto>> _filas(List<_Foto> l, double w, double h) {
    List<List<_Foto>>? melhor;
    var pior = double.infinity;
    for (var n = 1; n <= math.min(l.length, 4); n++) {
      final o = <List<_Foto>>[];
      var de = 0;
      for (var k = 0; k < n; k++) {
        final q = (l.length + k) ~/ n;
        o.add(l.sublist(de, de += q));
      }
      final f = (math.log(o.fold(0.0, (s, r) => s + _natural(r, w)) / h)).abs();
      if (f < pior) {
        pior = f;
        melhor = o;
      }
    }
    return melhor!;
  }

  static double _natural(List<_Foto> r, double w) => (w - 4 * (r.length - 1)) / r.fold(0.0, (s, f) => s + (f.im.w / f.im.h).clamp(.7, 1.9));

  /// Fotografias encostadas, a encher [h] ou menos. Devolve a altura que usou.
  /// Com [grande], a primeira ocupa a largura toda.
  double _mosaico(List<_Foto> l, double y, double h, {bool grande = false}) {
    final filas = !grande || l.length < 2 ? _filas(l, w, h) : [[l.first], ..._filas(l.sublist(1), w, math.max(h - _natural([l.first], w) - 4, h * .3))], natural = filas.fold(0.0, (s, r) => s + _natural(r, w)) + 4 * (filas.length - 1);
    final uso = math.min(h, natural * 1.06), f = (uso - 4 * (filas.length - 1)) / (natural - 4 * (filas.length - 1));
    var q = y;
    for (final r in filas) {
      final a = _natural(r, w), alto = a * f;
      var x = m;
      for (final e in r) {
        final largo = a * (e.im.w / e.im.h).clamp(.7, 1.9), x0 = x, q0 = q;
        _ordens.add((p) => foto(p, e.im, x0, q0, largo, alto, e.corte));
        fotosNasFolhas.add((_folhas.length - 1, e.ficheiro, x0, q0, largo, alto));
        x += largo + 4;
      }
      q += alto + 4;
    }
    return uso;
  }

  String _dizer(List<_Foto> l) {
    final escritas = [for (final f in l) if (f.legenda.isNotEmpty) f.legenda];
    if (escritas.isNotEmpty) return escritas.take(3).join('. ');
    final n = {for (final f in l) f.nome}.toList();
    if (n.length < 2) return n.firstOrNull ?? '';
    return n.length > 3 ? '${n.take(3).join(', ')} e mais ${n.length - 3}' : '${n.take(n.length - 1).join(', ')} e ${n.last}';
  }

  void _fotografias(List<_Foto> l, double h, {bool grande = false}) {
    final a = _mosaico(l, _y, h - 27 * z, grande: grande), q = _y + a + 12 * z, s = letras.corta(_dizer(l), w, 9.5 * z, Letra.italico);
    _ordens.add((p) => p.texto(s, m, q, 9.5 * z, Letra.italico, _suave));
    _y += a + 26 * z;
  }

  void _texto(String s) {
    if (s.isEmpty) return;
    final c = _corpo * 1.06, entre = c * 1.5;
    final primeira = String.fromCharCode(s.runes.first), capitular = s.length > 110 && RegExp(r'^[A-Za-zÀ-ÿ]$').hasMatch(primeira);
    if (capitular && _y + entre * 3 < _fundo) {
      final z3 = entre * 2 + c * .72, corpo = z3 / .66, menos = letras.largura(primeira.toUpperCase(), corpo, Letra.titulo) + 7 * z;
      final l = letras.linhas(String.fromCharCodes(s.runes.skip(1)).trimLeft(), w, c, Letra.texto, 3, menos), y = _y;
      _ordens.add((p) => p.texto(primeira.toUpperCase(), m - 1, y + z3 + c * .1, corpo, Letra.titulo, _cor));
      _escreve(l.take(3).toList(), Letra.texto, _tinta, c, menos, 1.5);
      if (l.length < 3) _y = y + entre * 3;
      _escreve(l.skip(3).toList(), Letra.texto, _tinta, c, 0, 1.5);
    } else {
      _escreve(letras.linhas(s, w, c), Letra.texto, _tinta, c, 0, 1.5);
    }
    _y += 12 * z;
  }

  double _alturaDoTexto(String s) => s.isEmpty ? 0 : (letras.linhas(s, w * .97, _corpo * 1.06).length + (s.length > 110 ? 1 : 0)) * _corpo * 1.06 * 1.5 + 12 * z;

  void _dia(int i) {
    final d = v.dias[i], todos = _todos(i);
    if (d.paragens.isEmpty && d.texto.isEmpty && !noMar(v, i)) return;
    // A foto do dia vem à frente.
    final nomes = {for (final p in d.paragens) for (final f in p.fotos) f: p.nome};
    final grande = d.grande.isNotEmpty && nomes.containsKey(d.grande) && !v.foraDoPdf.contains(d.grande);
    final fotos = [
      if (o.fotos)
        for (final f in fotosDoDiaNoPdf(d))
          if (!v.foraDoPdf.contains(f)) if (imagens[f] case final im?) _Foto(f, im, nomes[f]!, v.legendas[f] ?? '', v.corteDe(f)),
    ];
    final planta = plantaDoDia(v, i, trocos[i], mapa.lugares, ruas: ruas), itens = _itens(i, planta);
    final vista = Enquadramento.de([d.paragens], [todos], const [], mapa.lugares), ondes = vista.pontos;
    final regiao = planta == null && terrasDe(d.paragens.where((p) => !p.casa), mapa.lugares).length > 1;
    final comMapa = planta != null || regiao, notas = itens.any((x) => x.nota.isNotEmpty);

    // Poucos sítios ficam ao lado do mapa. Muitos, em duas colunas por cima dele.
    final aoLado = comMapa && (itens.length <= 8 || notas), duas = !aoLado && itens.length > 5 && !notas;
    final largo = aoLado ? w * .45 : duas ? (w - 26 * z) / 2 : w, altura = itens.fold(0.0, (s, x) => s + _alturaDe(x, largo));
    final metade = (itens.length / 2).ceil(), lista = duas ? metade * 22 * z : altura;
    double bloco(double mapaH) => (aoLado ? math.max(altura, mapaH) : lista + (comMapa ? mapaH + 14 * z : 0)) + 10 * z;
    final minimo = (aoLado ? 190 : 170) * z, cabeca = 78 * z, texto = _alturaDoTexto(d.texto), folha = _fundo - m;
    final sem = cabeca + texto + bloco(minimo);

    // Com fotos, o dia tem folha própria. Sem elas, vai a seguir ao anterior se couber.
    if (fotos.isNotEmpty || i == 0 || _y + math.min(sem, folha) > _fundo) {
      _nova();
    } else {
      _y += 26 * z;
    }
    _cabecaDoDia(i);
    var resto = const <_Foto>[];
    if (fotos.isNotEmpty) {
      final livre = folha - sem, junto = livre >= 150 * z;
      // Uma foto grande pede espaço: se o mapa não couber, passa para a folha seguinte.
      final alto = junto && (!grande || livre >= 330 * z) ? livre : math.max(math.min(_fundo - _y - math.min(texto, 200 * z), (grande ? 520 : 420) * z), 240 * z);
      final cabem = grande ? 5 : alto < 210 * z ? 3 : alto < 300 * z ? 5 : 8, n = fotos.length <= cabem ? fotos.length : math.min(cabem, grande ? 4 : 6);
      _fotografias(fotos.take(n).toList(), math.min(alto, (grande ? 520 : 430) * z), grande: grande);
      resto = fotos.sublist(n);
    }
    _texto(d.texto);

    void mapaEm(double x, double y, double largo, double alto) {
      if (planta != null) {
        _ordens.add((p) => mapa.comCirculos(p, x, y, largo, alto, planta, esc: z, nomes: !aoLado));
      } else {
        _ordens.add((p) => mapa.desenha(p, x, y, largo, alto, enquadra: ondes, linhas: todos, paragens: d.paragens, pontos: destaquesDe(v, d.paragens, mapa.lugares), esc: .9 * z, fora: vista.fora));
      }
    }

    if (itens.isNotEmpty) {
      if (bloco(minimo) <= folha - 40 * z && _y + bloco(minimo) > _fundo) {
        _nova();
        _cabecaDoDia(i, resto: true);
      }
      // O mapa cresce com o espaço que sobra, sem exagerar.
      final sobra = _fundo - _y;
      if (aoLado && altura <= sobra) {
        final alto = math.max(altura, math.min(math.max(minimo, sobra * .8), 300 * z)).clamp(0.0, sobra);
        _lista(itens, m, _y, largo);
        mapaEm(m + w * .5, _y, w * .5, math.min(alto, 380 * z));
        _y += alto + 8 * z;
      } else if (duas && lista <= sobra) {
        _lista(itens.take(metade).toList(), m, _y, largo, segue: true);
        _lista(itens.skip(metade).toList(), m + largo + 26 * z, _y, largo);
        _y += lista + 14 * z;
        if (comMapa) {
          final alto = math.min(_fundo - _y, 330 * z);
          mapaEm(m, _y, w, alto);
          _y += alto + 8 * z;
        }
      } else {
        // Muito escrito: a lista corre de folha em folha.
        if (comMapa) {
          _precisa(230 * z);
          mapaEm(m, _y, w, 210 * z);
          _y += 224 * z;
        }
        for (final (k, x) in itens.indexed) {
          final h = math.min(_alturaDe(x, w), folha * .9);
          if (_y + h > _fundo) {
            _nova();
            _cabecaDoDia(i, resto: true);
          }
          _lista([x], m, _y, w, segue: k < itens.length - 1 && _y + h + _alturaDe(itens[k + 1], w) <= _fundo);
          _y += _alturaDe(x, w);
        }
      }
    }
    while (resto.isNotEmpty) {
      final n = resto.length <= 9 ? resto.length : resto.length < 16 ? (resto.length / 2).ceil() : 8;
      _nova();
      _cabecaDoDia(i, resto: true);
      _fotografias(resto.take(n).toList(), _fundo - _y);
      resto = resto.sublist(n);
      _y = _fundo;
    }
  }

  // ---------- fim ----------

  void _fim() {
    final l = mapa.lugares, mem = v.memoria(), balanco = mem && (v.temBalanco || v.espera.isNotEmpty);
    final fav = mem ? [for (final p in v.paragens) if (p.favorito && visita(p, l)) p] : const <Paragem>[];
    if (balanco || fav.isNotEmpty) {
      _nova();
      _titulo('Para recordar');
      if (mem && v.balanco > 0) {
        final y = _y + 17 * z, passo = 34 * z;
        _ordens.add((p) {
          for (var i = 0; i < 5; i++) {
            final x = m + 13 * z + i * passo, on = i < v.balanco, r = 7.5 * z, cor = on ? _cor : _fina;
            if (i < 4) p.traco([[(x, y + 14 * z), (x + passo, y + 14 * z)]], i + 1 < v.balanco ? _cor : _fina, i + 1 < v.balanco ? 1.4 : .8);
            p
              ..traco([[(x, y + r - 4 * z), (x, y + 14 * z)]], cor, 1)
              ..cheio([circulo(x, y - 4 * z, r)], on ? _cor : _branco)
              ..traco([circulo(x, y - 4 * z, r)], cor, 1);
            if (on) p.cheio([circulo(x, y - 4 * z, r * .36)], _branco);
            p.cheio([circulo(x, y + 14 * z, 1.9 * z)], cor);
          }
        });
        _y = y + 50 * z;
        _escreve([balancos[v.balanco - 1]], Letra.titulo, _tinta, 27 * z);
        _y += 12 * z;
      }
      _paragrafo('O que esperava', v.espera, corpo: 13 * z);
      final meia = (w - 28 * z) / 2, c = 13 * z, a = letras.linhas(v.melhor, meia, c), b = letras.linhas(v.pior, meia, c);
      if (v.melhor.isNotEmpty && v.pior.isNotEmpty && a.length < 9 && b.length < 9) {
        _precisa(150 * z);
        _regua(_y, _fina, .5);
        _y += 12 * z;
        final de = _y;
        _escreve(['O melhor'], Letra.italico, _suave, 11 * z);
        _y += 2 * z;
        _escreve(a, Letra.texto, _tinta, c);
        final fim = _y;
        _y = de;
        _escreve(['O pior'], Letra.italico, _suave, 11 * z, meia + 28 * z);
        _y += 2 * z;
        _escreve(b, Letra.texto, _tinta, c, meia + 28 * z);
        _y = math.max(fim, _y) + 14 * z;
      } else {
        _paragrafo('O melhor', v.melhor, corpo: c);
        _paragrafo('O pior', v.pior, corpo: c);
      }
      if (fav.isNotEmpty) {
        _precisa(60 * z);
        _regua(_y, _fina, .5);
        _y += 12 * z;
        _escreve(['Favoritos'], Letra.italico, _suave, 11 * z);
        _y += 4 * z;
        for (final p in fav.take(24)) {
          _precisa(20 * z);
          final e = especieDe(p, l), y = _y + 10 * z, terra = nomesDasTerras(v, l)[p] ?? '';
          _ordens.add((f) {
            f.cheio([for (final a in linhasDoIcone(Tracos.coracao)) [for (final b in a) (m + 6 * z + (b.$1 - 12) * .5 * z, y - 4 * z + (b.$2 - 12) * .5 * z)]], mapa.cores.favorito);
            final nome = letras.corta(p.nome, w * .6, c);
            f.texto(nome, m + 19 * z, y, c);
            final nota = [if (terra != p.nome) terra, if (e.mundial > 0) 'Património Mundial'].join(', ');
            f.texto(letras.corta(nota, w - 30 * z - letras.largura(nome, c), 11 * z, Letra.italico), m + 27 * z + letras.largura(nome, c), y, 11 * z, Letra.italico, _suave);
          });
          _y += 20 * z;
        }
        _y += 10 * z;
      }
    }
    if (v.pontos.isNotEmpty) _listaDePontos(nova: !(balanco || fav.isNotEmpty));
  }

  void _listaDePontos({required bool nova}) {
    if (nova && _y + 140 * z > _fundo || !nova && _y + 120 * z > _fundo) {
      _nova();
    } else {
      _y += 16 * z;
    }
    _titulo(v.memoria() ? 'Outros sítios' : 'Sem dia marcado');
    final l = [...v.pontos.where((p) => p.favorito), ...v.pontos.where((p) => !p.favorito)], meia = (w - 20) / 2;
    for (var i = 0; i < l.length; i += 2) {
      _precisa(32);
      final q = _y;
      for (final (k, s) in l.skip(i).take(2).indexed) {
        final x = m + k * (meia + 20), mundial = especieDoPonto(s, mapa.lugares).mundial > 0, cor = s.favorito ? mapa.cores.favorito : mundial ? _cor : _tinta;
        final nota = [
          if (!v.memoria() && s.opcional) 'Se der tempo',
          if (v.memoria() && ficouPorVer(v, s)) 'Ficou para a próxima',
          s.nota,
        ].where((t) => t.isNotEmpty).join('. ').replaceAll('\n', ' ');
        _ordens.add((p) {
          selo(p, s, x + 9, q + 10, 9, cor, _branco);
          if (mundial) contornoDuplo(p, x + 9, q + 10, 9, cor, _branco);
          p
            ..texto(letras.corta(s.nome, meia - 26, 11.5, Letra.medio), x + 25, q + 10, 11.5, Letra.medio)
            ..texto(letras.corta(nota.isEmpty ? iconesPontos[s.icone].nome : nota, meia - 26, 9.5, Letra.italico), x + 25, q + 22, 9.5,
                Letra.italico, _suave);
        });
      }
      _y += 32;
    }
  }
}
