---
description: Costura wikilinks entre notas do Cérebro que já se citam em texto.
---

Vault: `{{VAULT}}`

Transformar menção em aresta. O grafo só serve para navegar se as ligações existirem de fato.

## Regras

1. Varrer os `.md` do vault (menos `gastos/`, `recibos/` e o que o `CEREBRO_EXCLUDE` listar).
2. Onde uma nota **menciona em texto** outra nota que existe, transformar a primeira menção em
   `[[wikilink]]`. Só a primeira: link repetido no mesmo arquivo é ruído.
3. `MASTER.md` é o hub central e cita todas as notas de primeiro nível.
4. Nunca criar link para nota que não existe. Wikilink que não resolve vira nó fantasma no grafo.
5. Nunca linkar dentro de bloco de código, e nunca tocar na seção `## Vizinhos` (é autogerada).
6. Wikilink com caminho completo quando a nota mora em subpasta: `[[projetos/x/x|x]]`.
7. Se o vault usa clusters isolados (bolhas que não devem se tocar no grafo), respeitar: menção
   entre clusters fica em texto puro, sem colchetes.

## Saída

Uma linha por arquivo tocado:

```
arquivo.md -> [alvos linkados]
```
