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

```markdown
# cerebro.env — configuração do Cérebro. Instalado em ~/.claude/cerebro.env
# Todo script do Cérebro lê este arquivo. Nenhum caminho fica escrito no código.

# Caminho absoluto do vault Obsidian, sem barra no final. Obrigatório.
#   macOS + iCloud: $HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Cerebro
#   local:          $HOME/Cerebro
CEREBRO_VAULT="$HOME/Cerebro"

# Nome de quem é dono do cérebro. Usado só nas sementes do vault.
CEREBRO_OWNER=""

# Tracking de custo por sessão: on | off
CEREBRO_GASTOS=on

# Moeda local do relatório de gasto (o custo bruto vem sempre em USD).
CEREBRO_MOEDA=BRL
CEREBRO_MOEDA_SIMBOLO="R$"
CEREBRO_TAXA_API="https://economia.awesomeapi.com.br/json/last/USD-BRL"
CEREBRO_TAXA_FALLBACK=5.75

# Teto do recall em bytes. Passou disso, corta e avisa.
CEREBRO_RECALL_MAX=20000

# Citações necessárias para uma nota virar hub emergente.
CEREBRO_HUB_MIN=5

# Pastas ignoradas em toda varredura (separadas por espaço).
CEREBRO_EXCLUDE=".obsidian gastos recibos _backup arquivo .trash"

# Notas que nunca recebem seção `## Vizinhos`.
CEREBRO_NO_BACKLINK="MASTER.md hubs.md"

# Pastas que não disputam ranking de hub (bolhas isoladas do grafo).
CEREBRO_HUB_SKIP=""
```

**Critério de aceite:** `. $HOME/.claude/cerebro.env; echo $CEREBRO_VAULT` imprime o caminho certo.

---

## Passo 3 — Os scripts

Sete arquivos em `$HOME/.claude/cerebro/`. Escreva cada um literal e depois
`chmod +x $HOME/.claude/cerebro/*.sh`.

### 3.1 `lib.sh` — base comum

Esconde as diferenças entre macOS e Linux, e concentra as duas primitivas que mantêm o vault
íntegro: lock de instância única e escrita atômica.

```bash
#!/bin/bash
# lib.sh — base comum dos scripts do Cérebro.
#
# Responsabilidades:
#   1. carregar a configuração (~/.claude/cerebro.env) e validar o vault;
#   2. esconder as diferenças de macOS (BSD) e Linux (GNU) em stat/date;
#   3. oferecer lock de instância única e escrita atômica.
#
# Nenhum script do Cérebro fala com o sistema de arquivos sem passar por aqui.

CEREBRO_HOME="${CEREBRO_HOME:-$HOME/.claude}"
CEREBRO_ENV="${CEREBRO_ENV:-$CEREBRO_HOME/cerebro.env}"

# --- Configuração --------------------------------------------------------

# shellcheck source=/dev/null
[ -f "$CEREBRO_ENV" ] && . "$CEREBRO_ENV"

VAULT="${CEREBRO_VAULT:-}"
OWNER="${CEREBRO_OWNER:-}"
MOEDA="${CEREBRO_MOEDA:-BRL}"
GASTOS="${CEREBRO_GASTOS:-on}"

# Diretórios do vault que nunca entram em varredura (bolhas isoladas do grafo,
# lixo do app e backups). Sobrescrevível pelo cerebro.env.
CEREBRO_EXCLUDE="${CEREBRO_EXCLUDE:-.obsidian gastos recibos _backup arquivo .trash}"

cerebro_require_vault() {
  if [ -z "$VAULT" ]; then
    echo "cerebro: CEREBRO_VAULT não definido em $CEREBRO_ENV" >&2
    return 1
  fi
  if [ ! -d "$VAULT" ]; then
    echo "cerebro: vault não encontrado: $VAULT" >&2
    return 1
  fi
  return 0
}

# Varredura padrão de notas: todos os .md do vault menos as pastas excluídas.
# Emite caminhos terminados em NUL. Predicados extras do find podem ser passados
# como argumentos (ex.: cerebro_find_md -mtime -1).
cerebro_find_md() {
  local args=() d
  for d in $CEREBRO_EXCLUDE; do args+=( -not -path "*/$d/*" ); done
  find "$VAULT" -name "*.md" "${args[@]}" "$@" -print0 2>/dev/null
}

# --- Portabilidade macOS / Linux ----------------------------------------

case "$(uname -s)" in
  Darwin)
    # BSD stat. O -t recebe uma string strftime, igual à do date do GNU.
    _mtime_fmt() { stat -f "%Sm" -t "$2" "$1" 2>/dev/null; }
    _mtime_epoch() { stat -f "%m" "$1" 2>/dev/null; }
    _size_bytes() { stat -f "%z" "$1" 2>/dev/null; }
    ;;
  *)
    _mtime_fmt() { date -d "@$(stat -c %Y "$1" 2>/dev/null)" +"$2" 2>/dev/null; }
    _mtime_epoch() { stat -c "%Y" "$1" 2>/dev/null; }
    _size_bytes() { stat -c "%s" "$1" 2>/dev/null; }
    ;;
esac

# --- Lock de instância única --------------------------------------------
#
# mkdir é atômico nos dois sistemas e não depende do flock, que o macOS não traz.
# Um lock com mais de TTL minutos é considerado órfão (a execução anterior morreu)
# e é recolhido antes da tentativa de aquisição.
#
#   cerebro_lock <nome> [ttl_minutos]   -> 0 adquiriu, 1 já havia outra instância
#
# Quem adquire é responsável por chamar cerebro_unlock no trap de saída.

cerebro_lock() {
  local name="$1" ttl="${2:-15}"
  CEREBRO_LOCKDIR="${TMPDIR:-/tmp}/cerebro-$name.lock.d"
  if [ -d "$CEREBRO_LOCKDIR" ] && [ -n "$(find "$CEREBRO_LOCKDIR" -prune -mmin +"$ttl" 2>/dev/null)" ]; then
    rmdir "$CEREBRO_LOCKDIR" 2>/dev/null
  fi
  mkdir "$CEREBRO_LOCKDIR" 2>/dev/null || return 1
  return 0
}

cerebro_unlock() {
  [ -n "$CEREBRO_LOCKDIR" ] && rmdir "$CEREBRO_LOCKDIR" 2>/dev/null
  return 0
}

# --- Escrita atômica -----------------------------------------------------
#
# Um temp no MESMO diretório do alvo faz do mv um rename(2), que é atômico
# dentro do mesmo sistema de arquivos: ou o leitor vê o arquivo antigo inteiro,
# ou o novo inteiro, nunca metade dos dois. Temp de nome fixo em /tmp já causou
# corrupção quando duas sessões rodaram junto; por isso mktemp sempre.
#
#   tmp=$(cerebro_tmp_for "$alvo") ; ... > "$tmp" ; cerebro_commit "$tmp" "$alvo" [keep-mtime]

cerebro_tmp_for() {
  mktemp "$(dirname "$1")/.cerebro.XXXXXX"
}

cerebro_commit() {
  local tmp="$1" target="$2" keep="${3:-}"
  [ -s "$tmp" ] || { rm -f "$tmp"; return 1; }
  # touch -r copia o mtime do original para o temp antes da troca: atualização
  # automática (backlink) não conta como edição de conteúdo e não pode disparar
  # o filtro de "modificado nas últimas 24h" do recall.
  if [ "$keep" = "keep-mtime" ] && [ -f "$target" ]; then
    touch -r "$target" "$tmp" 2>/dev/null
  fi
  mv -f "$tmp" "$target"
}
```

### 3.2 `cerebro-recall.sh` — o que entra no contexto

```bash
#!/bin/bash
# cerebro-recall.sh — injeta o contexto do Cérebro no início de cada sessão.
#
# O que entra no contexto:
#   1. MASTER.md inteiro. É o índice, e sem índice não há navegação.
#   2. Um ÍNDICE do que mudou nas últimas 24h: uma linha por arquivo com
#      caminho, hora, tamanho e primeiro heading. NUNCA o conteúdo.
#
# O modelo lê o arquivo relevante sob demanda (puxa, não recebe empurrado).
# Despejar o conteúdo de tudo que mudou parece útil e é a ruína: o recall é
# recontado em todo turno até a compactação, então cada KB aqui é cobrado
# dezenas de vezes na mesma conversa.
#
# Teto duro em CEREBRO_RECALL_MAX bytes. Se o índice estourar, corta e avisa.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

cerebro_require_vault || exit 0
MAX_BYTES="${CEREBRO_RECALL_MAX:-20000}"

recall_output() {
  echo "=== CEREBRO RECALL ==="
  echo ""
  echo "INSTRUCAO: antes da primeira resposta da sessao, se o prompt tocar em"
  echo "qualquer projeto ou topico do MASTER abaixo ou do indice de alteracoes,"
  echo "LER o arquivo correspondente do vault ANTES de responder. O indice lista"
  echo "SO caminhos: a leitura e sob demanda, nunca automatica."
  echo ""

  if [ -f "$VAULT/MASTER.md" ]; then
    mod_time=$(_mtime_fmt "$VAULT/MASTER.md" "%Y-%m-%d %H:%M")
    echo "--- MASTER.md ($mod_time) [SEMPRE INJETADO] ---"
    cat "$VAULT/MASTER.md"
    echo ""
  else
    echo "[aviso] $VAULT/MASTER.md nao existe. O cerebro esta sem indice."
    echo ""
  fi

  echo "=== ALTERACOES RECENTES (ultimas 24h) — INDICE, ler sob demanda ==="
  echo ""

  count=0
  while IFS= read -r -d '' f; do
    relpath="${f#"$VAULT"/}"
    [ "$relpath" = "MASTER.md" ] && continue
    mod_time=$(_mtime_fmt "$f" "%d/%m %H:%M")
    kb=$(( ( $(_size_bytes "$f" || echo 0) + 512 ) / 1024 ))
    heading=$(grep -m1 "^#" "$f" 2>/dev/null | cut -c1-80)
    [ -z "$heading" ] && heading=$(grep -m1 "[^[:space:]]" "$f" 2>/dev/null | cut -c1-80)
    echo "- $relpath ($mod_time, ${kb}KB) ${heading:+— $heading}"
    count=$((count + 1))
  done < <(cerebro_find_md -mtime -1 | sort -z)

  [ "$count" -eq 0 ] && echo "Nenhuma alteracao nas ultimas 24h."

  echo ""
  echo "=== FIM RECALL ==="
}

out=$(recall_output)
if [ ${#out} -gt "$MAX_BYTES" ]; then
  printf '%s' "$out" | head -c "$MAX_BYTES"
  echo ""
  echo "[RECALL TRUNCADO em ${MAX_BYTES} bytes: o indice passou do teto. Ler MASTER.md direto se faltar algo.]"
else
  printf '%s\n' "$out"
fi
```

### 3.3 `vizinhos.sh` — backlinks de graça

```bash
#!/bin/bash
# vizinhos.sh — mantém, em cada nota, uma seção `## Vizinhos` com a linha
#
#     _backlinks (auto):_ [[a]] · [[b]] · [[c]]
#
# listando quem aponta para ela. Custo em tokens: zero. É shell puro, roda em
# segundo plano no início da sessão, e o modelo colhe o resultado ao abrir
# qualquer nota: uma leitura entrega de 5 a 15 rotas de navegação.
#
# Três invariantes que este script não pode violar:
#
#   1. Idempotência. Rodar duas vezes não duplica nada. Linhas de vizinhos
#      escritas à mão (que não começam com `_backlinks (auto):_`) ficam intactas.
#   2. Passada única. A versão ingênua fazia um grep por nota dentro do laço de
#      notas, O(N²) de processos, e levava minutos num vault de 180 notas. Aqui
#      um único awk extrai todos os pares (alvo, fonte) de uma vez.
#   3. mtime preservado. Escrever backlink não é editar conteúdo. Se o mtime
#      subir, o recall passa a enxergar o vault inteiro como "modificado nas
#      últimas 24h" e injeta tudo. Foi exatamente esse laço de realimentação que
#      levou um recall a 426KB por sessão.
#
# Só o corpo da nota conta como citação: a leitura para em `## Vizinhos`. Sem
# isso o backlink automático de ontem viraria a citação de hoje, e o grafo
# convergiria para todo mundo apontando para todo mundo.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

cerebro_require_vault || exit 0
cerebro_lock vizinhos 15 || exit 0
trap 'cerebro_unlock' EXIT

WORK=$(mktemp -d "${TMPDIR:-/tmp}/vizinhos.XXXXXX") || exit 1
trap 'rm -rf "$WORK"; cerebro_unlock' EXIT

# Notas que nunca recebem seção de vizinhos: o índice (que é hub de tudo e
# ficaria com uma linha quilométrica) e os arquivos gerados.
NO_BACKLINK="${CEREBRO_NO_BACKLINK:-MASTER.md hubs.md}"

is_excluded_target() {
  local rel="$1" d
  for d in $NO_BACKLINK; do [ "$rel" = "$d" ] && return 0; done
  for d in $CEREBRO_EXCLUDE; do case "$rel" in "$d"/*|*/"$d"/*) return 0 ;; esac; done
  return 1
}

# --- Passada 1: extrair pares "alvo<TAB>fonte" de todas as notas de uma vez.
# Links com # (heading ou bloco) são ignorados; o alias depois do | é descartado;
# o caminho é reduzido ao basename, que é como o Obsidian resolve.
cerebro_find_md | xargs -0 awk '
  FNR == 1 {
    inbody = 1
    srcbase = FILENAME
    sub(/\.md$/, "", srcbase)
    sub(/^.*\//, "", srcbase)
  }
  /^## Vizinhos[[:space:]]*$/ { inbody = 0 }
  inbody {
    line = $0
    while (match(line, /\[\[[^]]+\]\]/)) {
      lk = substr(line, RSTART + 2, RLENGTH - 4)
      line = substr(line, RSTART + RLENGTH)
      sub(/\|.*$/, "", lk)
      if (lk ~ /#/) continue
      sub(/^.*\//, "", lk)
      gsub(/^[ \t]+|[ \t]+$/, "", lk)
      if (lk != "" && lk != srcbase) print lk "\t" srcbase
    }
  }
' | sort -u > "$WORK/pairs"

# --- Passada 2: agrupar em "alvo<TAB>[[a]] · [[b]] · ...".
awk -F'\t' '
  $1 != prev {
    if (prev != "") print prev "\t" acc
    prev = $1; acc = "[[" $2 "]]"
    next
  }
  { acc = acc " · [[" $2 "]]" }
  END { if (prev != "") print prev "\t" acc }
' "$WORK/pairs" > "$WORK/map"

# --- Passada 3: atualizar cada alvo, e só quando a linha automática mudou.
while IFS= read -r -d '' target; do
  rel="${target#"$VAULT"/}"
  is_excluded_target "$rel" && continue
  base=$(basename "$target" .md)

  backlinks=$(awk -F'\t' -v k="$base" '$1 == k { print $2; exit }' "$WORK/map")
  [ -z "$backlinks" ] && continue

  auto_line="_backlinks (auto):_ $backlinks"

  current=$(grep -m1 "^_backlinks (auto):_" "$target" 2>/dev/null)
  [ "$current" = "$auto_line" ] && continue   # no-op: nem abre para escrita

  if grep -q "^## Vizinhos" "$target"; then
    tmp=$(cerebro_tmp_for "$target") || continue
    awk -v auto="$auto_line" '
      BEGIN { in_sec=0; placed=0 }
      /^## Vizinhos[[:space:]]*$/ { print; in_sec=1; placed=0; next }
      in_sec && /^_backlinks \(auto\):_/ {
        if (!placed) { print auto; placed=1 }
        next
      }
      in_sec && (/^## / || /^# /) {
        if (!placed) { print auto; print ""; placed=1 }
        in_sec=0; print; next
      }
      { print }
      END { if (in_sec && !placed) print auto }
    ' "$target" > "$tmp" && cerebro_commit "$tmp" "$target" keep-mtime || rm -f "$tmp"
  else
    ref=$(mktemp "${TMPDIR:-/tmp}/viz-ref.XXXXXX")
    touch -r "$target" "$ref" 2>/dev/null
    printf "\n## Vizinhos\n%s\n" "$auto_line" >> "$target"
    touch -r "$ref" "$target" 2>/dev/null
    rm -f "$ref"
  fi
done < <(cerebro_find_md | sort -z)
```

### 3.4 `hubs.sh` — descobrir os pontos de entrada

```bash
#!/bin/bash
# hubs.sh — regenera `hubs.md` com as notas que acumularam MIN ou mais citações
# no corpo das outras notas. Custo em tokens: zero.
#
# A ideia é que hub não se decreta, se descobre. Contar grau de entrada revela
# os agrupamentos que já existem no vault e ainda não têm nome. É a versão
# barata da noção de autoridade em grafos de hipertexto: quem é citado por
# muitos é ponto de entrada natural, e ponto de entrada é o que o modelo precisa
# para navegar em duas leituras.
#
# Decisões que importam:
#   - MASTER.md e hubs.md não contam como fonte de citação. O índice aponta para
#     tudo; se contasse, o ranking mediria o índice, não o vault.
#   - Só o corpo conta (a leitura para em `## Vizinhos`), pelo mesmo motivo do
#     vizinhos.sh: backlink automático não é citação.
#   - Escreve em hubs.md, nunca no MASTER. Um bloco autogerado dentro do arquivo
#     que é injetado inteiro em toda sessão dobra o custo fixo da sessão.
#   - No-op quando a lista não muda: não reescreve, não mexe no mtime.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

cerebro_require_vault || exit 0
cerebro_lock hubs 15 || exit 0
trap 'cerebro_unlock' EXIT

HUBSFILE="$VAULT/hubs.md"
MIN="${CEREBRO_HUB_MIN:-5}"
# Pastas que são bolhas independentes no grafo e não disputam ranking de hub.
HUB_SKIP="${CEREBRO_HUB_SKIP:-}"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/hubs.XXXXXX") || exit 1
trap 'rm -rf "$WORK"; cerebro_unlock' EXIT

is_excluded_target() {
  local rel="$1" d
  case "$rel" in MASTER.md|hubs.md) return 0 ;; esac
  for d in $CEREBRO_EXCLUDE $HUB_SKIP; do
    case "$rel" in "$d"/*|*/"$d"/*) return 0 ;; esac
  done
  return 1
}

cerebro_find_md -not -name "MASTER.md" -not -name "hubs.md" | xargs -0 awk '
  FNR == 1 {
    inbody = 1
    srcbase = FILENAME
    sub(/\.md$/, "", srcbase)
    sub(/^.*\//, "", srcbase)
  }
  /^## Vizinhos[[:space:]]*$/ { inbody = 0 }
  inbody {
    line = $0
    while (match(line, /\[\[[^]]+\]\]/)) {
      lk = substr(line, RSTART + 2, RLENGTH - 4)
      line = substr(line, RSTART + RLENGTH)
      sub(/\|.*$/, "", lk)
      if (lk ~ /#/) continue
      sub(/^.*\//, "", lk)
      gsub(/^[ \t]+|[ \t]+$/, "", lk)
      if (lk != "" && lk != srcbase) print lk "\t" srcbase
    }
  }
' | sort -u > "$WORK/pairs"

awk -F'\t' '{ n[$1]++ } END { for (k in n) print n[k] "\t" k }' "$WORK/pairs" > "$WORK/counts"

: > "$WORK/hits"
while IFS= read -r -d '' target; do
  rel="${target#"$VAULT"/}"
  is_excluded_target "$rel" && continue
  base=$(basename "$target" .md)
  count=$(awk -F'\t' -v k="$base" '$2 == k { print $1; exit }' "$WORK/counts")
  [ -n "$count" ] && [ "$count" -ge "$MIN" ] && printf "%d\t%s\t%s\n" "$count" "$base" "$rel" >> "$WORK/hits"
done < <(cerebro_find_md)

# Basename repetido em pastas diferentes: linkar com caminho para desambiguar.
dupes=$(cut -f2 "$WORK/hits" 2>/dev/null | sort | uniq -d)

{
  echo "# Hubs emergentes"
  echo ""
  echo "_Notas com >= ${MIN} citações no corpo das outras notas. Autogerado por \`hubs.sh\`._"
  echo ""
  if [ -s "$WORK/hits" ]; then
    sort -t"$(printf '\t')" -k1,1nr -k2,2 "$WORK/hits" | while IFS=$'\t' read -r n base rel; do
      pathless="${rel%.md}"
      if printf '%s\n' "$dupes" | grep -qx "$base"; then
        echo "- [[$pathless|$base]] — ${n}×"
      elif [ "$pathless" = "$base" ]; then
        echo "- [[$base]] — ${n}×"
      else
        echo "- [[$pathless|$base]] — ${n}×"
      fi
    done
  else
    echo "_(nenhuma nota atingiu o limiar ainda)_"
  fi
} > "$WORK/section"

if [ -f "$HUBSFILE" ] && cmp -s "$WORK/section" "$HUBSFILE"; then
  exit 0
fi
tmp=$(cerebro_tmp_for "$HUBSFILE") || exit 1
cat "$WORK/section" > "$tmp" && cerebro_commit "$tmp" "$HUBSFILE" || rm -f "$tmp"
```

### 3.5 `session-start.sh` — o gancho de início de sessão

```bash
#!/bin/bash
# session-start.sh — o único hook SessionStart do Cérebro. Faz, nesta ordem:
#
#   1. fecha as linhas LIVE de gasto que a sessão anterior deixou abertas;
#   2. dispara vizinhos.sh e hubs.sh em segundo plano (zero token, alguns
#      segundos; o resultado é colhido pela sessão seguinte, então bloquear
#      aqui só atrasaria o primeiro prompt sem ganho nenhum);
#   3. imprime o recall, que é a única coisa que custa contexto.
#
# Tudo que este arquivo escreve na saída padrão entra no contexto da sessão.
# Cuidado com echo de depuração aqui dentro.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

export LC_ALL=C
TMP="${TMPDIR:-/tmp}"

if [ "$GASTOS" = "on" ] && [ -n "$VAULT" ] && [ -d "$VAULT/gastos/claude-code" ]; then
  for f in "$VAULT"/gastos/claude-code/*.md; do
    [ -f "$f" ] || continue
    grep -q "^| LIVE" "$f" 2>/dev/null || continue
    # A hora de fim da sessão é o último mtime do arquivo: foi a última vez que
    # aquela sessão gravou custo.
    ts=$(_mtime_fmt "$f" "%H:%M:%S")
    [ -z "$ts" ] && ts=$(date +%H:%M:%S)
    gtmp=$(cerebro_tmp_for "$f") || continue
    awk -v ts="$ts" '
      /^\| LIVE:[0-9]+/ { sub(/LIVE:[0-9]+/, ts); print; next }
      /^\| LIVE/        { sub(/LIVE/, ts); print; next }
      { print }
    ' "$f" > "$gtmp" && cerebro_commit "$gtmp" "$f" || rm -f "$gtmp"
  done
fi

# Zera o debounce de custo e os rótulos de assunto da sessão anterior.
rm -f "$TMP"/cerebro_cost_*.txt "$TMP"/cerebro_topic_*.txt "$TMP/cerebro_session_topic.txt" 2>/dev/null

"$DIR/vizinhos.sh" >/dev/null 2>&1 &
"$DIR/hubs.sh"     >/dev/null 2>&1 &

exec "$DIR/cerebro-recall.sh"
```

### 3.6 `update-gastos.sh` — custo por sessão (opcional)

```bash
#!/bin/bash
# update-gastos.sh — escreve o custo da sessão em curso no vault, em tempo real.
# Chamado pela statusline a cada mudança de custo. Nenhum token envolvido: a
# statusline já recebe as métricas do processo do Claude Code e este script só
# faz aritmética e edição de tabela.
#
# Uso: update-gastos.sh <custo_usd> <taxa> <duracao_ms> <modelo> <tokens> <sid>
#
# Cada sessão tem sua própria linha LIVE:<sid>, o que torna o arquivo seguro com
# várias sessões abertas ao mesmo tempo. O session-start.sh da próxima sessão
# carimba a hora por cima do LIVE e fecha a linha.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

export LC_ALL=C
[ "$GASTOS" = "on" ] || exit 0
cerebro_require_vault || exit 0

cost_usd="$1"; rate="$2"; duration_ms="$3"; model="$4"; tokens="$5"; sid="${6:-$$}"
[ -n "$cost_usd" ] || exit 0

GASTOS_DIR="$VAULT/gastos"
TODAY=$(date +%Y-%m-%d)
DAILY_FILE="$GASTOS_DIR/claude-code/$TODAY.md"
TOTAL_FILE="$GASTOS_DIR/total.md"
SIMBOLO="${CEREBRO_MOEDA_SIMBOLO:-R$}"
mkdir -p "$GASTOS_DIR/claude-code"

cost_usd_fmt=$(awk "BEGIN { printf \"%.2f\", $cost_usd }")
cost_loc_fmt=$(awk "BEGIN { printf \"%.2f\", $cost_usd * $rate }")

duration_sec=$((duration_ms / 1000))
if [ "$duration_sec" -ge 3600 ]; then
  duration_fmt="$((duration_sec / 3600))h$(( (duration_sec % 3600) / 60 ))m"
elif [ "$duration_sec" -ge 60 ]; then
  duration_fmt="$((duration_sec / 60))m"
else
  duration_fmt="${duration_sec}s"
fi

# Cabeçalho reconstruído se faltar qualquer uma das três linhas estruturais.
# O arquivo vive num vault sincronizado e editável à mão; assumir que ele
# continua íntegro entre duas execuções é otimismo caro.
needs_header=false
if [ ! -f "$DAILY_FILE" ]; then
  needs_header=true
elif ! grep -q "^# $TODAY" "$DAILY_FILE" || ! grep -q "^Total:" "$DAILY_FILE" || ! grep -q "^| Hora |" "$DAILY_FILE"; then
  needs_header=true
fi

if $needs_header; then
  existing_rows=""
  [ -f "$DAILY_FILE" ] && existing_rows=$(grep -E "^\| [0-9LI]" "$DAILY_FILE" 2>/dev/null)
  {
    echo "# $TODAY $(date +%H:%M:%S) — [[gastos/total|Gastos]]"
    echo ""
    echo "Total: \$0.00 / $SIMBOLO 0.00"
    echo ""
    echo "| Hora | Modelo | Duracao | Tokens | USD | ${CEREBRO_MOEDA:-BRL} | Assunto |"
    echo "|---|---|---|---|---|---|---|"
    [ -n "$existing_rows" ] && printf "%s\n" "$existing_rows"
  } > "$DAILY_FILE"
fi

TMP="${TMPDIR:-/tmp}"
topic=$(cat "$TMP/cerebro_topic_${sid}.txt" 2>/dev/null || cat "$TMP/cerebro_session_topic.txt" 2>/dev/null || echo "—")
topic=$(printf '%s' "$topic" | tr '|' '-' | tr -d '\n')

LIVE_TAG="LIVE:${sid}"
NEW_LINE="| ${LIVE_TAG} | $model | $duration_fmt | $tokens | \$$cost_usd_fmt | $SIMBOLO $cost_loc_fmt | $topic |"
if grep -q "^| ${LIVE_TAG}" "$DAILY_FILE" 2>/dev/null; then
  tmp=$(cerebro_tmp_for "$DAILY_FILE") || exit 0
  awk -v tag="$LIVE_TAG" -v line="$NEW_LINE" '
    index($0, "| " tag) == 1 { print line; next }
    { print }
  ' "$DAILY_FILE" > "$tmp" && cerebro_commit "$tmp" "$DAILY_FILE" || rm -f "$tmp"
else
  printf "%s\n" "$NEW_LINE" >> "$DAILY_FILE"
fi

day_usd=$(awk -F'|' '/^\| [0-9LI]/ { gsub(/[$ ]/, "", $6); if ($6+0 > 0) sum += $6 } END { printf "%.2f", sum }' "$DAILY_FILE")
day_loc=$(awk "BEGIN { printf \"%.2f\", $day_usd * $rate }")
tmp=$(cerebro_tmp_for "$DAILY_FILE") || exit 0
awk -v total="Total: \$$day_usd / $SIMBOLO $day_loc" '
  /^Total:/ { print total; next }
  { print }
' "$DAILY_FILE" > "$tmp" && cerebro_commit "$tmp" "$DAILY_FILE" || rm -f "$tmp"

# --- Agregado geral -------------------------------------------------------
total_usd=0; total_sessions=0; days_active=0; total_tokens=0
month_table=""
for f in "$GASTOS_DIR"/claude-code/*.md; do
  [ -f "$f" ] || continue
  days_active=$((days_active + 1))
  file_data=$(awk -F'|' '/^\| [0-9LI]/ { gsub(/[$ ]/, "", $6); if ($6+0 > 0) { sum += $6; n++ } } END { printf "%.2f|%d", sum, n }' "$f")
  fusd=${file_data%%|*}; fn=${file_data##*|}
  total_usd=$(awk "BEGIN { printf \"%.2f\", $total_usd + $fusd }")
  total_sessions=$((total_sessions + fn))
  ft=$(awk -F'|' '/^\| [0-9LI]/ { gsub(/[ ]/, "", $5); if ($5+0 > 0) sum += $5 } END { printf "%d", sum }' "$f")
  total_tokens=$((total_tokens + ft))
  bn=$(basename "$f" .md)
  month_table="$month_table${bn:0:7}|$fusd|$ft\n"
done
total_loc=$(awk "BEGIN { printf \"%.2f\", $total_usd * $rate }")

month_rows=$(printf '%b' "$month_table" | awk -F'|' '
  { usd[$1] += $2; tok[$1] += $3 }
  END { for (m in usd) printf "%s|%.2f|%d\n", m, usd[m], tok[m] }
' | sort -r)

month_md=""
while IFS='|' read -r m musd mtok; do
  [ -z "$m" ] && continue
  mloc=$(awk "BEGIN { printf \"%.2f\", $musd * $rate }")
  month_md="$month_md| $m | $mtok | \$$musd | $SIMBOLO $mloc |\n"
done <<< "$month_rows"

daily_links=""
for f in "$GASTOS_DIR"/claude-code/*.md; do
  [ -f "$f" ] || continue
  d=$(basename "$f" .md)
  daily_links="$daily_links- [[gastos/claude-code/$d|$d]]\n"
done

ttmp=$(mktemp "$GASTOS_DIR/.total.XXXXXX") || exit 0
cat > "$ttmp" <<EOF
# Gastos Claude

| Tokens | USD | ${CEREBRO_MOEDA:-BRL} | Sessoes | Dias |
|---|---|---|---|---|
| $total_tokens | \$$total_usd | $SIMBOLO $total_loc | $total_sessions | $days_active |

## Por mes

| Mes | Tokens | USD | ${CEREBRO_MOEDA:-BRL} |
|---|---|---|---|
$(printf '%b' "$month_md")

## Dias

$(printf '%b' "$daily_links")

> Atualizado: $(date +%Y-%m-%d\ %H:%M:%S)
EOF
cerebro_commit "$ttmp" "$TOTAL_FILE" || rm -f "$ttmp"
```

### 3.7 `statusline.sh` — linha de status e gatilho do gasto (opcional)

```bash
#!/bin/bash
# statusline.sh — linha de status do Claude Code e gatilho do tracking de gasto.
#
# O Claude Code entrega um JSON na entrada padrão a cada atualização. Duas
# coisas acontecem aqui:
#   1. imprime branch, modelo, ocupação de contexto, tokens, custo e duração;
#   2. quando o custo muda, chama update-gastos.sh em segundo plano.
#
# O tracking pega carona na statusline porque ela já roda de graça a cada
# atualização de tela. Um hook próprio para isso custaria uma execução extra por
# turno sem entregar nada a mais.
#
# Dependências: jq. Sem rede, a cotação cai para o último valor em cache e, na
# falta dele, para CEREBRO_TAXA_FALLBACK.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

input=$(cat)
command -v jq >/dev/null 2>&1 || { printf "cerebro: jq nao instalado"; exit 0; }

cwd=$(printf '%s' "$input" | jq -r '.cwd // "."')
context_pct=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // 0')
cost_usd=$(printf '%s' "$input" | jq -r '.cost.total_cost_usd // 0')
duration_ms=$(printf '%s' "$input" | jq -r '.cost.total_duration_ms // 0')
model=$(printf '%s' "$input" | jq -r '.model.display_name // "unknown"')
tokens_in=$(printf '%s' "$input" | jq -r '.context_window.total_input_tokens // 0')
tokens_out=$(printf '%s' "$input" | jq -r '.context_window.total_output_tokens // 0')
tokens_now=$((tokens_in + tokens_out))

TMP="${TMPDIR:-/tmp}"
RATE_CACHE="$TMP/cerebro_rate.txt"
FALLBACK="${CEREBRO_TAXA_FALLBACK:-1}"
API="${CEREBRO_TAXA_API:-https://economia.awesomeapi.com.br/json/last/USD-BRL}"
SIMBOLO="${CEREBRO_MOEDA_SIMBOLO:-R$}"

rate=""
now=$(date +%s)
if [ -f "$RATE_CACHE" ]; then
  cached_time=$(awk 'NR==1' "$RATE_CACHE")
  cached_rate=$(awk 'NR==2' "$RATE_CACHE")
  [ $((now - cached_time)) -lt 3600 ] && [ -n "$cached_rate" ] && rate="$cached_rate"
fi
if [ -z "$rate" ]; then
  if [ "${CEREBRO_MOEDA:-BRL}" = "USD" ]; then
    rate=1
  else
    fetched=$(curl -s --max-time 2 "$API" 2>/dev/null | jq -r '.USDBRL.bid // empty' 2>/dev/null)
    if [ -n "$fetched" ]; then
      rate="$fetched"
      printf "%s\n%s\n" "$now" "$rate" > "$RATE_CACHE"
    else
      rate="${cached_rate:-$FALLBACK}"
    fi
  fi
fi
cost_loc=$(awk "BEGIN { printf \"$SIMBOLO%.2f\", $cost_usd * $rate }")

git_branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)
if [ -n "$git_branch" ]; then
  [ -n "$(git -C "$cwd" status --porcelain 2>/dev/null)" ] && git_branch="${git_branch} *"
  git_part="⎇ ${git_branch}"
else
  git_part="⎇ no git"
fi

duration_sec=$((duration_ms / 1000))
if [ "$duration_sec" -ge 3600 ]; then
  duration_fmt=$(printf "%dh%02dm" $((duration_sec / 3600)) $(( (duration_sec % 3600) / 60 )))
elif [ "$duration_sec" -ge 60 ]; then
  duration_fmt=$(printf "%dm%02ds" $((duration_sec / 60)) $((duration_sec % 60)))
else
  duration_fmt="${duration_sec}s"
fi

if [ "$tokens_now" -ge 1000 ]; then
  tokens_fmt=$(awk "BEGIN { printf \"%.1fk\", $tokens_now / 1000 }")
else
  tokens_fmt="$tokens_now"
fi

if [ "$context_pct" -ge 80 ]; then ctx_color="\033[38;5;196m"
elif [ "$context_pct" -ge 60 ]; then ctx_color="\033[38;5;214m"
else ctx_color="\033[38;5;78m"; fi
reset="\033[0m"

# Gasto: só grava quando o custo muda, e nunca quando ele cai (sessão nova
# reiniciando o contador).
SID="$PPID"
echo "$SID" > "$TMP/cerebro_current_sid.txt"
prev_cost=$(cat "$TMP/cerebro_cost_${SID}.txt" 2>/dev/null || echo "0")
if [ "$GASTOS" = "on" ] && [ "$cost_usd" != "$prev_cost" ]; then
  echo "$cost_usd" > "$TMP/cerebro_cost_${SID}.txt"
  if [ "$(awk "BEGIN { print ($cost_usd < $prev_cost) }")" = "0" ]; then
    "$DIR/update-gastos.sh" "$cost_usd" "$rate" "$duration_ms" "$model" "$tokens_now" "$SID" &
  fi
fi

printf "\033[38;5;96m${git_part}${reset} | \033[38;5;75m${model}${reset} | ${ctx_color}ctx:${context_pct}%%${reset} | tokens:${tokens_fmt} | ${cost_loc} | ⏱ ${duration_fmt}"
```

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

```markdown
<!-- cerebro:inicio -->
# Cérebro (memória permanente)

Vault: `{{VAULT}}`. Dono: {{OWNER}}.

Este bloco é carregado em toda sessão, então ele é curto de propósito: só ativação e contrato.
O detalhe mora no vault e é lido sob demanda.

## Como usar o cérebro

- Ler `MASTER.md` para navegar. Ele é o índice, e chega injetado no início da sessão pelo recall.
- Se o assunto da conversa tocar um projeto ou tópico do MASTER, **ler o arquivo correspondente
  antes de responder**. O recall entrega caminhos, não conteúdo.
- Depois de qualquer `/clear`, o recall reaparece: reler o MASTER e só o que o assunto pedir.
- **Teto de 2 arquivos do vault por turno**, salvo varredura pedida pelo dono. Reabrir o que já
  está no contexto cobra o mesmo token duas vezes. Cada nota tem uma seção `## Vizinhos` mantida
  em shell, com 5 a 15 rotas: dá para navegar sem abrir mais nada.

## Captura contínua (não esperar o /save)

Sempre que um destes disparar na conversa, gravar no vault **na mesma resposta**, mesmo que seja
uma linha:

1. Decisão durável ("daqui pra frente é assim").
2. Prazo ou entrega nova (data e o quê).
3. Gotcha resolvido (algo falhou de jeito não óbvio, e como se resolveu) → `ferramentas/<tool>.md`.
4. Preferência ou regra nova sobre como trabalhar → `regras.md`.
5. Ferramenta nova, ou uso novo de ferramenta conhecida → `ferramentas/`.
6. Projeto novo, ou virada relevante em projeto existente → `projetos/`.
7. Fato do perfil (curso, função, contexto pessoal que muda decisão) → `perfil.md`.
8. Agente, comando ou automação nova → registrar onde o MASTER aponta.

## Onde gravar

- Projeto ativo mora em `projetos/<nome>/` com hub `<nome>.md` (estado atual, o que vale hoje) e
  changelog `<nome>-historico.md` (o que mudou e por quê). Sessão durável entra no histórico como
  `### Sessão AAAA-MM-DD — <título curto sem acento>`, nunca no hub.
- Ferramenta ou técnica cross-projeto: `ferramentas/<nome>.md`.
- Nada de arquivo solto na raiz fora das sementes (`MASTER`, `perfil`, `regras`, `stack`, `hubs`).

## Higiene do grafo

- Toda nota nova precisa de **pelo menos uma citação** vindo de outra nota, senão nasce invisível.
  O hub do projeto cita o arquivo na primeira menção.
- `[[wikilink]]` que não resolve vira nó fantasma no grafo. Se o alvo não existe como nota, usar
  `código inline`, não wikilink.
- Wikilink com caminho completo (`[[projetos/x/x|x]]`) sobrevive a renomeação.
- **Atualizar, não acumular.** Fato que mudou é reescrito, não empilhado. O histórico do projeto
  é o lugar do que aconteceu; o hub é o lugar do que é.
- Escrever só o que não é derivável do código ou do git.

## O que roda sozinho

- `SessionStart` fecha o gasto da sessão anterior, atualiza backlinks e hubs em segundo plano, e
  injeta o recall. Tudo em shell, zero token.
- `## Vizinhos` de cada nota é autogerado. Não editar essa linha à mão; linhas manuais na mesma
  seção são preservadas.
- `hubs.md` é autogerado por contagem de citações. Não editar.

## Comandos

- `/save` consolida a conversa no vault e prepara o `/clear`.
- `/link` costura wikilinks entre notas que se citam em texto.
- `/consolidar` funde duplicatas e arquiva o que morreu, sem apagar nada.
<!-- cerebro:fim -->
```

**Critério de aceite:** `grep -c cerebro:inicio $HOME/.claude/CLAUDE.md` devolve 1, e o conteúdo
que já existia no arquivo continua lá.

---

## Passo 6 — Os comandos

Três arquivos em `$HOME/.claude/commands/`. Substitua `{{VAULT}}` pelo caminho real.

### 6.1 `save.md`

```markdown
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
```

### 6.2 `link.md`

````markdown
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
````

### 6.3 `consolidar.md`

```markdown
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
```

**Critério de aceite:** os três arquivos existem e não têm `{{VAULT}}` sobrando.

---

## Passo 7 — As sementes do vault

Quatro arquivos na raiz do vault. **Não sobrescreva** o que já existir. Substitua `{{OWNER}}` e
`{{DATA}}`, e preencha o que você já sabe sobre o dono a partir do Passo 0.

### 7.1 `MASTER.md` — o índice

É o único arquivo injetado inteiro em toda sessão. Cada linha aqui custa em todo turno de toda
conversa. Uma linha por nota, com um gancho curto que baste para decidir se vale abrir.

```markdown
# Cérebro

Memória permanente de {{OWNER}}. Criado em {{DATA}}.

Este arquivo é injetado **inteiro** em toda sessão. Ele é o índice, não o conteúdo: uma linha por
nota, com um gancho curto que baste para decidir se vale abrir. Se ele passar de umas 60 linhas,
está virando conteúdo, e conteúdo custa em todo turno da conversa.

## Mapa

- [[perfil]] — quem é o dono: contexto, objetivos, preferências
- [[regras]] — regras que mudam o comportamento do assistente
- [[stack]] — eixo do anel de ferramentas e técnicas (`ferramentas/`)
- [[hubs]] — notas mais citadas do vault (autogerado)
- `projetos/` — uma subpasta por projeto ativo: hub `<nome>.md` e changelog `<nome>-historico.md`
- `ferramentas/` — uma nota por ferramenta ou técnica que reaparece entre projetos

### Projetos ativos

_(uma linha por projeto: nome, o que é, onde está)_

### Encerrados

_(projetos que pararam; ficam listados para o histórico não sumir)_

## Automações

- **Recall** — no início da sessão, injeta este arquivo e um índice do que mudou em 24h. Só
  caminhos, nunca conteúdo. Teto de 20KB.
- **Vizinhos** — cada nota ganha uma seção `## Vizinhos` com quem aponta para ela. Shell puro,
  zero token, roda em segundo plano.
- **Hubs** — `hubs.md` lista as notas com 5 ou mais citações. Hub não se decreta, se descobre.
- **Gastos** — custo por sessão em `gastos/`, escrito pela statusline. Zero token.

## Regras do vault

- Atualizar, não acumular.
- Só o que não é derivável do código ou do git.
- Toda nota nova precisa de pelo menos uma citação vindo de outra nota.
- Wikilink com caminho completo (`[[projetos/x/x|x]]`) sobrevive a renomeação.
```

### 7.2 `perfil.md`

```markdown
# Perfil — {{OWNER}}

Indexado em [[MASTER]]. Este arquivo responde "com quem eu estou falando" na primeira linha de
qualquer sessão. Vale mais um fato concreto que muda uma decisão do que dez adjetivos.

## Quem é

- _(função, curso, onde trabalha, cidade)_
- _(idiomas, se importa para o trabalho)_
- _(handles: GitHub, site)_

## Contexto de trabalho

- _(máquina principal, sistema, limitações reais: memória, rede, ferramenta que falta)_
- _(stack do dia a dia)_

## Objetivos

- _(o que essa pessoa quer nos próximos meses, e o que isso implica para as decisões)_

## Preferências de trabalho

- _(direto ou detalhado; pergunta antes ou executa; formato de resposta preferido)_

## Vizinhos
```

### 7.3 `regras.md`

```markdown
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
```

### 7.4 `stack.md`

````markdown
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
````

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
