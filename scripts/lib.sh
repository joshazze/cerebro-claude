#!/bin/bash
# lib.sh — base comum dos scripts do Cérebro.
#
# Responsabilidades:
#   1. carregar a configuração (~/.claude/cerebro.env) e validar o vault;
#   2. esconder as diferenças de macOS (BSD) e Linux (GNU) em stat/date;
#   3. oferecer lock de instância única e escrita atômica.
#
# Nenhum script do Cérebro fala com o sistema de arquivos sem passar por aqui.

CEREBRO_HOME="${CEREBRO_HOME:-$HOME/.claude}"
CEREBRO_ENV="${CEREBRO_ENV:-$CEREBRO_HOME/cerebro.env}"

# --- Configuração --------------------------------------------------------

# shellcheck source=/dev/null
[ -f "$CEREBRO_ENV" ] && . "$CEREBRO_ENV"

VAULT="${CEREBRO_VAULT:-}"
OWNER="${CEREBRO_OWNER:-}"
MOEDA="${CEREBRO_MOEDA:-BRL}"
GASTOS="${CEREBRO_GASTOS:-on}"

# Diretórios do vault que nunca entram em varredura (bolhas isoladas do grafo,
# lixo do app e backups). Sobrescrevível pelo cerebro.env.
CEREBRO_EXCLUDE="${CEREBRO_EXCLUDE:-.obsidian gastos recibos _backup arquivo .trash}"

cerebro_require_vault() {
  if [ -z "$VAULT" ]; then
    echo "cerebro: CEREBRO_VAULT não definido em $CEREBRO_ENV" >&2
    return 1
  fi
  if [ ! -d "$VAULT" ]; then
    echo "cerebro: vault não encontrado: $VAULT" >&2
    return 1
  fi
  return 0
}

# Varredura padrão de notas: todos os .md do vault menos as pastas excluídas.
# Emite caminhos terminados em NUL. Predicados extras do find podem ser passados
# como argumentos (ex.: cerebro_find_md -mtime -1).
cerebro_find_md() {
  local args=() d
  for d in $CEREBRO_EXCLUDE; do args+=( -not -path "*/$d/*" ); done
  find "$VAULT" -name "*.md" "${args[@]}" "$@" -print0 2>/dev/null
}

# --- Portabilidade macOS / Linux ----------------------------------------

case "$(uname -s)" in
  Darwin)
    # BSD stat. O -t recebe uma string strftime, igual à do date do GNU.
    _mtime_fmt() { stat -f "%Sm" -t "$2" "$1" 2>/dev/null; }
    _mtime_epoch() { stat -f "%m" "$1" 2>/dev/null; }
    _size_bytes() { stat -f "%z" "$1" 2>/dev/null; }
    ;;
  *)
    _mtime_fmt() { date -d "@$(stat -c %Y "$1" 2>/dev/null)" +"$2" 2>/dev/null; }
    _mtime_epoch() { stat -c "%Y" "$1" 2>/dev/null; }
    _size_bytes() { stat -c "%s" "$1" 2>/dev/null; }
    ;;
esac

# --- Lock de instância única --------------------------------------------
#
# mkdir é atômico nos dois sistemas e não depende do flock, que o macOS não traz.
# Um lock com mais de TTL minutos é considerado órfão (a execução anterior morreu)
# e é recolhido antes da tentativa de aquisição.
#
#   cerebro_lock <nome> [ttl_minutos]   -> 0 adquiriu, 1 já havia outra instância
#
# Quem adquire é responsável por chamar cerebro_unlock no trap de saída.

cerebro_lock() {
  local name="$1" ttl="${2:-15}"
  CEREBRO_LOCKDIR="${TMPDIR:-/tmp}/cerebro-$name.lock.d"
  if [ -d "$CEREBRO_LOCKDIR" ] && [ -n "$(find "$CEREBRO_LOCKDIR" -prune -mmin +"$ttl" 2>/dev/null)" ]; then
    rmdir "$CEREBRO_LOCKDIR" 2>/dev/null
  fi
  mkdir "$CEREBRO_LOCKDIR" 2>/dev/null || return 1
  return 0
}

cerebro_unlock() {
  [ -n "$CEREBRO_LOCKDIR" ] && rmdir "$CEREBRO_LOCKDIR" 2>/dev/null
  return 0
}

# --- Escrita atômica -----------------------------------------------------
#
# Um temp no MESMO diretório do alvo faz do mv um rename(2), que é atômico
# dentro do mesmo sistema de arquivos: ou o leitor vê o arquivo antigo inteiro,
# ou o novo inteiro, nunca metade dos dois. Temp de nome fixo em /tmp já causou
# corrupção quando duas sessões rodaram junto; por isso mktemp sempre.
#
#   tmp=$(cerebro_tmp_for "$alvo") ; ... > "$tmp" ; cerebro_commit "$tmp" "$alvo" [keep-mtime]

cerebro_tmp_for() {
  mktemp "$(dirname "$1")/.cerebro.XXXXXX"
}

cerebro_commit() {
  local tmp="$1" target="$2" keep="${3:-}"
  [ -s "$tmp" ] || { rm -f "$tmp"; return 1; }
  # touch -r copia o mtime do original para o temp antes da troca: atualização
  # automática (backlink) não conta como edição de conteúdo e não pode disparar
  # o filtro de "modificado nas últimas 24h" do recall.
  if [ "$keep" = "keep-mtime" ] && [ -f "$target" ]; then
    touch -r "$target" "$tmp" 2>/dev/null
  fi
  mv -f "$tmp" "$target"
}
