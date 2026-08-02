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
