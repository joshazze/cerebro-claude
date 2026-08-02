# Módulo C — Aulas

Captura de aula com atrito perto de zero, e polimento depois. O problema que este módulo resolve é
específico: **o tempo entre abrir o notebook e começar a digitar o que o professor está falando**.
Se esse tempo passa de dois segundos, a anotação não acontece.

A solução separa duas coisas que costumam ser feitas juntas e mal:

1. **Capturar** é do humano, em tempo real, sem formatação, sem pensar em nome de arquivo.
2. **Organizar** é do agente, depois, sem perder uma palavra do que foi digitado.

## O fluxo

```
  clique / atalho                       fim do dia                    depois
        │                                    │                           │
        ▼                                    ▼                           ▼
  nota nasce nomeada,           /save lê a fila e aplica o         nota vira
  taggeada "desorganizada"  →   protocolo de arquivamento     →    "NN - Assunto.md",
  e a linha entra na fila       nota por nota, in place            tag "organizada"
```

**Nascer nomeada** é o pulo do gato. O plugin [`blank-page`](https://github.com/joshazze/obsidian-blank-page)
(MIT, instalável por BRAT) cria a nota já dentro da pasta certa, com nome derivado da pasta e da
data, frontmatter preenchido e a tag `desorganizada`. O corpo vem vazio de propósito: a graça é a
folha em branco com o cursor piscando.

**A fila** é o que liga o plugin ao agente. A cada captura, o plugin grava uma linha
`- [[nota]] · AAAA-MM-DD HH:MM` num arquivo de inbox. Quem processa depois (humano, script ou
agente) sabe exatamente o que ainda está cru, e o wikilink continua apontando para a nota mesmo
depois de ela ser renomeada. Templater e QuickAdd criam a nota e esquecem dela; a fila é a
diferença entre um monte de rascunhos e uma pilha de trabalho com estado.

**O polimento** roda no `/save`, uma nota por vez, no lugar (não gera cópia). O contrato é de
arquivista, não de redator:

- fidelidade total ao texto e ao vocabulário de quem digitou, sem resumo e sem reinterpretação;
- tópico curto e fragmentado é desenvolvido até ficar compreensível sozinho, no mesmo tom;
- correção de digitação e pontuação sim, troca de palavra por sinônimo não;
- enriquecimento visual (negrito em termo-chave, tabela onde havia comparação, bloco de código,
  fórmula) e hierarquia de títulos;
- ao terminar: `tags: [aula, <SIGLA>, organizada]`, `polida_em: AAAA-MM-DD`, nome
  `NN - Assunto.md`, e a linha correspondente sai da fila.

Fila vazia significa que não há aula crua pendente. É o único indicador que precisa ser olhado.

Esse contrato é exatamente o heterónimo **Marcus Domenicano** do módulo B. Com os heterónimos
instalados, o comando é `/marcus-review <arquivo>`; sem eles, o próprio `README` de cada disciplina
serve de contrato para o agente.

## Estrutura de pastas

Ver [`estrutura.md`](estrutura.md). O resumo:

```
<vault-de-aulas>/
├── CLAUDE.md              contrato do vault (o agente lê ao entrar)
├── Atual/                 semestre corrente
│   ├── _fila.md           fila de capturas cruas
│   ├── _estudo.md         plano de estudo, se houver prova no horizonte
│   └── <SIGLA>/           uma pasta por disciplina
│       ├── Materiais/     slides, apostilas, PDFs convertidos
│       ├── Exercícios/    listas e provas antigas
│       └── NN - Assunto.md
├── Concluidas/<ano>.<semestre>/
├── Calendarios/
└── _anexos/
```

## Instalação

```bash
./install.sh --com-aulas ~/Aulas
```

Cria o esqueleto, o `_fila.md` e o `CLAUDE.md` do vault. O plugin instala-se pelo Obsidian (BRAT →
`joshazze/obsidian-blank-page`); o perfil pronto está em
[`blank-page-profile.json`](blank-page-profile.json), para colar em
`.obsidian/plugins/blank-page/data.json` ou reproduzir na tela de configuração.

O vault de aulas pode ser o mesmo do Cérebro, mas separar costuma ser melhor: o Cérebro é memória
operacional do agente e vive em umas duas centenas de notas; um vault de aulas cresce por semestre e
tem outro ciclo de vida. Se forem separados, o Cérebro guarda só um índice apontando para lá, sem
copiar conteúdo.
