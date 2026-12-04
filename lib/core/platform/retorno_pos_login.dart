import 'package:web/web.dart' as web;

const _chave = 'oauth_voltar_para';

/// Para onde voltar depois de um redirect OAuth que não é o login em si
/// (ex.: "Conectar Google Drive" a partir da tela de comprovantes). Fica no
/// `sessionStorage` porque o redirect de página inteira apaga a memória.
void guardarRetornoPosLogin(String rota) {
  if (rota.startsWith('/')) web.window.sessionStorage.setItem(_chave, rota);
}

/// Lê e apaga a rota guardada. Só aceita caminho interno (`/algo`), nunca
/// URL externa.
String? consumirRetornoPosLogin() {
  final rota = web.window.sessionStorage.getItem(_chave);
  web.window.sessionStorage.removeItem(_chave);
  if (rota == null || !rota.startsWith('/') || rota.startsWith('//')) return null;
  return rota;
}
