#!/bin/bash
# statusline.sh — linha de status do Claude Code e gatilho do tracking de gasto.
#
# O Claude Code entrega um JSON na entrada padrão a cada atualização. Duas
# coisas acontecem aqui:
#   1. imprime branch, modelo, ocupação de contexto, tokens, custo e duração;
#   2. quando o custo muda, chama update-gastos.sh em segundo plano.
#
# O tracking pega carona na statusline porque ela já roda de graça a cada
# atualização de tela. Um hook próprio para isso custaria uma execução extra por
# turno sem entregar nada a mais.
#
# Dependências: jq. Sem rede, a cotação cai para o último valor em cache e, na
# falta dele, para CEREBRO_TAXA_FALLBACK.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

input=$(cat)
command -v jq >/dev/null 2>&1 || { printf "cerebro: jq nao instalado"; exit 0; }

cwd=$(printf '%s' "$input" | jq -r '.cwd // "."')
context_pct=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // 0')
cost_usd=$(printf '%s' "$input" | jq -r '.cost.total_cost_usd // 0')
duration_ms=$(printf '%s' "$input" | jq -r '.cost.total_duration_ms // 0')
model=$(printf '%s' "$input" | jq -r '.model.display_name // "unknown"')
tokens_in=$(printf '%s' "$input" | jq -r '.context_window.total_input_tokens // 0')
tokens_out=$(printf '%s' "$input" | jq -r '.context_window.total_output_tokens // 0')
tokens_now=$((tokens_in + tokens_out))

TMP="${TMPDIR:-/tmp}"
RATE_CACHE="$TMP/cerebro_rate.txt"
FALLBACK="${CEREBRO_TAXA_FALLBACK:-1}"
API="${CEREBRO_TAXA_API:-https://economia.awesomeapi.com.br/json/last/USD-BRL}"
SIMBOLO="${CEREBRO_MOEDA_SIMBOLO:-R$}"

rate=""
now=$(date +%s)
if [ -f "$RATE_CACHE" ]; then
  cached_time=$(awk 'NR==1' "$RATE_CACHE")
  cached_rate=$(awk 'NR==2' "$RATE_CACHE")
  [ $((now - cached_time)) -lt 3600 ] && [ -n "$cached_rate" ] && rate="$cached_rate"
fi
if [ -z "$rate" ]; then
  if [ "${CEREBRO_MOEDA:-BRL}" = "USD" ]; then
    rate=1
  else
    fetched=$(curl -s --max-time 2 "$API" 2>/dev/null | jq -r '.USDBRL.bid // empty' 2>/dev/null)
    if [ -n "$fetched" ]; then
      rate="$fetched"
      printf "%s\n%s\n" "$now" "$rate" > "$RATE_CACHE"
    else
      rate="${cached_rate:-$FALLBACK}"
    fi
  fi
fi
cost_loc=$(awk "BEGIN { printf \"$SIMBOLO%.2f\", $cost_usd * $rate }")

git_branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)
if [ -n "$git_branch" ]; then
  [ -n "$(git -C "$cwd" status --porcelain 2>/dev/null)" ] && git_branch="${git_branch} *"
  git_part="⎇ ${git_branch}"
else
  git_part="⎇ no git"
fi

duration_sec=$((duration_ms / 1000))
if [ "$duration_sec" -ge 3600 ]; then
  duration_fmt=$(printf "%dh%02dm" $((duration_sec / 3600)) $(( (duration_sec % 3600) / 60 )))
elif [ "$duration_sec" -ge 60 ]; then
  duration_fmt=$(printf "%dm%02ds" $((duration_sec / 60)) $((duration_sec % 60)))
else
  duration_fmt="${duration_sec}s"
fi

if [ "$tokens_now" -ge 1000 ]; then
  tokens_fmt=$(awk "BEGIN { printf \"%.1fk\", $tokens_now / 1000 }")
else
  tokens_fmt="$tokens_now"
fi

if [ "$context_pct" -ge 80 ]; then ctx_color="\033[38;5;196m"
elif [ "$context_pct" -ge 60 ]; then ctx_color="\033[38;5;214m"
else ctx_color="\033[38;5;78m"; fi
reset="\033[0m"

# Gasto: só grava quando o custo muda, e nunca quando ele cai (sessão nova
# reiniciando o contador).
SID="$PPID"
echo "$SID" > "$TMP/cerebro_current_sid.txt"
prev_cost=$(cat "$TMP/cerebro_cost_${SID}.txt" 2>/dev/null || echo "0")
if [ "$GASTOS" = "on" ] && [ "$cost_usd" != "$prev_cost" ]; then
  echo "$cost_usd" > "$TMP/cerebro_cost_${SID}.txt"
  if [ "$(awk "BEGIN { print ($cost_usd < $prev_cost) }")" = "0" ]; then
    "$DIR/update-gastos.sh" "$cost_usd" "$rate" "$duration_ms" "$model" "$tokens_now" "$SID" &
  fi
fi

printf "\033[38;5;96m${git_part}${reset} | \033[38;5;75m${model}${reset} | ${ctx_color}ctx:${context_pct}%%${reset} | tokens:${tokens_fmt} | ${cost_loc} | ⏱ ${duration_fmt}"
