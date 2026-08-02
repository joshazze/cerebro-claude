---
description: Consolida a conversa no Cérebro e prepara o /clear.
---

Vault: `{{VAULT}}`

Salvar o que esta conversa produziu de durável. O critério é um só: **isto vai fazer falta numa
sessão futura?** Se a resposta for não, não entra.

## Passo 1 — Separar o que fica

Fica:
- decisões tomadas e o motivo;
- estado novo de projeto (o que está no ar, o que quebrou, o que falta);
- prazo, entrega, número concreto;
- gotcha: algo que falhou de jeito não óbvio, e a saída;
- preferência nova sobre como trabalhar.

Não fica:
- código já commitado (o git guarda melhor);
- tentativa que falhou e não ensinou nada;
- resumo da conversa como narrativa.

## Passo 2 — Gravar

- Atualizar arquivo existente antes de criar arquivo novo. Duplicata é o começo do apodrecimento.
- Projeto: hub `projetos/<nome>/<nome>.md` recebe o **estado atual**; o changelog
  `projetos/<nome>/<nome>-historico.md` recebe um bloco novo:

  `### Sessão AAAA-MM-DD — <título curto, sem acento, identificável num grep>`

  seguido de um ou dois parágrafos com contexto, referências (PR, commit, arquivo) e números.
- Regra ou preferência nova: `regras.md`. Fato de perfil: `perfil.md`. Ferramenta: `ferramentas/`.
- Estrutura mudou (projeto novo, pasta nova): atualizar o `MASTER.md`.
- Toda nota nova precisa de pelo menos uma citação vindo de outra nota, senão nasce órfã.

## Passo 3 — Rótulo do gasto

Gerar uma descrição de até 30 caracteres do assunto principal da sessão e gravar em
`${TMPDIR:-/tmp}/cerebro_topic_$(cat ${TMPDIR:-/tmp}/cerebro_current_sid.txt).txt`, mais um
fallback em `${TMPDIR:-/tmp}/cerebro_session_topic.txt`. É o que aparece na coluna Assunto do
relatório de gasto.

## Passo 4 — Confirmar

Listar em três a seis linhas o que foi criado e o que foi atualizado, com o caminho de cada
arquivo. Depois dizer apenas:

> Roda `/clear` agora.
