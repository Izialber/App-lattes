import 'package:flutter_test/flutter_test.dart';

import 'package:certificados_lattes/features/dossie_builder/domain/entities/criterio_pontuacao.dart';
import 'package:certificados_lattes/features/dossie_builder/domain/entities/vinculo_aprovado.dart';
import 'package:certificados_lattes/features/dossie_builder/domain/usecases/calcular_pontuacao_estimada.dart';

List<VinculoAprovado> _aprovados(String criterioId, int n,
        {DecisaoVinculo decisao = DecisaoVinculo.aprovado}) =>
    [
      for (var i = 0; i < n; i++)
        VinculoAprovado(comprovanteId: '$criterioId-$i', criterioId: criterioId, decisao: decisao),
    ];

void main() {
  const doutorado = CriterioPontuacao(
    id: 'dout',
    descricao: 'Doutorado',
    pontosPorUnidade: 10,
    limiteMaximoUnidades: 1,
    grupo: 'Formação acadêmica',
  );
  const docencia = CriterioPontuacao(
    id: 'doc',
    descricao: 'Experiência docente (por ano)',
    pontosPorUnidade: 2,
    limiteMaximoUnidades: 10,
    grupo: 'Experiência profissional',
    tetoDoGrupo: 20,
  );
  const tecnica = CriterioPontuacao(
    id: 'tec',
    descricao: 'Experiência técnica (por ano)',
    pontosPorUnidade: 1,
    limiteMaximoUnidades: 10,
    grupo: 'Experiência profissional',
    tetoDoGrupo: 20,
  );

  test('sem aprovados: total zero e nenhum grupo', () {
    final p = calcularPontuacaoEstimada(const [doutorado, docencia], const []);
    expect(p.total, 0);
    expect(p.grupos, isEmpty);
  });

  test('limite de unidades por critério', () {
    final p = calcularPontuacaoEstimada(const [doutorado], _aprovados('dout', 3));
    expect(p.total, 10);
  });

  test('teto do grupo corta a soma das linhas do grupo', () {
    // 8 anos de docência (16) + 6 de técnica (6) = 22 → teto 20.
    final p = calcularPontuacaoEstimada(
      const [doutorado, docencia, tecnica],
      [..._aprovados('doc', 8), ..._aprovados('tec', 6), ..._aprovados('dout', 1)],
    );
    final experiencia = p.grupos.singleWhere((g) => g.grupo == 'Experiência profissional');
    expect(experiencia.somaSemTeto, 22);
    expect(experiencia.pontos, 20);
    expect(experiencia.atingiuTeto, isTrue);
    expect(p.total, 30);
  });

  test('abaixo do teto não corta nada', () {
    final p = calcularPontuacaoEstimada(const [docencia], _aprovados('doc', 3));
    expect(p.total, 6);
    expect(p.grupos.single.atingiuTeto, isFalse);
  });

  test('só aprovados contam; excluídos e alterados não', () {
    final p = calcularPontuacaoEstimada(const [docencia], [
      ..._aprovados('doc', 2),
      ..._aprovados('doc', 5, decisao: DecisaoVinculo.excluido),
    ]);
    expect(p.total, 4);
  });

  test('critério sem pontos é contado à parte e não soma', () {
    const semPontos = CriterioPontuacao(id: 'cap', descricao: 'Capacitação');
    final p = calcularPontuacaoEstimada(const [semPontos], _aprovados('cap', 2));
    expect(p.total, 0);
    expect(p.aprovadosSemPontos, 2);
  });

  test('critério sem grupo ignora teto e soma direto', () {
    const solto = CriterioPontuacao(id: 's', descricao: 'Solto', pontosPorUnidade: 5, tetoDoGrupo: 1);
    final p = calcularPontuacaoEstimada(const [solto], _aprovados('s', 2));
    expect(p.total, 10);
  });
}
