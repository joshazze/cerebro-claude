#!/bin/bash
# doctor.sh — diagnóstico da instalação e da saúde do vault. Não escreve nada.
#
#   ./doctor.sh            # diagnóstico completo
#
# Serve para duas perguntas: "está instalado direito?" e "o cérebro está
# saudável?". A segunda importa mais com o tempo: recall inchado, notas órfãs e
# nós fantasma aparecem devagar e ninguém percebe até a conta chegar.

CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
CEREBRO_DIR="$CLAUDE_DIR/cerebro"
SETTINGS="$CLAUDE_DIR/settings.json"

ok()   { printf '  \033[38;5;78m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[38;5;214m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[38;5;196m✗\033[0m %s\n' "$*"; }
sec()  { printf '\n  \033[1m%s\033[0m\n' "$*"; }

echo ""
echo "  Cérebro — diagnóstico"
echo "  ====================="

sec "Dependências"
for dep in jq awk find git; do
  if command -v "$dep" >/dev/null 2>&1; then ok "$dep"; else bad "$dep ausente"; fi
done
for dep in python3 node pandoc; do
  if command -v "$dep" >/dev/null 2>&1; then ok "$dep (opcional)"; else warn "$dep ausente (opcional)"; fi
done

sec "Instalação"
if [ -f "$CLAUDE_DIR/cerebro.env" ]; then
  ok "cerebro.env"
  # shellcheck source=/dev/null
  . "$CLAUDE_DIR/cerebro.env"
else
  bad "cerebro.env ausente: rode ./install.sh"
  exit 1
fi
for s in session-start.sh cerebro-recall.sh vizinhos.sh hubs.sh lib.sh; do
  if [ -x "$CEREBRO_DIR/$s" ]; then ok "$s"; else bad "$s ausente ou sem permissão"; fi
done
if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
  if jq -e --arg c "$CEREBRO_DIR/session-start.sh" '[.hooks.SessionStart[]?.hooks[]?.command] | index($c)' "$SETTINGS" >/dev/null; then
    ok "hook SessionStart ligado"
  else
    bad "hook SessionStart NÃO ligado no settings.json"
  fi
  jq -e '.statusLine' "$SETTINGS" >/dev/null 2>&1 && ok "statusline configurada" || warn "sem statusline (tracking de gasto desligado)"
fi
grep -q "cerebro:inicio" "$CLAUDE_DIR/CLAUDE.md" 2>/dev/null && ok "bloco no CLAUDE.md" || bad "bloco ausente no CLAUDE.md"

VAULT="${CEREBRO_VAULT:-}"
[ -d "$VAULT" ] || { bad "vault não encontrado: $VAULT"; exit 1; }

sec "Vault ($VAULT)"
total=$(find "$VAULT" -name "*.md" -not -path "*/.obsidian/*" -not -path "*/gastos/*" -not -path "*/recibos/*" | wc -l | tr -d ' ')
ok "$total notas"
[ -f "$VAULT/MASTER.md" ] && ok "MASTER.md ($(wc -c < "$VAULT/MASTER.md" | tr -d ' ') bytes)" || bad "MASTER.md ausente"
[ -d "$VAULT/.git" ] && ok "vault versionado em git" || warn "vault sem git: uma nota corrompida não tem volta"

com_viz=$(grep -rl "^## Vizinhos" "$VAULT" --include="*.md" 2>/dev/null | wc -l | tr -d ' ')
ok "$com_viz notas com seção Vizinhos"

if [ -x "$CEREBRO_DIR/cerebro-recall.sh" ]; then
  bytes=$("$CEREBRO_DIR/cerebro-recall.sh" | wc -c | tr -d ' ')
  aprox_tokens=$((bytes / 4))
  if [ "$bytes" -lt 8000 ]; then ok "recall: $bytes bytes (~$aprox_tokens tokens por turno)"
  elif [ "$bytes" -lt 20000 ]; then warn "recall: $bytes bytes (~$aprox_tokens tokens). O MASTER está grande."
  else bad "recall: $bytes bytes. No teto; enxugue o MASTER."; fi
fi

sec "Saúde do grafo"
# Nó fantasma: wikilink que não resolve para nenhuma nota. No grafo do Obsidian
# vira bolinha cinza avulsa e polui a navegação.
# O sed tira os trechos em `código` antes de procurar link: wikilink citado
# como exemplo de sintaxe não é ligação e não deve contar como fantasma.
alvos=$(find "$VAULT" -name "*.md" -not -path "*/.obsidian/*" -exec sed 's/`[^`]*`//g' {} \; 2>/dev/null \
  | grep -oE "\[\[[^]|#]+" | sed 's/^\[\[//' | sed 's|.*/||' | sort -u)
existentes=$(find "$VAULT" -name "*.md" -not -path "*/.obsidian/*" -exec basename {} .md \; | sort -u)
fantasmas=$(comm -23 <(printf '%s\n' "$alvos") <(printf '%s\n' "$existentes") | grep -c . || true)
[ "${fantasmas:-0}" -eq 0 ] && ok "nenhum nó fantasma" || warn "$fantasmas alvos de wikilink não resolvem"

orfas=0
while IFS= read -r f; do
  base=$(basename "$f" .md)
  case "$base" in MASTER|hubs) continue ;; esac
  if ! grep -rqF "[[$base" "$VAULT" --include="*.md" 2>/dev/null; then
    orfas=$((orfas + 1))
  fi
done < <(find "$VAULT" -name "*.md" -not -path "*/.obsidian/*" -not -path "*/gastos/*" -not -path "*/recibos/*")
[ "$orfas" -eq 0 ] && ok "nenhuma nota órfã" || warn "$orfas notas sem nenhuma citação (invisíveis na navegação)"

maiores=$(find "$VAULT" -name "*.md" -not -path "*/.obsidian/*" -size +40k 2>/dev/null | wc -l | tr -d ' ')
[ "$maiores" -eq 0 ] && ok "nenhuma nota acima de 40KB" || warn "$maiores notas acima de 40KB (candidatas a dividir)"

echo ""
echo "  Medição completa do grafo: python3 tools/medir.py --vault \"$VAULT\""
echo ""
