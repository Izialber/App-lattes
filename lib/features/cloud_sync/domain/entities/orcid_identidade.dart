/// Quem entrou pelo login ORCID: o ORCID iD (`0000-0002-1825-0097`),
/// confirmado pela assinatura do `id_token`, e o nome público, quando o
/// ORCID o informa. O ORCID não devolve e-mail (ver DECISOES.md, "Login com
/// ORCID").
class OrcidIdentidade {
  final String orcidId;
  final String? nome;

  const OrcidIdentidade({required this.orcidId, this.nome});

  /// Chave usada na trava de código de convite (`acessos_autorizados` e
  /// `codigos.usadoPara` no Firestore). O prefixo evita colisão com e-mail,
  /// que sempre tem `@`.
  String get identificadorConvite => identificadorConviteOrcid(orcidId);
}

String identificadorConviteOrcid(String orcidId) => 'orcid:${orcidId.trim()}';

bool ehIdentificadorOrcid(String identificador) => identificador.startsWith('orcid:');
