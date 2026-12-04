import 'package:fpdart/fpdart.dart' show Either, Left, Right, Unit, unit;
import 'package:web/web.dart' as web;

import '../../../../core/error/failures.dart';
import '../../../../core/platform/secure_storage/secure_storage_service.dart';
import '../../domain/entities/orcid_identidade.dart';
import '../../domain/repositories/orcid_auth_repository.dart';
import '../datasources/orcid_id_token_validator.dart';
import '../datasources/orcid_oidc_datasource.dart';

class OrcidAuthRepositoryImpl implements OrcidAuthRepository {
  final OrcidOidcDatasource _datasource;
  final SecureStorageService _secureStorage;

  const OrcidAuthRepositoryImpl(this._datasource, this._secureStorage);

  @override
  Future<Either<Failure, Unit>> iniciarLogin() async {
    try {
      web.window.location.href = _datasource.montarUrlAutorizacao().toString();
      return const Right(unit);
    } on UnimplementedError catch (e) {
      return Left(AuthFailure(e.message ?? 'Login com ORCID indisponível.'));
    } catch (e) {
      return Left(AuthFailure('Não foi possível iniciar o login com ORCID: $e'));
    }
  }

  @override
  bool get temRetornoPendente => _datasource.temRetornoPendente;

  @override
  Future<Either<Failure, OrcidIdentidade>> concluirLogin() async {
    try {
      final identidade = await _datasource.concluirLogin();
      await _secureStorage.write(key: SecureStorageKeys.orcidId, value: identidade.orcidId);
      final nome = identidade.nome;
      if (nome != null) {
        await _secureStorage.write(key: SecureStorageKeys.orcidNome, value: nome);
      } else {
        await _secureStorage.delete(key: SecureStorageKeys.orcidNome);
      }
      return Right(identidade);
    } on StateError catch (e) {
      return Left(AuthFailure(e.message, requiresReauth: true));
    } on IdTokenOrcidInvalido {
      return const Left(AuthFailure(
        'Não foi possível confirmar seu login no ORCID — tente novamente.',
        requiresReauth: true,
      ));
    } catch (e) {
      return Left(AuthFailure('Falha ao concluir o login com ORCID: $e', requiresReauth: true));
    }
  }

  @override
  Future<OrcidIdentidade?> sessaoSalva() async {
    final id = await _secureStorage.read(key: SecureStorageKeys.orcidId);
    if (id == null || id.isEmpty) return null;
    final nome = await _secureStorage.read(key: SecureStorageKeys.orcidNome);
    return OrcidIdentidade(orcidId: id, nome: nome);
  }

  @override
  Future<void> logout() async {
    await _secureStorage.delete(key: SecureStorageKeys.orcidId);
    await _secureStorage.delete(key: SecureStorageKeys.orcidNome);
  }
}
