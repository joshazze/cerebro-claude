# Instalar o Cérebro

> **Para o Claude Code que está lendo isto:** você está numa máquina que ainda não tem memória
> permanente. Este arquivo é um roteiro executável. Leia até o fim antes de começar, depois execute
> o **Passo 0 ao 12 em ordem**, sem pular. Cada bloco de código vai literal para o disco, só com os
> placeholders substituídos. Ao terminar, você terá instalado o seu próprio cérebro.
>
> **Para a pessoa que está lendo isto:** abra o Claude Code numa pasta qualquer e diga
> `leia INSTALAR.md e execute`. Leva uns três minutos. Se preferir o caminho sem gastar token,
> clone o repositório e rode `./install.sh`, que faz exatamente o mesmo.

Este arquivo é **gerado** a partir dos arquivos reais do repositório (`tools/gerar-instalar.sh`),
então o que está aqui dentro é byte a byte o que roda em produção.

---

## O que vai ser instalado

Um assistente que esquece tudo entre sessões é um estagiário no primeiro dia, todo dia. O conserto
não é um prompt maior: é dar a ele um sistema de arquivos com índice, um jeito barato de decidir o
que ler, e rotinas que mantêm isso arrumado sem gastar token.

| Peça | O que faz | Custo por sessão |
|:--|:--|:--|
| Vault Obsidian | onde a memória mora, em markdown legível por humano | zero |
| `session-start.sh` | roda no início da sessão: fecha gasto, atualiza grafo, injeta o recall | ~1s de relógio |
| `cerebro-recall.sh` | injeta o índice e a lista do que mudou em 24h, nunca o conteúdo | 1 a 4 mil tokens |
| `vizinhos.sh` | escreve em cada nota quem aponta para ela | zero token |
| `hubs.sh` | descobre as notas mais citadas | zero token |
| `statusline.sh` + `update-gastos.sh` | registram custo por sessão dentro do vault | zero token |
| `/save`, `/link`, `/consolidar` | consolidar, costurar o grafo, fazer faxina | sob demanda |

Três decisões explicam o resto:

1. **Puxar, não empurrar.** O recall entrega caminhos, não conteúdo. O modelo lê o arquivo quando o
   assunto pede. Despejar tudo que mudou parece útil e é ruinoso: o recall é recontado a cada turno
   até a compactação, então cada KB ali é cobrado dezenas de vezes na mesma conversa.
2. **O que shell resolve, shell resolve.** Contar backlink, achar hub, medir custo: nada disso
   precisa de modelo. Sai de graça e fica pronto antes do primeiro prompt.
3. **Navegar em dois saltos.** Cada nota carrega a lista de quem a cita. Abrir uma nota devolve de
   5 a 15 rotas. Num vault de 183 notas medido em produção, dois saltos a partir do índice alcançam
   97% do acervo.

---

## Passo 0 — Coletar o que falta

Pergunte, em uma mensagem só, curto:

1. **Caminho absoluto do vault Obsidian** (sem barra no fim). Se não existir, você cria no Passo 1.
   - macOS com iCloud: `$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Cerebro`
   - local: `$HOME/Cerebro`
2. **Nome de quem é dono da máquina.**
3. **Stack principal** em uma linha (linguagens, nuvem, ferramentas do dia a dia). Aceita "não sei".
4. **Quer tracking de custo por sessão?** (sim/não)
5. **Quer os heterónimos** (personas com gatilho próprio) e a **camada de aulas**? (sim/não cada)

Rode `uname -s` para saber o sistema (`Darwin` é macOS). Guarde:

- `VAULT` = caminho do vault, `OWNER` = nome, `STACK` = a linha da pergunta 3
- `CLAUDE_DIR` = `$HOME/.claude`, `CEREBRO_DIR` = `$HOME/.claude/cerebro`

> Onde aparecer `>>>VAULT<<<`, `>>>OWNER<<<` ou `>>>DATA<<<` (hoje, em `AAAA-MM-DD`), substitua ao
> escrever o arquivo. Nenhum placeholder pode sobrar no disco.

**Critério de aceite:** você sabe o caminho do vault e o nome do dono.

---

## Passo 1 — Plantar a estrutura

```bash
mkdir -p ">>>VAULT<<<"/{projetos,ferramentas}
mkdir -p "$HOME/.claude"/{cerebro,commands}
```

Se o dono topar versionar o vault (recomendado: é a única volta possível de uma nota corrompida):

```bash
git -C ">>>VAULT<<<" init -q 2>/dev/null
printf '.obsidian/workspace*\n.DS_Store\n' > ">>>VAULT<<</.gitignore"
```

**Critério de aceite:** as pastas existem.

---

## Passo 2 — Configuração

Escreva `$HOME/.claude/cerebro.env` com os valores coletados. Todo script lê daqui; nenhum caminho
fica escrito no código.

{{ARQUIVO:cerebro.env.example}}

**Critério de aceite:** `. $HOME/.claude/cerebro.env; echo $CEREBRO_VAULT` imprime o caminho certo.

---

## Passo 3 — Os scripts

Sete arquivos em `$HOME/.claude/cerebro/`. Escreva cada um literal e depois
`chmod +x $HOME/.claude/cerebro/*.sh`.

### 3.1 `lib.sh` — base comum

Esconde as diferenças entre macOS e Linux, e concentra as duas primitivas que mantêm o vault
íntegro: lock de instância única e escrita atômica.

{{ARQUIVO:scripts/lib.sh}}

### 3.2 `cerebro-recall.sh` — o que entra no contexto

{{ARQUIVO:scripts/cerebro-recall.sh}}

### 3.3 `vizinhos.sh` — backlinks de graça

{{ARQUIVO:scripts/vizinhos.sh}}

### 3.4 `hubs.sh` — descobrir os pontos de entrada

{{ARQUIVO:scripts/hubs.sh}}

### 3.5 `session-start.sh` — o gancho de início de sessão

{{ARQUIVO:scripts/session-start.sh}}

### 3.6 `update-gastos.sh` — custo por sessão (opcional)

{{ARQUIVO:scripts/update-gastos.sh}}

### 3.7 `statusline.sh` — linha de status e gatilho do gasto (opcional)

{{ARQUIVO:scripts/statusline.sh}}

**Critério de aceite:** `bash -n` passa em todos, e `$HOME/.claude/cerebro/cerebro-recall.sh` roda
sem erro (vai reclamar que falta MASTER.md, e tudo bem: ele nasce no Passo 5).

---

## Passo 4 — Ligar no `settings.json`

**Nunca sobrescreva o `settings.json`.** A pessoa pode já ter hooks. Faça backup e mescle com `jq`:

```bash
S="$HOME/.claude/settings.json"
[ -f "$S" ] || echo '{}' > "$S"
cp "$S" "$S.bak-$(date +%Y%m%d-%H%M%S)"

CMD="$HOME/.claude/cerebro/session-start.sh"
jq --arg cmd "$CMD" '
  .hooks = (.hooks // {})
  | .hooks.SessionStart = (.hooks.SessionStart // [])
  | if ([.hooks.SessionStart[]?.hooks[]?.command] | index($cmd)) then .
    else .hooks.SessionStart += [{hooks: [{type: "command", command: $cmd}]}] end
' "$S" > "$S.tmp" && mv "$S.tmp" "$S"

# statusline: só se o dono ainda não tiver a dele
jq --arg cmd "$HOME/.claude/cerebro/statusline.sh" '
  if (.statusLine | type) == "object" then . else .statusLine = {type:"command", command:$cmd} end
' "$S" > "$S.tmp" && mv "$S.tmp" "$S"

jq empty "$S" && echo "settings.json válido"
```

**Critério de aceite:** `jq '.hooks.SessionStart' "$S"` mostra o script, e o que já existia antes
continua lá.

---

## Passo 5 — O `CLAUDE.md` global

Este bloco é carregado em toda sessão, então ele é curto de propósito: ativação e contrato, nada
mais. Se o arquivo já existe, **acrescente o bloco ao final** (ou substitua entre os marcadores,
se já houver um bloco de uma instalação anterior). Substitua os placeholders.

{{ARQUIVO:claude/CLAUDE.md.tmpl}}

**Critério de aceite:** `grep -c cerebro:inicio $HOME/.claude/CLAUDE.md` devolve 1, e o conteúdo
que já existia no arquivo continua lá.

---

## Passo 6 — Os comandos

Três arquivos em `$HOME/.claude/commands/`. Substitua `{{VAULT}}` pelo caminho real.

### 6.1 `save.md`

{{ARQUIVO:commands/save.md}}

### 6.2 `link.md`

{{ARQUIVO:commands/link.md}}

### 6.3 `consolidar.md`

{{ARQUIVO:commands/consolidar.md}}

**Critério de aceite:** os três arquivos existem e não têm `{{VAULT}}` sobrando.

---

## Passo 7 — As sementes do vault

Quatro arquivos na raiz do vault. **Não sobrescreva** o que já existir. Substitua `{{OWNER}}` e
`{{DATA}}`, e preencha o que você já sabe sobre o dono a partir do Passo 0.

### 7.1 `MASTER.md` — o índice

É o único arquivo injetado inteiro em toda sessão. Cada linha aqui custa em todo turno de toda
conversa. Uma linha por nota, com um gancho curto que baste para decidir se vale abrir.

{{ARQUIVO:vault-seed/MASTER.md}}

### 7.2 `perfil.md`

{{ARQUIVO:vault-seed/perfil.md}}

### 7.3 `regras.md`

{{ARQUIVO:vault-seed/regras.md}}

### 7.4 `stack.md`

{{ARQUIVO:vault-seed/stack.md}}

**Critério de aceite:** os quatro existem, sem placeholder sobrando, e o `MASTER.md` tem menos de
60 linhas.

---

## Passo 8 — Semear o anel de ferramentas

Aqui o cérebro deixa de ser esqueleto. Você, modelo, sabe muita coisa sobre a stack que o dono
descreveu no Passo 0. Escreva de **12 a 20 notas** em `ferramentas/`, uma por ferramenta ou técnica
que ele provavelmente vai usar, no formato do `stack.md`:

```markdown
# <ferramenta>

Uma linha do que é e por que está aqui. Volta para [[stack]].

## Pra quê serve (neste contexto)
## Comandos-âncora
## Gotchas conhecidos
## Quando NÃO usar
## Vizinhos
```

Regras deste passo:

- Escreva **o que você sabe de verdade**, com comando que funciona e gotcha que você já viu quebrar.
  Nota genérica de documentação oficial não vale o token que custou.
- Cada nota cita `[[stack]]` e as duas vizinhas temáticas mais próximas, formando um anel. Nota sem
  citação nasce invisível para a navegação.
- Acrescente cada uma ao anel do `stack.md` e ao índice do `MASTER.md`.
- Se o dono respondeu "não sei" no Passo 0: escolha o mínimo comum (`git`, o editor, o terminal, a
  linguagem que aparecer na máquina) e pare em cinco notas. O anel cresce sozinho depois, pelos
  gatilhos de captura.

**Critério de aceite:** `ls ferramentas/ | wc -l` devolve o que você escreveu, e cada nota tem as
cinco seções.

---

## Passo 9 — Heterónimos (opcional)

Se o dono topou no Passo 0:

```bash
mkdir -p "$HOME/.claude/vendor"
git clone --depth 1 https://github.com/joshazze/fernando-pessoa-agents.git \
  "$HOME/.claude/vendor/fernando-pessoa-agents"
cd "$HOME/.claude/vendor/fernando-pessoa-agents" && ./install.sh
```

O instalador de lá costura as personas no `CLAUDE.md`, copia os comandos e posiciona os hooks. Os
hooks precisam ser ligados no `settings.json` com o mesmo `jq` do Passo 4: `UserPromptSubmit` para
persona ambiente, `PreToolUse` (com `matcher` de escrita) para persona de guarda.

**Critério de aceite:** uma sessão nova reconhece o gatilho da persona sem que ninguém cite o nome
dela.

---

## Passo 10 — Camada de aulas (opcional)

Se o dono estuda e quer capturar aula:

```bash
AULAS=">>>VAULT_AULAS<<<"      # pode ser o mesmo vault, mas separar costuma ser melhor
mkdir -p "$AULAS"/{Atual,Concluidas,Calendarios,_anexos}
printf '# Fila de notas cruas\n\nUma linha por captura. O /save esvazia.\n\n## Fila\n' > "$AULAS/Atual/_fila.md"
```

Escreva também um `CLAUDE.md` na raiz desse vault com o contrato de captura (nota crua nasce
taggeada `desorganizada`, organizar é trabalho de arquivista sem resumir nada, exercício é do aluno).
O molde está em `aulas/CLAUDE.md.tmpl` no repositório.

A captura sem atrito usa o plugin `blank-page` (instalável por BRAT a partir de
`joshazze/obsidian-blank-page`): a nota nasce nomeada, taggeada e com uma linha na fila.

**Critério de aceite:** `Atual/_fila.md` existe e o `CLAUDE.md` do vault de aulas está escrito.

---

## Passo 11 — Primeira passada

```bash
"$HOME/.claude/cerebro/vizinhos.sh"
"$HOME/.claude/cerebro/hubs.sh"
```

A primeira passada de backlinks leva um a dois segundos num vault pequeno. Da segunda em diante,
quando nada muda, ela não reescreve arquivo nenhum.

**Critério de aceite:** as notas com citações ganharam uma seção `## Vizinhos`, e `hubs.md` existe.

---

## Passo 12 — Verificar e entregar

```bash
bytes=$("$HOME/.claude/cerebro/cerebro-recall.sh" | wc -c)
echo "recall: $bytes bytes (~$((bytes / 4)) tokens por turno)"
[ "$bytes" -lt 20000 ] && echo "dentro do teto" || echo "ACIMA DO TETO: enxugue o MASTER.md"
jq -e '.hooks.SessionStart' "$HOME/.claude/settings.json" >/dev/null && echo "hook ligado"
grep -q "cerebro:inicio" "$HOME/.claude/CLAUDE.md" && echo "CLAUDE.md ok"
```

Depois entregue ao dono, em no máximo dez linhas:

- onde o cérebro mora e como abrir no Obsidian;
- o que roda sozinho (recall, backlinks, hubs, gasto) e o que ele chama (`/save`, `/link`,
  `/consolidar`);
- o custo medido do recall, em tokens por turno;
- a única coisa que ele precisa lembrar: **falar naturalmente, e rodar `/save` antes do `/clear`**;
- que o vault é dele, local, e que nada disso sai da máquina.

**Critério de aceite:** o recall roda abaixo do teto, o hook está ligado, e a próxima sessão começa
sabendo quem é o dono.

---

## Depois da instalação

- **Diagnóstico:** `./doctor.sh` no repositório (ou peça ao Claude para checar dependências, recall,
  notas órfãs e nós fantasma).
- **Medir o próprio grafo:** `python3 tools/medir.py --vault <VAULT>`. Sai um JSON com número de
  notas, ligações, componentes, caminho médio, agrupamento e hubs, mais quatro figuras. Roda
  anonimizado por padrão: um grafo de vault com rótulos conta a vida de quem o escreveu.
- **Desinstalar:** `./install.sh --desinstalar` tira os hooks, o bloco do `CLAUDE.md` e os scripts.
  O vault fica onde está, porque ele é da pessoa, não do programa.
- **A teoria por trás disso:** `docs/teoria.pdf` no repositório.
