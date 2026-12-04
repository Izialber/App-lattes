import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../../domain/entities/orcid_identidade.dart';

/// O `id_token` do ORCID não passou na validação. [motivo] é texto técnico
/// para log/teste; a tela mostra uma mensagem genérica.
class IdTokenOrcidInvalido implements Exception {
  final String motivo;
  const IdTokenOrcidInvalido(this.motivo);

  @override
  String toString() => 'IdTokenOrcidInvalido: $motivo';
}

/// Valida o `id_token` devolvido pelo fluxo implícito OIDC do ORCID (ver
/// DECISOES.md, "Login com ORCID"), inteiramente em Dart puro: decodifica o
/// JWT, confere a assinatura RS256 contra a chave pública do ORCID (JWKS) e
/// os claims `iss`, `aud`, `exp`, `iat` e `nonce`.
///
/// Sem servidor, esta é a única prova de que o ORCID iD veio mesmo do
/// ORCID: o token chega no fragmento da URL, e qualquer um poderia montar
/// um fragmento falso à mão. A assinatura impede isso; o `nonce` (gerado e
/// guardado no `sessionStorage` antes do redirect) impede reaproveitar um
/// token de outra sessão.
class OrcidIdTokenValidator {
  const OrcidIdTokenValidator();

  static const emissor = 'https://orcid.org';

  /// Folga de relógio aceita entre o navegador e o ORCID.
  static const folgaRelogio = Duration(minutes: 5);

  static final _formatoOrcidId = RegExp(r'^\d{4}-\d{4}-\d{4}-\d{3}[\dX]$');

  OrcidIdentidade validar({
    required String idToken,
    required List<Map<String, dynamic>> chaves,
    required String clientId,
    required String nonceEsperado,
    DateTime? agora,
  }) {
    final partes = idToken.split('.');
    if (partes.length != 3) {
      throw const IdTokenOrcidInvalido('JWT sem três partes');
    }

    final header = _jsonDaParte(partes[0], 'header');
    final claims = _jsonDaParte(partes[1], 'payload');
    final assinatura = _base64UrlParaBytes(partes[2]);

    if (header['alg'] != 'RS256') {
      throw IdTokenOrcidInvalido('alg não suportado: ${header['alg']}');
    }

    final kid = header['kid'];
    final chave = chaves.where((c) => c['kid'] == kid && c['kty'] == 'RSA').firstOrNull;
    if (chave == null) {
      throw IdTokenOrcidInvalido('nenhuma chave do ORCID com kid=$kid');
    }

    final assinado = Uint8List.fromList(ascii.encode('${partes[0]}.${partes[1]}'));
    final valida = verificarRs256(
      mensagem: assinado,
      assinatura: assinatura,
      modulo: _bigIntDeBase64Url(chave['n'] as String),
      expoente: _bigIntDeBase64Url(chave['e'] as String),
    );
    if (!valida) {
      throw const IdTokenOrcidInvalido('assinatura não confere');
    }

    if (claims['iss'] != emissor) {
      throw IdTokenOrcidInvalido('iss inesperado: ${claims['iss']}');
    }

    final aud = claims['aud'];
    final audOk = aud == clientId || (aud is List && aud.contains(clientId));
    if (!audOk) {
      throw const IdTokenOrcidInvalido('aud não é este app');
    }

    if (nonceEsperado.isEmpty || claims['nonce'] != nonceEsperado) {
      throw const IdTokenOrcidInvalido('nonce não confere');
    }

    final momento = (agora ?? DateTime.now()).toUtc();
    final exp = claims['exp'];
    if (exp is! num) {
      throw const IdTokenOrcidInvalido('exp ausente');
    }
    final expiraEm = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
    if (momento.isAfter(expiraEm.add(folgaRelogio))) {
      throw const IdTokenOrcidInvalido('token expirado');
    }
    final iat = claims['iat'];
    if (iat is num) {
      final emitidoEm = DateTime.fromMillisecondsSinceEpoch(iat.toInt() * 1000, isUtc: true);
      if (emitidoEm.isAfter(momento.add(folgaRelogio))) {
        throw const IdTokenOrcidInvalido('iat no futuro');
      }
    }

    final sub = claims['sub'];
    if (sub is! String || !_formatoOrcidId.hasMatch(sub)) {
      throw IdTokenOrcidInvalido('sub não é um ORCID iD: $sub');
    }

    return OrcidIdentidade(orcidId: sub, nome: _nomeDosClaims(claims));
  }

  String? _nomeDosClaims(Map<String, dynamic> claims) {
    final nome = claims['name'];
    if (nome is String && nome.trim().isNotEmpty) return nome.trim();
    final partes = [claims['given_name'], claims['family_name']]
        .whereType<String>()
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    return partes.isEmpty ? null : partes.join(' ');
  }

  Map<String, dynamic> _jsonDaParte(String parte, String nome) {
    try {
      final dados = jsonDecode(utf8.decode(_base64UrlParaBytes(parte)));
      if (dados is Map<String, dynamic>) return dados;
    } catch (_) {
      // cai no throw abaixo
    }
    throw IdTokenOrcidInvalido('$nome do JWT ilegível');
  }
}

/// Lê o fragmento (`#a=1&b=2`, com ou sem o `#`) que o ORCID devolve no
/// fluxo implícito.
Map<String, String> parametrosDoFragmento(String fragmento) {
  final semCerquilha = fragmento.startsWith('#') ? fragmento.substring(1) : fragmento;
  if (semCerquilha.isEmpty) return const {};
  try {
    return Uri.splitQueryString(semCerquilha);
  } catch (_) {
    return const {};
  }
}

/// Prefixo DER do `DigestInfo` de SHA-256 (RFC 8017, seção 9.2, nota 1).
const _prefixoDigestInfoSha256 = [
  0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, //
  0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20,
];

/// Verificação RSASSA-PKCS1-v1_5 com SHA-256 (RS256), só com `BigInt`.
/// Verificar usa apenas a chave pública, então não há segredo a proteger de
/// ataques de tempo aqui.
bool verificarRs256({
  required Uint8List mensagem,
  required Uint8List assinatura,
  required BigInt modulo,
  required BigInt expoente,
}) {
  final k = (modulo.bitLength + 7) ~/ 8;
  if (assinatura.length != k) return false;

  final s = _bigIntDeBytes(assinatura);
  if (s >= modulo) return false;

  final em = _bytesDeBigInt(s.modPow(expoente, modulo), k);

  final hash = crypto.sha256.convert(mensagem).bytes;
  final t = [..._prefixoDigestInfoSha256, ...hash];
  final tamanhoPreenchimento = k - t.length - 3;
  if (tamanhoPreenchimento < 8) return false;

  final esperado = <int>[
    0x00,
    0x01,
    ...List.filled(tamanhoPreenchimento, 0xff),
    0x00,
    ...t,
  ];

  var diferenca = 0;
  for (var i = 0; i < k; i++) {
    diferenca |= em[i] ^ esperado[i];
  }
  return diferenca == 0;
}

Uint8List _base64UrlParaBytes(String texto) {
  try {
    return base64Url.decode(base64Url.normalize(texto));
  } on FormatException {
    throw const IdTokenOrcidInvalido('base64url inválido');
  }
}

BigInt _bigIntDeBase64Url(String texto) => _bigIntDeBytes(_base64UrlParaBytes(texto));

BigInt _bigIntDeBytes(List<int> bytes) {
  var resultado = BigInt.zero;
  for (final b in bytes) {
    resultado = (resultado << 8) | BigInt.from(b);
  }
  return resultado;
}

Uint8List _bytesDeBigInt(BigInt valor, int tamanho) {
  final bytes = Uint8List(tamanho);
  var resto = valor;
  final mascara = BigInt.from(0xff);
  for (var i = tamanho - 1; i >= 0; i--) {
    bytes[i] = (resto & mascara).toInt();
    resto = resto >> 8;
  }
  return bytes;
}
