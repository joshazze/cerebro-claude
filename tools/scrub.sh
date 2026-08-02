#!/bin/bash
# scrub.sh — barreira de privacidade. Falha se algum dado pessoal escapou para
# dentro do repositório.
#
#   ./tools/scrub.sh                    # padrões genéricos
#   ./tools/scrub.sh --deny lista.txt   # mais uma lista de termos, um por linha
#   ./tools/scrub.sh --pdf docs/teoria.pdf
#
# Por que existe: este repositório nasceu de uma instalação real, cheia de nome
# de projeto, caminho de máquina e endereço. Higienizar depois do commit não
# adianta, porque o histórico do git guarda. Então a regra é: o scrub roda ANTES
# do commit e sai diferente de zero se achar qualquer coisa.
#
# A lista de termos específicos (nomes próprios, projetos, domínios) NÃO fica
# versionada: o próprio arquivo de proibições seria o vazamento. Ela mora fora
# do repositório e entra por --deny. Os termos casam por PALAVRA INTEIRA
# (grep -w), senão "estacio" acusa "estacionária" e a barreira vira ruído que
# todo mundo aprende a ignorar.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DENY=""; PDF=""
while [ $# -gt 0 ]; do
  case "$1" in
    --deny) DENY="$2"; shift 2 ;;
    --pdf)  PDF="$2";  shift 2 ;;
    *) echo "uso: scrub.sh [--deny lista.txt] [--pdf arquivo.pdf]" >&2; exit 2 ;;
  esac
done

HITS=$(mktemp); trap 'rm -f "$HITS"' EXIT
add() { printf '%s\t%s\n' "$1" "$2" >> "$HITS"; }

cd "$ROOT" || exit 2
alvos=$(git ls-files 2>/dev/null)
[ -z "$alvos" ] && alvos=$(find . -type f -not -path "./.git/*" | sed 's|^\./||')

pular() {
  case "$1" in
    tools/scrub.sh|*.png|*.jpg|*.jpeg|*.pdf|*.polyfill.js|*.woff*|*.svg) return 0 ;;
  esac
  return 1
}

echo ""
echo "  Higienização de privacidade"
echo "  ==========================="
echo ""

# --- padrões genéricos ----------------------------------------------------
while IFS= read -r arq; do
  pular "$arq" && continue
  [ -f "$arq" ] || continue

  # Caminho de casa real. Placeholders e variáveis são aceitos.
  while IFS= read -r hit; do
    [ -n "$hit" ] && add "caminho de usuário" "$arq → ${hit:0:80}"
  done < <(grep -noE '/(Users|home)/[A-Za-z0-9._-]+' "$arq" 2>/dev/null \
           | grep -vE '/(Users|home)/(\$|\{|<|nome|user|usuario|voce|fulano|runner)' | head -3)

  while IFS= read -r hit; do
    [ -n "$hit" ] && add "email" "$arq → ${hit:0:80}"
  done < <(grep -noE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$arq" 2>/dev/null \
           | grep -vEi '(example|dominio|seu-?email|noreply|users\.noreply|@2x)' | head -3)

  while IFS= read -r hit; do
    [ -n "$hit" ] && add "telefone" "$arq → ${hit:0:80}"
  done < <(grep -noE '\(?[0-9]{2}\)? ?9[0-9]{4}-[0-9]{4}' "$arq" 2>/dev/null | head -2)

  while IFS= read -r hit; do
    [ -n "$hit" ] && add "possível segredo" "$arq → ${hit:0:60}"
  done < <(grep -noE '(sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{12,}|BEGIN [A-Z ]*PRIVATE KEY)' "$arq" 2>/dev/null | head -2)
done <<< "$alvos"

# --- lista de termos proibidos --------------------------------------------
if [ -n "$DENY" ] && [ -f "$DENY" ]; then
  n_termos=0
  while IFS= read -r termo; do
    [ -z "$termo" ] && continue
    case "$termo" in \#*) continue ;; esac
    n_termos=$((n_termos + 1))
    while IFS= read -r h; do
      [ -n "$h" ] && add "termo proibido: $termo" "$h"
    done < <(grep -rilw -- "$termo" $alvos 2>/dev/null | grep -v '^tools/scrub.sh$' | head -5)
  done < "$DENY"
  printf '  lista de termos: %s (%d termos)\n' "$DENY" "$n_termos"
else
  printf '  \033[38;5;214m!\033[0m sem --deny: só os padrões genéricos foram checados\n'
fi

# --- PDF: texto extraído e metadados --------------------------------------
if [ -n "$PDF" ] && [ -f "$PDF" ]; then
  if command -v pdftotext >/dev/null 2>&1; then
    txt=$(mktemp); pdftotext "$PDF" "$txt" 2>/dev/null
    if [ -n "$DENY" ] && [ -f "$DENY" ]; then
      while IFS= read -r termo; do
        [ -z "$termo" ] && continue
        case "$termo" in \#*) continue ;; esac
        grep -qiw -- "$termo" "$txt" && add "termo no PDF: $termo" "$PDF"
      done < "$DENY"
    fi
    grep -qE '/(Users|home)/[A-Za-z0-9._-]+' "$txt" && add "caminho no PDF" "$PDF"
    rm -f "$txt"
    printf '  texto do PDF verificado: %s\n' "$PDF"
  else
    printf '  \033[38;5;214m!\033[0m pdftotext ausente: o texto do PDF não foi verificado\n'
  fi
  if command -v mdls >/dev/null 2>&1; then
    meta=$(mdls -name kMDItemAuthors -name kMDItemCreator -name kMDItemTitle "$PDF" 2>/dev/null | tr '\n' ' ')
    case "$meta" in
      *"(null)"*) : ;;
    esac
    if printf '%s' "$meta" | grep -qiE '(chrome|skia|/Users/)'; then
      add "metadado do PDF" "$(printf '%s' "$meta" | cut -c1-90)"
    fi
  fi
fi

echo ""
total=$(wc -l < "$HITS" | tr -d ' ')
if [ "$total" -eq 0 ]; then
  printf '  \033[38;5;78m✓\033[0m nada encontrado em %d arquivos. Pode commitar.\n\n' "$(printf '%s\n' "$alvos" | wc -l | tr -d ' ')"
  exit 0
fi
sort -u "$HITS" | while IFS=$'\t' read -r tipo onde; do
  printf '  \033[38;5;196m✗\033[0m %-30s %s\n' "$tipo" "$onde"
done
printf '\n  %s achado(s). NÃO commite antes de resolver.\n\n' "$total"
exit 1
