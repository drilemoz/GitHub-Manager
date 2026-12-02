# GitHub Manager 2.0.160+200174

- Exibe o applicationId Android em uma linha compacta abaixo do título (até duas linhas quando necessário), independentemente da descrição.
- Consulta Gradle Kotlin/Groovy do módulo principal mesmo quando a versão já foi identificada; usa metadados explícitos como alternativa. Não usa namespace ou nome Flutter como pacote.
- Valores não identificados ficam ocultos; variantes, sufixos e expressões dinâmicas não são avaliados. Repositórios acompanhados mantêm a consulta reduzida anterior.
- Preserva SDK 36, atualização própria, sincronização de workflows e AL Sistemas Core.
