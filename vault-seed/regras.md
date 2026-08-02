# Regras

Regras que valem em qualquer projeto e mudam o comportamento do assistente. Indexado em [[MASTER]].
Cada regra nasce de um caso real: quando algo dá errado duas vezes, vira linha aqui.

## Comunicação

- _(tamanho de resposta, tom, o que nunca fazer no texto)_

## Trabalho

- Auditoria antes de correção: investigar tudo, apresentar o relatório com severidade e arquivo,
  corrigir depois da aprovação. Quando o dono disser "corrige tudo", aplicar em bloco.
- _(convenção de commit, branch, deploy)_

## Teto de leitura do vault por turno

Máximo **2 arquivos do vault por turno**, salvo varredura pedida. O caminho vem do índice do
[[MASTER]]; não abrir arquivo "para conferir". A seção `## Vizinhos`, mantida em shell, entrega de
5 a 15 rotas em qualquer nota, e isso resolve quase toda navegação.

Motivo: o recall é recontado a cada turno até a compactação. Reabrir o que já está no contexto
cobra o mesmo token duas vezes.

## Captura contínua — 8 gatilhos

Não esperar o `/save`. Decisão durável, prazo novo, gotcha resolvido, preferência nova, ferramenta
nova, projeto novo, fato de perfil, automação nova: grava na mesma resposta, nem que seja uma linha.

## Histórico por projeto

Projeto ativo mora em `projetos/<nome>/` com hub `<nome>.md` (o que vale hoje) e changelog
`<nome>-historico.md` (o que mudou, com data). Sessão durável entra no histórico como
`### Sessão AAAA-MM-DD — <título sem acento>`, nunca no hub.

## Higiene do grafo

- Toda nota precisa de pelo menos uma citação vindo de outra nota.
- Wikilink que não resolve vira nó fantasma: usar código inline quando o alvo não é nota.
- Clusters que não devem se tocar no grafo (assuntos independentes) não trocam wikilink: menção
  entre eles fica em texto puro.

## Vizinhos
