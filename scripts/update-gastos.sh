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
