import 'package:equatable/equatable.dart';

/// Um critério de pontuação da Prova de Títulos, conforme interpretado do
/// edital (ex.: "Doutorado: 10 pontos, máximo 1 título"). `pontosPorUnidade`
/// e `limiteMaximoUnidades` são nulos quando o LLM não conseguiu extrair um
/// valor numérico claro — nesse caso a UI exige preenchimento manual antes
/// de permitir a compilação do dossiê.
///
/// `grupo` e `tetoDoGrupo`: muitos editais limitam a soma de um GRUPO de
/// linhas (ex.: "Experiência profissional — máximo 20 pontos"), além do
/// limite de cada linha. O teto vem em PONTOS e é repetido em todos os
/// critérios do mesmo grupo; nulo quando o edital não define teto do grupo.
class CriterioPontuacao extends Equatable {
  final String id;
  final String descricao;
  final double? pontosPorUnidade;
  final int? limiteMaximoUnidades;
  final String? grupo;
  final double? tetoDoGrupo;

  const CriterioPontuacao({
    required this.id,
    required this.descricao,
    this.pontosPorUnidade,
    this.limiteMaximoUnidades,
    this.grupo,
    this.tetoDoGrupo,
  });

  @override
  List<Object?> get props =>
      [id, descricao, pontosPorUnidade, limiteMaximoUnidades, grupo, tetoDoGrupo];
}
