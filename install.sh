#!/bin/bash
# install.sh — instala o Cérebro numa máquina.
#
#   ./install.sh                          # interativo
#   ./install.sh --vault ~/Cerebro --owner "Nome" --nao-interativo
#   ./install.sh --com-heteronimos --com-aulas ~/Aulas
#   ./install.sh --desinstalar
#
# Este é o caminho determinístico. O caminho agêntico (INSTALAR.md, colado num
# Claude Code) faz o mesmo, na mesma ordem, e ainda semeia o vault com o que
# souber sobre quem instalou. Os dois convergem para o mesmo estado.
#
# Regras que o instalador respeita:
#   - Idempotente. Rodar de novo não duplica hook, bloco ou comando.
#   - Não destrutivo. settings.json e CLAUDE.md existentes são MESCLADOS, com
#     backup datado antes de qualquer escrita.
#   - Nada é sobrescrito no vault. Semente só nasce onde não havia arquivo.

set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
CEREBRO_DIR="$CLAUDE_DIR/cerebro"
ENV_FILE="$CLAUDE_DIR/cerebro.env"
SETTINGS="$CLAUDE_DIR/settings.json"
CLAUDE_MD="$CLAUDE_DIR/CLAUDE.md"
STAMP=$(date +%Y%m%d-%H%M%S)

VAULT=""; OWNER=""; GASTOS="on"; INTERATIVO=1
COM_HET=0; COM_AULAS=0; AULAS_VAULT=""; DESINSTALAR=0

while [ $# -gt 0 ]; do
  case "$1" in
    --vault) VAULT="$2"; shift 2 ;;
    --owner) OWNER="$2"; shift 2 ;;
    --sem-gastos) GASTOS="off"; shift ;;
    --com-heteronimos) COM_HET=1; shift ;;
    --com-aulas)
      COM_AULAS=1; shift
      case "${1:-}" in ""|--*) ;; *) AULAS_VAULT="$1"; shift ;; esac
      ;;
    --nao-interativo) INTERATIVO=0; shift ;;
    --desinstalar) DESINSTALAR=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "argumento desconhecido: $1" >&2; exit 2 ;;
  esac
done

say()  { printf '  %s\n' "$*"; }
ok()   { printf '  \033[38;5;78m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[38;5;214m!\033[0m %s\n' "$*"; }
die()  { printf '  \033[38;5;196m✗\033[0m %s\n' "$*" >&2; exit 1; }

echo ""
echo "  Cérebro — instalador"
echo "  ===================="
echo ""

# --- Desinstalação --------------------------------------------------------
if [ "$DESINSTALAR" = "1" ]; then
  command -v jq >/dev/null 2>&1 || die "jq é necessário para desinstalar com segurança."
  if [ -f "$SETTINGS" ]; then
    cp "$SETTINGS" "$SETTINGS.bak-$STAMP"
    tmp=$(mktemp)
    # Os parênteses em torno do `|=` não são decoração: sem eles o segundo map
    # cai sobre a entrada inteira {key, value} em vez de cair sobre o array, e o
    # jq morre tentando indexar a string da chave.
    jq --arg dir "$CEREBRO_DIR" '
      (if .hooks then .hooks |= with_entries(
         .value |= ( map(.hooks |= map(select(.command | contains($dir) | not)))
                   | map(select((.hooks | length) > 0)) )
       ) else . end)
      | (if ((.statusLine.command? // "") | contains($dir)) then del(.statusLine) else . end)
    ' "$SETTINGS" > "$tmp" || die "jq falhou ao limpar o settings.json; nada foi alterado"
    mv "$tmp" "$SETTINGS"
    ok "hooks e statusline removidos do settings.json (backup em settings.json.bak-$STAMP)"
  fi
  if [ -f "$CLAUDE_MD" ] && grep -q "<!-- cerebro:inicio -->" "$CLAUDE_MD"; then
    cp "$CLAUDE_MD" "$CLAUDE_MD.bak-$STAMP"
    tmp=$(mktemp)
    awk '/<!-- cerebro:inicio -->/{s=1} !s{print} /<!-- cerebro:fim -->/{s=0}' "$CLAUDE_MD" > "$tmp" && mv "$tmp" "$CLAUDE_MD"
    ok "bloco do Cérebro removido do CLAUDE.md"
  fi
  rm -rf "$CEREBRO_DIR"
  ok "scripts removidos de $CEREBRO_DIR"
  say "O vault e os comandos em $CLAUDE_DIR/commands continuam onde estavam."
  echo ""
  exit 0
fi

# --- Passo 0: dependências e configuração ---------------------------------
command -v jq   >/dev/null 2>&1 || die "jq não instalado (brew install jq / apt install jq)."
command -v awk  >/dev/null 2>&1 || die "awk não encontrado."
command -v git  >/dev/null 2>&1 || warn "git não encontrado: versionar o vault fica de fora."

if [ -z "$VAULT" ] && [ -f "$ENV_FILE" ]; then
  VAULT=$(. "$ENV_FILE"; printf '%s' "${CEREBRO_VAULT:-}")
  [ -n "$VAULT" ] && say "vault do cerebro.env existente: $VAULT"
fi
if [ -z "$VAULT" ] && [ "$INTERATIVO" = "1" ]; then
  printf "  Caminho do vault Obsidian [%s/Cerebro]: " "$HOME"
  read -r VAULT || true
fi
VAULT="${VAULT:-$HOME/Cerebro}"
VAULT="${VAULT%/}"
case "$VAULT" in "~"*) VAULT="$HOME${VAULT#\~}" ;; esac

if [ -z "$OWNER" ] && [ "$INTERATIVO" = "1" ]; then
  printf "  Nome de quem é dono do cérebro: "
  read -r OWNER || true
fi

mkdir -p "$CLAUDE_DIR" "$CEREBRO_DIR" "$CLAUDE_DIR/commands"

# --- Passo 1: cerebro.env -------------------------------------------------
if [ -f "$ENV_FILE" ]; then
  cp "$ENV_FILE" "$ENV_FILE.bak-$STAMP"
  warn "cerebro.env já existia (backup em cerebro.env.bak-$STAMP); atualizando vault e dono"
  tmp=$(mktemp)
  awk -v v="$VAULT" -v o="$OWNER" -v g="$GASTOS" '
    /^CEREBRO_VAULT=/  { print "CEREBRO_VAULT=\"" v "\""; next }
    /^CEREBRO_OWNER=/  { print "CEREBRO_OWNER=\"" o "\""; next }
    /^CEREBRO_GASTOS=/ { print "CEREBRO_GASTOS=" g; next }
    { print }
  ' "$ENV_FILE" > "$tmp" && mv "$tmp" "$ENV_FILE"
else
  sed -e "s|^CEREBRO_VAULT=.*|CEREBRO_VAULT=\"$VAULT\"|" \
      -e "s|^CEREBRO_OWNER=.*|CEREBRO_OWNER=\"$OWNER\"|" \
      -e "s|^CEREBRO_GASTOS=.*|CEREBRO_GASTOS=$GASTOS|" \
      "$ROOT/cerebro.env.example" > "$ENV_FILE"
fi
ok "configuração em $ENV_FILE"

# --- Passo 2: scripts -----------------------------------------------------
cp "$ROOT"/scripts/*.sh "$CEREBRO_DIR/"
cp "$ROOT"/scripts/*.py "$CEREBRO_DIR/"
chmod +x "$CEREBRO_DIR"/*.sh "$CEREBRO_DIR"/*.py
ok "scripts em $CEREBRO_DIR"

# --- Passo 3: comandos ----------------------------------------------------
for c in "$ROOT"/commands/*.md; do
  [ -f "$c" ] || continue
  sed -e "s|{{VAULT}}|$VAULT|g" "$c" > "$CLAUDE_DIR/commands/$(basename "$c")"
  say "comando /$(basename "${c%.md}")"
done
ok "comandos em $CLAUDE_DIR/commands"

# --- Passo 4: estrutura e sementes do vault -------------------------------
mkdir -p "$VAULT/projetos" "$VAULT/ferramentas"
[ "$GASTOS" = "on" ] && mkdir -p "$VAULT/gastos/claude-code"
criadas=0
for seed in "$ROOT"/vault-seed/*.md; do
  [ -f "$seed" ] || continue
  destino="$VAULT/$(basename "$seed")"
  if [ -e "$destino" ]; then
    say "$(basename "$seed") já existe, mantido"
  else
    sed -e "s|{{OWNER}}|${OWNER:-o dono}|g" -e "s|{{DATA}}|$(date +%Y-%m-%d)|g" "$seed" > "$destino"
    criadas=$((criadas + 1))
  fi
done
ok "vault em $VAULT ($criadas sementes criadas)"

# --- Passo 5: CLAUDE.md global (bloco com marcador) -----------------------
BLOCO=$(sed -e "s|{{OWNER}}|${OWNER:-o dono}|g" -e "s|{{VAULT}}|$VAULT|g" "$ROOT/claude/CLAUDE.md.tmpl")
if [ -f "$CLAUDE_MD" ] && grep -q "<!-- cerebro:inicio -->" "$CLAUDE_MD"; then
  cp "$CLAUDE_MD" "$CLAUDE_MD.bak-$STAMP"
  tmp=$(mktemp)
  printf '%s\n' "$BLOCO" > "$tmp.bloco"
  awk -v blocofile="$tmp.bloco" '
    /<!-- cerebro:inicio -->/ { s=1; while ((getline l < blocofile) > 0) print l; next }
    /<!-- cerebro:fim -->/    { s=0; next }
    !s { print }
  ' "$CLAUDE_MD" > "$tmp" && mv "$tmp" "$CLAUDE_MD"
  rm -f "$tmp.bloco"
  ok "bloco do Cérebro atualizado no CLAUDE.md"
else
  tmpc=$(mktemp)
  if [ -f "$CLAUDE_MD" ]; then
    cp "$CLAUDE_MD" "$CLAUDE_MD.bak-$STAMP"
    cat "$CLAUDE_MD" > "$tmpc"
    echo "" >> "$tmpc"
  fi
  printf '%s\n' "$BLOCO" >> "$tmpc"
  mv "$tmpc" "$CLAUDE_MD"
  ok "bloco do Cérebro escrito no CLAUDE.md"
fi

# --- Passo 6: settings.json (merge, nunca sobrescrita) --------------------
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
jq empty "$SETTINGS" 2>/dev/null || die "$SETTINGS não é JSON válido. Conserte antes de instalar."
cp "$SETTINGS" "$SETTINGS.bak-$STAMP"

merge_hook() {   # evento, comando, matcher (vazio = sem matcher)
  local ev="$1" cmd="$2" m="${3:-}" tmp
  tmp=$(mktemp)
  jq --arg ev "$ev" --arg cmd "$cmd" --arg m "$m" '
    .hooks = (.hooks // {})
    | .hooks[$ev] = (.hooks[$ev] // [])
    | if ([.hooks[$ev][]?.hooks[]?.command] | index($cmd)) then .
      else .hooks[$ev] += [
        (if $m == "" then {hooks: [{type: "command", command: $cmd}]}
         else {matcher: $m, hooks: [{type: "command", command: $cmd}]} end)
      ] end
  ' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
}

merge_hook SessionStart "$CEREBRO_DIR/session-start.sh" ""
if [ "$GASTOS" = "on" ]; then
  tmp=$(mktemp)
  jq --arg cmd "$CEREBRO_DIR/statusline.sh" '
    if (.statusLine | type) == "object" and ((.statusLine.command // "") != $cmd)
    then .   # statusline própria do dono: não mexer
    else .statusLine = {type: "command", command: $cmd} end
  ' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
fi
jq empty "$SETTINGS" || die "merge quebrou o settings.json; restaure de $SETTINGS.bak-$STAMP"
ok "settings.json mesclado (backup em settings.json.bak-$STAMP)"

# --- Passo 7: heterónimos (opcional) --------------------------------------
if [ "$COM_HET" = "1" ]; then
  VENDOR="$CLAUDE_DIR/vendor/fernando-pessoa-agents"
  mkdir -p "$CLAUDE_DIR/vendor"
  if [ -d "$VENDOR/.git" ]; then
    git -C "$VENDOR" pull --quiet --ff-only || warn "não consegui atualizar o fernando-pessoa-agents"
  else
    git clone --quiet --depth 1 https://github.com/joshazze/fernando-pessoa-agents.git "$VENDOR" \
      || warn "clone do fernando-pessoa-agents falhou; instale os heterónimos depois"
  fi
  if [ -x "$VENDOR/install.sh" ]; then
    ( cd "$VENDOR" && ./install.sh >/dev/null ) && ok "heterónimos instalados"
    [ -f "$CLAUDE_DIR/hooks/rogi.sh" ]    && merge_hook UserPromptSubmit "$CLAUDE_DIR/hooks/rogi.sh" ""
    [ -f "$CLAUDE_DIR/hooks/stefano.sh" ] && merge_hook PreToolUse "$CLAUDE_DIR/hooks/stefano.sh" "Edit|Write|MultiEdit"
    ok "hooks dos heterónimos ligados"
  fi
fi

# --- Passo 8: camada de aulas (opcional) ----------------------------------
if [ "$COM_AULAS" = "1" ]; then
  AULAS_VAULT="${AULAS_VAULT:-$VAULT}"
  AULAS_VAULT="${AULAS_VAULT%/}"
  mkdir -p "$AULAS_VAULT/Atual" "$AULAS_VAULT/Concluidas" "$AULAS_VAULT/Calendarios" "$AULAS_VAULT/_anexos"
  [ -f "$AULAS_VAULT/Atual/_fila.md" ] || printf '# Fila de notas cruas\n\nUma linha por captura. O /save esvazia.\n\n## Fila\n' > "$AULAS_VAULT/Atual/_fila.md"
  if [ ! -f "$AULAS_VAULT/CLAUDE.md" ]; then
    sed -e "s|{{OWNER}}|${OWNER:-o dono}|g" "$ROOT/aulas/CLAUDE.md.tmpl" > "$AULAS_VAULT/CLAUDE.md"
  fi
  ok "camada de aulas em $AULAS_VAULT"
fi

# --- Passo 9: primeira passada e verificação ------------------------------
"$CEREBRO_DIR/vizinhos.sh" >/dev/null 2>&1 || true
"$CEREBRO_DIR/hubs.sh"     >/dev/null 2>&1 || true

echo ""
echo "  Verificação"
echo "  -----------"
falhas=0
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else warn "$1"; falhas=$((falhas + 1)); fi; }
check "vault com MASTER.md"        "[ -f '$VAULT/MASTER.md' ]"
check "scripts executáveis"        "[ -x '$CEREBRO_DIR/session-start.sh' ]"
check "settings.json válido"       "jq empty '$SETTINGS'"
check "hook SessionStart ligado"   "jq -e '[.hooks.SessionStart[]?.hooks[]?.command] | index(\"$CEREBRO_DIR/session-start.sh\")' '$SETTINGS'"
check "CLAUDE.md com o bloco"      "grep -q 'cerebro:inicio' '$CLAUDE_MD'"
recall_bytes=$("$CEREBRO_DIR/cerebro-recall.sh" | wc -c | tr -d ' ')
check "recall dentro do teto ($recall_bytes bytes)" "[ '$recall_bytes' -lt 20000 ]"

echo ""
if [ "$falhas" = "0" ]; then
  echo "  Pronto. Abra uma sessão nova do Claude Code e diga: \"o que você sabe sobre mim?\""
else
  echo "  Instalado com $falhas aviso(s). Rode ./doctor.sh para o diagnóstico."
fi
echo ""
