# GitHub Manager 2.0.157+200171

Data: 01/12/2026. Android versionCode: 200171.

- Adiciona navegação por pasta SAF com filtro por nome para .env, variantes, TXT, JSON e XML; preserva subpastas.
- Downloads e recentes usam o seletor de documentos com filtro MIME e validação final por nome e conteúdo. Alguns provedores Android não classificam .env como texto; use uma pasta selecionável nesses casos.
- Lê arquivos em memória, com limite de 6 MiB, sem novas permissões de armazenamento nem cópia persistente. Revisão e criptografia existentes preservadas.
- Flutter analyze/test e APK dependem do GitHub Actions; teste em dispositivo pendente.

No Android 11+, a raiz Downloads e outras pastas restritas não podem ser concedidas via ACTION_OPEN_DOCUMENT_TREE. Use Downloads e recentes para arquivos classificados por MIME, ou selecione uma subpasta permitida para filtrar por nome. O seletor do sistema pode exibir arquivos de mesmo MIME com extensão não aceita; esses são rejeitados antes da leitura.
