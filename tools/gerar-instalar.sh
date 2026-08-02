#!/bin/bash
# gerar-instalar.sh — monta o INSTALAR.md a partir dos arquivos reais do repo.
#
#   ./tools/gerar-instalar.sh
#
# O INSTALAR.md precisa ser autocontido (o amigo cola o arquivo num Claude Code
# e pronto), mas manter os scripts copiados à mão dentro dele garantiria que um
# dia o roteiro e o repositório divergiriam. Então o roteiro é GERADO: o
# template tem marcadores {{ARQUIVO:caminho}} e este script troca cada um pelo
# conteúdo do arquivo de verdade, dentro de um bloco de código.

set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="$ROOT/tools/INSTALAR.template.md"
SAIDA="$ROOT/INSTALAR.md"

linguagem() {
  case "$1" in
    *.sh) echo bash ;;
    *.json) echo json ;;
    *.py) echo python ;;
    *) echo markdown ;;
  esac
}

: > "$SAIDA.tmp"
while IFS= read -r linha; do
  case "$linha" in
    *"{{ARQUIVO:"*)
      arq=$(printf '%s' "$linha" | sed -e 's/.*{{ARQUIVO://' -e 's/}}.*//')
      if [ ! -f "$ROOT/$arq" ]; then
        echo "gerar-instalar: arquivo não existe: $arq" >&2
        exit 1
      fi
      # A cerca precisa ser mais longa que qualquer cerca dentro do arquivo,
      # senão um bloco de código no meio de um .md fecha o bloco de fora.
      dentro=$(grep -oE '^`+' "$ROOT/$arq" 2>/dev/null | awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }')
      n=3; [ "$dentro" -ge 3 ] && n=$((dentro + 1))
      cerca=$(printf '%*s' "$n" "" | tr ' ' '`')
      printf '%s%s\n' "$cerca" "$(linguagem "$arq")" >> "$SAIDA.tmp"
      cat "$ROOT/$arq" >> "$SAIDA.tmp"
      printf '%s\n' "$cerca" >> "$SAIDA.tmp"
      ;;
    *)
      printf '%s\n' "$linha" >> "$SAIDA.tmp"
      ;;
  esac
done < "$TEMPLATE"

mv "$SAIDA.tmp" "$SAIDA"
linhas=$(wc -l < "$SAIDA" | tr -d ' ')
echo "INSTALAR.md gerado: $linhas linhas"
