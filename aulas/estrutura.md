# Convenções do vault de aulas

Convenção existe para o agente não ter que adivinhar, e para o humano achar a nota em três meses.
Cada regra abaixo tem uma razão prática.

## Pastas

| Caminho | Conteúdo | Razão |
|:--|:--|:--|
| `Atual/` | semestre corrente | o agente procura aqui primeiro, sempre |
| `Atual/<SIGLA>/` | uma pasta por disciplina | a sigla vira tag e vira parte do nome do arquivo |
| `Atual/<SIGLA>/Materiais/` | slides, apostilas, PDFs convertidos | fonte para o agente fundamentar explicação |
| `Atual/<SIGLA>/Exercícios/` | listas, provas antigas | banco de problemas para treino |
| `Atual/_fila.md` | fila de capturas cruas | única lista de trabalho pendente |
| `Atual/_estudo.md` | plano de estudo do período | montado uma vez, não replanejado por dia |
| `Concluidas/<ano>.<semestre>/` | semestres fechados | `2026.1`, ordenável, sobrevive a mudança de curso |
| `Calendarios/` | datas de prova e entrega | o agente cruza com o plano de estudo |
| `_anexos/` | imagens, PDFs soltos | mantém a raiz limpa |

Arquivo que começa com `_` é infraestrutura, não conteúdo. Ordena primeiro na lista e sinaliza
"não é nota de aula".

## Nomes de nota

- Crua: `<SIGLA> AAAA-MM-DD.md`, gerada pelo plugin.
- Organizada: `NN - Assunto.md`, onde `NN` é a contagem de aulas da disciplina (`03 - Ponteiros.md`).
  A numeração dá ordem cronológica sem depender da data no nome, e o assunto dá busca por palavra.
- Nunca renomear à mão depois de existirem links: o Obsidian atualiza os wikilinks na renomeação
  feita por ele, não na feita pelo Finder.

## Frontmatter

```yaml
---
tipo: aula
disciplina: <SIGLA>
data: AAAA-MM-DD
tags: [aula, <SIGLA>, desorganizada]
---
```

Ao ser organizada, `desorganizada` vira `organizada` e entra `polida_em: AAAA-MM-DD`. Duas tags
bastam para o vault inteiro ser filtrável por estado, sem plugin de banco de dados.

## Fila

```markdown
# Fila de notas cruas

## Fila
- [[EEE 2026-08-04]] · 2026-08-04 08:12
```

Uma linha por captura, adicionada pelo plugin. Removida pelo agente quando a nota é organizada.
A fila é a fonte de verdade sobre o que está pendente: varrer o vault procurando tag
`desorganizada` também funciona, mas custa uma varredura inteira, e a fila custa uma leitura.

## Regras de convivência com o agente

- **Nada é apagado.** Arquivo que sai de lugar é movido, com registro do caminho antigo.
- **Anexo vai para `_anexos/`**, nunca fica solto na pasta da disciplina.
- **Material extraído de PDF** (via `markitdown` ou equivalente) vira `.md` em `Materiais/`, e o
  binário original fica em `_anexos/`. O agente lê o `.md`, que custa uma fração do PDF em tokens.
- **Exercício é do aluno.** Se o vault serve de estudo, o agente entrega enunciado, esqueleto e
  explicação, e não escreve a solução. Isso se garante com um hook `PreToolUse` que nega escrita em
  arquivo de código dentro deste vault; ver o módulo de heterónimos.
