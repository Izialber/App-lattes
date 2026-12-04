import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/access_control/presentation/pages/admin_codigos_page.dart';
import '../../features/access_control/presentation/pages/codigo_pendente_page.dart';
import '../../features/certificate_capture/presentation/pages/certificate_capture_page.dart';
import '../../features/cloud_sync/presentation/pages/login_page.dart';
import '../../features/cloud_sync/presentation/pages/oauth_callback_page.dart';
import '../../features/cloud_sync/presentation/providers/auth_providers.dart';
import '../../features/comprovantes/presentation/pages/anexar_em_lote_page.dart';
import '../../features/comprovantes/presentation/pages/comprovantes_lattes_page.dart';
import '../../features/dossie_builder/presentation/pages/dossie_checklist_page.dart';
import '../../features/dossie_builder/presentation/pages/dossie_compile_page.dart';
import '../../features/dossie_builder/presentation/pages/dossie_new_page.dart';
import '../../features/lattes_parser/presentation/pages/lattes_import_page.dart';
import '../../features/llm_shared/presentation/pages/llm_settings_page.dart';
import 'app_shell.dart';

/// Rotas nomeadas via go_router. Usar rotas de URL real (não apenas troca de
/// widget em memória) é requisito indireto do projeto: o app precisa
/// "sobreviver a uma recarga no meio do fluxo sem perder trabalho do
/// usuário" — isso só é possível de forma robusta se a URL identificar em
/// qual etapa o usuário estava, permitindo à camada de apresentação
/// restaurar o estado persistido (Hive) correspondente àquela rota ao
/// montar a página novamente após o reload.
abstract class AppRoutes {
  static const login = '/login';
  static const importarLattes = '/importar-lattes';
  static const capturarCertificados = '/certificados';
  static const comprovantes = '/comprovantes';
  static const comprovantesEmLote = '/comprovantes/lote';
  static const configuracoesLlm = '/configuracoes/llm';
  static const dossieNovo = '/dossie/novo';
  static const dossieChecklist = '/dossie/:dossieId/checklist';
  static const dossieCompilar = '/dossie/:dossieId/compilar';

  /// Login Google concluído, mas o e-mail ainda não resgatou um código de
  /// convite — única rota alcançável nesse estado intermediário (ver
  /// [AuthPendenteCodigo], DECISOES.md).
  static const codigoPendente = '/login/codigo';

  /// Gestão de códigos de convite — gate próprio dentro da página (Firebase
  /// Auth, independente do `AuthController` do resto do app, ver
  /// DECISOES.md), não pelo `redirect` do router.
  static const adminCodigos = '/admin/codigos';

  // Rota especial: destino do redirect OAuth2 (Google/Microsoft). Não
  // renderiza UI própria — apenas processa `code`/`state` da query string via
  // `AuthController.tratarRetornoDeRedirect` e redireciona de volta para
  // dentro do app (ou para o login, em caso de falha) — ver
  // `OAuthCallbackPage`.
  static const oauthCallback = '/oauth/callback';
}

/// Notifica o go_router para reavaliar `redirect` sempre que o estado de
/// autenticação mudar — sem isso, uma mudança de [authControllerProvider]
/// (ex.: login concluído) não teria efeito até a próxima navegação manual.
class _AuthRouterRefresh extends ChangeNotifier {
  _AuthRouterRefresh(Ref ref) {
    ref.listen(authControllerProvider, (_, __) => notifyListeners());
  }
}

/// Rotas com gate PRÓPRIO, independente do `AuthState` geral do resto do
/// app — hoje só [AppRoutes.adminCodigos] (sessão Firebase Auth do admin,
/// ver `AdminCodigosPage`). Usada nos DOIS lugares do `redirect` abaixo que
/// checam `AuthState` (a checagem geral autenticado/não-autenticado E o
/// desvio de `AuthPendenteCodigo`) — um único predicado em vez de dois
/// checks hardcoded independentes. Achado em revisão de código: a versão
/// anterior já tinha causado um bug ao vivo (corrigiu um dos dois pontos,
/// esqueceu o outro — ver DECISOES.md); uma rota auto-gerenciada nova
/// repetiria o mesmo bug se precisasse lembrar de tocar em dois lugares.
bool _rotaComGateProprio(String location) => location == AppRoutes.adminCodigos;

/// Rotas que não exigem sessão ativa — o gate de autenticação nunca redireciona
/// para longe delas por conta própria (a navegação de saída delas é sempre
/// explícita: [LoginPage] ao logar, [OAuthCallbackPage] ao terminar de processar).
bool _rotaPublica(String location) =>
    location == AppRoutes.login ||
    location == AppRoutes.oauthCallback ||
    _rotaComGateProprio(location);

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRouterRefresh(ref);

  return GoRouter(
    initialLocation: AppRoutes.login,
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final indoParaRotaPublica = _rotaPublica(state.matchedLocation);

      return authState.when(
        loading: () => null,
        error: (_, __) => indoParaRotaPublica ? null : AppRoutes.login,
        data: (value) {
          // Login Google concluído, mas falta resgatar o código de convite
          // (ver DECISOES.md) — trava em /login/codigo até isso resolver,
          // antes mesmo da checagem geral de autenticado/não-autenticado.
          // Exceção: rotas com gate próprio (ver `_rotaComGateProprio`) —
          // sem essa exceção, uma sessão Google pendente de código
          // bloquearia o admin de entrar mesmo já autenticado como admin
          // via Firebase. Achado testando ao vivo.
          if (value is AuthPendenteCodigo && !_rotaComGateProprio(state.matchedLocation)) {
            return state.matchedLocation == AppRoutes.codigoPendente
                ? null
                : AppRoutes.codigoPendente;
          }
          final autenticado = value is AuthAuthenticated;
          if (!autenticado && !indoParaRotaPublica) return AppRoutes.login;
          if (autenticado &&
              (state.matchedLocation == AppRoutes.login ||
                  state.matchedLocation == AppRoutes.codigoPendente)) {
            return AppRoutes.importarLattes;
          }
          return null;
        },
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.oauthCallback,
        builder: (context, state) => const OAuthCallbackPage(),
      ),
      // Telas autenticadas dentro da moldura de navegação (ver AppShell).
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.importarLattes,
            builder: (context, state) => const LattesImportPage(),
          ),
          GoRoute(
            path: AppRoutes.capturarCertificados,
            builder: (context, state) => const CertificateCapturePage(),
          ),
          GoRoute(
            path: AppRoutes.comprovantes,
            builder: (context, state) => const ComprovantesLattesPage(),
          ),
          GoRoute(
            path: AppRoutes.comprovantesEmLote,
            builder: (context, state) => const AnexarEmLotePage(),
          ),
          GoRoute(
            path: AppRoutes.configuracoesLlm,
            builder: (context, state) => const LlmSettingsPage(),
          ),
          GoRoute(
            path: AppRoutes.dossieNovo,
            builder: (context, state) => const DossieNewPage(),
          ),
          GoRoute(
            path: AppRoutes.dossieChecklist,
            builder: (context, state) => DossieChecklistPage(
              dossieId: state.pathParameters['dossieId']!,
            ),
          ),
          GoRoute(
            path: AppRoutes.dossieCompilar,
            builder: (context, state) => DossieCompilePage(
              dossieId: state.pathParameters['dossieId']!,
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.codigoPendente,
        builder: (context, state) => const CodigoPendentePage(),
      ),
      GoRoute(
        path: AppRoutes.adminCodigos,
        builder: (context, state) => const AdminCodigosPage(),
      ),
    ],
  );
});
