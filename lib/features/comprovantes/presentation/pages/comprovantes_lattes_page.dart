import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/platform/download/browser_download_web.dart';
import '../../../../core/routing/app_router.dart';
import '../../../cloud_sync/presentation/providers/comprovantes_sync_providers.dart';
import '../../domain/entities/categoria_entrada_lattes.dart';
import '../../domain/entities/comprovante_entrada.dart';
import '../../domain/entities/entrada_lattes_ref.dart';
import '../providers/comprovantes_providers.dart';

/// Módulo 2 redesenhado: cada entrada do currículo Lattes (Módulo 1) já
/// pede diretamente seu comprovante, sem LLM e sem tentar adivinhar vínculo
/// nenhum — o vínculo já é certo porque o botão de upload está do lado da
/// própria entrada (ver DECISOES.md). Seções e ordem dos itens seguem
/// exatamente a mesma ordem do XML do Lattes já usada em
/// `CurriculoListView` — nenhuma reordenação.
class ComprovantesLattesPage extends ConsumerStatefulWidget {
  const ComprovantesLattesPage({super.key});

  @override
  ConsumerState<ComprovantesLattesPage> createState() => _ComprovantesLattesPageState();
}

class _ComprovantesLattesPageState extends ConsumerState<ComprovantesLattesPage> {
  final _buscaController = TextEditingController();
  String _busca = '';

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(comprovantesControllerProvider);
    final estadoSync = ref.watch(comprovantesSyncControllerProvider);
    final temPendentes = estado.comprovantes.values.expand((l) => l).any(
          (c) => c.statusSincronizacao != StatusSincronizacaoComprovante.sincronizado,
        );

    return Scaffold(
      appBar: AppBar(
        // Área principal: a navegação do AppShell substitui o botão de voltar.
        automaticallyImplyLeading: false,
        title: const Text('Comprovantes'),
        actions: [
          // Ação principal da tela com rótulo, em vez de três ícones soltos.
          // "Importar XML" e "Montar dossiê" saíram daqui: ficam na navegação
          // principal (Currículo e Dossiê).
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              icon: estadoSync.sincronizando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text(temPendentes ? 'Enviar ao Drive' : 'Tudo no Drive'),
              onPressed: (!temPendentes || estadoSync.sincronizando)
                  ? null
                  : () => ref.read(comprovantesSyncControllerProvider.notifier).sincronizarTodos(),
            ),
          ),
        ],
      ),
      // Atalho opcional pra pastas com dezenas de certificados — o botão por
      // entrada continua sendo o caminho principal (ver DECISOES.md, "Anexar
      // vários comprovantes de uma vez").
      floatingActionButton: estado.entradas.isEmpty
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.library_add_outlined),
              label: const Text('Anexar vários'),
              tooltip: 'Escolher vários arquivos ou uma pasta e deixar a IA sugerir as entradas',
              onPressed: () => context.go(AppRoutes.comprovantesEmLote),
            ),
      body: Column(
        children: [
          if (estado.erro != null)
            MaterialBanner(
              content: Text(estado.erro!),
              leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
              actions: [
                TextButton(
                  onPressed: () =>
                      ref.read(comprovantesControllerProvider.notifier).limparErro(),
                  child: const Text('Fechar'),
                ),
              ],
            ),
          if (estadoSync.erro != null)
            MaterialBanner(
              content: Text(estadoSync.erro!),
              leading: const Icon(Icons.cloud_off_outlined),
              actions: [
                TextButton(
                  onPressed: () =>
                      ref.read(comprovantesSyncControllerProvider.notifier).limparErro(),
                  child: const Text('Fechar'),
                ),
              ],
            ),
          if (estado.entradas.isNotEmpty) _cabecalhoProgresso(context, estado),
          if (estadoSync.sincronizando && estadoSync.totalParaSincronizar > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Enviando ${estadoSync.enviados} de ${estadoSync.totalParaSincronizar} '
                    'arquivos para o Drive...',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          if (estado.entradas.isNotEmpty) _campoBusca(context),
          Expanded(
            child: estado.entradas.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nenhuma entrada encontrada no currículo importado.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                    children: [
                      for (final categoria in CategoriaEntradaLattes.values)
                        _secao(context, ref, estado, categoria),
                      _secaoOrfaos(context, ref, estado),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// Quantas entradas (de qualquer categoria) já têm pelo menos um
  /// comprovante anexado — usado tanto no cabeçalho geral quanto no título
  /// de cada seção, pra dar visibilidade de progresso num currículo que
  /// pode ter dezenas de entradas (ninguém preenche tudo numa sessão só).
  int _concluidas(ComprovantesState estado, Iterable<EntradaLattesRef> entradas) {
    return entradas.where((e) => estado.comprovantes[e.id]?.isNotEmpty ?? false).length;
  }

  Widget _cabecalhoProgresso(BuildContext context, ComprovantesState estado) {
    final total = estado.entradas.length;
    final concluidas = _concluidas(estado, estado.entradas);
    final fracao = total == 0 ? 0.0 : concluidas / total;

    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Text('${(fracao * 100).round()}%',
                  style: tema.textTheme.headlineSmall?.copyWith(color: tema.colorScheme.primary)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$concluidas de $total entradas do Lattes com comprovante',
                        style: tema.textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: fracao, minHeight: 8),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Caixa de busca por nome/instituição — currículos reais têm 30-40+
  /// entradas espalhadas por 8 categorias (achado de pesquisa de UX: listas
  /// longas pedem busca além de scroll/recolher, ver DECISOES.md). Por
  /// decisão do usuário, as 8 seções continuam SEMPRE visíveis mesmo
  /// buscando — só os itens dentro de cada uma são filtrados.
  Widget _campoBusca(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: TextField(
        controller: _buscaController,
        decoration: InputDecoration(
          hintText: 'Buscar por nome da entrada...',
          isDense: true,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _busca.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Limpar busca',
                  onPressed: () {
                    _buscaController.clear();
                    setState(() => _busca = '');
                  },
                ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onChanged: (valor) => setState(() => _busca = valor),
      ),
    );
  }

  bool _bateComABusca(EntradaLattesRef entrada) {
    if (_busca.isEmpty) return true;
    final alvo = '${entrada.titulo} ${entrada.subtitulo}'.toLowerCase();
    return alvo.contains(_busca.toLowerCase());
  }

  /// Seção recolhível (uma por categoria) — currículos grandes têm dezenas
  /// de entradas espalhadas por 8 categorias, ninguém consegue (nem
  /// precisa) ver tudo expandido ao mesmo tempo. Aberta por padrão porque é
  /// o comportamento que a tela já tinha antes disto existir; o usuário
  /// recolhe as seções que já terminou.
  Widget _secao(
    BuildContext context,
    WidgetRef ref,
    ComprovantesState estado,
    CategoriaEntradaLattes categoria,
  ) {
    final entradas = estado.entradas.where((e) => e.categoria == categoria).toList();
    if (entradas.isEmpty) return const SizedBox.shrink();

    final concluidas = _concluidas(estado, entradas);
    final entradasFiltradas = entradas.where(_bateComABusca).toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        title: Text(
          '${categoria.rotulo} (${entradas.length})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Text('$concluidas de ${entradas.length} com comprovante'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: [
          if (entradasFiltradas.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Nenhuma entrada desta categoria corresponde à busca.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (final entrada in entradasFiltradas) _linhaEntrada(context, ref, estado, entrada),
        ],
      ),
    );
  }

  /// Comprovantes cujo `entradaId` não bate com nenhuma entrada do currículo
  /// atual — acontece quando o Lattes é reimportado e um campo identificador
  /// de alguma entrada mudou (ver docstring de `gerarIdEntrada`, DECISOES.md).
  /// Fica visível em vez de simplesmente sumir, pra não perder o arquivo.
  Widget _secaoOrfaos(BuildContext context, WidgetRef ref, ComprovantesState estado) {
    final idsAtuais = estado.entradas.map((e) => e.id).toSet();
    final orfaos = estado.comprovantes.values
        .expand((lista) => lista)
        .where((c) => !idsAtuais.contains(c.entradaId))
        .toList();
    if (orfaos.isEmpty) return const SizedBox.shrink();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Comprovantes sem entrada correspondente (${orfaos.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'O Lattes foi reimportado e alguma dessas entradas mudou — o arquivo '
              'continua aqui, só não está mais ligado a nenhum item da lista acima.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final comprovante in orfaos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.help_outline),
                title: Text(comprovante.nomeArquivo),
                // Categoria gravada no momento do anexo — pra um órfão,
                // "desatualizada" é a palavra certa, não só "possivelmente
                // errada": achado em revisão de código, a divisão de
                // Formação acadêmica em técnico/graduação/pós lato/pós
                // stricto (ver DECISOES.md) já reclassificou o enum sem
                // reclassificar comprovantes antigos — um anexo de
                // Doutorado órfão de antes dessa migração mostraria
                // "Graduação" como se fosse fato. Qualificador deixa claro
                // que não é confiável, sem apagar a informação.
                subtitle: Text('Categoria (pode estar desatualizada): ${comprovante.categoria.rotulo}'),
                trailing: IconButton(
                  tooltip: 'Remover comprovante',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => ref
                      .read(comprovantesControllerProvider.notifier)
                      .remover(comprovante.entradaId, comprovante.id),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Status de sincronização de UM comprovante — nuvem cinza (ainda não
  /// enviado), spinner (enviando agora), nuvem com check verde (já está no
  /// Drive), nuvem com erro que, ao tocar, tenta de novo só esse arquivo.
  Widget _indicadorSincronizacao(
    BuildContext context,
    WidgetRef ref,
    ComprovanteEntrada anexo,
  ) {
    switch (anexo.statusSincronizacao) {
      case StatusSincronizacaoComprovante.sincronizando:
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      case StatusSincronizacaoComprovante.sincronizado:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(
            Icons.cloud_done_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
        );
      case StatusSincronizacaoComprovante.falha:
        return IconButton(
          iconSize: 18,
          visualDensity: VisualDensity.compact,
          tooltip:
              anexo.mensagemErroSincronizacao ?? 'Falha ao sincronizar — toque para tentar de novo',
          icon: Icon(Icons.cloud_off_outlined, color: Theme.of(context).colorScheme.error),
          onPressed: () =>
              ref.read(comprovantesSyncControllerProvider.notifier).retentarUm(anexo.id),
        );
      case StatusSincronizacaoComprovante.naoSincronizado:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(Icons.cloud_outlined, size: 18, color: Theme.of(context).hintColor),
        );
    }
  }

  Widget _linhaEntrada(
    BuildContext context,
    WidgetRef ref,
    ComprovantesState estado,
    EntradaLattesRef entrada,
  ) {
    final anexos = estado.comprovantes[entrada.id] ?? const [];
    final processando = estado.entradaProcessando == entrada.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              anexos.isEmpty ? Icons.upload_file_outlined : Icons.check_circle,
              color: anexos.isEmpty ? null : Theme.of(context).colorScheme.primary,
            ),
            title: Text(entrada.titulo),
            subtitle: entrada.subtitulo.isEmpty ? null : Text(entrada.subtitulo),
            trailing: processando
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    tooltip:
                        '${anexos.isEmpty ? 'Anexar comprovante' : 'Anexar mais um comprovante'} '
                        '— JPG, PNG, HEIC, WEBP ou PDF, até 15MB',
                    icon: const Icon(Icons.upload_outlined),
                    onPressed: () => ref
                        .read(comprovantesControllerProvider.notifier)
                        .selecionarEAnexar(entrada),
                  ),
          ),
          for (final anexo in anexos)
            Padding(
              padding: const EdgeInsets.only(left: 32, bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.description_outlined, size: 18, color: Theme.of(context).hintColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      anexo.nomeArquivo,
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _indicadorSincronizacao(context, ref, anexo),
                  IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Baixar',
                    icon: const Icon(Icons.download_outlined),
                    onPressed: () {
                      final bytes =
                          ref.read(comprovantesControllerProvider.notifier).lerBytes(anexo.id);
                      if (bytes != null) {
                        baixarArquivoWeb(bytes, anexo.nomeArquivo, mimeType: anexo.mimeType);
                      }
                    },
                  ),
                  IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Remover',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => ref
                        .read(comprovantesControllerProvider.notifier)
                        .remover(entrada.id, anexo.id),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
