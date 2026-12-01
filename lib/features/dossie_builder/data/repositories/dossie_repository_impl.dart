import 'package:fpdart/fpdart.dart' show Either, Left, Right;
import 'package:uuid/uuid.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/platform/task_runner/task_runner.dart';
import '../../../comprovantes/data/local/comprovante_local_store.dart';
import '../../../comprovantes/domain/entities/comprovante_entrada.dart';
import '../../../comprovantes/domain/entities/entrada_lattes_ref.dart';
import '../../../comprovantes/domain/entities/sugerir_entrada_por_nome.dart'
    show palavrasSignificativas;
import '../../domain/entities/criterio_pontuacao.dart';
import '../../domain/entities/dossie.dart';
import '../../domain/entities/edital.dart';
import '../../domain/entities/vinculo_aprovado.dart';
import '../../domain/entities/vinculo_sugerido_dossie.dart';
import '../../domain/repositories/dossie_repository.dart';
import '../../domain/usecases/decidir_estrategia_de_memoria.dart';
import '../datasources/llm_edital_datasource.dart';
import '../datasources/pdf_merge_datasource.dart';
import '../local/dossie_local_store.dart';

const _uuid = Uuid();

/// Implementação real do módulo 4.
///
/// `compilarDossieFinal` usa a estratégia de 3 níveis decidida pelo usuário
/// (ver DECISOES.md e `DecidirEstrategiaDeMemoria`), mas só a estratégia
/// `direta` está de fato implementada nesta rodada — `emPartes` depende de
/// mesclar PDFs intermediários já prontos, o que `PdfMergeDatasource` ainda
/// não faz (ver docstring da classe e DECISOES.md, "Mesclagem do dossiê");
/// nesse caso o método retorna uma [DossieFailure] clara em vez de tentar e
/// falhar de um jeito confuso.
class DossieRepositoryImpl implements DossieRepository {
  final LlmEditalDatasource _llmEditalDatasource;
  final PdfMergeDatasource _pdfMergeDatasource;
  final TaskRunner _taskRunner;
  final DecidirEstrategiaDeMemoria _decidirEstrategia;
  final DossieLocalStore _localStore;
  final ComprovanteLocalStore _comprovanteLocalStore;

  const DossieRepositoryImpl(
    this._llmEditalDatasource,
    this._pdfMergeDatasource,
    this._taskRunner,
    this._localStore,
    this._comprovanteLocalStore, [
    this._decidirEstrategia = const DecidirEstrategiaDeMemoria(),
  ]);

  @override
  Future<Either<Failure, Edital>> extrairCriterios({
    required String editalId,
    required String nomeArquivoOriginal,
    required List<int> editalPdfBytes,
  }) async {
    final Map<String, dynamic> json;
    final List<CriterioPontuacao> criterios;
    try {
      json = await _llmEditalDatasource.extrairCriterios(editalPdfBytes);
      // Coerção defensiva, não cast direto: o schema pedido ao LLM no
      // prompt não é imposto pela API — cada item de "criterios" que não
      // vier no formato esperado é simplesmente ignorado, em vez de um
      // `as Map`/`as String?` direto derrubar a extração inteira do edital
      // por causa de UM item malformado (achado da revisão de código).
      final criteriosBrutos = (json['criterios'] as List?) ?? const [];
      criterios = criteriosBrutos
          .whereType<Map>()
          .map((c) => CriterioPontuacao(
                id: _uuid.v4(),
                descricao: c['descricao']?.toString() ?? 'Critério sem descrição',
                pontosPorUnidade: _comoDoubleOpcional(c['pontosPorUnidade']),
                limiteMaximoUnidades: _comoInteiroOpcional(c['limiteMaximoUnidades']),
                grupo: _comoTextoOpcional(c['grupo']),
                tetoDoGrupo: _comoDoubleOpcional(c['pontuacaoMaximaDoGrupo']),
              ))
          .toList();
    } catch (e) {
      // StateError é como o datasource sinaliza um erro já explicado ao
      // usuário; o toString() dele poria "Bad state:" na frente da mensagem.
      final motivo = e is StateError ? e.message : '$e';
      return Left(DossieFailure('Falha ao interpretar o edital: $motivo'));
    }

    final edital = Edital(
      id: editalId,
      nomeArquivoOriginal: nomeArquivoOriginal,
      orgaoOuBanca: json['orgaoOuBanca']?.toString(),
      criterios: criterios,
    );

    await _localStore.salvarEdital(edital);
    return Right(edital);
  }

  String? _comoTextoOpcional(dynamic valor) {
    final texto = valor?.toString().trim();
    return texto == null || texto.isEmpty || texto == 'null' ? null : texto;
  }

  double? _comoDoubleOpcional(dynamic valor) {
    if (valor == null) return null;
    if (valor is num) return valor.toDouble();
    return double.tryParse(valor.toString().replaceAll(',', '.'));
  }

  int? _comoInteiroOpcional(dynamic valor) {
    if (valor == null) return null;
    if (valor is num) return valor.round();
    return int.tryParse(valor.toString().replaceAll(RegExp('[^0-9-]'), ''));
  }

  @override
  Future<Either<Failure, List<VinculoSugeridoDossie>>> sugerirVinculos({
    required Edital edital,
    required List<ComprovanteEntrada> comprovantesSincronizados,
    required List<EntradaLattesRef> entradas,
  }) async {
    final entradasPorId = {for (final e in entradas) e.id: e};
    final sugestoes = <VinculoSugeridoDossie>[];
    for (final comprovante in comprovantesSincronizados) {
      final sugestao = _melhorCriterioPara(
        comprovante,
        entradasPorId[comprovante.entradaId],
        edital.criterios,
      );
      if (sugestao != null) sugestoes.add(sugestao);
    }
    return Right(sugestoes);
  }

  /// Heurística pura de similaridade textual (sem LLM): compara o
  /// título/subtítulo da entrada do currículo ligada ao comprovante
  /// (`ComprovanteEntrada` em si não carrega texto descritivo nenhum — é só
  /// um arquivo anexado, ver DECISOES.md "Conectar o Módulo 4") contra a
  /// descrição de cada critério do edital, por sobreposição de palavras
  /// (Jaccard simplificado — interseção sobre o tamanho da descrição do
  /// critério). [entrada] nula (comprovante órfão — entrada removida numa
  /// reimportação do Lattes) cai no nome do arquivo em vez de ficar de fora
  /// do match. Decisão deliberada de NÃO chamar LLM aqui: o resultado é só
  /// uma sugestão inicial que o usuário sempre revisa no checklist — ver
  /// DECISOES.md.
  VinculoSugeridoDossie? _melhorCriterioPara(
    ComprovanteEntrada comprovante,
    EntradaLattesRef? entrada,
    List<CriterioPontuacao> criterios,
  ) {
    const limiarMinimoDeConfianca = 0.15;

    final textoComprovante = entrada == null
        ? comprovante.nomeArquivo.toLowerCase()
        : '${entrada.titulo} ${entrada.subtitulo}'.toLowerCase();
    final palavrasComprovante = _palavrasRelevantes(textoComprovante);
    if (palavrasComprovante.isEmpty) return null;

    CriterioPontuacao? melhorCriterio;
    double melhorPontuacao = 0;

    for (final criterio in criterios) {
      final palavrasCriterio = _palavrasRelevantes(criterio.descricao.toLowerCase());
      if (palavrasCriterio.isEmpty) continue;

      final intersecao = palavrasComprovante.intersection(palavrasCriterio).length;
      final pontuacao = intersecao / palavrasCriterio.length;
      if (pontuacao > melhorPontuacao) {
        melhorPontuacao = pontuacao;
        melhorCriterio = criterio;
      }
    }

    if (melhorCriterio == null || melhorPontuacao < limiarMinimoDeConfianca) return null;
    return VinculoSugeridoDossie(
      comprovanteId: comprovante.id,
      criterioId: melhorCriterio.id,
      confianca: melhorPontuacao.clamp(0, 1),
    );
  }

  /// Mesma normalização do anexo em lote (sem acento, sem palavras vazias).
  /// Não usar `\W+` aqui: sem `unicode: true`, letra acentuada vira separador
  /// e "magistério" casava com "Rio de Janeiro" pelo pedaço "rio".
  Set<String> _palavrasRelevantes(String texto) => palavrasSignificativas(texto);

  @override
  Future<Either<Failure, Dossie>> registrarDecisaoVinculo({
    required String dossieId,
    required VinculoAprovado decisao,
  }) async {
    final dossie = _localStore.buscarDossie(dossieId);
    if (dossie == null) {
      return Left(DossieFailure('Dossiê $dossieId não encontrado.'));
    }

    // Substitui uma decisão anterior para o mesmo par comprovante/critério
    // em vez de duplicar — o usuário pode mudar de ideia no checklist.
    final semDuplicata = dossie.vinculosRevisados
        .where((v) =>
            !(v.comprovanteId == decisao.comprovanteId && v.criterioId == decisao.criterioId))
        .toList();

    final atualizado = dossie.copyWith(vinculosRevisados: [...semDuplicata, decisao]);
    await _localStore.salvarDossie(atualizado);
    return Right(atualizado);
  }

  @override
  Future<Either<Failure, Dossie>> compilarDossieFinal(
    String dossieId, {
    required List<EntradaLattesRef> entradas,
  }) async {
    final dossie = _localStore.buscarDossie(dossieId);
    if (dossie == null) {
      return Left(DossieFailure('Dossiê $dossieId não encontrado.'));
    }

    final aprovados =
        dossie.vinculosRevisados.where((v) => v.decisao == DecisaoVinculo.aprovado).toList();
    if (aprovados.isEmpty) {
      return const Left(
        DossieFailure('Nenhum vínculo aprovado ainda — revise o checklist antes de compilar.'),
      );
    }

    await _localStore.salvarDossie(dossie.copyWith(status: StatusDossie.compilando));

    final entradasPorId = {for (final e in entradas) e.id: e};
    final arquivos = <ArquivoParaDossie>[];
    final titulos = <String>[];

    for (final vinculo in aprovados) {
      final comprovante = _comprovanteLocalStore.buscar(vinculo.comprovanteId);
      final bytes = _comprovanteLocalStore.lerBytes(vinculo.comprovanteId);
      if (comprovante == null || bytes == null) continue;

      arquivos.add(ArquivoParaDossie(bytes: bytes, mimeType: comprovante.mimeType));
      titulos.add(entradasPorId[comprovante.entradaId]?.titulo ?? comprovante.nomeArquivo);
    }

    if (arquivos.isEmpty) {
      await _localStore.salvarDossie(dossie.copyWith(status: StatusDossie.falhaCompilacao));
      return const Left(
        DossieFailure('Nenhum comprovante aprovado tem arquivo disponível localmente.'),
      );
    }

    final tamanhos = arquivos.map((a) => a.bytes.length).toList();
    final plano = _decidirEstrategia(
      tamanhosBytesPorPdf: tamanhos,
      estimatedSafeHeapBytes: _taskRunner.estimatedSafeHeapBytes,
      batchSizeBytesHint: _taskRunner.batchSizeBytesHint,
    );

    switch (plano.estrategia) {
      case EstrategiaMesclagemDossie.direta:
        return _compilarDireto(dossie, arquivos, titulos);
      case EstrategiaMesclagemDossie.emPartes:
        return _compilarEmPartes(dossie, arquivos, titulos, plano.tamanhosDosLotes);
      case EstrategiaMesclagemDossie.inviavelNoDispositivo:
        const mensagem = 'Pelo menos um certificado é grande demais para este dispositivo. '
            'Conclua a compilação num computador desktop.';
        await _localStore.salvarDossie(
          dossie.copyWith(
            status: StatusDossie.degradadoAguardandoDesktop,
            mensagemDegradacao: mensagem,
          ),
        );
        return Left(
          InsufficientDeviceMemoryFailure(
            mensagem,
            estimatedBytesNeeded: tamanhos.reduce((a, b) => a > b ? a : b),
            estimatedBytesAvailable: _taskRunner.estimatedSafeHeapBytes,
          ),
        );
    }
  }

  /// Dossiê grande demais para uma mesclagem só: mescla lote a lote (cada
  /// lote abre um comprovante por vez) e depois junta os intermediários com
  /// o sumário. O dossiê fica em `compilandoEmPartes` com o lote atual
  /// gravado, para a tela poder mostrar o progresso.
  Future<Either<Failure, Dossie>> _compilarEmPartes(
    Dossie dossie,
    List<ArquivoParaDossie> arquivos,
    List<String> titulos,
    List<int> tamanhosDosLotes,
  ) async {
    try {
      final lotes = <LoteMesclado>[];
      var inicio = 0;
      for (var i = 0; i < tamanhosDosLotes.length; i++) {
        await _localStore.salvarDossie(dossie.copyWith(
          status: StatusDossie.compilandoEmPartes,
          loteAtual: i + 1,
          totalDeLotes: tamanhosDosLotes.length,
        ));
        final fim = inicio + tamanhosDosLotes[i];
        lotes.add(await _pdfMergeDatasource.mesclarLote(arquivos.sublist(inicio, fim)));
        inicio = fim;
      }

      final pdfFinal = await _pdfMergeDatasource.mesclarIntermediariosComSumario(
        lotes: lotes,
        titulosParaSumario: titulos,
      );
      await _localStore.salvarPdfFinal(dossie.id, pdfFinal);

      final atualizado = dossie.copyWith(
        status: StatusDossie.compilado,
        caminhoPdfFinal: dossie.id,
        loteAtual: 0,
        totalDeLotes: 0,
        limparNotaCompilacao: true,
      );
      await _localStore.salvarDossie(atualizado);
      return Right(atualizado);
    } catch (e) {
      await _localStore.salvarDossie(dossie.copyWith(status: StatusDossie.falhaCompilacao));
      return Left(DossieFailure('Falha ao mesclar o dossiê em partes: $e'));
    }
  }

  Future<Either<Failure, Dossie>> _compilarDireto(
    Dossie dossie,
    List<ArquivoParaDossie> arquivos,
    List<String> titulos,
  ) async {
    try {
      final pdfFinal = await _pdfMergeDatasource.mesclarComSumario(
        arquivosEmOrdem: arquivos,
        titulosParaSumario: titulos,
      );
      await _localStore.salvarPdfFinal(dossie.id, pdfFinal);

      // `limparNotaCompilacao`: compilações anteriores a 2026-10-24 podiam
      // ter gravado aqui o aviso de "PDF de origem ficou de fora" — com a
      // mesclagem de PDF via Syncfusion, ninguém mais fica de fora, e a
      // nota antiga não pode ficar presa no dossiê.
      final atualizado = dossie.copyWith(
        status: StatusDossie.compilado,
        caminhoPdfFinal: dossie.id,
        limparNotaCompilacao: true,
      );
      await _localStore.salvarDossie(atualizado);
      return Right(atualizado);
    } catch (e) {
      await _localStore.salvarDossie(dossie.copyWith(status: StatusDossie.falhaCompilacao));
      return Left(DossieFailure('Falha ao mesclar o dossiê: $e'));
    }
  }
}
