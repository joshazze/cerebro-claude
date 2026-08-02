#!/bin/bash
# gerar.sh — pipeline completo do documento técnico.
#
#   ./docs/build/gerar.sh [--figuras <vault>]
#
# Etapas:
#   1. (opcional) remede o grafo de um vault e redesenha as quatro figuras de topologia
#   2. redesenha as três figuras de medição a partir de docs/medicoes.json
#   3. pandoc + montagem do index.html com CSS e SVG embutidos
#   4. Chrome via DevTools Protocol, esperando o paged.js paginar
#   5. remove os metadados do PDF (o Chrome carimba versão do sistema e do navegador)
#
# Dependências: pandoc, node, python3, Google Chrome, qpdf (opcional, para o passo 5).

set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DOCS="$ROOT/docs"
PY="$(command -v python3 || echo /usr/bin/python3)"
PORTA="${PORTA:-9333}"

VAULT=""
[ "${1:-}" = "--figuras" ] && VAULT="${2:-}"

echo ""
echo "  Documento técnico"
echo "  ================="

if [ -n "$VAULT" ]; then
  echo "  1. medindo o vault e redesenhando as figuras de topologia"
  "$PY" "$ROOT/tools/medir.py" --vault "$VAULT" --out "$DOCS/figuras" >/dev/null
fi

echo "  2. figuras de medição"
"$PY" "$ROOT/tools/medir.py" --figuras-doc "$DOCS/medicoes.json" --out "$DOCS/figuras" >/dev/null

echo "  3. montando o html"
node "$DOCS/build/build.js"

echo "  4. paginando e imprimindo"
# Um Chrome órfão de uma execução anterior segura a porta de depuração e a
# próxima fica esperando para sempre.
pkill -f "chrome-pdf-cerebro-$PORTA" 2>/dev/null || true
node "$DOCS/build/print.js" "$DOCS/build/index.html" "$DOCS/teoria.pdf" "$PORTA"

if command -v qpdf >/dev/null 2>&1; then
  echo "  5. limpando metadados"
  qpdf --empty --pages "$DOCS/teoria.pdf" 1-z -- "$DOCS/.teoria-limpo.pdf" \
    && mv "$DOCS/.teoria-limpo.pdf" "$DOCS/teoria.pdf"
else
  echo "  5. qpdf ausente: metadados do Chrome ficaram no PDF"
fi

if command -v pdfinfo >/dev/null 2>&1; then
  paginas=$(pdfinfo "$DOCS/teoria.pdf" | awk '/^Pages:/ { print $2 }')
  echo ""
  echo "  pronto: $paginas páginas, $(( $(wc -c < "$DOCS/teoria.pdf") / 1024 )) KB"
fi
echo ""
