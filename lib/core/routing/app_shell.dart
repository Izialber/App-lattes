import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cloud_sync/presentation/providers/auth_providers.dart';
import '../config/admin_config.dart';
import '../theme/app_theme.dart';
import '../utils/breakpoints.dart';
import 'app_router.dart';

class _Destino {
  final String rota;
  final String rotulo;
  final IconData icone;
  final IconData iconeSelecionado;

  /// Prefixos de rota que acendem este destino (ex.: /dossie/x/checklist).
  final List<String> prefixos;

  const _Destino(this.rota, this.rotulo, this.icone, this.iconeSelecionado, this.prefixos);
}

const _destinos = [
  _Destino(AppRoutes.importarLattes, 'Currículo', Icons.school_outlined, Icons.school,
      [AppRoutes.importarLattes]),
  _Destino(AppRoutes.comprovantes, 'Comprovantes', Icons.folder_copy_outlined, Icons.folder_copy,
      [AppRoutes.comprovantes, AppRoutes.capturarCertificados]),
  _Destino(AppRoutes.dossieNovo, 'Dossiê', Icons.description_outlined, Icons.description,
      ['/dossie']),
  _Destino(AppRoutes.configuracoesLlm, 'Ajustes', Icons.tune_outlined, Icons.tune,
      ['/configuracoes']),
];

/// Moldura das telas autenticadas: navegação lateral (tablet/desktop) ou
/// barra inferior (celular) com as quatro áreas do app. Antes, as áreas só
/// eram alcançáveis por ícones soltos na barra da tela do currículo.
class AppShell extends ConsumerWidget {
  final Widget child;
  const AppShell({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = GoRouterState.of(context).matchedLocation;
    final indice = _destinos.indexWhere((d) => d.prefixos.any(local.startsWith));
    final selecionado = indice < 0 ? null : indice;
    final compacto = MediaQuery.sizeOf(context).width <= Breakpoints.compactMax;

    void irPara(int i) => context.go(_destinos[i].rota);

    if (compacto) {
      return Scaffold(
        body: child,
        bottomNavigationBar: NavigationBar(
          selectedIndex: selecionado ?? 0,
          onDestinationSelected: irPara,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final d in _destinos)
              NavigationDestination(
                icon: Icon(d.icone),
                selectedIcon: Icon(d.iconeSelecionado),
                label: d.rotulo,
              ),
          ],
        ),
      );
    }

    final cores = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: selecionado,
            onDestinationSelected: irPara,
            minWidth: 88,
            groupAlignment: -0.85,
            leading: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Tooltip(
                message: 'Certificados Lattes',
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: cores.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.workspace_premium_outlined, color: cores.onPrimary),
                ),
              ),
            ),
            trailing: const Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: MenuDaConta(),
                ),
              ),
            ),
            destinations: [
              for (final d in _destinos)
                NavigationRailDestination(
                  icon: Icon(d.icone),
                  selectedIcon: Icon(d.iconeSelecionado),
                  label: Text(d.rotulo),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          // Cada tela fica numa coluna central de até 1200px: em monitor
          // largo, cartões e textos esticados de ponta a ponta ficavam soltos.
          Expanded(child: ConteudoLimitado(child: child)),
        ],
      ),
    );
  }
}

/// Conta do usuário: e-mail, painel de admin (só para o admin) e sair.
/// Fica no rodapé da navegação lateral e, no celular, na barra da tela do
/// currículo.
class MenuDaConta extends ConsumerWidget {
  const MenuDaConta({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider).valueOrNull;
    final email = auth is AuthAuthenticated ? auth.email : null;
    final ehAdmin = email?.toLowerCase() == AdminConfig.email;

    return PopupMenuButton<String>(
      tooltip: 'Conta',
      icon: const Icon(Icons.account_circle_outlined),
      onSelected: (acao) {
        if (acao == 'admin') context.go(AppRoutes.adminCodigos);
        if (acao == 'sair') ref.read(authControllerProvider.notifier).logout();
      },
      itemBuilder: (context) => [
        if (email != null)
          PopupMenuItem<String>(
            enabled: false,
            child: Text(email, style: Theme.of(context).textTheme.bodySmall),
          ),
        if (ehAdmin)
          const PopupMenuItem(
            value: 'admin',
            child: ListTile(
              leading: Icon(Icons.admin_panel_settings_outlined),
              title: Text('Códigos de convite'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        const PopupMenuItem(
          value: 'sair',
          child: ListTile(
            leading: Icon(Icons.logout),
            title: Text('Sair'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}
