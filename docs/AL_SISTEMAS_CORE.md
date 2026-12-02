# AL Sistemas Core — contrato 1

Módulo Flutter/Dart em `lib/core/al_sistemas_core`: validação de dados (`core_config.dart`), persistência/HTTP (`core_service.dart`), UI (`core_ui.dart`), ciclo de vida (`core_refresh_watcher.dart`) e observação de rotas (`core_navigation.dart`). Integração com o coordenador de startup existente. Identificador estável: `br.com.githubmanager.app`, lido do manifesto de metadados `github-manager.json`; nome, linguagem, framework, versão e build também vêm desse asset. Ícone é uma cópia do ícone Android existente; manter sincronizado ao mudar a marca. A arquitetura ABI mostrada é a do dispositivo, não uma inferência sobre o APK instalado.

## Configuração e transporte

`assets/al_sistemas_core.json` é a configuração padrão e exemplo completo do contrato. O portal `https://alsistemas.vercel.app` ainda não é tratado como API. Quando houver endpoint oficial, compilar com `--dart-define=AL_CORE_ENDPOINT=https://<host>/<endpoint>` (substitua pelo endereço HTTPS real). Não há token nem envio de identificadores, conteúdo privado ou dados de uso. O cliente usa GET, não segue redirecionamentos, aceita somente HTTP 200, limita corpo a 512 KiB, conexão a 8 s e operação a 15 s. Requisição em isolate assíncrono no processo principal, sem agendar serviços quando Android suspende/encerra o processo. No retorno ao app e a cada hora de processo ativo, verifica intervalo persistido de 24 h entre tentativas; atualização manual tem intervalo de 1 min. Nenhuma requisição por abertura de tela. Cache SQLite da última configuração validada; sem API configurada, usa asset local.

## Campos JSON

| Campo | Tipo / significado |
|---|---|
| schemaVersion | inteiro 1; incompatível é rejeitado |
| configVersion | inteiro positivo crescente; rollback rejeitado |
| updatedAt | data/hora ISO 8601 com timezone |
| organization | objeto: name, country, independent |
| developer | objeto: name |
| contacts | objeto: email, whatsapp, whatsappUrl, website, developerWebsite; URLs HTTPS |
| donations | objeto: enabled, pixKey, pixKeyType, pixPayload (BR Code EMV), qrCodeUrl (opcional) |
| supporters | lista de objetos, consentimento público obrigatório |
| applications | lista de objetos de catálogo |
| announcements | lista de comunicados |
| appConfig | mapa por identificador estável de aplicativo; repository, welcomeEnabled, welcomeMessage, announcementsEnabled, privacyUrl (opcional) |
| preferences | objeto: refreshHours (24 inicialmente), donationReminders (false por padrão) |

Campos desconhecidos podem ser adicionados; não alteram comportamento nem são executados. Listas limitadas a 300 elementos. As informações institucionais não devem conter dados privados. O cliente usa exclusivamente os dados locais de pagamento, mesmo após carregar cache remoto; `pixPayload` e `qrCodeUrl` reservados para integração futura. Nenhum QR fictício é produzido. Para ativar payload e QR, implementar/verificar BR Code e autenticidade criptográfica com chave pública embarcada, rotação e proteção contra rollback; não aceitar mudança de dados de pagamento apenas via HTTPS. Links da central de doação também usam os contatos locais confiáveis.

### Apoiadores

`publicConsent: true`, `anonymous: true|false`, `name` (nome/apelido autorizado), `message` opcional, `date` opcional ISO 8601 com `dateConsent: true`, `projectId` (ausente ou `*` = apoio geral). O cliente descarta valores e campos bancários, ignora registros sem consentimento e não exibe nome real quando anônimo.

### Catálogo

`id`, `name`, `description`, `platform`, `version`, `url`, `downloadUrl` e `iconUrl` opcionais conforme aplicável (id, name e url obrigatórios). URLs HTTPS. A interface usa ícones remotos somente do host institucional, quando o catálogo é aberto; em outros casos usa ícone genérico; downloads somente por ação explícita. Sem catálogo, oferece o portal.

### Comunicados

`id` (único), `title`, `message`, `type` (informativo, novidade, lançamento, manutenção, aviso, problema, correção, apoio ou divulgação), `priority` (`low|normal|high`), `publishedAt`, `expiresAt` (ISO 8601, prazo exclusivo), `targets` (lista de IDs ou `*`), `minVersion`/`maxVersion` opcionais (X.Y.Z), `url` opcional HTTPS, `frequency` (`once|daily|manual`). Estado de leitura/dispensa fica somente no SQLite local. Os comunicados automáticos são avaliados em aberturas elegíveis da Home, no máximo um por ciclo de startup; os manuais ficam na central. Prioridade não transforma avisos em bloqueios. A opção de desativar mensagens opcionais é local. Não há lembretes automáticos de doação.

## Integração e limites

- O registro legado `app.whats_new.last_seen_version` diferencia instalações conhecidas e novas. Sem esse histórico, a instalação é tratada como primeira abertura. A versão é registrada após fechamento do diálogo. Encerramento abrupto antes do fechamento pode repetir a mensagem. Não exibe mensagem em reattach do engine, notificações, fora da Home, durante diálogos/teclado ou com transferências ativas. Tentativas de apresentação são limitadas; caso a Home não esteja segura, fica para a próxima inicialização elegível.
- Notas da release oficial são salvas antes de iniciar download do APK; usa o corpo real da Release. Fallback são as notas locais da versão empacotada; se indisponíveis, informa isso. Histórico completo aponta para Releases do repositório. A instalação e assinatura continuam sob controle do atualizador existente e Android.
- O módulo é separado, mas o adaptador de persistência, metadados e plataforma é específico deste projeto. Outros aplicativos devem adaptar essas três integrações e o gate de tarefas críticas.
- Sem API, mural e comunicados ficam vazios e catálogo aponta ao portal. Política de privacidade somente se configurada. Sem payload Pix confirmado, apenas chave e-mail e compartilhamento de texto.
- Testes Flutter e APK dependem do ambiente CI; não há Flutter/Dart instalado na sessão de edição. Testes em dispositivo e endpoint real permanecem pendentes.
