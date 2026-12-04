import 'dart:convert';
import 'dart:typed_data';

import 'package:certificados_lattes/features/cloud_sync/data/datasources/orcid_id_token_validator.dart';
import 'package:certificados_lattes/features/cloud_sync/domain/entities/orcid_identidade.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';

// Par de chaves RSA-2048 gerado só para estes testes (nunca usado fora
// daqui). O expoente privado assina tokens falsos "do ORCID" para conferir
// que o validador aceita os bons e recusa os adulterados.
const _n =
    'tTC6UdqvJ9qsTahrP9Yt_ZjxCBrQmzs_t8mNvs9dRFaggdbfU0oOyWkD2Cw3k5uRYCr-JZQsvQTIeiO3gsn5eBu4nH3hxUP_'
    'y2N_YqceTkrgPP2JBDerfUEEAEa67hfezWiovewT_HobS92d82t1N25MV2fkgocpJG4Kw-Fn4aaO3-oVkncuEtccYySbBNG3'
    'JevsDO-QFB-wwjJR8f8yDs6PbcKlAvCnDyoe9v4O7HNcZYdZnt5DN0puYI8W29c9aOwcCoKw0Gj3e3lCsLvX6DpLB9cYBwYH'
    'X7fPlLh4rkRl4iQJHuCEh96yuGc6hNLfQdvif3nFKQJFQdUCiZT1gw';
const _d =
    'g332aXrjzG-ExeLo2m4L-FOq8G_NXipUZoOOK6B_lh2r5C5U6jP_oSlmEdadCrFGgl0RDaKICTDUcNdE0VTUh9bOVjuAwlFD'
    '7I2rn6OaecUbEQgKDJZ-DKtHRRAPjsSh-73tX89Y_cx7zMXrYAFnErAoFPKfwh5mvDpj8528buPgxKzY_QD-sMMKpelSMXCU'
    'oGh82npMau_cgl5UpXT_H6SVx07AZ9L8-gFx1aohMPIbGbIraFYKplsav8Ej8--K0HrxD0nUXfWdy88UV8oLxeYtkftMHg67'
    'AiuNYhWR-4C0qzbLzyCJXqHMuexqXYk6HPAWCK-n1zqvqgd0MUFeyQ';
const _kid = 'chave-de-teste';
const _clientId = 'APP-TESTE123';
const _nonce = 'nonce-da-sessao';

final _agora = DateTime.utc(2026, 12, 3, 12);
final _jwks = [
  {'kty': 'RSA', 'e': 'AQAB', 'use': 'sig', 'kid': _kid, 'n': _n},
];

BigInt _big(String b64) {
  var r = BigInt.zero;
  for (final b in base64Url.decode(base64Url.normalize(b64))) {
    r = (r << 8) | BigInt.from(b);
  }
  return r;
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

String _b64Json(Map<String, dynamic> m) => _b64(utf8.encode(jsonEncode(m)));

/// Assinatura RS256 de teste (PKCS#1 v1.5), usando o expoente privado.
String _assinar(String entrada) {
  final n = _big(_n);
  final k = (n.bitLength + 7) ~/ 8;
  final hash = crypto.sha256.convert(ascii.encode(entrada)).bytes;
  final t = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, //
    0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20, ...hash,
  ];
  final em = [0x00, 0x01, ...List.filled(k - t.length - 3, 0xff), 0x00, ...t];
  var m = BigInt.zero;
  for (final b in em) {
    m = (m << 8) | BigInt.from(b);
  }
  var s = m.modPow(_big(_d), n);
  final out = Uint8List(k);
  for (var i = k - 1; i >= 0; i--) {
    out[i] = (s & BigInt.from(0xff)).toInt();
    s = s >> 8;
  }
  return _b64(out);
}

Map<String, dynamic> _claimsValidos() => {
      'iss': 'https://orcid.org',
      'aud': _clientId,
      'sub': '0000-0002-1825-0097',
      'nonce': _nonce,
      'iat': _agora.millisecondsSinceEpoch ~/ 1000 - 30,
      'exp': _agora.millisecondsSinceEpoch ~/ 1000 + 600,
      'given_name': 'Josiah',
      'family_name': 'Carberry',
    };

String _token({Map<String, dynamic>? claims, Map<String, dynamic>? header}) {
  final h = _b64Json(header ?? {'alg': 'RS256', 'kid': _kid, 'typ': 'JWT'});
  final p = _b64Json(claims ?? _claimsValidos());
  return '$h.$p.${_assinar('$h.$p')}';
}

OrcidIdentidade _validar(String token, {String nonce = _nonce, DateTime? agora}) {
  return const OrcidIdTokenValidator().validar(
    idToken: token,
    chaves: _jwks,
    clientId: _clientId,
    nonceEsperado: nonce,
    agora: agora ?? _agora,
  );
}

Matcher _recusado(String trecho) => throwsA(
      isA<IdTokenOrcidInvalido>().having((e) => e.motivo, 'motivo', contains(trecho)),
    );

void main() {
  group('OrcidIdTokenValidator', () {
    test('aceita token válido e devolve ORCID iD e nome', () {
      final id = _validar(_token());
      expect(id.orcidId, '0000-0002-1825-0097');
      expect(id.nome, 'Josiah Carberry');
      expect(id.identificadorConvite, 'orcid:0000-0002-1825-0097');
    });

    test('aceita aud em lista e ORCID iD com dígito X', () {
      final claims = _claimsValidos()
        ..['aud'] = ['outro', _clientId]
        ..['sub'] = '0000-0001-5109-370X';
      expect(_validar(_token(claims: claims)).orcidId, '0000-0001-5109-370X');
    });

    test('prefere o claim name quando existe', () {
      final claims = _claimsValidos()..['name'] = 'J. Carberry';
      expect(_validar(_token(claims: claims)).nome, 'J. Carberry');
    });

    test('recusa payload adulterado depois de assinado', () {
      final partes = _token().split('.');
      final falso = _b64Json(_claimsValidos()..['sub'] = '0000-0003-0000-0001');
      expect(() => _validar('${partes[0]}.$falso.${partes[2]}'), _recusado('assinatura'));
    });

    test('recusa alg none', () {
      final h = _b64Json({'alg': 'none', 'kid': _kid});
      final p = _b64Json(_claimsValidos());
      expect(() => _validar('$h.$p.'), _recusado('alg'));
    });

    test('recusa kid desconhecido', () {
      expect(
        () => _validar(_token(header: {'alg': 'RS256', 'kid': 'outra'})),
        _recusado('kid'),
      );
    });

    test('recusa nonce diferente ou vazio', () {
      expect(() => _validar(_token(), nonce: 'outro'), _recusado('nonce'));
      expect(() => _validar(_token(), nonce: ''), _recusado('nonce'));
    });

    test('recusa token para outro app', () {
      expect(() => _validar(_token(claims: _claimsValidos()..['aud'] = 'APP-OUTRO')), _recusado('aud'));
    });

    test('recusa emissor diferente', () {
      final claims = _claimsValidos()..['iss'] = 'https://sandbox.orcid.org';
      expect(() => _validar(_token(claims: claims)), _recusado('iss'));
    });

    test('recusa token expirado além da folga', () {
      expect(
        () => _validar(_token(), agora: _agora.add(const Duration(minutes: 20))),
        _recusado('expirado'),
      );
      // Dentro da folga de 5 minutos ainda passa.
      expect(_validar(_token(), agora: _agora.add(const Duration(minutes: 14))).orcidId, isNotEmpty);
    });

    test('recusa sub que não é ORCID iD', () {
      expect(() => _validar(_token(claims: _claimsValidos()..['sub'] = 'alguem@x.com')), _recusado('sub'));
    });

    test('recusa JWT malformado', () {
      expect(() => _validar('abc'), _recusado('três partes'));
      expect(() => _validar('a.b.c'), throwsA(isA<IdTokenOrcidInvalido>()));
    });
  });

  group('parametrosDoFragmento', () {
    test('lê fragmento com e sem #', () {
      expect(parametrosDoFragmento('#id_token=x&state=y'), {'id_token': 'x', 'state': 'y'});
      expect(parametrosDoFragmento('error=access_denied'), {'error': 'access_denied'});
      expect(parametrosDoFragmento(''), isEmpty);
      expect(parametrosDoFragmento('#'), isEmpty);
    });
  });

  test('identificador de convite do ORCID não colide com e-mail', () {
    expect(identificadorConviteOrcid('0000-0002-1825-0097'), 'orcid:0000-0002-1825-0097');
    expect(ehIdentificadorOrcid('orcid:0000-0002-1825-0097'), isTrue);
    expect(ehIdentificadorOrcid('alguem@example.com'), isFalse);
  });
}
