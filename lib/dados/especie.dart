import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import 'modelos.dart';
import 'patrimonio.dart';
import 'procura_web.dart' show parecidos;
import 'texto.dart';

/// O que a app reconhece num sítio: o ícone, se é Património Mundial e se é só de passagem.
class Especie {
  const Especie(this.icone, {this.mundial = 0, this.passagem = false, this.dentro = '', this.terra = false, this.casa = false});

  /// Posição em iconesPontos, ou -1 quando é uma terra ou não se sabe.
  final int icone;

  /// Número na lista do Património Mundial, ou zero.
  final int mundial;

  /// Aeroporto, porto ou estação.
  final bool passagem;

  /// Uma localidade, e não um sítio dentro dela.
  final bool terra;

  /// A casa da pessoa, de onde se parte ou aonde se volta.
  final bool casa;

  /// Nome do conjunto do Património Mundial em que está metido, sem ser ele próprio da lista.
  final String dentro;
}

bool _tem(String t, String quais) => RegExp(' (?:$quais) ').hasMatch(t);

/// Só pelo nome: o ícone e se é um sítio de passagem.
(int, bool) pelasPalavras(String nome) {
  final t = ' ${simplificar(nome)} ';
  if (_tem(t, 'aeroporto|airport|aeropuerto|aeroport|flughafen|aerodromo|lufthavn|flygplats')) return (43, true);
  if (_tem(t, 'metro|metropolitana|subway|u bahn')) return (42, true);
  if (!_tem(t, 'arqueologica|esqui|ski|espacial|meteorologica|servico|service') &&
      _tem(t, 'estacao|stazione|estacion|gare|station|bahnhof|hauptbahnhof|hbf|rodoviaria|autostazione|busbahnhof|termini')) return (42, true);
  if (_tem(t, r'ferry|ferries|embarcadero|embarcadouro|traghetti|traghetto|vaporetto|gare maritima|gare maritime|terminal (?:de )?(?:cruzeiros|maritimo|fluvial|ferry)|terminal|cruise port|cruise terminal|porto de cruzeiros|estacao fluvial|cais de embarque')) return (41, true);
  for (final (i, q) in const [
    (12, 'museu|museo|museum|galeria|galleria|gallery|pinacoteca|musee|exposicao|louvre|uffizi'),
    (29, 'mesquita|mosque|moschea|mezquita'),
    (53, 'sinagoga|synagogue|synagoge'),
    (28, 'templo|temple|tempio|pagode'),
    (10, 'notre dame|igreja|catedral|se|basilica|chiesa|church|cathedral|cattedrale|duomo|capela|cappella|chapel|convento|mosteiro|monastery|monastero|abadia|abbazia|abbey|santuario|kirche|dom|eglise|iglesia|battistero|baptisterio'),
    (26, 'palacio|palazzo|palace|palais|palast|schloss'),
    (11, 'castelo|castello|castle|castillo|chateau|fortaleza|forte|fortezza|burg|muralha|muralhas'),
    (15, 'ponte|bridge|puente|pont|brucke|viaduto'),
    (14, 'torre|tower|tour|turm|campanile'),
    (25, 'farol|faro lighthouse|lighthouse'),
    (13, 'coliseu|colosseo|colosseum|ruinas|ruins|rovine|anfiteatro|amphitheatre|necropole|arena'),
    (46, 'fonte|fontana|fontaine|fountain|fuente|chafariz'),
    (47, 'cemiterio|cemetery|friedhof|mausoleu|memorial'),
    (31, 'teatro|theatre|theater|opera'),
    (38, 'mercado|mercato|market|markt|marche|mercadinho|feira'),
    (3, 'cafe|caffe|coffee|pastelaria|pasticceria|gelataria|gelateria|bakery|padaria'),
    (37, 'vinho|adega|winery|cantina|enoteca|wine|quinta'),
    (2, 'restaurante|restaurant|ristorante|trattoria|osteria|pizzeria|pizza|bar|pub|taberna|tasca|jantar|almoco|cervejaria|brauhaus|bistro'),
    (1, 'praia|beach|spiaggia|playa|strand|plage'),
    (17, 'cascata|cascatas|waterfall|cascate|wasserfall'),
    (18, 'gruta|grutas|cave|caves|grotta|grotte'),
    (16, 'jardim|jardins|parque|giardino|giardini|garden|gardens|park|parco|jardin'),
    (20, 'lago|lagoa|lake|barragem|see|lagoon'),
    (0, 'miradouro|vista|viewpoint|belvedere|panoramica|piazzale michelangelo'),
    (27, 'estatua|statue|statua'),
    (32, 'estadio|stadium|stadio'),
    (33, 'parque de diversoes|disneyland|theme park|roda gigante'),
    (34, 'zoo|aquario|aquarium|acquario|jardim zoologico'),
    (35, 'termas|thermal|terme|spa|therme|baths'),
    (9, 'centro comercial|shopping|outlet|loja'),
    (40, 'trilho|trail|sentiero|passadicos|levada'),
    (39, 'campismo|camping'),
  ]) {
    if (_tem(t, q)) return (i, false);
  }
  return (-1, false);
}

final _vistas = <(String, Coord), Especie>{};
Lugares? _comQuais;

Especie _auto(String nome, Coord c, Lugares? l) {
  if (!identical(l, _comQuais)) {
    _vistas.clear();
    _comQuais = l;
  }
  return _vistas[(nome, c)] ??= () {
    var (i, passa) = pelasPalavras(nome);
    if (l == null) return Especie(i, passagem: passa);
    final chave = simplificar(nome);
    // "Porto de Leixões" é um porto; "Porto de Mós" é uma vila.
    if (!passa && RegExp(r'^(porto|puerto|port|cais|doca|marina) (de|do|da|di|of) ').hasMatch(chave) && !l.terrasPerto(c, 15).any((t) => t.chave == chave && km(t.coord, c) < 15)) {
      (i, passa) = (41, true);
    }
    if (passa) return Especie(i, passagem: true);
    // Uma terra é uma terra, mesmo que se chame Torre ou Ponte.
    final terra = l.cidadeEm(c);
    var eTerra = l.terrasPerto(c, 12).any((t) => (t.chave == chave || '|${t.outros}|'.contains('|$chave|')) && km(t.coord, c) < 12);
    final cidade = {if (terra != null) ...terra.chave.split(' ')};
    // O monumento com este nome, em qualquer língua que se conheça.
    Lugar? monumento;
    var m = .55;
    for (final s in l.sitiosPerto(c, 3)) {
      if ((s.coord.lat - c.lat).abs() > .012 || (s.coord.lon - c.lon).abs() > .025) continue;
      final mesmo = s.chave == chave || '|${s.outros}|'.contains('|$chave|');
      // Um bairro com o nome do monumento. Quem o escolhe quer ver o monumento.
      if (eTerra && !(mesmo && terra?.chave != chave && km(s.coord, c) < .5)) continue;
      var n = mesmo ? 2.0 : parecidos(nome, s.nome, cidade);
      for (final o in s.outros.split('|')) {
        if (o.isNotEmpty) n = n > parecidos(nome, o, cidade) ? n : parecidos(nome, o, cidade);
      }
      if (n > m) {
        m = n;
        monumento = s;
      }
    }
    if (monumento != null) eTerra = false;
    final nomes = [nome, if (monumento != null) monumento.nome];
    int? mundial;
    var dentro = '', perto = .6;
    for (final (p, x) in l.mundiaisPerto(c)) {
      {
        final d = km(x.coord, c);
        if (d > 5) continue;
        // "Torre de Belém" também dá nome a uma localidade, mas quem lá vai, vai à torre.
        final proprio = d < 3 && x.parte.isNotEmpty && simplificar(x.parte) == chave;
        if (proprio && i >= 0) eTerra = false;
        final igual = proprio || p.chave == chave || '|${p.outros}|'.contains('|$chave|') || !eTerra && nomes.any((n) => parecidos(n, x.nome, cidade) >= .75 || x.parte.isNotEmpty && parecidos(n, x.parte, cidade) >= (d < .25 ? .7 : .75));
        if (igual) {
          mundial = p.id;
          if (i < 0 && !eTerra) i = x.icone;
        } else if (d < perto) {
          perto = d;
          dentro = p.nome;
        }
      }
    }
    if (eTerra) i = -1;
    if (i < 0 && monumento != null) i = monumento.icone;
    return Especie(i, mundial: mundial ?? 0, dentro: mundial == null && !eTerra ? dentro : '', terra: eTerra);
  }();
}

/// O que a pessoa disse vale sempre mais do que a app reconheceu.
Especie especieDe(Paragem p, Lugares? l) {
  if (p.casa && p.passagem != false) return const Especie(44, passagem: true, casa: true);
  if (p.transito && p.passagem == null) return const Especie(-1, passagem: true, terra: true);
  // "Rua da Igreja" é uma rua, e não uma igreja.
  final a = _auto(p.auto == 3 ? 'x9' : p.nome, p.coord, l);
  if (p.icone == null && p.passagem == null) return a;
  final i = p.icone ?? a.icone;
  return Especie(i, mundial: a.mundial, passagem: p.passagem ?? (p.icone == null ? a.passagem : i > 40 && i < 44 && a.passagem), dentro: a.dentro, terra: a.terra && p.icone == null);
}

/// Uma paragem que é só a cidade, sem dizer onde. Foi a app que a criou, ou a pessoa ainda não a afinou.
bool soACidade(Paragem p, Lugares l) {
  if (p.icone != null || p.casa || p.auto > 1) return false;
  final n = p.nome.replaceFirst(RegExp(r', sítio \d+$'), '');
  if (n.startsWith('Perto de ')) return l.maisPerto(p.coord)?.$1.nome == n.substring(9);
  return _auto(n, p.coord, l).terra;
}

Especie especieDoPonto(Ponto p, Lugares? l) {
  final a = _auto(p.nome, p.coord, l);
  return Especie(p.icone, mundial: a.mundial, dentro: a.dentro);
}

/// As paragens que contam como visita.
bool visita(Paragem p, Lugares? l) => !especieDe(p, l).passagem;

/// Património Mundial por onde passaram viagens já feitas, reconhecido pelo nome.
Set<int> mundiaisVisitados(Iterable<Viagem> viagens, Lugares? l) => {
      if (l != null)
        for (final v in viagens)
          if (!v.exemplo && v.memoria())
            for (final p in v.paragens)
              if (especieDe(p, l) case final e when e.mundial > 0) e.mundial
    };

/// Um ponto sem dia passa a paragem, sem perder nada.
Paragem paragemDoPonto(Ponto p, {bool memoria = false}) => Paragem(p.nome, p.coord,
    icone: p.icone == 8 ? null : p.icone,
    favorito: p.favorito,
    morada: p.morada,
    plano: memoria ? '' : p.nota,
    texto: memoria ? p.nota : '');

/// Os que se destacam num mapa impresso: os sem dia, os favoritos e o Património Mundial.
List<Ponto> destaquesDe(Viagem v, Iterable<Paragem> paragens, Lugares? l) {
  final o = [...v.pontos], ja = <String>{for (final p in v.pontos) p.nome};
  for (final p in paragens) {
    final e = especieDe(p, l);
    // Uma terra inteira já tem o nome no mapa.
    if (e.icone < 0 || e.passagem || !p.favorito && e.mundial == 0 || !ja.add(p.nome)) continue;
    o.add(Ponto(p.nome, p.coord, e.icone, favorito: p.favorito));
  }
  return o;
}

Patrimonio? patrimonioDe(Especie e, Lugares? l) => e.mundial == 0 ? null : l?.mundial(e.mundial);
