import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/routing/app_shell.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/breakpoints.dart';
import '../providers/lattes_providers.dart';
import '../widgets/curriculo_list_view.dart';

/// Tela inicial do fluxo: seleção do XML (usa `file_picker`, funciona igual
/// em desktop e mobile) -> parser 100% local (sem LLM) -> currículo
/// estruturado, com a confirmação humana da ambiguidade de "vínculo em
/// andamento" (ver DECISOES.md). O currículo importado é persistido
/// (`CurriculoLocalStore`) — sobrevive a reload de aba, pré-requisito do
/// módulo de comprovantes. A navegação para as outras áreas fica no
/// `AppShell`.
class LattesImportPage extends ConsumerWidget {
  const LattesImportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(lattesImportControllerProvider);
    final compacto = MediaQuery.sizeOf(context).width <= Breakpoints.compactMax;
    void importar() => ref.read(lattesImportControllerProvider.notifier).importarArquivo();

    return Scaffold(
      // Em tela larga o título vai dentro do conteúdo, alinhado aos cartões
      // (a AppBar ficava colada na borda, longe do conteúdo centralizado).
      appBar: compacto
          ? AppBar(
              title: const Text('Meu currículo'),
              actions: const [MenuDaConta(), SizedBox(width: 8)],
            )
          : null,
      body: _corpo(context, estado, importar),
    );
  }

  Widget _corpo(BuildContext context, LattesImportState estado, VoidCallback importar) {
    if (estado.carregando) {
      return const Center(child: CircularProgressIndicator());
    }

    final curriculo = estado.curriculo;
    if (curriculo == null) {
      return _EstadoVazio(erro: estado.erro, onImportar: importar);
    }

    return CurriculoListView(curriculo: curriculo, onImportarOutro: importar, erro: estado.erro);
  }
}

class _EstadoVazio extends StatelessWidget {
  final String? erro;
  final VoidCallback onImportar;

  const _EstadoVazio({required this.erro, required this.onImportar});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConteudoLimitado(
        larguraMaxima: 560,
        child: Column(
          children: [
            const SizedBox(height: 32),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: cores.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(Icons.school_outlined, size: 36, color: cores.onPrimaryContainer),
            ),
            const SizedBox(height: 20),
            Text('Importe seu currículo Lattes',
                style: tema.textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'O app organiza sua formação, experiência e produção a partir do XML do Lattes. '
              'Tudo é lido aqui no seu navegador.',
              textAlign: TextAlign.center,
              style: tema.textTheme.bodyLarge?.copyWith(color: cores.onSurfaceVariant),
            ),
            if (erro != null) ...[
              const SizedBox(height: 20),
              _Aviso(texto: erro!, icone: Icons.error_outline, erro: true),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onImportar,
              icon: const Icon(Icons.upload_file),
              label: const Text('Selecionar XML do Lattes'),
            ),
            const SizedBox(height: 32),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Como baixar o XML', style: tema.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    for (final (i, passo) in const [
                      'Entre na Plataforma Lattes e abra o seu currículo.',
                      'No menu, escolha "Exportar" e o formato XML.',
                      'Descompacte o arquivo .zip, se vier compactado, e selecione o .xml aqui.',
                    ].indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: cores.secondaryContainer,
                              child: Text('${i + 1}',
                                  style: tema.textTheme.labelMedium
                                      ?.copyWith(color: cores.onSecondaryContainer)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(passo)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  final String texto;
  final IconData icone;
  final bool erro;

  const _Aviso({required this.texto, required this.icone, this.erro = false});

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final fundo = erro ? cores.errorContainer : cores.tertiaryContainer;
    final frente = erro ? cores.onErrorContainer : cores.onTertiaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, color: frente, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(texto, style: TextStyle(color: frente))),
        ],
      ),
    );
  }
}
