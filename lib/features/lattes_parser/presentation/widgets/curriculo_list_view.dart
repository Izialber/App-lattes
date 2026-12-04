import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/breakpoints.dart';
import '../../domain/entities/curriculo_lattes.dart';
import '../../domain/entities/curso.dart';
import '../../domain/entities/experiencia_profissional.dart';
import '../providers/lattes_providers.dart';

/// Exibe o currículo importado: cabeçalho com o perfil e os atalhos
/// principais, depois uma seção por tipo de entrada. Usa `LayoutBuilder`
/// para ir de 1 coluna (celular) a 2 colunas equilibradas pela altura
/// (tablet/desktop) — não é "o mesmo layout desktop encolhido" (ver
/// ARQUITETURA.md).
class CurriculoListView extends ConsumerWidget {
  final CurriculoLattes curriculo;
  final VoidCallback onImportarOutro;
  final String? erro;

  const CurriculoListView({
    super.key,
    required this.curriculo,
    required this.onImportarOutro,
    this.erro,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tamanho = screenSizeFor(constraints.maxWidth);
        final duasColunas = tamanho != ScreenSize.compact && constraints.maxWidth >= 840;

        // `curriculo.cursos` junta todo nível de formação num único campo —
        // achado ao vivo em duas rodadas: primeiro formação complementar
        // misturada com a acadêmica, depois pedido do usuário pra também
        // discriminar dentro da acadêmica (técnico/graduação/pós lato/pós
        // stricto sensu são coisas diferentes pra uma Prova de Títulos). Ver
        // `mapear_entradas_lattes.dart` (mesma separação usada lá).
        final gruposDeFormacao = {
          'Técnico': curriculo.cursos.where((c) => c.nivel == NivelCurso.tecnico).toList(),
          'Graduação': curriculo.cursos.where((c) => c.nivel == NivelCurso.graduacao).toList(),
          'Pós-graduação lato sensu':
              curriculo.cursos.where((c) => c.nivel == NivelCurso.especializacao).toList(),
          'Pós-graduação stricto sensu': curriculo.cursos
              .where((c) => [NivelCurso.mestrado, NivelCurso.doutorado, NivelCurso.posDoutorado]
                  .contains(c.nivel))
              .toList(),
          'Formação complementar': curriculo.cursos
              .where((c) => [NivelCurso.cursoCurta, NivelCurso.outro].contains(c.nivel))
              .toList(),
        };

        final secoes = <_Secao>[
          for (final grupo in gruposDeFormacao.entries)
            // "Graduação" sempre aparece (mesmo vazia), mesmo comportamento
            // que a antiga seção única "Formação acadêmica" já tinha; os
            // demais níveis só aparecem quando há pelo menos uma entrada —
            // nem todo currículo tem técnico ou pós, por exemplo.
            if (grupo.key == 'Graduação' || grupo.value.isNotEmpty)
              _secaoLista(
                context,
                icone: _iconeDaFormacao(grupo.key),
                titulo: grupo.key,
                quantidade: grupo.value.length,
                itens: grupo.value
                    .map((c) => _ItemTile(
                          titulo: c.nomeCurso,
                          subtitulo: [
                            if (c.instituicao != null) c.instituicao!,
                            if (c.anoInicio != null || c.anoConclusao != null)
                              '${c.anoInicio ?? '?'}–${c.anoConclusao ?? 'atual'}',
                            if (c.cargaHorariaHoras != null) '${c.cargaHorariaHoras}h',
                          ].join(' · '),
                        ))
                    .toList(),
              ),
          _secaoExperiencias(context, ref),
          _secaoLista(
            context,
            icone: Icons.menu_book_outlined,
            titulo: 'Produção bibliográfica',
            quantidade: curriculo.publicacoes.length,
            itens: curriculo.publicacoes
                .map((p) => _ItemTile(
                      titulo: p.titulo,
                      subtitulo: [
                        if (p.nomeVeiculo != null) p.nomeVeiculo!,
                        if (p.ano != null) '${p.ano}',
                      ].join(' · '),
                    ))
                .toList(),
          ),
          if (curriculo.orientacoes.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.supervisor_account_outlined,
              titulo: 'Orientações',
              quantidade: curriculo.orientacoes.length,
              itens: curriculo.orientacoes
                  .map((o) => _ItemTile(
                        titulo: o.tituloTrabalho,
                        subtitulo: [
                          if (o.nomeOrientado != null) 'Orientado(a): ${o.nomeOrientado}',
                          o.situacao.name,
                        ].join(' · '),
                      ))
                  .toList(),
            ),
          if (curriculo.producoesTecnicas.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.build_outlined,
              titulo: 'Produção técnica',
              quantidade: curriculo.producoesTecnicas.length,
              itens: curriculo.producoesTecnicas
                  .map((p) => _ItemTile(
                        titulo: p.titulo,
                        subtitulo: [
                          if (p.finalidadeOuNatureza != null) p.finalidadeOuNatureza!,
                          if (p.ano != null) '${p.ano}',
                        ].join(' · '),
                      ))
                  .toList(),
            ),
          if (curriculo.participacoesEventos.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.event_outlined,
              titulo: 'Participação em eventos',
              quantidade: curriculo.participacoesEventos.length,
              itens: curriculo.participacoesEventos
                  .map((p) => _ItemTile(
                        titulo: p.titulo,
                        subtitulo: [
                          if (p.nomeEvento != null && p.nomeEvento != p.titulo) p.nomeEvento!,
                          if (p.ano != null) '${p.ano}',
                        ].join(' · '),
                      ))
                  .toList(),
            ),
          if (curriculo.projetos.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.science_outlined,
              titulo: 'Projetos de pesquisa',
              quantidade: curriculo.projetos.length,
              itens: curriculo.projetos
                  .map((p) => _ItemTile(
                        titulo: p.nome,
                        subtitulo: [
                          if (p.situacao != null) p.situacao!,
                          if (p.anoInicio != null || p.anoFim != null)
                            '${p.anoInicio ?? '?'}–${p.anoFim ?? 'atual'}',
                        ].join(' · '),
                      ))
                  .toList(),
            ),
          if (curriculo.areasDeAtuacao.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.category_outlined,
              titulo: 'Áreas de atuação',
              quantidade: curriculo.areasDeAtuacao.length,
              itens: curriculo.areasDeAtuacao
                  .map((area) => _ItemTile(titulo: area, subtitulo: ''))
                  .toList(),
            ),
          if (curriculo.idiomas.isNotEmpty)
            _secaoLista(
              context,
              icone: Icons.translate,
              titulo: 'Idiomas',
              quantidade: curriculo.idiomas.length,
              itens: curriculo.idiomas
                  .map((idioma) => _ItemTile(
                        titulo: idioma.descricao,
                        subtitulo: [
                          if (idioma.proficienciaLeitura != null) 'Leitura: ${idioma.proficienciaLeitura}',
                          if (idioma.proficienciaFala != null) 'Fala: ${idioma.proficienciaFala}',
                        ].join(' · '),
                      ))
                  .toList(),
            ),
        ];

        final topo = <Widget>[
          if (duasColunas) ...[
            Text('Meu currículo', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
          ],
          _CabecalhoPerfil(curriculo: curriculo, onImportarOutro: onImportarOutro),
          if (erro != null) ...[
            const SizedBox(height: 16),
            _faixa(context, erro!, Icons.error_outline, erro: true),
          ],
          if (curriculo.temVinculosPendentesDeConfirmacao) ...[
            const SizedBox(height: 16),
            _faixa(
              context,
              'Alguns vínculos profissionais não têm data de término no XML do Lattes. '
              'Confirme em "Experiência profissional" se ainda estão ativos antes de usá-los '
              'em um dossiê.',
              Icons.info_outline,
            ),
          ],
          const SizedBox(height: 24),
        ];

        final padding = EdgeInsets.symmetric(
          horizontal: duasColunas ? 32 : 16,
          vertical: duasColunas ? 24 : 16,
        );

        if (!duasColunas) {
          return ListView(
            padding: padding,
            children: [
              ...topo,
              for (final secao in secoes) ...[secao, const SizedBox(height: 16)],
            ],
          );
        }

        // 2 colunas equilibradas pela altura estimada (nº de itens), em vez
        // de alternar seção sim/seção não — isso deixava uma coluna bem mais
        // comprida que a outra.
        final coluna1 = <Widget>[];
        final coluna2 = <Widget>[];
        var peso1 = 0, peso2 = 0;
        for (final secao in secoes) {
          final peso = secao.peso;
          if (peso1 <= peso2) {
            coluna1..add(secao)..add(const SizedBox(height: 20));
            peso1 += peso;
          } else {
            coluna2..add(secao)..add(const SizedBox(height: 20));
            peso2 += peso;
          }
        }
        return SingleChildScrollView(
          padding: padding,
          child: ConteudoLimitado(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...topo,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch, children: coluna1),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch, children: coluna2),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  IconData _iconeDaFormacao(String grupo) => switch (grupo) {
        'Técnico' => Icons.engineering_outlined,
        'Graduação' => Icons.school_outlined,
        'Formação complementar' => Icons.workspace_premium_outlined,
        _ => Icons.history_edu_outlined,
      };

  Widget _faixa(BuildContext context, String texto, IconData icone, {bool erro = false}) {
    final cores = Theme.of(context).colorScheme;
    final fundo = erro ? cores.errorContainer : cores.tertiaryContainer;
    final frente = erro ? cores.onErrorContainer : cores.onTertiaryContainer;
    return Container(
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

  _Secao _secaoExperiencias(BuildContext context, WidgetRef ref) {
    final experiencias = curriculo.experienciasProfissionais;
    return _Secao(
      icone: Icons.work_outline,
      titulo: 'Experiência profissional',
      quantidade: experiencias.length,
      filhos: [for (final e in experiencias) _ExperienciaTile(experiencia: e, ref: ref)],
    );
  }

  _Secao _secaoLista(
    BuildContext context, {
    required IconData icone,
    required String titulo,
    required int quantidade,
    required List<_ItemTile> itens,
  }) {
    return _Secao(icone: icone, titulo: titulo, quantidade: quantidade, filhos: itens);
  }
}

/// Cabeçalho do currículo: iniciais, nome, dados de citação, números-resumo
/// e os atalhos para os próximos passos (comprovantes e dossiê).
class _CabecalhoPerfil extends StatelessWidget {
  final CurriculoLattes curriculo;
  final VoidCallback onImportarOutro;

  const _CabecalhoPerfil({required this.curriculo, required this.onImportarOutro});

  String get _iniciais {
    final partes = curriculo.nomeCompleto.trim().split(RegExp(r'\s+'));
    if (partes.isEmpty || partes.first.isEmpty) return '?';
    final primeira = partes.first[0];
    final ultima = partes.length > 1 ? partes.last[0] : '';
    return (primeira + ultima).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final compacto = MediaQuery.sizeOf(context).width <= Breakpoints.compactMax;

    final numeros = [
      ('Formações', curriculo.cursos.length),
      ('Experiências', curriculo.experienciasProfissionais.length),
      ('Publicações', curriculo.publicacoes.length),
      ('Eventos', curriculo.participacoesEventos.length),
    ];

    final identidade = Row(
      children: [
        CircleAvatar(
          radius: compacto ? 26 : 32,
          backgroundColor: cores.primary,
          child: Text(
            _iniciais,
            style: tema.textTheme.titleLarge?.copyWith(color: cores.onPrimary),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(curriculo.nomeCompleto,
                  style: compacto ? tema.textTheme.titleLarge : tema.textTheme.headlineSmall),
              const SizedBox(height: 2),
              if (curriculo.nomeEmCitacoesBibliograficas != null)
                Text('Citações: ${curriculo.nomeEmCitacoesBibliograficas}',
                    style: tema.textTheme.bodyMedium?.copyWith(color: cores.onSurfaceVariant)),
              if (curriculo.dataAtualizacaoCv != null)
                Text(
                  'Lattes atualizado em '
                  '${DateFormat('dd/MM/yyyy').format(curriculo.dataAtualizacaoCv!)}',
                  style: tema.textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ],
    );

    final acoes = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: () => context.go(AppRoutes.comprovantes),
          icon: const Icon(Icons.folder_copy_outlined, size: 18),
          label: const Text('Anexar comprovantes'),
        ),
        OutlinedButton.icon(
          onPressed: () => context.go(AppRoutes.dossieNovo),
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('Montar dossiê'),
        ),
        TextButton.icon(
          onPressed: onImportarOutro,
          icon: const Icon(Icons.upload_file, size: 18),
          label: const Text('Importar outro XML'),
        ),
      ],
    );

    return Card(
      child: Padding(
        padding: EdgeInsets.all(compacto ? 16 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            identidade,
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (rotulo, valor) in numeros)
                  Container(
                    constraints: const BoxConstraints(minWidth: 120),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: cores.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$valor',
                            style: tema.textTheme.headlineSmall?.copyWith(color: cores.primary)),
                        Text(rotulo, style: tema.textTheme.bodySmall),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            acoes,
          ],
        ),
      ),
    );
  }
}

/// Um cartão de seção: ícone, título, contador e itens separados por linha.
class _Secao extends StatelessWidget {
  final IconData icone;
  final String titulo;
  final int quantidade;
  final List<Widget> filhos;

  const _Secao({
    required this.icone,
    required this.titulo,
    required this.quantidade,
    required this.filhos,
  });

  /// Altura estimada, usada para equilibrar as duas colunas.
  int get peso => 2 + filhos.length;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
            child: Row(
              children: [
                Icon(icone, size: 20, color: cores.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(titulo, style: tema.textTheme.titleMedium)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: cores.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('$quantidade',
                      style: tema.textTheme.labelMedium
                          ?.copyWith(color: cores.onSecondaryContainer)),
                ),
              ],
            ),
          ),
          const Divider(),
          if (filhos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Nada encontrado nesta seção do currículo.',
                  style: tema.textTheme.bodySmall),
            )
          else
            for (var i = 0; i < filhos.length; i++) ...[
              if (i > 0) const Divider(indent: 20, endIndent: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: filhos[i],
              ),
            ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  final String titulo;
  final String subtitulo;

  const _ItemTile({required this.titulo, required this.subtitulo});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
          if (subtitulo.isNotEmpty) const SizedBox(height: 2),
          if (subtitulo.isNotEmpty)
            Text(subtitulo, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Uma experiência profissional, com os botões de confirmação de "ainda
/// ativo?" quando ambígua. Alvos de toque >=48dp mesmo aqui (requisito de
/// UI usável com o polegar, ver ARQUITETURA.md/RISCOS.md).
class _ExperienciaTile extends StatelessWidget {
  final ExperienciaProfissional experiencia;
  final WidgetRef ref;

  const _ExperienciaTile({required this.experiencia, required this.ref});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(experiencia.instituicao,
                    style: Theme.of(context)
                        .textTheme
                        .bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w500)),
              ),
              if (!experiencia.precisaConfirmacaoVinculoAtual)
                _PilulaStatus(ativo: experiencia.vinculoAtual),
            ],
          ),
          if (experiencia.cargo != null)
            Text(experiencia.cargo!, style: Theme.of(context).textTheme.bodySmall),
          if (experiencia.precisaConfirmacaoVinculoAtual)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Este vínculo ainda está ativo?'),
                  SizedBox(
                    height: Breakpoints.minTouchTarget,
                    child: FilledButton(
                      onPressed: () => ref
                          .read(lattesImportControllerProvider.notifier)
                          .confirmarVinculo(experiencia, aindaAtivo: true),
                      child: const Text('Sim'),
                    ),
                  ),
                  SizedBox(
                    height: Breakpoints.minTouchTarget,
                    child: OutlinedButton(
                      onPressed: () => ref
                          .read(lattesImportControllerProvider.notifier)
                          .confirmarVinculo(experiencia, aindaAtivo: false),
                      child: const Text('Não'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PilulaStatus extends StatelessWidget {
  final bool ativo;
  const _PilulaStatus({required this.ativo});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 8, top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ativo ? cores.primaryContainer : cores.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        ativo ? 'Ativo' : 'Encerrado',
        style: tema.textTheme.labelSmall?.copyWith(
          color: ativo ? cores.onPrimaryContainer : cores.onSurfaceVariant,
        ),
      ),
    );
  }
}
