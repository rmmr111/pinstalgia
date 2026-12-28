import '../mapa/geo.dart';
import '../mapa/mosaico.dart' show ondeNaLinha;
import 'modelos.dart';

const nomeDaEstacao = 'Estação do funicular';

/// Uma estação posta pela app. As fotos que tiver são do caminho.
bool eEstacao(Paragem p) => p.passagem == true && p.icone == 42 && p.nome == nomeDaEstacao;

/// Um sítio que a app fez de fotos tiradas já dentro da cabine. Se a pessoa lhe mexeu, fica como está.
bool _doCaminho(Paragem p, List<Coord> linha) =>
    (p.auto > 0 || p.nome.startsWith('Perto de ') || RegExp(r', sítio \d+$').hasMatch(p.nome)) &&
    p.texto.isEmpty && p.plano.isEmpty && !p.favorito && !p.casa && p.icone == null && p.notas.isEmpty &&
    ondeNaLinha(p.coord, linha).dentro;

/// Põe as estações do funicular na viagem, quando ficam longe dos sítios. São só de passagem.
/// Os sítios que eram só fotos tiradas pelo caminho deixam de o ser, e as fotos ficam na estação de partida.
/// Devolve de onde a onde se vai de funicular, ou nulo se os dois sítios já não estiverem seguidos.
(Coord, Coord)? porEstacoes(Viagem v, String deId, String paraId, List<Coord> linha) {
  for (final d in v.dias) {
    final l = d.paragens, i = l.indexWhere((p) => p.id == deId);
    if (i < 0) continue;
    if (i + 1 >= l.length || l[i + 1].id != paraId || linha.length < 2) return null;
    Transporte ate(double k) => k < 3.5 ? Transporte.pe : Transporte.carro;
    Paragem estacao(Coord c, Transporte t) => Paragem(nomeDaEstacao, c, seguinte: t, passagem: true, icone: 42);

    var de = i, fim = i + 1;
    while (de >= 0 && _doCaminho(l[de], linha)) {
      de--;
    }
    while (fim < l.length && _doCaminho(l[fim], linha)) {
      fim++;
    }
    final antes = de < 0 ? null : l[de], depois = fim < l.length ? l[fim] : null, caminho = l.sublist(de + 1, fim);
    final a = linha.first, longe = depois == null ? null : km(linha.last, depois.coord);
    final partida = caminho.isNotEmpty || antes == null || km(antes.coord, a) > .2, chegada = longe == null || longe > .2;
    final novas = [
      if (partida) estacao(a, Transporte.funicular),
      if (chegada) estacao(linha.last, longe == null ? Transporte.pe : ate(longe)),
    ];
    if (caminho.isNotEmpty) {
      final e = novas.first..hora = caminho.first.hora;
      for (final p in caminho) {
        e.fotos.addAll(p.fotos);
        e.tiradas.addAll(p.tiradas);
      }
    }
    if (antes != null) antes.seguinte = partida ? ate(km(antes.coord, a)) : Transporte.funicular;
    l.replaceRange(de + 1, fim, novas);
    return (partida ? a : antes.coord, chegada ? linha.last : depois!.coord);
  }
  return null;
}

/// Por baixo de uma foto, "No funicular" diz mais do que o nome da estação.
String nomeNaFoto(Paragem p) => eEstacao(p) ? 'No funicular' : p.nome;
