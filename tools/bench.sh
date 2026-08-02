#!/bin/bash
# bench.sh — mede o custo das rotinas de manutenção do vault em função do
# tamanho, comparando a implementação ingênua com a que está no repositório.
#
#   ./tools/bench.sh [saida.json]
#
# Roda sobre vaults SINTÉTICOS gerados na hora (nada do vault real entra aqui),
# então o resultado é reproduzível na máquina de quem clonar. A implementação
# ingênua está reproduzida abaixo de propósito: é a versão que qualquer um
# escreveria primeiro, e é ela que define a linha de base.

set -eu
export LC_ALL=C   # senão o awk usa vírgula decimal e o JSON sai inválido
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/docs/medicoes-bench.json}"
TAMANHOS="${TAMANHOS:-40 80 120 160 200}"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/cerebro-bench.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

PY="$(command -v python3 || echo /usr/bin/python3)"

agora_ms() { "$PY" -c 'import time; print(int(time.time()*1000))'; }

# --- implementação ingênua: um grep por nota, dentro do laço de notas -------
ingenua() {
  local vault="$1" alvo base
  while IFS= read -r alvo; do
    base=$(basename "$alvo" .md)
    grep -l -F "[[$base]]" "$vault"/*.md 2>/dev/null | head -100 >/dev/null
  done < <(find "$vault" -name "*.md")
}

# --- implementação do repositório: passada única em awk --------------------
passada_unica() {
  local vault="$1"
  find "$vault" -name "*.md" -print0 | xargs -0 awk '
    FNR == 1 { inbody = 1; src = FILENAME; sub(/\.md$/, "", src); sub(/^.*\//, "", src) }
    /^## Vizinhos[[:space:]]*$/ { inbody = 0 }
    inbody {
      line = $0
      while (match(line, /\[\[[^]]+\]\]/)) {
        lk = substr(line, RSTART + 2, RLENGTH - 4)
        line = substr(line, RSTART + RLENGTH)
        sub(/\|.*$/, "", lk); if (lk ~ /#/) continue
        sub(/^.*\//, "", lk)
        if (lk != "" && lk != src) print lk "\t" src
      }
    }
  ' | sort -u > /dev/null
}

echo "  Banco de prova: manutenção de backlinks" >&2
printf '  %-8s %14s %14s %8s\n' "notas" "ingênua (s)" "passada (s)" "razão" >&2

pontos_ing=""; pontos_uni=""
for n in $TAMANHOS; do
  v="$WORK/v$n"
  "$PY" "$ROOT/tools/medir.py" --sintetico "$n" --out "$v" >/dev/null

  t0=$(agora_ms); ingenua "$v";        t1=$(agora_ms)
  t2=$(agora_ms); passada_unica "$v";  t3=$(agora_ms)

  s_ing=$(awk "BEGIN { printf \"%.3f\", ($t1 - $t0) / 1000 }")
  s_uni=$(awk "BEGIN { printf \"%.3f\", ($t3 - $t2) / 1000 }")
  razao=$(awk "BEGIN { printf \"%.0f\", ($t1 - $t0) / ($t3 - $t2 + 1) }")
  printf '  %-8s %14s %14s %7sx\n' "$n" "$s_ing" "$s_uni" "$razao" >&2

  pontos_ing="$pontos_ing[$n, $s_ing], "
  pontos_uni="$pontos_uni[$n, $s_uni], "
done

# Recall e diagnóstico num vault do tamanho de referência.
v="$WORK/vref"
"$PY" "$ROOT/tools/medir.py" --sintetico 183 --out "$v" >/dev/null
cat > "$WORK/env" <<EOF
CEREBRO_VAULT="$v"
CEREBRO_GASTOS=off
EOF
t0=$(agora_ms); CEREBRO_ENV="$WORK/env" bash "$ROOT/scripts/cerebro-recall.sh" > "$WORK/recall.txt"; t1=$(agora_ms)
recall_ms=$((t1 - t0))
recall_bytes=$(wc -c < "$WORK/recall.txt" | tr -d ' ')
t0=$(agora_ms); CEREBRO_ENV="$WORK/env" bash "$ROOT/scripts/vizinhos.sh"; t1=$(agora_ms)
viz_frio=$((t1 - t0))
t0=$(agora_ms); CEREBRO_ENV="$WORK/env" bash "$ROOT/scripts/vizinhos.sh"; t1=$(agora_ms)
viz_quente=$((t1 - t0))
t0=$(agora_ms); CEREBRO_ENV="$WORK/env" bash "$ROOT/scripts/hubs.sh"; t1=$(agora_ms)
hubs_ms=$((t1 - t0))

cat > "$OUT" <<EOF
{
  "vault_referencia": 183,
  "complexidade": [
    { "rotulo": "laço com um grep por nota", "pontos": [ ${pontos_ing%, } ] },
    { "rotulo": "passada única em awk",      "pontos": [ ${pontos_uni%, } ] }
  ],
  "latencia": [
    { "rotulo": "recall (183 notas)",              "ms": $recall_ms },
    { "rotulo": "backlinks, primeira passada",     "ms": $viz_frio },
    { "rotulo": "backlinks, nada mudou (no-op)",   "ms": $viz_quente },
    { "rotulo": "hubs",                            "ms": $hubs_ms }
  ],
  "recall_bytes_sintetico": $recall_bytes
}
EOF
echo "" >&2
echo "  recall: ${recall_ms}ms, ${recall_bytes} bytes · backlinks frio ${viz_frio}ms, no-op ${viz_quente}ms · hubs ${hubs_ms}ms" >&2
echo "  gravado em $OUT" >&2
