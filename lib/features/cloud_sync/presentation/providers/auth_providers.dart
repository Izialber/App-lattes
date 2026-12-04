import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/firebase_config.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/platform/secure_storage/secure_storage_service.dart';
import '../../../access_control/presentation/providers/codigo_acesso_providers.dart';
import '../../data/datasources/oauth_pkce_datasource.dart';
import '../../../../core/platform/retorno_pos_login.dart';
import '../../data/datasources/orcid_oidc_datasource.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../../data/repositories/orcid_auth_repository_impl.dart';
import '../../domain/entities/cloud_provider.dart';
import '../../domain/entities/orcid_identidade.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/repositories/orcid_auth_repository.dart';

/// Como o usuário "entrou" no app. Login por email/senha (Firebase) e por
/// ORCID são vias de acesso INDEPENDENTES de conectar um provedor de nuvem —
/// quem entra assim conecta o Google Drive à parte ("Conectar Google
/// Drive", no menu da conta), diferente de quem já loga com Google (onde as
/// duas coisas são a mesma conta). Ver DECISOES.md.
enum MetodoLogin { google, microsoft, email, orcid }

/// Estado de autenticação do app. Não existe conta própria do app com
/// backend compartilhado (ver DECISOES.md) — cada método de login é
/// independente: Google/Microsoft (OAuth PKCE, sem servidor), ORCID (OIDC
/// implícito, sem servidor) ou email/senha (Firebase Authentication, que
/// cuida de hash de senha/recuperação, mas não guarda nenhum arquivo do
/// usuário).
sealed class AuthState {
  const AuthState();
}

class AuthAuthenticated extends AuthState {
  final MetodoLogin metodo;
  final CloudProvider? cloudProvider;
  final String? email;

  /// Só no login ORCID.
  final String? orcidId;
  final String? nome;

  /// Conta Google com o Drive conectado: no login Google é a própria
  /// [email]; no login por e-mail/ORCID, a conta conectada à parte (ou
  /// `null` se ainda não conectou).
  final String? emailDrive;

  const AuthAuthenticated({
    required this.metodo,
    this.cloudProvider,
    this.email,
    this.orcidId,
    this.nome,
    this.emailDrive,
  });

  /// Como mostrar a conta no menu.
  String get rotuloConta {
    if (email != null) return email!;
    if (orcidId != null) return nome == null ? 'ORCID $orcidId' : '$nome · ORCID $orcidId';
    return 'Conta';
  }
}

class AuthUnauthenticated extends AuthState {
  final String? erro;
  const AuthUnauthenticated({this.erro});
}

/// Login concluído (Google ou ORCID), mas esta conta ainda não resgatou um
/// código de convite — ver DECISOES.md, "Códigos de convite". Estado
/// intermediário: `/login/codigo` é a única tela alcançável enquanto isto
/// for verdade (ver `app_router.dart`).
class AuthPendenteCodigo extends AuthState {
  final MetodoLogin metodo;

  /// Chave da trava de convite: o e-mail (Google) ou `orcid:<iD>` (ORCID).
  final String identificador;

  /// Como mostrar a conta na tela do código.
  final String rotulo;

  /// Só no login ORCID — para montar o estado autenticado depois do resgate.
  final OrcidIdentidade? orcid;

  const AuthPendenteCodigo({
    required this.metodo,
    required this.identificador,
    required this.rotulo,
    this.orcid,
  });
}

final oauthPkceDatasourceProvider = Provider((ref) => OauthPkceDatasource());

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepositoryImpl(
    ref.watch(oauthPkceDatasourceProvider),
    ref.watch(secureStorageServiceProvider),
  );
});

final orcidOidcDatasourceProvider = Provider((ref) => OrcidOidcDatasource());

final orcidAuthRepositoryProvider = Provider<OrcidAuthRepository>((ref) {
  return OrcidAuthRepositoryImpl(
    ref.watch(orcidOidcDatasourceProvider),
    ref.watch(secureStorageServiceProvider),
  );
});

/// Único provedor de NUVEM suportado por enquanto (decisão do usuário:
/// Google primeiro, Microsoft fica para depois — ver DECISOES.md). Não
/// confundir com o login por email/senha, que não depende disto.
const _providerPrincipal = CloudProvider.googleDrive;

/// Traduz uma [FirebaseAuthException] para uma mensagem em português que faz
/// sentido para quem está tentando entrar/criar conta — os códigos do
/// Firebase não devem vazar para a UI.
String _mensagemErroFirebase(FirebaseAuthException e) {
  switch (e.code) {
    case 'invalid-email':
      return 'E-mail inválido.';
    case 'user-disabled':
      return 'Esta conta foi desativada.';
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
      return 'E-mail ou senha incorretos.';
    case 'email-already-in-use':
      return 'Já existe uma conta com este e-mail. Tente entrar em vez de criar uma nova.';
    case 'weak-password':
      return 'Senha muito fraca — use pelo menos 6 caracteres.';
    case 'too-many-requests':
      return 'Muitas tentativas seguidas. Aguarde um pouco antes de tentar de novo.';
    default:
      return 'Não foi possível completar: ${e.message ?? e.code}';
  }
}

class AuthController extends AsyncNotifier<AuthState> {
  @override
  Future<AuthState> build() async {
    if (FirebaseConfig.isConfigured) {
      final firebaseUser = await FirebaseAuth.instance.authStateChanges().first;

      // Continua escutando depois do primeiro evento para refletir
      // login/logout feitos em outra aba sem precisar de F5. Só reage aqui
      // quando o método atual é 'email' (Google e ORCID são controlados
      // pelos próprios fluxos de redirect, não pelo Firebase).
      final subscription = FirebaseAuth.instance.authStateChanges().skip(1).listen((user) async {
        final atual = state.valueOrNull;
        if (user != null) {
          state = AsyncData(await _estadoEmail(user));
        } else if (atual is AuthAuthenticated && atual.metodo == MetodoLogin.email) {
          state = const AsyncData(AuthUnauthenticated());
        }
      });
      ref.onDispose(subscription.cancel);

      if (firebaseUser != null) {
        return _estadoEmail(firebaseUser);
      }
    }
    return _resolverEstadoSemFirebase();
  }

  /// Ordem de precedência das sessões guardadas: e-mail/senha (Firebase),
  /// depois ORCID, depois Google. Tokens do Google guardados junto de uma
  /// sessão e-mail/ORCID são só a conexão do Drive, não um login Google —
  /// por isso o Google vem por último.
  Future<AuthState> _resolverEstado() async {
    final usuario = FirebaseConfig.isConfigured ? FirebaseAuth.instance.currentUser : null;
    if (usuario != null) return _estadoEmail(usuario);
    return _resolverEstadoSemFirebase();
  }

  Future<AuthState> _resolverEstadoSemFirebase() async {
    final orcid = await ref.read(orcidAuthRepositoryProvider).sessaoSalva();
    if (orcid != null) return _resolverEstadoOrcid(orcid);

    final resultado = await ref.read(authRepositoryProvider).obterTokenValido(_providerPrincipal);
    if (resultado.isLeft()) {
      return const AuthUnauthenticated();
    }
    return _resolverEstadoGoogle();
  }

  Future<AuthState> _estadoEmail(User usuario) async => AuthAuthenticated(
        metodo: MetodoLogin.email,
        email: usuario.email,
        emailDrive: await _emailDriveConectado(),
      );

  /// E-mail da conta Google com Drive conectado, ou `null`.
  Future<String?> _emailDriveConectado() async {
    final token = await ref.read(authRepositoryProvider).obterTokenValido(_providerPrincipal);
    if (token.isLeft()) return null;
    return ref.read(secureStorageServiceProvider).read(key: SecureStorageKeys.googleEmail);
  }

  /// Token de Drive válido confirmado — falta só checar o gate de código de
  /// convite (ver DECISOES.md). `googleEmail` é escrito por
  /// `AuthRepositoryImpl.tratarRetornoRedirect` no momento do login; se
  /// ainda não existir (sessão de antes desta feature existir), força um
  /// novo login em vez de assumir acesso liberado.
  Future<AuthState> _resolverEstadoGoogle() async {
    final email = await ref.read(secureStorageServiceProvider).read(key: SecureStorageKeys.googleEmail);
    if (email == null) {
      return const AuthUnauthenticated();
    }

    final autorizado = await ref.read(codigoAcessoRepositoryProvider).emailAutorizado(email);
    return autorizado.match(
      (falha) => AuthUnauthenticated(erro: falha.message),
      (jaAutorizado) => jaAutorizado
          ? AuthAuthenticated(
              metodo: MetodoLogin.google,
              cloudProvider: _providerPrincipal,
              email: email,
              emailDrive: email,
            )
          : AuthPendenteCodigo(metodo: MetodoLogin.google, identificador: email, rotulo: email),
    );
  }

  /// Mesma trava de convite do Google, chaveada pelo ORCID iD
  /// (`orcid:<iD>`), porque o ORCID não devolve e-mail — ver DECISOES.md,
  /// "Login com ORCID".
  Future<AuthState> _resolverEstadoOrcid(OrcidIdentidade orcid) async {
    final autorizado =
        await ref.read(codigoAcessoRepositoryProvider).emailAutorizado(orcid.identificadorConvite);
    final falha = autorizado.getLeft().toNullable();
    if (falha != null) return AuthUnauthenticated(erro: falha.message);
    if (autorizado.getRight().toNullable() != true) {
      return AuthPendenteCodigo(
        metodo: MetodoLogin.orcid,
        identificador: orcid.identificadorConvite,
        rotulo: orcid.nome == null ? 'ORCID ${orcid.orcidId}' : '${orcid.nome} (ORCID ${orcid.orcidId})',
        orcid: orcid,
      );
    }
    return _estadoOrcidAutorizado(orcid);
  }

  Future<AuthAuthenticated> _estadoOrcidAutorizado(OrcidIdentidade orcid) async => AuthAuthenticated(
        metodo: MetodoLogin.orcid,
        orcidId: orcid.orcidId,
        nome: orcid.nome,
        emailDrive: await _emailDriveConectado(),
      );

  /// Um login novo não herda o Drive de uma sessão anterior (de outra
  /// pessoa, talvez) que ficou guardada neste navegador.
  Future<void> _esquecerDriveAnterior() => ref.read(authRepositoryProvider).logout(_providerPrincipal);

  /// Redireciona a aba inteira para o provedor OAuth. Não há "depois" a
  /// tratar aqui além de um erro imediato (ex.: provedor não configurado):
  /// em caso de sucesso, a página literalmente navega para fora do app.
  Future<void> loginComGoogle() async {
    final repositorio = ref.read(authRepositoryProvider);
    final resultado = await repositorio.iniciarLogin(_providerPrincipal);
    resultado.match(
      (falha) => state = AsyncData(AuthUnauthenticated(erro: falha.message)),
      (_) {},
    );
  }

  /// Mesmo esquema de [loginComGoogle], indo para o ORCID.
  Future<void> loginComOrcid() async {
    await _esquecerDriveAnterior();
    final resultado = await ref.read(orcidAuthRepositoryProvider).iniciarLogin();
    resultado.match(
      (falha) => state = AsyncData(AuthUnauthenticated(erro: falha.message)),
      (_) {},
    );
  }

  /// Conecta o Google Drive a uma sessão de e-mail/ORCID SEM trocar o login
  /// do app: os tokens do Google são guardados e, na volta, a precedência de
  /// [_resolverEstado] mantém a sessão original. Não passa pela trava de
  /// convite (a pessoa já passou por ela ao entrar). [voltarPara] é a rota
  /// onde a pessoa estava. Retorna mensagem de erro ou `null`.
  Future<String?> conectarGoogleDrive({String? voltarPara}) async {
    if (voltarPara != null) guardarRetornoPosLogin(voltarPara);
    final resultado = await ref.read(authRepositoryProvider).iniciarLogin(_providerPrincipal);
    return resultado.match((falha) => falha.message, (_) => null);
  }

  /// Desconecta só o Drive, mantendo o login por e-mail/ORCID.
  Future<void> desconectarGoogleDrive() async {
    final atual = state.valueOrNull;
    if (atual is! AuthAuthenticated || atual.metodo == MetodoLogin.google) return;
    await _esquecerDriveAnterior();
    state = AsyncData(await _resolverEstado());
  }

  /// Chamado pela página de callback (`/oauth/callback`) ao montar — serve
  /// tanto à volta do Google quanto à do ORCID. Retorna uma mensagem quando
  /// a conexão do Drive (a partir de uma sessão e-mail/ORCID) falhou sem
  /// derrubar o login; nos demais casos o erro vai para o próprio estado.
  Future<String?> tratarRetornoDeRedirect() async {
    state = const AsyncLoading();

    final orcidRepo = ref.read(orcidAuthRepositoryProvider);
    if (orcidRepo.temRetornoPendente) {
      final resultado = await orcidRepo.concluirLogin();
      final erro = resultado.match((falha) => falha.message, (_) => null);
      state = AsyncData(erro != null ? AuthUnauthenticated(erro: erro) : await _resolverEstado());
      return null;
    }

    final resultado = await ref.read(authRepositoryProvider).tratarRetornoRedirect();
    final erro = resultado.match((falha) => falha.message, (_) => null);
    final estado = await _resolverEstado();
    if (erro != null) {
      // Falhou conectar o Drive, mas a sessão e-mail/ORCID continua válida.
      if (estado is AuthAuthenticated && estado.metodo != MetodoLogin.google) {
        state = AsyncData(estado);
        return 'Não foi possível conectar o Google Drive: $erro';
      }
      state = AsyncData(AuthUnauthenticated(erro: erro));
      return null;
    }
    state = AsyncData(estado);
    return null;
  }

  /// Retorna `null` em caso de sucesso (o listener de [build] já atualiza o
  /// estado global) ou uma mensagem de erro pronta para mostrar na tela.
  Future<String?> entrarComEmailSenha({required String email, required String senha}) async {
    try {
      await _esquecerDriveAnterior();
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: senha);
      return null;
    } on FirebaseAuthException catch (e) {
      return _mensagemErroFirebase(e);
    }
  }

  /// Resgata o código PRIMEIRO, só then cria a conta no Firebase — se a
  /// criação falhar depois (e-mail já em uso, senha fraca), o código já foi
  /// queimado; aceito (admin gera outro, ver DECISOES.md, "Códigos de
  /// convite"). A ordem inversa arriscaria uma conta criada sem nunca ter
  /// passado por um código válido, caso o resgate falhasse depois.
  Future<String?> criarContaComEmailSenha({
    required String email,
    required String senha,
    required String codigo,
  }) async {
    final resgate = await ref
        .read(codigoAcessoRepositoryProvider)
        .resgatarCodigo(codigo: codigo, identificador: email);
    final erroCodigo = resgate.match((falha) => falha.message, (_) => null);
    if (erroCodigo != null) return erroCodigo;

    try {
      await _esquecerDriveAnterior();
      await FirebaseAuth.instance.createUserWithEmailAndPassword(email: email, password: senha);
      return null;
    } on FirebaseAuthException catch (e) {
      return _mensagemErroFirebase(e);
    }
  }

  /// Chamado pela tela de código pendente (`/login/codigo`) — só aplicável
  /// quando o login Google ou ORCID já terminou mas a conta ainda não tinha
  /// código resgatado (ver [AuthPendenteCodigo]).
  Future<String?> resgatarCodigoPendente(String codigo) async {
    final atual = state.valueOrNull;
    if (atual is! AuthPendenteCodigo) {
      return 'Nenhum login pendente de código.';
    }

    final resultado = await ref
        .read(codigoAcessoRepositoryProvider)
        .resgatarCodigo(codigo: codigo, identificador: atual.identificador);

    final erro = resultado.match((falha) => falha.message, (_) => null);
    if (erro != null) return erro;

    final orcid = atual.orcid;
    state = AsyncData(orcid != null
        ? await _estadoOrcidAutorizado(orcid)
        : AuthAuthenticated(
            metodo: MetodoLogin.google,
            cloudProvider: _providerPrincipal,
            email: atual.identificador,
            emailDrive: atual.identificador,
          ));
    return null;
  }

  Future<String?> enviarEmailRecuperacaoSenha(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      return null;
    } on FirebaseAuthException catch (e) {
      return _mensagemErroFirebase(e);
    }
  }

  /// Sai de TUDO: sessão Firebase, sessão ORCID e tokens do Drive. Sem
  /// apagar os tokens do Drive, a próxima carga do app acharia um token
  /// Google válido e entraria como login Google.
  Future<void> logout() async {
    if (FirebaseConfig.isConfigured && FirebaseAuth.instance.currentUser != null) {
      await FirebaseAuth.instance.signOut();
    }
    await ref.read(orcidAuthRepositoryProvider).logout();
    await ref.read(authRepositoryProvider).logout(_providerPrincipal);
    state = const AsyncData(AuthUnauthenticated());
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, AuthState>(AuthController.new);
