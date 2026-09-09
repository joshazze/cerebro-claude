#!/bin/bash
# Ledger de erro pago — wrapper com lock. Motor no licoes.py ao lado.
#
#   licoes.sh add <slug> --area A --quebrou "..." --regra "..." [--trava "..."]
#   licoes.sh hit <slug>                  # +1 reincidencia, promove o degrau
#   licoes.sh trava <slug> "<onde>"       # registra a trava do degrau 3
#   licoes.sh quentes [--bytes N]         # bloco que o recall injeta
#   licoes.sh status | list [--area A]
#
# Leitura (quentes, status, list) roda sem lock: e so leitura e o recall chama a
# cada SessionStart. Escrita (add, hit, trava) passa por vault:licoes.md, porque
# voce trabalha com varios chats abertos e dois /save simultaneos disputariam
# o mesmo arquivo.
set -u
PY=/opt/homebrew/bin/python3
[ -x "$PY" ] || PY=python3
DIR="$(cd "$(dirname "$0")" && pwd)"
ENGINE="$DIR/licoes.py"

case "${1:-}" in
  add|hit|trava)
    exec "$DIR/vault-lock.sh" run "vault:licoes.md" --wait 180 -- \
         "$PY" "$ENGINE" "$@"
    ;;
  *)
    exec "$PY" "$ENGINE" "$@"
    ;;
esac
