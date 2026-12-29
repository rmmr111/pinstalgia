import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../dados/esboco.dart' show Esboco;
import '../dados/especie.dart';
import '../dados/fotos_por_dia.dart' show semRua;
import '../dados/modelos.dart';
import '../dados/paises.dart' as nomes show juntarPaises, nomeDoPais, paises;
import '../dados/passeio.dart';
import '../dados/visitados.dart';
import 'atlas.dart';
import 'chao.dart';
import 'cidades.dart';
import 'costa_fina.dart';
import 'geo.dart';
import 'mar.dart';
import 'mosaico.dart';
import 'pronto.dart';
import 'rotas.dart';
import 'terreno.dart';
import 'troco.dart';

export 'troco.dart';

/// Recebe os códigos dos dois sítios e a linha. Devolve de onde a onde se vai mesmo de funicular.
typedef AoPartir = (Coord, Coord)? Function(String, String, List<Coord>);

class _Rota {
  _Rota(this.pontos, this.km, [this.nota = '']);
  final List<Coord> pontos;
  final double km;
  final String nota;
}

/// Junta o mapa, as localidades e as rotas. Tudo vem dentro da app ou já está no telemóvel.
class Cartografia extends ChangeNotifier {
  Cartografia([this.cidades, this.chao]) {
    cidades?.addListener(_mudaramCidades);
    chao?.addListener(_mudaramCidades);
    chao?.estradas.addListener(_melhora);
  }

  /// Os mapas de ruas guardados. Sem eles, os percursos a pé são aproximados.
  final Cidades? cidades;

  /// As estradas e o terreno entre as cidades: países guardados e o que se vê com internet.
  final Chao? chao;
  final _ruas = OficinaDeRuas();
  String _comQue = '';

  void _mudaramCidades() {
    final agora = [for (final m in cidades!.guardados) '${m.id}${m.bytes}'].join(' ') + (chao?.marca ?? '');
    if (agora == _comQue) return;
    _comQue = agora;
    _rotas.removeWhere((k, _) => !k.startsWith(Transporte.aviao.codigo) && !k.startsWith(Transporte.barco.codigo) && !k.startsWith(Transporte.cruzeiro.codigo));
    notifyListeners();
  }

  /// Chegaram estradas verdadeiras: os percursos de carro que passavam só por alto refazem-se, sem se deixarem de ver.
  Future<void> _melhora() async {
    for (final k in [..._rotas.keys]) {
      final p = k.split(','), r = _rotas[k];
      if (p.length != 5 || p[0] != Transporte.carro.codigo || r == null) continue;
      final n = p.skip(1).map(double.parse).toList(), a = Coord(n[0], n[1]), b = Coord(n[2], n[3]);
      if (chao!.percurso(a, b) != null || cidades?.rotaGuardada(a, b, Transporte.carro) != null || await _peloPais(a, b, km(a, b)) == null) continue;
      _rotas[k] = await _calcular(a, b, Transporte.carro, km(a, b));
      _avisaJa();
    }
  }

  bool _porAvisar = false;

  /// Muitas rotas acabam ao mesmo tempo. Avisa-se uma vez por todas, para não redesenhar tudo a cada uma.
  void _avisaJa() {
    if (_porAvisar) return;
    _porAvisar = true;
    Timer(const Duration(milliseconds: 90), () {
      _porAvisar = false;
      notifyListeners();
    });
  }

  MapaBase? base;
  Lugares? lugares;
  Terreno? terreno;
  final _rotas = <String, _Rota?>{};
  final _quadros = <int, Quadro?>{};

  /// Muda quando chegam mais estradas para desenhar.
  final estradasProntas = ValueNotifier(0);
  final _pedidos = <int, Completer<Object?>>{};
  final _pronta = Completer<SendPort>();
  int _seguinte = 0;

  static Future<Uint8List> _ler(String n) async {
    final d = await rootBundle.load('assets/dados/$n');
    return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
  }

  static MapaBase _base(List<Uint8List> b) => MapaBase.ler(b[0], b[1], b[2], _abre(b[3]));
  static Lugares _lugares(List<Uint8List> b) => Lugares.ler(_abre(b[0]), _abre(b[1]), _abre(b[2]), _abre(b[3]));
  static Terreno _terreno(Uint8List b) => Terreno.ler(_abre(b));
  static Uint8List _abre(Uint8List b) => Uint8List.fromList(gzip.decode(b));

  /// Num computador há folga para ler o relevo e as localidades ao mesmo tempo. No telemóvel vai um de cada vez.
  Future<void> abrir({bool aoMesmoTempo = false}) async {
    _relogio.start();
    base = await compute(_base, [await _ler('mundo.txt'), await _ler('detalhe.txt'), await _ler('fronteiras.txt'), await _ler('paises.txt.gz')]);
    notifyListeners();
    debugPrint('[PINSTALGIA_MAPA] mapa ${_relogio.elapsedMilliseconds} ms');
    if (aoMesmoTempo) {
      await Future.wait([_abrirTerreno(), _abrirLugares()]);
    } else {
      // Um passo de cada vez, com folga para o ecrã responder.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await _abrirTerreno();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await _abrirLugares();
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await _abrirRotas();
  }

  /// Onde ficam as listas já arrumadas, para abrir depressa. Sem pasta, faz-se tudo de cada vez.
  Directory? listas;

  /// Já houve uma vez em que se fizeram as listas.
  bool get temListas {
    try {
      final l = listas;
      return l != null && l.existsSync() && l.listSync().where((f) => !f.path.endsWith('.novo')).length >= 2;
    } catch (_) {
      return false;
    }
  }

  static T _dasListas<T>(String? pasta, String tipo, List<Uint8List> gz, T Function(File) le, T Function() faz, void Function(File, T) grava) {
    if (pasta == null) return faz();
    final f = File('$pasta/${tipo}_${assinatura(gz)}');
    try {
      if (f.existsSync()) return le(f);
    } catch (_) {
      // Estragada: faz-se outra.
    }
    final x = faz();
    try {
      grava(f, x);
    } catch (_) {
      // Sem espaço ou sem licença: fica para a próxima vez.
    }
    return x;
  }

  static Terreno _terrenoPronto((String?, Uint8List) x) => _dasListas(x.$1, 'relevo', [x.$2], lerTerreno, () => _terreno(x.$2), gravarTerreno);
  static Lugares _lugaresProntos((String?, List<Uint8List>) x) => _dasListas(x.$1, 'terras', x.$2.sublist(0, 2),
      (f) => Lugares.comListas(lerLugares(f), _abre(x.$2[2]), _abre(x.$2[3])), () => _lugares(x.$2), (f, l) => gravarLugares(f, l.terras, l.sitios));

  Future<void> _abrirTerreno() async {
    terreno = await compute(_terrenoPronto, (listas?.path, await _ler('terreno.txt.gz')));
    notifyListeners();
    debugPrint('[PINSTALGIA_MAPA] terreno ${_relogio.elapsedMilliseconds} ms');
  }

  Future<void> _abrirLugares() async {
    lugares = await compute(_lugaresProntos, (listas?.path, [await _ler('localidades.tsv.gz'), await _ler('sitios.tsv.gz'), await _ler('patrimonio.tsv.gz'), await _ler('nacoes.txt.gz')]));
    debugPrint('[PINSTALGIA_MAPA] localidades ${_relogio.elapsedMilliseconds} ms');
    notifyListeners();
  }

  final _relogio = Stopwatch();
  Future<void>? _rotasAbertas;

  /// Estradas e ferrovias. Abrem quando fazem falta ou, com calma, depois do resto.
  Future<void> _abrirRotas() => _rotasAbertas ??= () async {
        final porta = ReceivePort(), chegou = Completer<SendPort>();
        await Isolate.spawn(_oficina, porta.sendPort);
        porta.listen((m) {
          if (m is SendPort) {
            chegou.complete(m);
          } else if (m is List) {
            _pedidos.remove(m[0])?.complete(m[1]);
          }
        });
        final p = await chegou.future;
        p.send(['rede', 0, TransferableTypedData.fromList([await _ler('estradas.txt.gz')])]);
        p.send(['rede', 1, TransferableTypedData.fromList([await _ler('ferrovias.txt.gz')])]);
        _pronta.complete(p);
        debugPrint('[PINSTALGIA_MAPA] rotas pedidas ${_relogio.elapsedMilliseconds} ms');
      }();

  /// Corre à parte do ecrã, para o mapa nunca prender.
  static void _oficina(SendPort resposta) {
    final porta = ReceivePort(), redes = <Rede?>[null, null];
    resposta.send(porta.sendPort);
    porta.listen((m) {
      m as List;
      if (m[0] == 'rede') {
        final b = _abre((m[2] as TransferableTypedData).materialize().asUint8List());
        redes[m[1] as int] = Rede.ler(b, m[1] == 0 ? Rede.fatoresEstrada : Rede.fatoresFerrovia);
        return;
      }
      Object? r;
      try {
        if (m[0] == 'rota') {
          final c = redes[m[2] as int]
              ?.caminho(Coord(m[3] as double, m[4] as double), Coord(m[5] as double, m[6] as double), m[2] == 0 ? 90 : 60);
          if (c != null) r = Float64List.fromList([for (final p in c) ...[p.lat, p.lon]]);
        } else if (m[0] == 'quadro') {
          final (g, o) = redes[0]!.segmentos(m[2] as int);
          r = [g, o];
        }
      } catch (e) {
        r = null;
      }
      resposta.send([m[1], r]);
    });
  }

  Future<Object?> _pedir(List<Object?> m) async {
    final id = _seguinte++, c = Completer<Object?>();
    _pedidos[id] = c;
    unawaited(_abrirRotas());
    (await _pronta.future).send([m.first, id, ...m.skip(1)]);
    return c.future;
  }

  Quadro? quadro(int q) {
    if (!_quadros.containsKey(q)) {
      _quadros[q] = null;
      _pedir(['quadro', q]).then((r) {
        if (r is! List) return;
        _quadros[q] = Quadro(r[0] as Float32List, r[1] as Float32List);
        estradasProntas.value++;
      });
    }
    return _quadros[q];
  }

  /// Todos os troços da viagem, já com a rota verdadeira.
  Future<List<List<Troco>>> trocosProntos(Viagem v) async {
    for (var i = 0; i < 400; i++) {
      final l = [for (final d in v.dias) trocos(d)];
      if (!_todos(v).any((t) => t.espera)) {
        return l;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return [for (final d in v.dias) trocos(d)];
  }

  /// Os troços entre sítios, ao alojamento e dentro das cidades.
  List<Troco> _todos(Viagem v) => [
        for (var i = 0; i < v.dias.length; i++) ...doDia(v, i),
        for (final p in v.paragens)
          if (Passeio.de(p) case final x?) ...doPasseio(p, x),
      ];

  static bool _acertavel(Troco t) => !t.espera && !t.desenhado && t.modo != Transporte.aviao && !t.modo.noMar && km(t.a.coord, t.b.coord) >= .05;

  /// O que se está a acertar: a viagem, a cidade, quantas já foram e quantas são.
  (String, String, int, int)? aAcertar;

  /// Percursos que ainda não seguem ruas verdadeiras.
  List<Troco> porAcertar(Viagem v) {
    final c = cidades, l = lugares;
    if (c == null || l == null) return const [];
    return [
      for (final t in _todos(v))
        if (_acertavel(t) || t.espera && !t.modo.noMar)
          // Até à 0.14, um funicular que não se encontrava ficava guardado como uma linha direita.
          if (c.rotaGuardada(t.a.coord, t.b.coord, t.modo) case final r when r == null || t.modo == Transporte.funicular && r.length < 3)
            if (t.modo == Transporte.funicular && !(c.ruasEm(t.a.coord) != null && c.ruasEm(t.b.coord) != null) || c.ruasEm(t.a.coord) == null && l.cidadeEm(t.a.coord) != null || c.ruasEm(t.b.coord) == null && l.cidadeEm(t.b.coord) != null) t
    ];
  }

  /// As cidades de que é preciso ter as ruas, e só essas.
  List<ZonaDaCidade> _zonasPara(Viagem v, List<Troco> l) {
    final q = {
      for (final t in l) ...[QuadroDaCidade.de(t.a.coord), QuadroDaCidade.de(t.b.coord)],
      for (final p in semRua(v, lugares!)) QuadroDaCidade.de(p.coord),
    };
    return cidades!.emFalta([for (final z in Cidades.zonas(v, lugares!)) if (v.ruas || z.quadros.any(q.contains)) z]);
  }

  /// Quanto se conta descarregar para acertar esta viagem, em bytes.
  int aDescarregar(Viagem v) => cidades == null || lugares == null ? 0 : _zonasPara(v, porAcertar(v)).fold(0, (n, z) => n + z.aBaixar);

  /// Descarrega as ruas, calcula os percursos e volta a apagar as ruas. Fica só o que está certo.
  /// O que já estiver feito fica guardado, mesmo que a ligação falhe a meio.
  /// [aoNomear] recebe o nome da rua de cada sítio, para o guardar na viagem.
  Future<void> acertar(Viagem v, Iterable<Viagem> todas, {void Function(Map<String, String>)? aoNomear, AoPartir? aoPartir}) async {
    final c = cidades;
    if (c == null || lugares == null || aAcertar != null || c.emCurso != null) return;
    try {
      final l = _zonasPara(v, porAcertar(v));
      try {
        for (final (i, z) in l.indexed) {
          aAcertar = (v.id, z.nome, i, l.length);
          notifyListeners();
          // As cidades muito grandes vêm em partes.
          for (var falta = c.emFalta([z]); falta.isNotEmpty; falta = c.emFalta([z])) {
            final antes = falta.first.quadros.length;
            await c.descarregar(falta.first);
            if ((c.emFalta([z]).firstOrNull?.quadros.length ?? 0) >= antes) break;
          }
        }
      } finally {
        aAcertar = (v.id, '', l.length, l.length);
        notifyListeners();
        if (aoNomear != null) await nomear(v, aoNomear);
        if (aoPartir != null) await estacoes(v, aoPartir);
        await trocosProntos(v);
        await c.guardarRotas([
          for (final t in _todos(v))
            if (_acertavel(t) && t.modo != Transporte.funicular && (c.ruasEm(t.a.coord) != null || c.ruasEm(t.b.coord) != null)) (t.modo, t.pontos)
        ]);
        if (!v.ruas) await largarRuas(v, todas);
      }
    } finally {
      aAcertar = null;
      _rotas.removeWhere((k, _) => k.startsWith(Transporte.pe.codigo) || k.startsWith(Transporte.carro.codigo) || k.startsWith(Transporte.comboio.codigo) || k.startsWith(Transporte.funicular.codigo));
      notifyListeners();
    }
  }

  /// Nos troços de funicular, acha a linha e as estações. [aoPartir] põe as estações na viagem.
  Future<void> estacoes(Viagem v, AoPartir aoPartir) async {
    final c = cidades;
    if (c == null) return;
    for (final d in [...v.dias]) {
      for (final t in trocos(d)) {
        if (t.modo != Transporte.funicular || t.desenhado || (c.rotaGuardada(t.a.coord, t.b.coord, t.modo)?.length ?? 0) > 2) continue;
        final l = await c.funicular(t.a.coord, t.b.coord);
        if (l == null) {
          // Três pontos dizem que já se procurou e não há linha no mapa.
          if (c.ruasEm(t.a.coord) != null && c.ruasEm(t.b.coord) != null) {
            final a = t.a.coord, b = t.b.coord;
            await c.guardarRotas([(Transporte.funicular, [a, Coord((a.lat + b.lat) / 2, (a.lon + b.lon) / 2), b])]);
          }
          continue;
        }
        final r = aoPartir(t.a.id, t.b.id, l);
        if (r != null) await c.guardarRotas([(Transporte.funicular, [r.$1, ...l, r.$2])]);
      }
    }
    _rotas.removeWhere((k, _) => k.startsWith(Transporte.funicular.codigo));
    _avisaJa();
  }

  /// Vê em que rua ficam os sítios que ainda só dizem a cidade.
  Future<void> nomear(Viagem v, void Function(Map<String, String>) aoNomear) async {
    final c = cidades, l = lugares;
    if (c == null || l == null) return;
    try {
      final n = await c.ruasDe({for (final p in semRua(v, l)) p.id: p.coord});
      if (n.isNotEmpty) aoNomear(n);
    } catch (e) {
      debugPrint('[PINSTALGIA_CIDADES] nomes das ruas: $e');
    }
  }

  /// Quantos sítios esperam pelo nome da rua.
  int porNomear(Viagem v) => cidades == null || lugares == null ? 0 : semRua(v, lugares!).length;

  /// Apaga as ruas desta viagem, menos as que outra viagem quer manter.
  Future<void> largarRuas(Viagem v, Iterable<Viagem> todas) async {
    final c = cidades, l = lugares;
    if (c == null || l == null) return;
    final outras = {for (final o in todas) if (o.ruas && o.id != v.id) for (final m in c.daViagem(Cidades.zonas(o, l))) m.id};
    for (final m in c.daViagem(Cidades.zonas(v, l))) {
      if (!m.leve && !outras.contains(m.id)) await libertar(m.id, todas);
    }
  }

  /// Tira as ruas de um mapa guardado. Antes, guarda os caminhos das viagens que lá passam.
  Future<void> libertar(String id, Iterable<Viagem> viagens) async {
    final m = cidades?.guardados.where((m) => m.id == id).firstOrNull;
    if (m == null || m.leve) return;
    final rotas = <(Transporte, List<Coord>)>[];
    for (final v in viagens) {
      if (!v.paragens.any((p) => m.quadros.contains(QuadroDaCidade.de(p.coord)))) continue;
      await trocosProntos(v);
      for (final t in _todos(v)) {
        if (_acertavel(t) && (m.quadros.contains(QuadroDaCidade.de(t.pontos.first)) || m.quadros.contains(QuadroDaCidade.de(t.pontos.last)))) rotas.add((t.modo, t.pontos));
      }
    }
    await cidades!.aliviar(id, rotas);
  }

  Future<List<Coord>?> _naRede(int rede, Coord a, Coord b) async {
    final r = await _pedir(['rota', rede, a.lat, a.lon, b.lat, b.lon]);
    if (r is! Float64List) return null;
    return [for (var i = 0; i < r.length; i += 2) Coord(r[i], r[i + 1])];
  }

  _Rota _porTrilho(Coord a, Coord b, [String nota = '']) {
    final p = trilho(a, b, base!.emTerra);
    return _Rota(p, comprimento(p), nota);
  }

  _Rota? _rota(Coord a, Coord b, Transporte modo) {
    final t = modo.via;
    final chave = '${t.codigo},${a.lat},${a.lon},${b.lat},${b.lon}';
    if (_rotas.containsKey(chave)) return _rotas[chave];
    final d = km(a, b);
    if (t == Transporte.aviao) return _rotas[chave] = _Rota(arco(a, b), d);
    if (d < .05) return _rotas[chave] = _Rota([a, b], d);
    if (base == null) return null;
    if (t.noMar) {
      _rotas[chave] = null;
      _porMar(a, b, d).then((r) {
        _rotas[chave] = r;
        _avisaJa();
      });
      return null;
    }
    if (cidades?.rotaGuardada(a, b, t) case final p?) return _rotas[chave] = _Rota(p, p.length < 3 && t != Transporte.funicular ? d * 1.25 : comprimento(p));
    // Um cabo vai quase sempre a direito.
    if (t == Transporte.funicular) return _rotas[chave] = _Rota([a, b], d);
    if (t == Transporte.pe && d < 45) {
      final m = d < 12 ? cidades?.comRuas(a, b) : null;
      // Dentro da cidade, sem ruas, uma linha direita é mais honesta do que um caminho inventado.
      if (m == null) return _rotas[chave] = d < 3 ? _Rota([a, b], d * 1.25) : _porTrilho(a, b);
      _rotas[chave] = null;
      _ruas.caminho('${m.id}${m.bytes}', cidades!.caminhoDe(m.id), a, b).then((p) {
        _rotas[chave] = p == null || comprimento(p) > d * 5 + 1 ? _porTrilho(a, b) : _Rota(p, comprimento(p));
        _avisaJa();
      });
      return null;
    }
    _rotas[chave] = null;
    _calcular(a, b, t, d).then((r) {
      _rotas[chave] = r;
      _avisaJa();
    });
    return null;
  }

  static List<Coord>? _mar(PedidoDeMar p) => caminhoNoMar(p);

  /// Pela água, à volta da terra. Perto usa a costa ao pormenor.
  Future<_Rota> _porMar(Coord a, Coord b, double d) async {
    for (var i = 0; i < 200 && terreno == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    for (final (x0, y0, x1, y1) in PedidoDeMar.zonas(a, b)) {
      final fina = d < 80 ? await CostaFina.eu.garantir(x0, y0, x1, y1) : null;
      final terra = [
        if (fina != null) ...[
          for (final q in fina) for (final m in q.terra) if (m.toca(x0, y0, x1, y1)) [for (final r in m.aneis) r.p],
        ] else
          for (final m in terreno?.terra ?? const <Mancha>[]) if (m.toca(x0, y0, x1, y1)) [for (final r in m.aneis) r.p],
      ];
      final p = await compute(_mar, PedidoDeMar(a, b, x0, y0, x1, y1, terra));
      if (p == null) continue;
      // Um sítio longe da costa não tem porto.
      if (p.length > 2 && (km(a, p[1]) > 30 + d * .1 || km(b, p[p.length - 2]) > 30 + d * .1)) break;
      return _Rota(p, comprimento(p));
    }
    return _Rota(arco(a, b), d, 'Não encontrei caminho pela água. Podes desenhá-lo à mão.');
  }

  /// Dentro das cidades com ruas guardadas, o princípio e o fim do caminho seguem as ruas.
  Future<_Rota> _calcular(Coord a, Coord b, Transporte t, double d) async {
    if (t == Transporte.comboio && d < 15) return _porCarris(a, b, d);
    if (t == Transporte.carro && d < 3 && cidades?.comRuas(a, b) == null) return _Rota([a, b], d * 1.3);
    if (t == Transporte.carro && d < 15 && cidades?.comRuas(a, b) != null) {
      final m = cidades!.comRuas(a, b)!, p = await _ruas.caminho('${m.id}${m.bytes}', cidades!.caminhoDe(m.id), a, b, carro: true);
      if (p != null && comprimento(p) < d * 4 + 2) return _Rota(p, comprimento(p));
    }
    final r = (t == Transporte.carro ? await _peloPais(a, b, d) : null) ?? await _pelaRede(a, b, t, d);
    var p = r.pontos;
    if (r.nota.isNotEmpty && p.length < 3) return r;
    p = await _entrada(p, t);
    p = (await _entrada(p.reversed.toList(), t)).reversed.toList();
    return _Rota(p, comprimento(p), r.nota);
  }

  /// Pelas estradas verdadeiras do país guardado. Nulo se não o houver, ou se o caminho não fizer sentido.
  Future<_Rota?> _peloPais(Coord a, Coord b, double d) async {
    if (d < 3 || d > 260) return null;
    if (chao?.percurso(a, b) case final p?) return _Rota(p, comprimento(p));
    final f = chao?.entre(a, b);
    if (f == null) return null;
    final p = await _ruas.pelasEstradas(f, a, b);
    if (p == null) return null;
    final n = comprimento(p);
    if (n > d * 2.4 + 4) return null;
    chao!.guardarPercurso(a, b, p);
    return _Rota(p, n);
  }

  /// Uma viagem curta de comboio ou elétrico: pelos carris da cidade ou, se não houver, a direito.
  Future<_Rota> _porCarris(Coord a, Coord b, double d) async {
    if (cidades?.comRuas(a, b) case final m?) {
      final p = await _ruas.caminho('${m.id}${m.bytes}', cidades!.caminhoDe(m.id), a, b, carris: true);
      if (p != null && comprimento(p) < d * 3 + 1) return _Rota(p, comprimento(p));
    }
    final p = await _naRede(1, a, b);
    if (p != null && comprimento(p) < d * 2.5 + 1 && km(p[0], p[1]) + km(p[p.length - 2], p.last) <= (d * .15 < .6 ? .6 : d * .15)) return _Rota(p, comprimento(p));
    return _Rota([a, b], d * 1.15, 'Não conheço carris entre estes dois sítios. Fica uma linha direita.');
  }

  Future<List<Coord>> _entrada(List<Coord> p, Transporte t) async {
    final m = cidades?.ruasEm(p.first);
    if (m == null || p.length < 3) return p;
    // Até onde o caminho anda dentro do mapa da cidade. De comboio, só até à linha.
    var i = 0;
    Coord? sai;
    final ate = t == Transporte.comboio ? 1 : p.length - 1;
    fora:
    for (var k = 1; k <= ate; k++) {
      final n = (km(p[k - 1], p[k]) / .12).ceil().clamp(1, 4000);
      for (var j = 1; j <= n; j++) {
        final c = Coord(p[k - 1].lat + (p[k].lat - p[k - 1].lat) * j / n, p[k - 1].lon + (p[k].lon - p[k - 1].lon) * j / n);
        if (!m.quadros.contains(QuadroDaCidade.de(c))) break fora;
        sai = c;
        i = j == n ? k + 1 : k;
      }
    }
    if (sai == null || km(p.first, sai) < .1) return p;
    // A rede geral passa ao lado das ruas verdadeiras: procura-se saída perto dela.
    final r = await _ruas.caminho('${m.id}${m.bytes}', cidades!.caminhoDe(m.id), p.first, sai, carro: t != Transporte.pe);
    if (r == null || comprimento(r) > km(p.first, sai) * 3 + 1) return p;
    return [...r, ...p.skip(i)];
  }

  Future<_Rota> _pelaRede(Coord a, Coord b, Transporte t, double d) async {
    bool serve(List<Coord>? p) => p != null && comprimento(p) < d * 3.2 + 12;
    var nota = '';
    if (t == Transporte.comboio) {
      final p = await _naRede(1, a, b);
      // Estações longe demais não contam como viagem de comboio.
      if (serve(p) && km(p![0], p[1]) + km(p[p.length - 2], p.last) <= (d * .2 < 3 ? 3 : d * .2)) {
        return _Rota(p, comprimento(p));
      }
      nota = 'Não conheço linha de comboio aqui. Segui a estrada.';
    }
    final p = await _naRede(0, a, b);
    if (serve(p)) return _Rota(p!, comprimento(p), nota);
    return _porTrilho(a, b, 'Não conheço estrada aqui. O traçado é inventado.');
  }

  List<Troco> trocos(Dia d) => [
        for (var i = 0; i + 1 < d.paragens.length; i++) _troco(d, d.paragens[i], d.paragens[i + 1]),
      ];

  /// De onde se vem quando não se saiu de um alojamento: o último sítio de antes e o primeiro deste dia.
  /// Dormindo a bordo liga-se sempre. Sem nada marcado nessa noite, só se se mudou de cidade.
  (Paragem, Paragem)? passagem(Viagem v, int i) {
    if (i < 1 || i >= v.dias.length || v.semDatas) return null;
    final d = v.dias[i], noite = v.dormida(i - 1);
    if (d.paragens.isEmpty || noite != null && !noite.bordo) return null;
    Paragem? de;
    for (var k = i - 1; k >= 0 && de == null; k--) {
      de = v.dias[k].paragens.lastOrNull;
      if (de == null && k > 0) {
        if (v.dormida(k - 1) case final a? when !a.bordo) de = a.paragem;
      }
    }
    if (de == null) return null;
    final para = d.paragens.first, k = km(de.coord, para.coord);
    if (k < .04) return null;
    if (noite == null) {
      final l = lugares;
      if (l == null || k < 3) return null;
      final a = l.cidadeEm(de.coord), b = l.cidadeEm(para.coord);
      // No campo não há cidade que o diga: conta a distância.
      // Um bairro com nome próprio continua a ser a mesma cidade.
      if (a != null && km(a.coord, para.coord) < l.alcanceDe(a) || b != null && km(b.coord, de.coord) < l.alcanceDe(b)) return null;
      if (a != null && identical(a, b) || (a == null || b == null) && k < 12) return null;
    }
    return (de, para);
  }

  /// A saída do alojamento onde se acordou, ou da cidade anterior, e a chegada àquele onde se dorme.
  (Troco?, Troco?) voltas(Viagem v, int i) {
    final d = v.dias[i];
    if (d.paragens.isEmpty) return (null, null);
    Troco? entre(Paragem a, Paragem b, Transporte? modo) {
      final k = km(a.coord, b.coord);
      if (k < .04) return null;
      return _entre(a, b, modo ?? (k < 3.5 ? Transporte.pe : k > 700 ? Transporte.aviao : Transporte.carro));
    }

    final de = v.dormida(i - 1), para = v.dormida(i);
    Troco? ida;
    if (de != null && !de.bordo) {
      ida = d.semVolta ? null : entre(de.paragem, d.paragens.first, d.ida);
    } else if (!d.semPassagem && !(d.semVolta && de != null)) {
      if (passagem(v, i) case (final a, final b)) {
        // O que estava escolhido para sair de um hotel ali ao lado não serve para mudar de cidade.
        final dito = d.ida == Transporte.pe && km(a.coord, b.coord) > 40 ? null : d.ida;
        ida = entre(a, b, dito ?? de?.meio ?? Esboco.comoIr(a.coord, b.coord, '${a.nome} ${b.nome}'));
      }
    }
    return (ida, d.semVolta || para == null || para.bordo ? null : entre(d.paragens.last, para.paragem, d.volta));
  }

  /// Tudo o que se anda num dia, com a ida e a volta ao alojamento.
  List<Troco> doDia(Viagem v, int i) {
    final (a, b) = voltas(v, i);
    return [if (a != null) a, ...trocos(v.dias[i]), if (b != null) b];
  }

  /// O passeio pelas fotos, pelas ruas quando há mapa da cidade.
  List<Troco> doPasseio(Paragem p, Passeio x) => [
        for (var i = 1; i < x.passos.length; i++)
          if (x.bocados[i - 1].aPe) _entre(Paragem('', x.passos[i - 1].coord, id: 'a'), Paragem('', x.passos[i].coord, id: 'b'), Transporte.pe)
      ];

  Troco _troco(Dia d, Paragem a, Paragem b) {
    final t = a.seguinte, meu = d.desenhos[Dia.chave(a, b)];
    if (meu != null && meu.modo == t) return Troco(a, b, t, meu.pontos, meu.km, desenhado: true);
    return _entre(a, b, t);
  }

  Troco _entre(Paragem a, Paragem b, Transporte t) {
    final r = _rota(a.coord, b.coord, t);
    if (r == null) return Troco(a, b, t, [a.coord, b.coord], km(a.coord, b.coord) * 1.25, cerca: true, espera: true);
    return Troco(a, b, t, r.pontos, r.km, cerca: t != Transporte.aviao, nota: r.nota);
  }

  final _codigos = <Coord, String>{};

  /// Código do país de um sítio: a terra mais próxima ou, longe de tudo, o contorno dos países.
  String codigoDe(Coord c) {
    final l = lugares;
    if (l == null) return '';
    return _codigos[c] ??= () {
      final p = l.maisPerto(c);
      if (p != null && p.$2 < 15) return p.$1.pais;
      final n = base?.paisEm(c) ?? '';
      return n.isNotEmpty ? n : p != null && p.$2 < 400 ? p.$1.pais : '';
    }();
  }

  /// Por onde se andou: "Itália e Suíça". A casa e as escalas não contam.
  String ondeFoi(Viagem v) {
    final l = lugares;
    final n = <String>{
      if (l != null)
        for (final p in v.paragens)
          if (visita(p, l))
            if (p.pais.isNotEmpty ? p.pais : codigoDe(p.coord) case final c) nomes.nomeDoPais(c == 'GB' ? l.nacaoDe(p.coord) : c) ?? nomes.paises[c] ?? '',
    }..remove('');
    if (n.isEmpty) return v.local == 'Destino por definir' ? '' : v.local;
    return nomes.juntarPaises(n);
  }

  /// Com [nacoes], a Escócia e as outras contam cada uma por si.
  Visitados visitados(Iterable<Viagem> l, {bool nacoes = false, bool planos = false}) =>
      Visitados.de(l, codigoDe, (p) => visita(p, lugares), (c) => lugares?.nacoes?.de(c) ?? '', nacoes, planos);

  /// Todos os sítios de uma viagem, para a enquadrar no mapa.
  List<Coord> pontosDe(Viagem v) => [
        for (final (i, d) in v.dias.indexed) ...[
          for (final t in doDia(v, i)) ...t.pontos,
          for (final p in d.paragens) p.coord,
        ],
        for (final a in v.alojamentos) if (!a.bordo) a.coord,
        if (v.paragens.isEmpty && v.alojamentos.isEmpty) ...[
          for (final p in v.pontos) p.coord,
          if (v.pontos.isEmpty && v.centro != null) v.centro!,
        ],
      ];
}
