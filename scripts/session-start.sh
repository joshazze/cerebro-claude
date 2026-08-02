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
