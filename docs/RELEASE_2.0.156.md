# GitHub Manager 2.0.156+200170

- Centraliza a leitura literal de versionName em Gradle Kotlin/Groovy para resumo, detalhes, builds e ZIP.
- Ignora chaves entre aspas, comentários e expressões dinâmicas, sem executar Gradle nem inventar versões.
- Mantém o indicador de versão em uma linha e informa quando não há versão identificada.
- Preserva SDK 36, workflows e assinatura. Testes Flutter e APK dependem do CI; script de versionamento validado localmente.
