<h1 align="center">Cérebro</h1>

<p align="center"><strong>Memória permanente para o Claude Code, em markdown, com custo de contexto medido.</strong></p>

<p align="center">
  Um vault Obsidian que o assistente lê e escreve sozinho, um índice que cabe no orçamento de<br>
  contexto, e rotinas em shell que mantêm o grafo arrumado sem gastar um token.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/runtime-Claude_Code-262624?style=flat-square" alt="Claude Code">
  <img src="https://img.shields.io/badge/vault-Obsidian-7c3aed?style=flat-square" alt="Obsidian">
  <img src="https://img.shields.io/badge/recall-4.3_KB_por_sess%C3%A3o-2a78d6?style=flat-square" alt="recall">
  <img src="https://img.shields.io/badge/depend%C3%AAncias-bash_%2B_jq-444?style=flat-square" alt="dependências">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-262624?style=flat-square" alt="MIT"></a>
</p>

---

## O problema

Seu assistente esquece tudo quando a sessão fecha. Amanhã ele não sabe qual decisão foi tomada hoje,
qual erro já custou três horas, nem que você odeia que perguntem duas vezes a mesma coisa.

A saída óbvia, escrever um arquivo de instruções gigante, funciona por uma semana. Depois o arquivo
tem trinta mil bytes e você está pagando por todos eles **em cada turno de cada conversa**, porque o
que entra no início da sessão é reenviado o tempo todo.

## A saída

Um vault de arquivos markdown organizado como grafo, mais um índice que entrega **caminhos, não
conteúdo**. O assistente lê o índice, decide o que abrir, e abre só aquilo. A manutenção do grafo
(quem cita quem, quais notas viraram centro, quanto custou a sessão) roda em shell, de graça, antes
do primeiro prompt.

Medido num vault de 183 notas em produção:

| | |
|:--|:--|
| custo fixo por sessão | **4,3 KB** (~1.100 tokens), contra 426 KB da versão que despejava conteúdo |
| caminho médio no grafo | **2,70 saltos** entre duas notas quaisquer |
| alcance em dois saltos | **97%** do acervo a partir do índice |
| manutenção do grafo | **~20 ms**, contra 1,9 s do laço ingênuo em 260 notas |
| custo em tokens da manutenção | **zero** |

Os números, o método e as figuras estão em **[docs/teoria.pdf](docs/teoria.pdf)** (31 páginas).

## Instalar

Dois caminhos, mesmo resultado.

**Com um comando:**

```bash
git clone https://github.com/joshazze/cerebro-claude.git
cd cerebro-claude && ./install.sh
```

**Ou pedindo ao próprio Claude:** baixe [`INSTALAR.md`](INSTALAR.md), abra o Claude Code em qualquer
pasta e diga *"leia INSTALAR.md e execute"*. O arquivo é autocontido: traz os scripts inteiros, doze
passos com critério de aceite, e é **gerado** a partir do mesmo código que o instalador copia, então
roteiro e programa nunca divergem. Esse caminho tem uma vantagem: o assistente aproveita para semear
o vault com o que ele já sabe sobre a sua stack.

Opções úteis:

```bash
./install.sh --com-heteronimos          # instala também as personas (módulo B)
./install.sh --com-aulas ~/Aulas        # instala a camada de captura de aula (módulo C)
./install.sh --sem-gastos               # sem tracking de custo
./install.sh --desinstalar              # tira ganchos, bloco e scripts; não toca no vault
./doctor.sh                             # diagnóstico da instalação e da saúde do vault
```

O instalador **mescla** o seu `settings.json` com `jq` em vez de sobrescrever, faz backup datado
antes de qualquer escrita, e nunca sobrescreve arquivo que já exista no vault.

## Os três módulos

| Módulo | O que resolve | Onde |
|:--|:--|:--|
| **A. Cérebro** | o que o assistente sabe entre sessões | este repositório |
| **B. Heterónimos** | quem ele é em cada tarefa (personas com gatilho, reforço e guarda) | [`heteronimos/`](heteronimos/) e [fernando-pessoa-agents](https://github.com/joshazze/fernando-pessoa-agents) |
| **C. Aulas** | capturar aula sem atrito e organizar depois, sem perder palavra | [`aulas/`](aulas/) |

Para instalar os três de uma vez, mais a camada do editor (Obsidian com captura em um clique e o
Claude Code rodando dentro do vault): **[setup-claude](https://github.com/joshazze/setup-claude)**,
com o roteiro executado pelo próprio agente.

## O que roda sozinho

| Rotina | Quando | Custo em token |
|:--|:--|:--|
| índice da sessão (`cerebro-recall.sh`) | ao abrir a sessão | 1 a 4 mil tokens |
| backlinks em cada nota (`vizinhos.sh`) | segundo plano | zero |
| descoberta de hubs (`hubs.sh`) | segundo plano | zero |
| custo por sessão (`statusline.sh`) | a cada atualização de tela | zero |

E três comandos que você chama: `/save` (consolidar antes do `/clear`), `/link` (costurar o grafo),
`/consolidar` (faxina que funde e arquiva, nunca apaga).

## Ferramentas de integridade

O pacote estrutural novo fica em Python puro, sem dependências externas:

```bash
python3 scripts/maintain_graph.py maintain "$CEREBRO_VAULT"
python3 tools/doctor_personal.py --vault "$CEREBRO_VAULT" --recall ~/.claude/cerebro/cerebro-recall.sh
python3 tools/workflow_candidates.py ~/.claude/projects --days 14
```

`graph_core.py` é a fonte única para links, backlinks, hubs e diagnóstico. Ele resolve caminhos completos, aliases normais e escapados, fragmentos e basenames repetidos sem unir notas diferentes. O doctor separa mudanças derivadas de conteúdo humano e avisa quando falta checkpoint. O auditor de rotinas lê os JSONL locais e aponta comandos repetidos que podem virar ferramentas, sem enviar os logs a um modelo.

## Escrita concorrente e reparo

Três utilitários que existem porque cada um deles já custou um arquivo:

```bash
~/.claude/cerebro/vault-lock.sh run "vault:notas.md" --wait 180 -- comando args
~/.claude/cerebro/licoes.sh add lock-furado --area infra --quebrou "..." --regra "..."
~/.claude/cerebro/obsidian-vaults-abertos.sh Cerebro   # 0 carregado, 1 fechado, 2 indeterminado
python3 tools/unwrap-md.py nota.md                     # simula; --apply aplica
```

`vault-lock.sh` é um mutex nomeado por arquivo do vault: duas sessões salvando ao mesmo tempo não
clobberam a mesma nota. O dono do lock é a sessão, não o processo, então ele é reentrante e o lock
de sessão morta é roubado por rename atômico, nunca por dois ao mesmo tempo.

`licoes.sh` mantém um ledger de erro pago em `licoes.md`, com três degraus: anotado, lembrado (entra
no recall do SessionStart) e impedido (virou hook ou validador e sai do recall). A escada existe pra
que só erro reincidente custe contexto. O `autoteste` prova que o merge não perde escrita paralela.

`obsidian-vaults-abertos.sh` responde quais cofres estão carregados numa janela agora. O CLI do
Obsidian não escreve headless: chamado com o cofre fechado, ele abre o seletor de cofres. Cofre
carregado recebe CLI, cofre fechado recebe escrita direta no disco.

`unwrap-md.py` desfaz hard wrap de parágrafo, que o Obsidian renderiza como quebra de linha. Ele
roda em simulação por padrão e preserva frontmatter, código, tabelas, listas e callouts.

## Medir o seu próprio vault

```bash
python3 tools/medir.py --vault ~/Cerebro
```

Sai um JSON com notas, ligações, componentes, caminho médio, agrupamento e hubs, mais quatro
figuras em SVG. Só biblioteca padrão, sem `pip`.

**A anonimização vem ligada.** Um grafo de vault com rótulos conta a vida de quem o escreveu: nomes
de projeto, de clientes, de pessoas. Para publicar com os nomes reais é preciso pedir com
`--sem-anon`, e pensar duas vezes antes.

## Privacidade

O vault é seu, fica na sua máquina, e nada aqui manda nada para lugar nenhum. Este repositório é
público, então ele passa por [`tools/scrub.sh`](tools/scrub.sh) antes de cada commit: um varredor
que procura caminho de usuário, email, telefone, chave e uma lista de termos proibidos, e falha se
achar qualquer coisa. As sementes do vault são moldes vazios, não cópias de um vault real.

## Estrutura

```
cerebro-claude/
├── INSTALAR.md        roteiro autocontido para o assistente executar
├── install.sh         instalador determinístico (e --desinstalar)
├── doctor.sh          diagnóstico de instalação e saúde do vault
├── scripts/           as rotinas de shell que rodam nos ganchos
├── commands/          /save, /link, /consolidar
├── claude/            bloco do CLAUDE.md global
├── vault-seed/        MASTER, perfil, regras, stack (moldes)
├── heteronimos/       módulo B
├── aulas/             módulo C
├── tools/             medir.py, bench.sh, scrub.sh, gerar-instalar.sh
└── docs/              teoria.md, teoria.pdf, figuras, pipeline do PDF
```

## Requisitos

`bash`, `awk`, `find`, `jq`. Opcionais: `git` (versionar o vault, recomendado), `python3` (medir o
grafo), `curl` (cotação para o tracking de custo). Testado em macOS; os scripts tratam as diferenças
de `stat` e `date` entre BSD e GNU, e o caminho do vault vem sempre de configuração, nunca do código.

## Licença

[MIT](LICENSE).

---

<p align="center"><sub>Um cérebro externo para assistentes de linha de comando</sub></p>
