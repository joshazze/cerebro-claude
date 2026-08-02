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
