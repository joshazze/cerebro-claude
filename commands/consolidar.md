---
description: Funde duplicatas e arquiva o que morreu, sem apagar nada.
---

Vault: `{{VAULT}}`

Faxina do cérebro. Um cérebro que só cresce fica caro de ler; um cérebro que apaga perde o que
custou a aprender. A saída é fundir e arquivar, nunca deletar.

## O que fazer

1. **Duplicatas.** Duas notas sobre a mesma coisa: manter a de nome mais previsível, mover o
   conteúdo único da outra para dentro dela, e substituir a perdedora por uma linha
   `Movido para [[nota-vencedora]] em AAAA-MM-DD.` antes de mandá-la para `arquivo/`.
2. **Notas mortas.** Projeto encerrado há meses, ferramenta que ninguém usa mais: mover para
   `arquivo/` mantendo o nome. O grafo esvazia, o histórico continua.
3. **Notas obesas.** Acima de ~40KB, quebrar por assunto e deixar um hub no lugar.
4. **Órfãs.** Nota que ninguém cita: ou ganha citação do hub certo, ou vai para `arquivo/`.
5. **Nós fantasma.** `[[link]]` que não resolve: ou a nota alvo nasce, ou o link vira código inline.
6. **MASTER.** Reler o índice inteiro no fim e corrigir o que não bate mais com a realidade.

## Restrições absolutas

- **Não apagar arquivo.** Mover para `arquivo/` é o mais destrutivo que este comando faz.
- Não reescrever texto do dono para "melhorar". Fundir é mover conteúdo, não reinterpretá-lo.
- Não mexer nas seções `## Vizinhos` nem no `hubs.md`: são autogeradas.
- Se a operação for ambígua (duas notas parecidas mas não iguais), perguntar antes.

## Confirmar

Tabela final: o que foi fundido, o que foi arquivado, o que ficou pendente de decisão do dono.
