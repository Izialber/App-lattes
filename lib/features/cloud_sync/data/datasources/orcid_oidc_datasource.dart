import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

import '../../../../core/config/oauth_config.dart';
import '../../domain/entities/orcid_identidade.dart';
import 'orcid_id_token_validator.dart';

const _sessionKeyState = 'orcid_state';
const _sessionKeyNonce = 'orcid_nonce';

/// Login com ORCID pelo fluxo implícito OIDC, direto no navegador e por
/// redirect de página inteira (nunca popup, bloqueado pelo Safari iOS). O
/// ORCID só aceita a troca de `code` por token com client secret, então o
/// fluxo implícito é o único possível sem servidor (ver DECISOES.md, "Login
/// com ORCID").
///
/// O ORCID devolve `id_token`/`state` no FRAGMENTO da URL
/// (`/oauth/callback#id_token=...`). O roteador do Flutter reescreve a URL
/// no primeiro frame e o fragmento se perderia, por isso [capturarRetornoDaUrl]
/// roda em `main()`, antes de `runApp`, e já apaga o token da barra de
/// endereço e do histórico.
class OrcidOidcDatasource {
  final Dio _dio;
  final OrcidIdTokenValidator _validador;

  OrcidOidcDatasource({Dio? dio, OrcidIdTokenValidator validador = const OrcidIdTokenValidator()})
      : _dio = dio ?? Dio(),
        _validador = validador;

  static Map<String, String>? _retornoCapturado;

  /// Chamar uma vez em `main()`, antes de `runApp`.
  static void capturarRetornoDaUrl() {
    final local = web.window.location;
    if (!local.pathname.endsWith('/oauth/callback')) return;

    final doFragmento = parametrosDoFragmento(local.hash);
    if (doFragmento.containsKey('id_token') || doFragmento.containsKey('error')) {
      _retornoCapturado = doFragmento;
      web.window.history.replaceState(null, '', '${local.pathname}${local.search}');
      return;
    }

    // Recusa do usuário pode vir na query (`?error=access_denied&state=...`).
    // Só é do ORCID se o `state` bater com o que este fluxo guardou.
    final query = Uri.base.queryParameters;
    final stateGuardado = web.window.sessionStorage.getItem(_sessionKeyState);
    if (query.containsKey('error') && stateGuardado != null && query['state'] == stateGuardado) {
      _retornoCapturado = query;
    }
  }

  /// A página `/oauth/callback` atual é a volta de um login ORCID (e não do
  /// Google, que usa a mesma rota com `?code=`).
  bool get temRetornoPendente => _retornoCapturado != null;

  String _aleatorio() {
    final bytes = Uint8List(24);
    web.window.crypto.getRandomValues(bytes.toJS);
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Uri montarUrlAutorizacao() {
    if (!OAuthConfig.orcidConfigurado) {
      throw UnimplementedError('Login com ORCID ainda não configurado (falta o Client ID).');
    }
    final state = _aleatorio();
    final nonce = _aleatorio();
    web.window.sessionStorage.setItem(_sessionKeyState, state);
    web.window.sessionStorage.setItem(_sessionKeyNonce, nonce);

    return Uri.parse(OAuthConfig.orcidAuthorizationEndpoint).replace(queryParameters: {
      'client_id': OAuthConfig.orcidClientId,
      'response_type': 'id_token token',
      'scope': 'openid',
      'redirect_uri': OAuthConfig.redirectUri,
      'state': state,
      'nonce': nonce,
    });
  }

  /// Consome o retorno capturado: confere `state`, baixa as chaves públicas
  /// do ORCID e valida o `id_token`. Lança [StateError] ou
  /// [IdTokenOrcidInvalido] em qualquer falha. Limpa `state`/`nonce` do
  /// `sessionStorage` com sucesso ou falha.
  Future<OrcidIdentidade> concluirLogin() async {
    final params = _retornoCapturado;
    _retornoCapturado = null;
    final stateEsperado = web.window.sessionStorage.getItem(_sessionKeyState);
    final nonceEsperado = web.window.sessionStorage.getItem(_sessionKeyNonce);
    web.window.sessionStorage.removeItem(_sessionKeyState);
    web.window.sessionStorage.removeItem(_sessionKeyNonce);

    if (params == null) {
      throw StateError('Nenhum retorno do ORCID para processar.');
    }
    final erro = params['error'];
    if (erro != null) {
      throw StateError(erro == 'access_denied'
          ? 'Você cancelou o login no ORCID.'
          : 'O ORCID recusou o login: $erro');
    }
    if (stateEsperado == null || nonceEsperado == null) {
      throw StateError('Sessão de login expirada — comece de novo pelo botão "Entrar com ORCID".');
    }
    if (params['state'] != stateEsperado) {
      throw StateError('State do ORCID não confere (possível CSRF) — login abortado.');
    }
    final idToken = params['id_token'];
    if (idToken == null || idToken.isEmpty) {
      throw StateError('O ORCID não devolveu o id_token.');
    }

    final resposta = await _dio.get<Map<String, dynamic>>(OAuthConfig.orcidJwksEndpoint);
    final chaves = (resposta.data?['keys'] as List? ?? const [])
        .whereType<Map>()
        .map((c) => Map<String, dynamic>.from(c))
        .toList();

    return _validador.validar(
      idToken: idToken,
      chaves: chaves,
      clientId: OAuthConfig.orcidClientId,
      nonceEsperado: nonceEsperado,
    );
  }
}
