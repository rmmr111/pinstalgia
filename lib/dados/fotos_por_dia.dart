import '../mapa/atlas.dart';
import '../mapa/geo.dart';
import '../mapa/mosaico.dart' show sinalDeMarco;
import 'especie.dart';
import 'lar.dart';
import 'modelos.dart';
import 'passeio.dart';
import 'reconhecer.dart';
import 'terras.dart' show semPerto;

/// Uma foto já guardada pela app, com a data e o local que trazia.
class FotoLida {
  FotoLida(this.nome, this.quando, [this.coord]);

  /// Muda quando a foto fica guardada na app.
  String nome;
  final DateTime quando;
  final Coord? coord;
}

/// Quantos dias vão da primeira à última foto.
int diasDasFotos(List<FotoLida> l) => diasEntre(l.first.quando, l.last.quando);

int diasEntre(DateTime a, DateTime b) {
  DateTime d(DateTime x) => DateTime.utc(x.year, x.month, x.day);
  return (d(b).difference(d(a)).inDays + 1).clamp(1, 90);
}

bool _mesmaCidade(Coord a, Coord b, Lugares l) {
  if (km(a, b) < 1.5) return true;
  final x = l.cidadeEm(a), y = l.cidadeEm(b);
  return x == null || y == null ? km(a, b) < 2.5 : identical(x, y);
}

/// Uma cidade por onde as fotos passaram.
class CidadeDasFotos {
  CidadeDasFotos(this.nome, this.coord);
  String nome;
  final Coord coord;
  int fotos = 0;
}

/// As cidades das fotos, pela ordem em que lá se esteve.
List<CidadeDasFotos> cidadesDasFotos(Iterable<(DateTime, Coord?)> fotos, Lugares l) {
  final o = <CidadeDasFotos>[];
  for (final (_, c) in [...fotos]..sort((a, b) => a.$1.compareTo(b.$1))) {
    if (c == null) continue;
    var x = o.where((x) => _mesmaCidade(x.coord, c, l)).firstOrNull;
    if (x == null) o.add(x = CidadeDasFotos(semPerto(l.cidadeDe(c)), c));
    x.fotos++;
  }
  return o;
}

/// "Estrasburgo, Baden-Baden e Heidelberga"
String nomePelasCidades(List<CidadeDasFotos> l) {
  final n = {for (final c in l) semPerto(c.nome)}.toList();
  if (n.length < 2) return n.firstOrNull ?? '';
  return n.length > 3 ? '${n[0]}, ${n[1]} e mais ${n.length - 2}' : '${n.sublist(0, n.length - 1).join(', ')} e ${n.last}';
}

/// Um sítio que as fotos mostram e que a viagem ainda não tem.
class SitioDasFotos {
  SitioDasFotos(this.dia, this.fotos);
  final int dia;
  final List<FotoLida> fotos;
  String nome = '';

  /// Quem deu o nome. Ver [Paragem.auto].
  int auto = 1;

  /// O ponto da viagem que estava à espera, sem dia, e que afinal é este sítio.
  Ponto? ponto;

  /// Outros monumentos ao pé, e se vale a pena perguntar.
  List<Candidato> outros = const [];
  bool duvida = false;

  /// Falso quando a pessoa não o quer: as fotos vão para o mais próximo.
  bool usar = true;

  Coord get coord {
    final l = [for (final f in fotos) if (f.coord case final c?) c];
    if (l.isEmpty) return _onde!;
    return Coord(l.fold(0.0, (n, c) => n + c.lat) / l.length, l.fold(0.0, (n, c) => n + c.lon) / l.length);
  }

  /// Quando nenhuma foto diz onde foi.
  Coord? _onde;
  DateTime get inicio => fotos.map((f) => f.quando).reduce((a, b) => a.isBefore(b) ? a : b);
}

/// Para onde vai cada foto. Nada muda na viagem até se chamar [aplicar].
class PlanoDeFotos {
  /// Por paragem que já existia.
  final ficam = <(Paragem, FotoLida)>[];
  final novos = <SitioDasFotos>[];

  /// Sem local e sem hora que ajude: foram para uma paragem, mas falta confirmar.
  final soltas = <(int, FotoLida)>[];

  /// Sem sítio nenhum onde as pôr.
  int fora = 0;
}

String _hora(DateTime q) => '${q.hour.toString().padLeft(2, '0')}:${q.minute.toString().padLeft(2, '0')}';

/// A hora a que se chegou a um sítio: a escrita ou a da primeira foto.
String horaDe(Paragem p) {
  if (p.hora.isNotEmpty) return p.hora;
  final l = [for (final f in p.fotos) if (p.tiradas[f] case final t?) t.quando];
  return l.isEmpty ? '' : _hora(l.reduce((a, b) => a.isBefore(b) ? a : b));
}

/// Dentro de uma cidade os sítios estão perto uns dos outros. No campo, longe.
double _raio(Coord c, Lugares l) => l.cidadeEm(c) == null ? 1.5 : .12;

/// Um sítio que a pessoa marcou apanha as fotos tiradas à volta dele.
double _alcance(Coord c, Lugares l) => l.cidadeEm(c) == null ? 1.5 : .2;

/// Escolhe o sítio de cada foto: o mais próximo de onde foi tirada ou, longe de todos, um novo.
/// [desfeitas] são paragens da app que estão a ser refeitas: não atraem fotos nem ocupam nomes.
/// [origem] diz em que paragem estava cada foto, para as que não trazem local lá ficarem.
PlanoDeFotos planearFotos(Viagem v, List<FotoLida> fotos, Lugares l,
    {Coord? onde, String nomeDeOnde = '', List<CidadeDasFotos> cidades = const [], Map<String, Paragem> origem = const {}, Set<Paragem> desfeitas = const {}}) {
  final o = PlanoDeFotos(), base = DateTime.utc(v.inicio.year, v.inicio.month, v.inicio.day);
  final ordem = [...fotos]..sort((a, b) => a.quando.compareTo(b.quando)), dias = <int, List<FotoLida>>{};
  for (final f in ordem) {
    final q = f.quando;
    (dias[v.semDatas ? 0 : DateTime.utc(q.year, q.month, q.day).difference(base).inDays.clamp(0, v.dias.length - 1)] ??= []).add(f);
  }
  final tomados = <Ponto, SitioDasFotos>{};
  final primeira = ordem.where((f) => f.coord != null).firstOrNull?.coord;
  String cidadeDe(Coord c) => cidades.where((x) => _mesmaCidade(x.coord, c, l)).firstOrNull?.nome ?? semPerto(l.cidadeDe(c));

  for (final i in dias.keys.toList()..sort()) {
    final d = v.dias[i], certas = [for (final p in d.paragens) if (!p.casa && !desfeitas.contains(p) && !soACidade(p, l)) p];
    // As que ainda guardam fotos sem local ficam, e o nome delas também.
    final ficam = {for (final e in origem.entries) if (dias[i]!.any((f) => f.nome == e.key && f.coord == null)) e.value};
    final vagas = [for (final p in d.paragens) if (!certas.contains(p) && (!desfeitas.contains(p) || ficam.contains(p))) p], meus = <SitioDasFotos>[], destino = <FotoLida, Object>{};

    // 1. O sítio marcado mais próximo.
    final longe = <FotoLida>[];
    for (final f in dias[i]!) {
      final c = f.coord;
      if (c == null) continue;
      Paragem? p;
      var m = _alcance(c, l);
      for (final x in certas) {
        final k = km(x.coord, c);
        if (k <= m) {
          m = k;
          p = x;
        }
      }
      p == null ? longe.add(f) : destino[f] = p;
    }

    // 2. As outras juntam-se por sítio, à volta de onde foram tiradas.
    final montes = <SitioDasFotos>[];
    for (final f in longe) {
      final perto = montes.where((s) => km(s.coord, f.coord!) < _raio(f.coord!, l)).toList()..sort((a, b) => km(a.coord, f.coord!).compareTo(km(b.coord, f.coord!)));
      perto.isEmpty ? montes.add(SitioDasFotos(i, [f])) : perto.first.fotos.add(f);
    }
    // Uma foto isolada a meio caminho não faz um sítio.
    for (final s in [...montes]) {
      if (s.fotos.length > 1) continue;
      final perto = montes.where((x) => !identical(x, s) && km(x.coord, s.coord) < _raio(s.coord, l) * 1.5).toList()..sort((a, b) => km(a.coord, s.coord).compareTo(km(b.coord, s.coord)));
      if (perto.isEmpty) continue;
      perto.first.fotos.addAll(s.fotos);
      montes.remove(s);
    }

    // 3. Um nome para cada um.
    for (final s in montes) {
      final c = s.coord, r = reconhecer([for (final f in s.fotos) f.coord!], l), cidade = cidadeDe(c);
      // Primeiro, o que a pessoa já queria ver e ainda não tinha dia.
      final perto = {for (final x in [if (r.certo != null) r.certo!, ...r.outros]) x.nome};
      Ponto? ponto;
      var m = double.infinity;
      for (final p in v.pontos) {
        final k = km(p.coord, c);
        if (k < m && (k < _alcance(c, l) || k < 1 && perto.contains(p.nome))) {
          m = k;
          ponto = p;
        }
      }
      final antes = ponto == null ? null : tomados[ponto];
      if (antes != null && antes.dia == i) {
        antes.fotos.addAll(s.fotos);
        for (final f in s.fotos) {
          destino[f] = antes;
        }
        continue;
      }
      if (ponto != null && antes == null) {
        tomados[ponto] = s
          ..ponto = ponto
          ..nome = ponto.nome
          ..auto = 0;
        meus.add(s);
        for (final f in s.fotos) {
          destino[f] = s;
        }
        continue;
      }
      // O monumento só dá o nome a quem esteve mesmo lá.
      var nome = r.certo?.nome ?? '';
      s
        ..auto = nome.isEmpty ? 1 : 2
        ..outros = r.outros
        ..duvida = r.duvida;
      if (nome.isNotEmpty) {
        final ja = certas.where((p) => p.nome == nome && km(p.coord, c) < 1).firstOrNull;
        if (ja != null) {
          for (final f in s.fotos) {
            destino[f] = ja;
          }
          continue;
        }
      } else {
        final vaga = l.cidadeEm(c) != null ? null : vagas.where((p) => km(p.coord, c) < 2.5).firstOrNull;
        if (vaga != null) {
          for (final f in s.fotos) {
            destino[f] = vaga;
          }
          continue;
        }
        nome = cidade;
      }
      final igual = meus.where((x) => x.nome == nome).firstOrNull;
      if (igual != null && s.auto == 2) {
        igual.fotos.addAll(s.fotos);
        for (final f in s.fotos) {
          destino[f] = igual;
        }
        continue;
      }
      if (igual != null || vagas.any((p) => p.nome == nome)) {
        var n = 2;
        while (meus.any((x) => x.nome == '$nome, sítio $n') || [...certas, ...vagas].any((p) => p.nome == '$nome, sítio $n')) {
          n++;
        }
        nome = '$nome, sítio $n';
      }
      meus.add(s..nome = nome);
      for (final f in s.fotos) {
        destino[f] = s;
      }
    }

    // 4. As que não trazem local vão com as da mesma altura.
    final comHora = [for (final p in d.paragens) if (!p.casa && p.hora.isNotEmpty) p];
    for (final f in dias[i]!) {
      if (destino.containsKey(f)) continue;
      Object? x;
      var m = 46;
      void ve(DateTime q, Object s) {
        final n = q.difference(f.quando).inMinutes.abs();
        if (n < m) {
          m = n;
          x = s;
        }
      }

      for (final e in destino.entries) {
        if (e.key.coord != null) ve(e.key.quando, e.value);
      }
      for (final p in d.paragens) {
        for (final n in p.fotos) {
          if (p.tiradas[n] case final t? when t.coord != null) ve(t.quando, p);
        }
      }
      x ??= origem[f.nome];
      x ??= comHora.where((p) => p.hora.compareTo(_hora(f.quando)) <= 0).lastOrNull;
      final todas = <Object>[for (final p in d.paragens) if (!p.casa && (!desfeitas.contains(p) || ficam.contains(p))) p, ...meus];
      if (x == null && todas.length == 1) x = todas.single;
      if (x == null && todas.isNotEmpty) x = todas.last;
      // Sem certeza, fica assinalada para a pessoa a arrumar.
      final certa = m < 46 || todas.length < 2 || origem[f.nome] == null && comHora.contains(x) || origem[f.nome] != null && !soACidade(origem[f.nome]!, l);
      if (x != null) {
        destino[f] = x!;
        if (!certa) o.soltas.add((i, f));
        continue;
      }
      final antes = v.dias.take(i).expand((x) => x.paragens).where((p) => !p.casa).lastOrNull, novoAntes = o.novos.lastOrNull;
      final (Coord, String)? s = novoAntes != null
          ? (novoAntes.coord, novoAntes.nome)
          : antes != null
              ? (antes.coord, antes.nome)
              : onde != null
                  ? (onde, nomeDeOnde.isEmpty ? l.nomeDe(onde) : nomeDeOnde)
                  : (primeira ?? v.paragens.firstOrNull?.coord) == null
                      ? null
                      : ((primeira ?? v.paragens.first.coord), l.nomeDe(primeira ?? v.paragens.first.coord));
      if (s == null) {
        o.fora++;
        continue;
      }
      final novo = SitioDasFotos(i, [])
        ..nome = s.$2
        .._onde = s.$1;
      meus.add(novo);
      destino[f] = novo;
    }
    for (final f in dias[i]!) {
      switch (destino[f]) {
        case final Paragem p:
          o.ficam.add((p, f));
        case final SitioDasFotos s:
          if (!s.fotos.contains(f)) s.fotos.add(f);
      }
    }
    o.novos.addAll(meus..sort((a, b) => a.inicio.compareTo(b.inicio)));
  }
  return o;
}

/// Põe na viagem o que ficou combinado. Devolve as paragens novas.
List<Paragem> aplicarFotos(Viagem v, PlanoDeFotos o) {
  void poe(Paragem p, FotoLida f) {
    if (!p.fotos.contains(f.nome)) p.fotos.add(f.nome);
    p.tiradas[f.nome] = Tirada(f.quando, f.coord);
  }

  final feitas = <Paragem>[];
  for (final (p, f) in o.ficam) {
    poe(p, f);
  }
  for (final s in o.novos) {
    final d = v.dias[s.dia], c = s.coord;
    if (!s.usar) {
      final perto = [for (final p in d.paragens) if (!p.casa) p]..sort((a, b) => km(a.coord, c).compareTo(km(b.coord, c)));
      if (perto.isNotEmpty) {
        for (final f in s.fotos) {
          poe(perto.first, f);
        }
        continue;
      }
    }
    s.fotos.sort((a, b) => a.quando.compareTo(b.quando));
    final hora = v.semDatas ? '' : _hora(s.inicio), ponto = v.pontos.where((x) => x.id == s.ponto?.id).firstOrNull;
    final p = ponto == null
        ? (Paragem(s.nome, c, hora: hora)..auto = s.auto)
        : (paragemDoPonto(ponto, memoria: v.memoria())
          ..nome = s.nome
          ..hora = hora);
    v.pontos.remove(ponto);
    for (final f in s.fotos) {
      poe(p, f);
    }
    // Entra pela hora, sem mexer na ordem dos que já lá estavam.
    final fim = fimDoDia(v, s.dia);
    var onde = fim;
    if (hora.isNotEmpty) {
      for (var k = 0; k < fim; k++) {
        final h = d.paragens[k].casa ? '' : horaDe(d.paragens[k]);
        if (h.isNotEmpty && h.compareTo(hora) > 0) {
          onde = k;
          break;
        }
      }
    }
    juntarAoDia(v, s.dia, p, onde: onde);
    feitas.add(p);
  }
  for (final (i, f) in o.soltas) {
    v.dias[i].soltas.add(f.nome);
  }
  return feitas;
}

/// Distribui as fotos pelos dias e pelos sítios. Devolve as que ficaram de fora, por não haver onde as pôr.
int distribuirFotos(Viagem v, List<FotoLida> fotos, Lugares l, {Coord? onde, String nomeDeOnde = '', List<CidadeDasFotos> cidades = const []}) {
  final o = planearFotos(v, fotos, l, onde: onde, nomeDeOnde: nomeDeOnde, cidades: cidades);
  aplicarFotos(v, o);
  return o.fora;
}

/// Passa uma foto para outra paragem, com o que se escreveu sobre ela.
void moverFoto(Viagem v, String f, Paragem para) {
  for (final d in v.dias) {
    d.soltas.remove(f);
    for (final p in d.paragens) {
      if (identical(p, para) || !p.fotos.contains(f)) continue;
      final t = p.tiradas[f];
      tirarFoto(p, f);
      p.tiradas.remove(f);
      if (!para.fotos.contains(f)) para.fotos.add(f);
      if (t != null) para.tiradas[f] = t;
    }
  }
}

/// Um nome que as versões anteriores puseram sozinhas, antes de haver marca disso.
bool _nomeDaApp(Paragem p, Lugares l) {
  if (p.auto > 0) return p.auto == 1;
  if (p.fotos.isEmpty || p.icone != null || p.plano.isNotEmpty || p.morada.isNotEmpty || p.casa) return false;
  if (p.nome.startsWith('Perto de ') || RegExp(r', sítio \d+$').hasMatch(p.nome)) return true;
  if (p.hora.isEmpty) return false;
  final m = l.monumentoPerto(p.coord), t = l.maisPerto(p.coord);
  // Quem escolhe um monumento na procura fica com a posição exata dele.
  return m != null && m.nome == p.nome && km(m.coord, p.coord) > .005 || t != null && t.$1.nome == p.nome;
}

/// Os sítios a que falta dar o nome da rua.
List<Paragem> semRua(Viagem v, Lugares l) => [for (final p in v.paragens) if (p.auto == 1 && l.cidadeEm(p.coord) != null) p];

/// Dá aos sítios o nome da rua. Quem não tem rua por perto fica como está, e não se volta a tentar.
void darNomes(Viagem v, Map<String, String> ruas, {double juntar = .2}) {
  for (final p in v.paragens) {
    if (p.auto != 1 || !ruas.containsKey(p.id)) continue;
    final n = ruas[p.id]!;
    final marco = n.startsWith(sinalDeMarco);
    if (n.isNotEmpty) p.nome = marco ? n.substring(1) : n;
    p.auto = n.isEmpty || marco ? 2 : 3;
  }
  juntarIguais(v, juntar: juntar);
}

/// Dois sítios seguidos na mesma rua ou no mesmo monumento, a dois passos um do outro, são o mesmo.
void juntarIguais(Viagem v, {double juntar = .2}) {
  for (final d in v.dias) {
    for (var k = 0; k + 1 < d.paragens.length; k++) {
      final a = d.paragens[k], b = d.paragens[k + 1];
      if (a.auto < 2 || b.auto < 2 || a.nome != b.nome || km(a.coord, b.coord) > (a.auto == 2 && b.auto == 2 ? juntar * 2 : juntar) || b.favorito || b.texto.isNotEmpty) continue;
      a.fotos.addAll(b.fotos);
      a.tiradas.addAll(b.tiradas);
      a.nomes.addAll(b.nomes);
      a.notas.addAll(b.notas);
      d.paragens.removeAt(k + 1);
      ligar(d, k);
      k--;
    }
  }
}

/// O que mudou numa viagem ao arrumar as fotos.
class Arrumacao {
  Arrumacao(this.viagem, this.novos, this.mexidas, this.porArrumar, this.nomeAntigo);

  /// A viagem já arrumada. A original não foi tocada.
  final Viagem viagem;
  final List<String> novos;
  final int mexidas, porArrumar;
  final String nomeAntigo;
}

/// Volta a pôr cada foto no sítio onde foi tirada. Nulo se já estava tudo bem.
Arrumacao? arrumarViagem(Viagem v0, Lugares l) {
  final v = v0.copia(), novos = <String>[];
  var mexidas = 0;
  Map<String, String> retrato(Viagem v) => {
        for (final p in v.paragens)
          for (final f in p.fotos) f: '${p.nome}|${([...p.fotos]..sort()).join(',')}'
      };
  final antes = retrato(v), autos = {for (final p in v.paragens) p.id: p.auto};
  for (final d in v.dias) {
    final soltas = <FotoLida>[], origem = <String, Paragem>{}, nomes = <String, String>{}, notas = <String, String>{}, vagas = <Paragem>[];
    for (final p in d.paragens) {
      if (p.fotos.isEmpty) continue;
      // O que a pessoa já escreveu ou marcou fica no sítio onde está.
      final minha = p.texto.isNotEmpty || p.favorito, vaga = !minha && (soACidade(p, l) || p.casa || _nomeDaApp(p, l));
      if (minha && _nomeDaApp(p, l)) {
        p.auto = 1;
        final base = p.nome.startsWith('Perto de ') ? l.cidadeEm(p.coord)?.nome : null;
        if (base != null) p.nome = base;
        continue;
      }
      if (vaga) vagas.add(p);
      for (final f in [...p.fotos]) {
        final t = p.tiradas[f], c = t?.coord;
        if (t == null || (c == null ? !vaga : !vaga && km(c, p.coord) <= (l.cidadeEm(c) == null ? 2 : .4))) continue;
        soltas.add(FotoLida(f, t.quando, c));
        origem[f] = p;
        if (p.nomes[f] case final n?) nomes[f] = n;
        if (p.notas[f] case final n?) notas[f] = n;
      }
    }
    if (soltas.isEmpty) continue;
    for (final f in soltas) {
      origem[f.nome]!.fotos.remove(f.nome);
    }
    // As fotos já estão no dia certo, mesmo que a pessoa as tenha posto noutro.
    final i = v.dias.indexOf(d), dia = v.data(i);
    final aqui = [for (final f in soltas) FotoLida(f.nome, DateTime(dia.year, dia.month, dia.day, f.quando.hour, f.quando.minute), f.coord)];
    final feitas = aplicarFotos(v, planearFotos(v, aqui, l, origem: origem, desfeitas: vagas.toSet()));
    final nomeados = <Paragem>{};
    for (final f in soltas) {
      final de = origem[f.nome]!, p = d.paragens.where((p) => p.fotos.contains(f.nome)).firstOrNull;
      if (p == null) {
        // Não devia acontecer, mas nenhuma foto se perde.
        de.fotos.add(f.nome);
        de.tiradas[f.nome] = Tirada(f.quando, f.coord);
        continue;
      }
      p.tiradas[f.nome] = Tirada(f.quando, f.coord);
      if (identical(p, de)) continue;
      de.tiradas.remove(f.nome);
      if (de.pais.isNotEmpty && p.pais.isEmpty) p.pais = de.pais;
      final n = nomes[f.nome], nota = notas[f.nome];
      de.nomes.remove(f.nome);
      de.notas.remove(f.nome);
      final meu = n != null && feitas.contains(p) && nomeados.add(p);
      if (meu) {
        p.nome = n;
        p.auto = 0;
      }
      if (nota != null) p.texto = [p.texto, n == null || meu ? nota : '$n. $nota'].where((s) => s.isNotEmpty).join('\n\n');
    }
    // Quem só dizia a cidade e ficou sem nada para mostrar, sai.
    for (final p in vagas) {
      recolherNotas(p);
      final outros = d.paragens.any((x) => !identical(x, p) && x.fotos.isNotEmpty);
      if (p.casa || p.fotos.isNotEmpty || p.texto.isNotEmpty || p.plano.isNotEmpty || p.favorito || p.morada.isNotEmpty || !outros) continue;
      final k = d.paragens.indexOf(p);
      d.paragens.removeAt(k);
      ligar(d, k - 1);
    }
    novos.addAll([for (final p in feitas) if (d.paragens.contains(p)) p.nome]);
    // Entre fotos, a app dava como feito a pé o que ia até 12 km.
    for (var k = 0; k + 1 < d.paragens.length; k++) {
      final a = d.paragens[k], b = d.paragens[k + 1];
      if (a.seguinte == Transporte.pe && km(a.coord, b.coord) > 3.5 && (a.auto > 0 || b.auto > 0)) ligar(d, k);
    }
  }
  retrato(v).forEach((f, x) {
    if (antes[f] != x) mexidas++;
  });
  final marcados = v.paragens.any((p) => autos.containsKey(p.id) && autos[p.id] != p.auto);
  // "Kinsale, Cork e Perto de Castleisland": o "Perto de" foi a app que o pôs.
  final nome = v.nome.replaceAllMapped(RegExp(r'Perto de ([^,]+?)(?=, | e |$)'), (m) => l.terras.any((t) => t.nome == m[1]) ? m[1]! : m[0]!);
  final mudou = nome != v.nome, antigo = v.nome;
  v.nome = nome;
  final por = v.dias.fold(0, (n, d) => n + d.porArrumar.length), porAntes = v0.dias.fold(0, (n, d) => n + d.porArrumar.length);
  // Uma cidade que só mudou de identidade não é novidade nenhuma.
  if (mexidas == 0 && !mudou && !marcados && por == porAntes) return null;
  return Arrumacao(v, novos, mexidas, por, mudou ? antigo : '');
}
