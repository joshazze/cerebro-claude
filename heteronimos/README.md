# Módulo B — Heterónimos

O Cérebro resolve **o que o assistente sabe**. Este módulo resolve **quem ele é** em cada tarefa.

Um heterónimo é uma persona estreita: obsessão única, voz própria, gatilho de ativação. Em vez de
um prompt gigante tentando ser bom em tudo (onde a regra de estudo vaza no trabalho de produção e a
regra de escrita se dissolve numa sessão longa), cada conjunto de regras ganha um corpo próprio,
ligado e desligado por gatilho.

A implementação vive num repositório separado, que é a fonte canônica:
**https://github.com/joshazze/fernando-pessoa-agents** (MIT).

## Anatomia de três camadas

| Camada | Mecanismo | Para que serve |
|:--|:--|:--|
| 1. Definição | bloco no `~/.claude/CLAUDE.md`, carregado toda sessão | a especificação da persona |
| 2. Hook | script disparado por evento, ligado no `settings.json` | reforço por turno (`UserPromptSubmit`) ou guarda de ação (`PreToolUse`) |
| 3. Memória | arquivo de auto-memória e ponteiro no índice | reforço via recall entre sessões |

O **gatilho decide o mecanismo**, e é aqui que a maioria das tentativas de "dar personalidade ao
assistente" falha:

- Persona **convocada pelo nome** precisa só da camada 1. Quem chama é o usuário.
- Persona **ambiente**, sempre ligada, precisa de um hook `UserPromptSubmit`. Sem ele, a regra
  entra na sessão, some sob vinte mil tokens de conversa, e ninguém percebe quando parou de valer.
- Persona de **guarda**, que precisa impedir uma ação, precisa de um hook `PreToolUse` que
  intercepte e negue. Instrução em prosa não impede nada: o modelo pode contornar sem má fé, e
  contorna. O hook não pode.

## Instalação

Junto com o Cérebro:

```bash
./install.sh --com-heteronimos
```

O instalador clona o repositório em `~/.claude/vendor/fernando-pessoa-agents`, roda o instalador de
lá (que costura as personas no `CLAUDE.md` e copia comandos e agentes) e liga os hooks no
`settings.json` com o mesmo merge não destrutivo do resto: hook alheio que já existia sobrevive.

Para escolher só algumas personas:

```bash
cd ~/.claude/vendor/fernando-pessoa-agents && ./install.sh marcus rogi
```

## Como escrever a sua

O guia completo está em `templates/COMO-ADICIONAR.md` no repositório dos heterónimos. Em uma frase:
defina a obsessão única (o que ela faz e nenhuma outra faz), a fronteira (quando ela NÃO age),
escolha as camadas pelo gatilho, escreva os arquivos a partir dos moldes, registre no roster e
instale.

O teste final é simples: abra uma sessão limpa e provoque o gatilho. Se a persona aparece sem você
citar o nome, as camadas estão de pé. Se ela some sob contexto longo, falta o hook. Se o assistente
não a convoca quando devia, falta o registro no índice.
