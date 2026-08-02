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
