import 'package:fpdart/fpdart.dart' show Either, Unit;

import '../../../../core/error/failures.dart';
import '../entities/orcid_identidade.dart';

/// Login com ORCID (ver DECISOES.md, "Login com ORCID"). Diferente de
/// [AuthRepository], não envolve nenhum provedor de nuvem: o ORCID só
/// identifica a pessoa. Salvar no Google Drive continua exigindo conectar o
/// Google à parte.
abstract class OrcidAuthRepository {
  /// Redireciona a aba inteira para o ORCID.
  Future<Either<Failure, Unit>> iniciarLogin();

  /// A rota `/oauth/callback` atual veio do ORCID.
  bool get temRetornoPendente;

  /// Valida o retorno do ORCID e guarda a sessão.
  Future<Either<Failure, OrcidIdentidade>> concluirLogin();

  /// Sessão ORCID guardada de uma visita anterior, se houver.
  Future<OrcidIdentidade?> sessaoSalva();

  Future<void> logout();
}
