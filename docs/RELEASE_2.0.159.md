# GitHub Manager 2.0.159+200173

- O envio manual permite sincronizar workflows com o ZIP ou preservar os anteriores; por padrão sincroniza quando há YAML de workflow no ZIP e caminhos obsoletos na branch.
- A prévia lista as exclusões e recalcula as proteções de envio. ZIP sem workflow YAML mantém os anteriores; outros arquivos de infraestrutura dentro da pasta continuam protegidos.
- Autorizações por caminho persistem na fila e nas retomadas. A regra é compartilhada entre árvore incremental, completa e Contents API. Novas exclusões de workflows não aprovadas bloqueiam a tentativa em modo de sincronização.
- A árvore resultante é conferida quando existem remoções de workflows; o Drive bloqueia envios com exclusões, exigindo revisão manual.
- O envio individual pode criar vários commits, como nas versões anteriores. Histórico de execuções do Actions não é excluído.
