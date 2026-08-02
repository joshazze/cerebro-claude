# stack

Eixo do **anel de ferramentas**. Toda ferramenta ou técnica que reaparece entre projetos ganha um
arquivo em `ferramentas/` e linka de volta para cá. Indexado em [[MASTER]].

O anel existe por um motivo prático: quando o assistente esbarra em `docker` num projeto e em
`docker` em outro, ele deveria chegar na mesma nota, com os mesmos gotchas já registrados. Sem o
eixo, cada projeto reaprende o que já custou caro uma vez.

Formato de cada nota de ferramenta:

```markdown
# <ferramenta>

Uma linha do que é e por que está aqui. Volta para [[stack]].

## Pra quê serve (neste contexto)
## Comandos-âncora
## Gotchas conhecidos
## Quando NÃO usar
## Vizinhos
```

Anel: _(vazio por enquanto. Cada nota nova de `ferramentas/` entra aqui como wikilink. Enquanto a
nota não existe, a menção fica em `código inline`: wikilink que não resolve vira nó fantasma no
grafo.)_

## Vizinhos
