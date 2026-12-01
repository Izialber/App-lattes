import '../entities/criterio_pontuacao.dart';
import '../entities/vinculo_aprovado.dart';

/// Subtotal de um grupo de critérios do edital, já com o teto aplicado.
class SubtotalGrupo {
  /// Nome do grupo, ou `null` para os critérios sem grupo.
  final String? grupo;
  final double somaSemTeto;
  final double? teto;

  const SubtotalGrupo({required this.grupo, required this.somaSemTeto, required this.teto});

  double get pontos => teto != null && somaSemTeto > teto! ? teto! : somaSemTeto;
  bool get atingiuTeto => teto != null && somaSemTeto > teto!;
}

class PontuacaoEstimada {
  final List<SubtotalGrupo> grupos;

  /// Comprovantes aprovados em critérios sem `pontosPorUnidade` — não
  /// somam nada, e a tela avisa que a estimativa está incompleta.
  final int aprovadosSemPontos;

  const PontuacaoEstimada({required this.grupos, required this.aprovadosSemPontos});

  double get total => grupos.fold(0, (soma, g) => soma + g.pontos);
}

/// Estimativa da nota na Prova de Títulos a partir dos vínculos APROVADOS:
/// cada critério soma `pontosPorUnidade` × quantidade aprovada, limitada a
/// `limiteMaximoUnidades`; depois cada grupo é cortado no `tetoDoGrupo`.
/// É só uma estimativa: quem pontua de fato é a banca.
PontuacaoEstimada calcularPontuacaoEstimada(
  List<CriterioPontuacao> criterios,
  List<VinculoAprovado> vinculos,
) {
  final aprovadosPorCriterio = <String, int>{};
  for (final v in vinculos) {
    if (v.decisao != DecisaoVinculo.aprovado) continue;
    aprovadosPorCriterio.update(v.criterioId, (n) => n + 1, ifAbsent: () => 1);
  }

  final somaPorGrupo = <String?, double>{};
  final tetoPorGrupo = <String?, double?>{};
  var aprovadosSemPontos = 0;

  for (final c in criterios) {
    final aprovados = aprovadosPorCriterio[c.id] ?? 0;
    if (aprovados == 0) continue;
    final grupo = _normalizarGrupo(c.grupo);
    if (c.pontosPorUnidade == null) {
      aprovadosSemPontos += aprovados;
      continue;
    }
    final limite = c.limiteMaximoUnidades;
    final unidades = limite != null && aprovados > limite ? limite : aprovados;
    somaPorGrupo.update(grupo, (s) => s + unidades * c.pontosPorUnidade!,
        ifAbsent: () => unidades * c.pontosPorUnidade!);
    // Critérios sem grupo nunca têm teto: o teto é sempre de um grupo.
    if (grupo != null && c.tetoDoGrupo != null) {
      final atual = tetoPorGrupo[grupo];
      // Se o LLM repetir tetos diferentes no mesmo grupo, vale o menor.
      tetoPorGrupo[grupo] =
          atual == null || c.tetoDoGrupo! < atual ? c.tetoDoGrupo : atual;
    }
  }

  return PontuacaoEstimada(
    grupos: [
      for (final entrada in somaPorGrupo.entries)
        SubtotalGrupo(
          grupo: entrada.key,
          somaSemTeto: entrada.value,
          teto: tetoPorGrupo[entrada.key],
        ),
    ],
    aprovadosSemPontos: aprovadosSemPontos,
  );
}

String? _normalizarGrupo(String? grupo) {
  final g = grupo?.trim();
  return g == null || g.isEmpty ? null : g;
}
