import 'dart:math' as math;

import '../mapa/geo.dart';
import 'texto.dart';

final _acaso = math.Random();
String novoId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36) + _acaso.nextInt(1 << 30).toRadixString(36);

enum Transporte {
  pe('walk', 'A pé'),
  carro('car', 'Carro'),
  autocarro('bus', 'Autocarro'),
  comboio('train', 'Comboio'),
  aviao('plane', 'Avião'),
  barco('boat', 'Barco'),
  cruzeiro('cruise', 'Cruzeiro'),
  funicular('funicular', 'Funicular ou teleférico');

  const Transporte(this.codigo, this.nome);
  final String codigo, nome;

  /// Por onde vai. O autocarro segue as mesmas estradas do carro.
  Transporte get via => this == autocarro ? carro : this;

  /// Vai pela água.
  bool get noMar => this == barco || this == cruzeiro;
  static Transporte ler(Object? c) => values.firstWhere((t) => t.codigo == c, orElse: () => pe);
}

double _num(Object? v) => v is num ? v.toDouble() : double.nan;
String _txt(Object? v) => v is String ? v : '';
List<Object?> _lista(Object? v) => v is List ? v : const [];
Map<String, String> _textos(Object? j) => {
      if (j is Map)
        for (final e in j.entries)
          if (_txt(e.value).isNotEmpty) '${e.key}': _txt(e.value),
    };
double _c6(double v) => double.parse(v.toStringAsFixed(6));

/// Onde e quando se tirou uma foto.
class Tirada {
  const Tirada(this.quando, [this.coord]);
  final DateTime quando;
  final Coord? coord;

  Object paraJson() => [quando.toIso8601String().substring(0, 16), if (coord case final c?) ...[_c6(c.lat), _c6(c.lon)]];

  static Tirada? ler(Object? j) {
    if (j is! List || j.isEmpty) return null;
    final q = DateTime.tryParse(_txt(j[0])), c = j.length > 2 ? Coord(_num(j[1]), _num(j[2])) : null;
    return q == null ? null : Tirada(q, c != null && c.valida ? c : null);
  }
}

/// Um sítio onde se para, com o plano e o diário no mesmo lugar.
class Paragem {
  Paragem(this.nome, this.coord,
      {String? id, this.hora = '', this.plano = '', this.texto = '', this.seguinte = Transporte.pe, this.pais = '', this.icone, this.favorito = false, this.passagem, this.morada = '', List<String>? fotos, Map<String, Tirada>? tiradas, Map<String, String>? nomes, Map<String, String>? notas})
      : id = id ?? novoId(),
        fotos = fotos ?? [],
        tiradas = tiradas ?? {},
        nomes = nomes ?? {},
        notas = notas ?? {};
  final String id;
  String nome, hora, plano, texto;
  Coord coord;

  /// Como se vai daqui até à paragem seguinte.
  Transporte seguinte;

  /// Código do país, só quando a pessoa o corrigiu.
  String pais;

  /// Ícone escolhido pela pessoa. Nulo deixa a app reconhecer o sítio.
  int? icone;
  bool favorito;

  /// Aeroporto, porto ou estação: passa-se, não se visita. Nulo deixa a app decidir.
  bool? passagem;
  String morada;

  /// Quem deu o nome: 0 a pessoa, 1 a app enquanto não sabe a rua, 2 um monumento, 3 uma rua.
  int auto = 0;

  /// É a casa da pessoa: ponto de partida ou de regresso. Não se guarda, vê-se pelo sítio.
  bool casa = false;

  /// Uma cidade onde só se apanhou ou largou o transporte. Também não se guarda, vê-se pela viagem.
  bool transito = false;

  /// Nomes dos ficheiros na pasta de fotos.
  List<String> fotos;

  /// A foto escolhida para representar o sítio. Vazio usa a primeira.
  String capa = '';
  String? get rosto => fotos.contains(capa) ? capa : fotos.firstOrNull;

  /// Local e hora de cada foto, quando os trazia.
  final Map<String, Tirada> tiradas;

  /// Nomes dados pela pessoa aos sítios dentro da cidade.
  final Map<String, String> nomes;

  /// O que se escreveu sobre cada um desses sítios.
  final Map<String, String> notas;

  Map<String, Object?> paraJson() => {
        'id': id, 'name': nome, 'lat': coord.lat, 'lon': coord.lon, 'time': hora, 'plan': plano, 'text': texto,
        'next': seguinte.codigo, if (pais.isNotEmpty) 'country': pais,
        if (icone != null) 'icon': icone, if (favorito) 'fav': true, if (passagem != null) 'pass': passagem, if (morada.isNotEmpty) 'addr': morada, if (auto > 0) 'auto': auto, 'photos': fotos,
        if (capa.isNotEmpty && fotos.contains(capa)) 'cover': capa,
        if (fotos.any(tiradas.containsKey))
          'shots': {for (final f in fotos) if (tiradas[f] case final t?) f: t.paraJson()},
        if (nomes.isNotEmpty) 'names': nomes, if (notas.isNotEmpty) 'notes': notas, //
      };

  static Paragem? ler(Object? j) {
    if (j is! Map) return null;
    final c = Coord(_num(j['lat']), _num(j['lon']));
    if (!c.valida) return null;
    return Paragem(compor(_txt(j['name'])), c,
        id: _txt(j['id']).isEmpty ? null : _txt(j['id']),
        hora: _txt(j['time']),
        plano: _txt(j['plan']),
        texto: _txt(j['text']),
        seguinte: Transporte.ler(j['next']),
        pais: RegExp(r'^[A-Z]{2}$').hasMatch(_txt(j['country'])) ? _txt(j['country']) : '',
        icone: j['icon'] is int && (j['icon'] as int) >= 0 && (j['icon'] as int) < 45 ? j['icon'] as int : null,
        favorito: j['fav'] == true,
        passagem: j['pass'] is bool ? j['pass'] as bool : null,
        morada: _txt(j['addr']),
        fotos: _lista(j['photos']).whereType<String>().where((f) => !f.contains('/')).toList(),
        tiradas: {
          if (j['shots'] case final Map m)
            for (final e in m.entries)
              if (Tirada.ler(e.value) case final t?) '${e.key}': t,
        },
        nomes: _textos(j['names']),
        notas: _textos(j['notes']))
      ..capa = _txt(j['cover'])
      ..auto = switch (j['auto']) { final int n when n > 0 && n < 4 => n, _ => 0 };
  }
}

/// Troço desenhado à mão entre duas paragens. Vale só para o transporte com que foi feito.
class Desenho {
  Desenho(this.pontos, this.km, this.modo);
  final List<Coord> pontos;
  final double km;
  final Transporte modo;

  Map<String, Object?> paraJson() => {
        'pts': [for (final p in pontos) ...[_c6(p.lat), _c6(p.lon)]],
        'km': km,
        'mode': modo.codigo,
      };

  static Desenho? ler(Object? j) {
    if (j is! Map) return null;
    final n = _lista(j['pts']).map(_num).toList();
    final p = [for (var i = 0; i + 1 < n.length; i += 2) Coord(n[i], n[i + 1])].where((c) => c.valida).toList();
    return p.length < 2 ? null : Desenho(p, _num(j['km']), Transporte.ler(j['mode']));
  }
}

class Dia {
  Dia([List<Paragem>? paragens, Map<String, Desenho>? desenhos])
      : paragens = paragens ?? [],
        desenhos = desenhos ?? {};
  List<Paragem> paragens;
  Map<String, Desenho> desenhos;

  /// A foto escolhida para o dia. Vazio usa a primeira.
  String foto = '';
  String? get fotoDoDia {
    final l = [for (final p in paragens) ...p.fotos];
    return l.contains(foto) ? foto : paragens.where((p) => p.fotos.isNotEmpty).firstOrNull?.rosto;
  }

  /// A foto grande deste dia, no PDF. Vazio deixa a app arrumar.
  String grande = '';

  /// O diário do dia.
  String texto = '';

  /// Fotos sem local que a app não soube arrumar. Estão numa paragem à espera de quem escolha a certa.
  Set<String> soltas = {};

  /// As que continuam por arrumar.
  List<String> get porArrumar => soltas.isEmpty ? const [] : [for (final p in paragens) for (final f in p.fotos) if (soltas.contains(f)) f];

  /// A pessoa fechou este dia no diário.
  bool fechado = false;

  /// Não contar a ida e a volta ao alojamento.
  bool semVolta = false;

  /// Não ligar o último sítio de antes ao primeiro deste dia.
  bool semPassagem = false;

  /// Como se sai do alojamento, ou da cidade anterior, e como se volta. Nulo deixa a app escolher pela distância.
  Transporte? ida, volta;

  static String chave(Paragem a, Paragem b) => '${a.id}|${b.id}';

  Map<String, Object?> paraJson() => {
        'stops': [for (final p in paragens) p.paraJson()],
        'paths': {for (final e in desenhos.entries) e.key: e.value.paraJson()},
        if (texto.isNotEmpty) 'text': texto,
        if (foto.isNotEmpty) 'photo': foto,
        if (grande.isNotEmpty) 'big': grande,
        if (fechado) 'closed': true,
        if (semVolta) 'nohome': true,
        if (semPassagem) 'nolink': true,
        if (porArrumar case final l when l.isNotEmpty) 'loose': l,
        if (ida != null) 'out': ida!.codigo,
        if (volta != null) 'back': volta!.codigo,
      };

  static Dia ler(Object? j) => (j is! Map
      ? Dia()
      : Dia(_lista(j['stops']).map(Paragem.ler).nonNulls.toList(), {
          if (j['paths'] case final Map m)
            for (final e in m.entries)
              if (Desenho.ler(e.value) case final d?) '${e.key}': d,
        }))
    ..texto = j is Map ? _txt(j['text']) : ''
    ..foto = j is Map ? _txt(j['photo']) : ''
    ..grande = j is Map ? _txt(j['big']) : ''
    ..fechado = j is Map && j['closed'] == true
    ..semVolta = j is Map && j['nohome'] == true
    ..semPassagem = j is Map && j['nolink'] == true
    ..soltas = j is Map ? _lista(j['loose']).whereType<String>().toSet() : {}
    ..ida = _modo(j, 'out')
    ..volta = _modo(j, 'back');

  static Transporte? _modo(Object? j, String k) =>
      j is Map && Transporte.values.any((t) => t.codigo == j[k]) ? Transporte.ler(j[k]) : null;

  /// Muda a ordem das paragens. O transporte fica no troço, não na paragem.
  void mover(int de, int para) {
    final modos = [for (final p in paragens) p.seguinte];
    paragens.insert(para, paragens.removeAt(de));
    for (var i = 0; i < paragens.length; i++) {
      paragens[i].seguinte = modos[i];
    }
  }
}

class Ponto {
  Ponto(this.nome, this.coord, this.icone, {String? id, this.favorito = false, this.opcional = false, this.visto, this.nota = '', this.morada = ''})
      : id = id ?? novoId();
  final String id;
  String nome, nota, morada;
  Coord coord;
  int icone;
  bool favorito;

  /// Só se der tempo.
  bool opcional;

  /// Nulo enquanto não se diz se foi visto ou não.
  bool? visto;

  Ponto copia() => Ponto(nome, coord, icone, id: id, favorito: favorito, opcional: opcional, visto: visto, nota: nota, morada: morada);

  Map<String, Object?> paraJson() => {
        'id': id, 'name': nome, 'lat': coord.lat, 'lon': coord.lon, 'icon': icone, 'fav': favorito, 'note': nota,
        'addr': morada, if (opcional) 'opt': true, if (visto != null) 'seen': visto, //
      };

  static Ponto? ler(Object? j) {
    if (j is! Map) return null;
    final c = Coord(_num(j['lat']), _num(j['lon'])), i = j['icon'];
    if (!c.valida) return null;
    return Ponto(compor(_txt(j['name'])), c, i is int && i >= 0 && i < 45 ? i : 8,
        id: _txt(j['id']).isEmpty ? null : _txt(j['id']),
        favorito: j['fav'] == true,
        opcional: j['opt'] == true,
        visto: j['seen'] is bool ? j['seen'] as bool : null,
        nota: _txt(j['note']),
        morada: _txt(j['addr']));
  }
}

/// Onde se dorme. A noite 0 é a do primeiro dia para o segundo.
class Alojamento {
  Alojamento(this.nome, this.coord, {String? id, this.morada = '', this.nota = '', this.meio, Set<int>? noites})
      : id = id ?? novoId(),
        noites = noites ?? {};
  final String id;
  String nome, morada, nota;
  Coord coord;
  Set<int> noites;

  /// Dorme-se a andar: num navio, num comboio, num avião ou num autocarro. Nulo em terra.
  Transporte? meio;
  static const meios = [Transporte.cruzeiro, Transporte.comboio, Transporte.aviao, Transporte.autocarro];

  /// A andar, não tem sítio no mapa.
  bool get bordo => meio != null;

  /// O alojamento como começo ou fim de um troço.
  Paragem get paragem => Paragem(nome, coord, id: 'dormir$id');

  Map<String, Object?> paraJson() => {
        'id': id, 'name': nome, 'lat': coord.lat, 'lon': coord.lon, 'nights': noites.toList()..sort(), if (meio case final m?) 'aboard': m == Transporte.cruzeiro ? true : m.codigo,
        if (morada.isNotEmpty) 'addr': morada, if (nota.isNotEmpty) 'note': nota, //
      };

  static Alojamento? ler(Object? j) {
    if (j is! Map) return null;
    final c = Coord(_num(j['lat']), _num(j['lon']));
    if (!c.valida) return null;
    return Alojamento(compor(_txt(j['name'])), c,
        id: _txt(j['id']).isEmpty ? null : _txt(j['id']),
        morada: _txt(j['addr']),
        nota: _txt(j['note']),
        meio: j['aboard'] == true ? Transporte.cruzeiro : meios.where((m) => m.codigo == j['aboard']).firstOrNull,
        noites: _lista(j['nights']).whereType<int>().where((n) => n >= 0 && n < 400).toSet());
  }
}

/// Um sítio que veio de um ficheiro e ainda não se sabe onde fica.
class PorLocalizar {
  PorLocalizar(this.nome, {String? id, this.morada = '', this.nota = '', this.hora = '', this.dia = 0, this.ordem = 0, this.depois = '', this.dormir = false})
      : id = id ?? novoId();
  final String id;
  final String nome, morada, nota, hora;
  final int dia, ordem;

  /// A paragem do mesmo dia que vem antes. Vazio se for a primeira.
  String depois;

  /// É um alojamento, e não uma paragem.
  final bool dormir;

  Map<String, Object?> paraJson() => {
        'id': id, 'name': nome, 'addr': morada, 'note': nota, 'time': hora, 'day': dia, 'order': ordem, if (depois.isNotEmpty) 'after': depois, if (dormir) 'sleep': true, //
      };

  static PorLocalizar? ler(Object? j) => j is! Map || compor(_txt(j['name'])).isEmpty
      ? null
      : PorLocalizar(compor(_txt(j['name'])),
          id: _txt(j['id']).isEmpty ? null : _txt(j['id']),
          morada: _txt(j['addr']),
          nota: _txt(j['note']),
          hora: _txt(j['time']),
          dia: j['day'] is int ? j['day'] as int : 0,
          ordem: j['order'] is int ? j['order'] as int : 0,
          depois: _txt(j['after']),
          dormir: j['sleep'] == true);
}

/// Com quem se viajou.
enum Companhia {
  solo('A solo', 'a solo'),
  dois('A dois', 'a dois'),
  familia('Família', 'em família'),
  amigos('Amigos', 'com amigos'),
  grupo('Grupo', 'em grupo');

  const Companhia(this.nome, this.frase);
  final String nome, frase;

  /// "Com amigos", para se ler sozinha.
  String get titulo => frase[0].toUpperCase() + frase.substring(1);
}

class Viagem {
  Viagem(this.nome, this.inicio, this.dias,
      {String? id, this.local = '', this.feita = false, this.semDatas = false, this.exemplo = false, this.capa = '', this.cor, this.centro, List<Ponto>? pontos})
      : id = id ?? novoId(),
        pontos = pontos ?? [];
  final String id;
  String nome, local;

  /// Primeiro dia (só a data conta).
  DateTime inicio;
  List<Dia> dias;
  List<Ponto> pontos;
  List<Alojamento> alojamentos = [];
  List<PorLocalizar> porLocalizar = [];

  /// Onde se dorme na noite do dia [i] para o seguinte.
  Alojamento? dormida(int i) => i < 0 || i >= dias.length ? null : alojamentos.where((a) => a.noites.contains(i)).firstOrNull;

  /// Fica só um alojamento em cada noite.
  void dormirEm(Alojamento a, Set<int> noites) {
    for (final x in alojamentos) {
      if (!identical(x, a)) x.noites.removeAll(noites);
    }
    a.noites = {...noites};
    if (!alojamentos.contains(a)) alojamentos.add(a);
  }

  /// Guardada logo como memória, sem ter sido planeada.
  bool feita;

  /// Um plano que a pessoa confirmou que aconteceu.
  bool aconteceu = false;

  /// Veio de uma versão que ainda não perguntava se a viagem aconteceu. Não se guarda.
  bool antiga = false;
  bool favorita = false;

  /// Nula quando ninguém o disse.
  Companhia? com;

  /// Os nomes de quem foi, como a pessoa os escreveu: "Marta e João".
  String quem = '';

  /// "Amigos, com Marta e João". Vazio quando não se disse nada.
  String get companhia => com == Companhia.solo || quem.isEmpty ? com?.titulo ?? '' : com == null ? 'Com $quem' : '${com!.nome}, com $quem';

  /// Quem mandou esta viagem. Nulo quando é da própria pessoa, vazio quando não disse o nome.
  String? de;

  /// Com quem essa pessoa tinha ido, quando aqui é só uma ideia.
  String deCom = '';
  String? get recebida => de == null ? null : de!.isEmpty ? 'Recebida' : 'De $de';

  /// O que se escreveu sobre uma foto, pelo nome do ficheiro.
  final Map<String, String> legendas = {};

  /// Que parte da foto se vê quando ela não cabe toda: de -1, o cimo, a 1, o fundo.
  final Map<String, double> cortes = {};

  /// Sem escolha, um pouco acima do meio, onde costumam estar as caras.
  static const corteNormal = -.25;
  double corteDe(String f) => cortes[f] ?? corteNormal;

  /// Viagem de demonstração: não conta para os países nem ocupa o destaque.
  final bool exemplo;

  /// O que se esperava desta viagem, e o balanço no fim: de 1 a 5, o melhor e o pior.
  String espera = '', melhor = '', pior = '';
  int balanco = 0;
  bool get temBalanco => balanco > 0 || melhor.isNotEmpty || pior.isNotEmpty;

  /// Fotos que ficam de fora do PDF. No diário e no álbum continuam.
  final Set<String> foraDoPdf = {};

  /// Foto escolhida para a capa. Vazio usa a primeira.
  String capa;

  /// Memória de que só se sabe o mês.
  bool semDatas;

  /// Manter as ruas das cidades no telemóvel, para as ver sem internet.
  bool ruas = false;
  Coord? centro;

  /// Onde se vivia nesta altura. Nulo usa a casa de agora.
  (String, Coord)? casa;

  /// Nesta viagem não se partiu de casa.
  bool semCasa = false;

  /// Sugestões que a pessoa não quer voltar a ver, e se as desligou todas.
  final Set<String> escondidos = {};
  bool semSugestoes = false;

  /// Cor da viagem (0xRRGGBB). Sem ela, usa-se a cor da app.
  int? cor;

  DateTime data(int i) => DateTime(inicio.year, inicio.month, inicio.day + i);

  /// Um plano só passa a memória quando a pessoa diz que aconteceu.
  bool memoria() => feita || aconteceu;

  /// As datas já passaram todas.
  bool passou([DateTime? agora]) => !data(dias.length).isAfter(agora ?? DateTime.now());

  /// Já chegou o primeiro dia.
  bool comecou([DateTime? agora]) => !(agora ?? DateTime.now()).isBefore(data(0));

  Iterable<Paragem> get paragens => dias.expand((d) => d.paragens);
  List<String> get fotos => [for (final p in paragens) ...p.fotos];

  /// A foto da capa, ou nada quando se mostra o mapa. Nos planos só aparece se foi escolhida.
  String? fotoDeCapa() {
    final l = fotos;
    return l.contains(capa) ? capa : memoria() ? l.firstOrNull : null;
  }

  /// Uma cópia à parte, para experimentar mudanças sem tocar nesta.
  Viagem copia() {
    final v = Viagem.ler(paraJson())!, casas = {for (final p in paragens) if (p.casa) p.id}, vias = {for (final p in paragens) if (p.transito) p.id};
    for (final p in v.paragens) {
      p.casa = casas.contains(p.id);
      p.transito = vias.contains(p.id);
    }
    return v;
  }

  Map<String, Object?> paraJson() => {
        'id': id, 'name': nome, 'place': local,
        'from': '${inicio.year.toString().padLeft(4, '0')}-${inicio.month.toString().padLeft(2, '0')}-'
            '${inicio.day.toString().padLeft(2, '0')}',
        'kind': feita ? 'mem' : 'plan', 'done': aconteceu, 'loose': semDatas,
        if (favorita) 'fav': true,
        if (com != null) 'with': com!.name,
        if (quem.isNotEmpty) 'who': quem,
        if (de != null) 'by': de,
        if (deCom.isNotEmpty) 'bywith': deCom,
        if (legendas.isNotEmpty) 'captions': legendas,
        if (cortes.isNotEmpty) 'crops': cortes,
        if (exemplo) 'example': true,
        if (capa.isNotEmpty) 'cover': capa,
        if (espera.isNotEmpty) 'hope': espera,
        if (balanco > 0) 'score': balanco,
        if (melhor.isNotEmpty) 'best': melhor,
        if (pior.isNotEmpty) 'worst': pior,
        if (cor != null) 'color': cor,
        if (centro case final c?) 'at': {'lat': c.lat, 'lon': c.lon},
        'days': [for (final d in dias) d.paraJson()],
        'points': [for (final p in pontos) p.paraJson()],
        if (ruas) 'streets': true,
        if (casa case final c?) 'home': {'name': c.$1, 'lat': _c6(c.$2.lat), 'lon': _c6(c.$2.lon)},
        if (semCasa) 'homeless': true,
        if (semSugestoes) 'quiet': true,
        if (foraDoPdf.isNotEmpty) 'noprint': foraDoPdf.toList(),
        if (escondidos.isNotEmpty) 'hidden': escondidos.toList(),
        if (alojamentos.isNotEmpty) 'stays': [for (final a in alojamentos) a.paraJson()],
        if (porLocalizar.isNotEmpty) 'unplaced': [for (final p in porLocalizar) p.paraJson()], //
      };

  /// Até à 0.5 o exemplo não trazia marca. Reconhece-se só se ninguém lhe mexeu no diário.
  static bool _exemploAntigo(Map j) =>
      j['name'] == 'Costa Vicentina' &&
      _lista(j['points']).any((p) => p is Map && p['name'] == 'Encher as garrafas') &&
      !_lista(j['days']).any((d) =>
          d is Map && _lista(d['stops']).any((s) => s is Map && (_txt(s['text']).isNotEmpty || _lista(s['photos']).isNotEmpty)));

  static Viagem? ler(Object? j) {
    if (j is! Map || _txt(j['id']).isEmpty) return null;
    final f = DateTime.tryParse(_txt(j['from']));
    if (f == null) return null;
    final at = j['at'], c = at is Map ? Coord(_num(at['lat']), _num(at['lon'])) : null;
    final dias = _lista(j['days']).map(Dia.ler).toList();
    final h = j['home'], lar = h is Map ? Coord(_num(h['lat']), _num(h['lon'])) : null;
    final v = Viagem(compor(_txt(j['name'])), DateTime(f.year, f.month, f.day), dias.isEmpty ? [Dia()] : dias,
        id: _txt(j['id']),
        local: _txt(j['place']),
        feita: j['kind'] == 'mem',
        semDatas: j['loose'] == true,
        exemplo: j['example'] == true || _exemploAntigo(j),
        capa: _txt(j['cover']),
        cor: switch (j['color']) { final int c when c >= 0 && c <= 0xFFFFFF => c, _ => null },
        centro: c != null && c.valida ? c : null,
        pontos: _lista(j['points']).map(Ponto.ler).nonNulls.toList())
      ..ruas = j['streets'] == true
      ..casa = lar != null && lar.valida ? (_txt((h as Map)['name']), lar) : null
      ..semCasa = j['homeless'] == true
      ..semSugestoes = j['quiet'] == true
      ..escondidos.addAll(_lista(j['hidden']).whereType<String>())
      ..foraDoPdf.addAll(_lista(j['noprint']).whereType<String>())
      ..espera = _txt(j['hope'])
      ..melhor = _txt(j['best'])
      ..pior = _txt(j['worst'])
      ..alojamentos = _lista(j['stays']).map(Alojamento.ler).nonNulls.toList()
      ..porLocalizar = _lista(j['unplaced']).map(PorLocalizar.ler).nonNulls.toList()
      ..balanco = switch (j['score']) { final int n when n > 0 && n < 6 => n, _ => 0 }
      ..favorita = j['fav'] == true
      ..com = Companhia.values.where((x) => x.name == j['with']).firstOrNull
      ..quem = _txt(j['who'])
      ..de = j['by'] is String ? j['by'] as String : null
      ..deCom = _txt(j['bywith'])
      ..legendas.addAll(_textos(j['captions']))
      ..cortes.addAll({
        if (j['crops'] case final Map m)
          for (final e in m.entries)
            if (e.value case final num n when n >= -1 && n <= 1) '${e.key}': n.toDouble(),
      })
      ..aconteceu = j['done'] == true
      ..antiga = !j.containsKey('done');
    // Até à 0.13 um plano passava sozinho às memórias. As que já lá estavam ficam.
    if (v.antiga && !v.feita) v.aconteceu = v.passou();
    return v;
  }
}
