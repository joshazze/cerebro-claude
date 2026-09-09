#!/bin/bash
# Mutex nomeado para escrita no Cerebro.
# Serve pra dois (ou mais) /save simultaneos nao clobberarem o mesmo arquivo.
#
#   vault-lock.sh acquire <nome> [--wait S] [--ttl S] [--label TXT]
#   vault-lock.sh release <nome> [--force]
#   vault-lock.sh run <nome> [--wait S] [--ttl S] -- cmd args...
#   vault-lock.sh status [nome]
#   vault-lock.sh gc [--ttl S]
#
# Dono do lock = a SESSAO (CLAUDE_PID), nao o processo bash. Reentrante: a mesma
# sessao pode readquirir o proprio lock em outra chamada de Bash (contador de
# profundidade). Lock de sessao morta ou vencido pelo TTL e roubado com rename
# atomico, entao duas sessoes nunca roubam o mesmo lock.
set -u
export LC_ALL=C

LOCK_ROOT="${VAULT_LOCK_ROOT:-/tmp/claude-vault-locks}"   # env so pra teste isolado
DEFAULT_WAIT=180
DEFAULT_TTL=900     # 15 min: teto de quanto tempo um lock vale sem renovar
ORPHAN_GRACE=10     # seg. ate considerar orfa uma pasta de lock sem arquivo owner

# Dono = a sessao do Claude. CLAUDE_PID vazio (nao so ausente) tem que cair no
# fallback, senao cada invocacao vira um dono diferente e o par acquire/release
# se perde.
# Identidade (dono, usada na reentrancia) e liveness (pid vivo, usado no kill -0)
# sao coisas DIFERENTES. Manutencao lancada pela sessao (vizinhos/hubs saem do
# gastos-flush.sh em background) herda CLAUDE_PID; sem essa separacao ela cai no
# ramo "o lock ja era meu" e escreve junto com a sessao que a lancou.
# VAULT_LOCK_OWNER muda so a identidade; VAULT_LOCK_PID muda so o pid vigiado.
OWNER_PID="${VAULT_LOCK_PID:-${CLAUDE_PID:-$PPID}}"
ME="${VAULT_LOCK_OWNER:-${CLAUDE_PID:-$PPID}}"
SESSION="${CLAUDE_CODE_SESSION_ID:-desconhecida}"

die() { printf '%s\n' "$*" >&2; exit 64; }

slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'; }

now() { date +%s; }

lock_dir() { printf '%s/%s.lock' "$LOCK_ROOT" "$(slug "$1")"; }

owner_field() { sed -n "${2}p" "$1/owner" 2>/dev/null; }

# Identidade do dono: linha 5. Lock gravado pela versao antiga nao tem linha 5,
# entao cai na linha 1 (que era pid e identidade ao mesmo tempo).
owner_id() {
  local v; v=$(owner_field "$1" 5)
  [ -n "$v" ] || v=$(owner_field "$1" 1)
  printf '%s' "$v"
}

# Idade do lock = desde a ultima renovacao, nao desde a aquisicao. O arquivo
# "renovado" era escrito no reacquire e nunca lido: lock renovado era roubavel.
owner_age_ts() {
  local a r
  a=$(owner_field "$1" 3); r=$(cat "$1/renovado" 2>/dev/null)
  case "$a" in ''|*[!0-9]*) a=0 ;; esac
  case "$r" in ''|*[!0-9]*) r=0 ;; esac
  [ "$r" -gt "$a" ] && a="$r"
  printf '%s' "$a"
}

# Rouba um lock morto/vencido, com trava propria: enquanto a pasta do lock
# existe, so um ladrao por vez pode avalia-la e remove-la. Sem isso, dois
# ladraos podem decidir "morto" juntos e um roubar o lock que o outro acabou
# de readquirir (TOCTOU), deixando dois donos ao mesmo tempo.
steal() {
  local d="$1" ttl="$2" sd="$1.steal" tomb rc=1

  if ! mkdir "$sd" 2>/dev/null; then
    # ladrao anterior morreu segurando a trava de roubo?
    local smt
    smt=$(stat -f %m "$sd" 2>/dev/null || printf 0)
    [ $(( $(now) - smt )) -ge 30 ] && rm -rf "$sd" 2>/dev/null
    return 1
  fi

  # reconfere ja com a trava na mao: a situacao pode ter mudado na espera
  if is_stale "$d" "$ttl"; then
    tomb="$LOCK_ROOT/.morto.$$.${RANDOM}.$(now)"
    mv "$d" "$tomb" 2>/dev/null && { rm -rf "$tomb"; rc=0; }
  fi
  rmdir "$sd" 2>/dev/null
  return $rc
}

is_stale() {
  local d="$1" ttl="$2" pid ts age
  [ -d "$d" ] || return 1                         # sumiu na nossa mao: nao e roubo, e retry
  pid=$(owner_field "$d" 1)
  ts=$(owner_age_ts "$d")

  if [ -z "$pid" ]; then
    # mkdir feito mas owner ainda nao escrito: so e orfa depois da carencia
    local mt
    mt=$(stat -f %m "$d" 2>/dev/null || echo 0)
    [ $(( $(now) - mt )) -ge "$ORPHAN_GRACE" ] && return 0
    return 1
  fi

  kill -0 "$pid" 2>/dev/null || return 0          # sessao dona morreu
  [ -z "$ts" ] && ts=0
  age=$(( $(now) - ts ))
  [ "$age" -ge "$ttl" ] && return 0               # venceu o TTL
  return 1
}

cmd_acquire() {
  local name="" wait_s="$DEFAULT_WAIT" ttl="$DEFAULT_TTL" label="" quiet=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --wait)  wait_s="$2"; shift 2 ;;
      --ttl)   ttl="$2";    shift 2 ;;
      --label) label="$2";  shift 2 ;;
      --quiet) quiet=1;     shift ;;
      -*) die "flag desconhecida: $1" ;;
      *)  [ -z "$name" ] && name="$1" || die "nome duplicado: $1"; shift ;;
    esac
  done
  [ -z "$name" ] && die "uso: vault-lock.sh acquire <nome>"
  [ -z "$label" ] && label="$name"

  mkdir -p "$LOCK_ROOT" 2>/dev/null
  local d deadline pid oid depth
  d=$(lock_dir "$name")
  deadline=$(( $(now) + wait_s ))

  while :; do
    if mkdir "$d" 2>/dev/null; then
      # Label com quebra de linha empurraria a identidade para fora da linha 5 e
      # o dono deixaria de reconhecer o proprio lock (release recusado, lock
      # vazando ate o TTL). Campo livre nunca pode deslocar campo posicional.
      printf '%s\n%s\n%s\n%s\n%s\n' "$OWNER_PID" "$SESSION" "$(now)" \
        "$(printf '%s' "$label" | tr '\n\r\t' '   ' | cut -c1-200)" "$ME" > "$d/owner"
      printf '1\n' > "$d/depth"
      [ "$quiet" = 1 ] || printf 'lock %s adquirido (sessao %s)\n' "$name" "$ME"
      return 0
    fi

    pid=$(owner_field "$d" 1)
    oid=$(owner_id "$d")
    if [ -n "$oid" ] && [ "$oid" = "$ME" ]; then
      depth=$(cat "$d/depth" 2>/dev/null || printf '1')
      printf '%s\n' $(( depth + 1 )) > "$d/depth"
      printf '%s\n' "$(now)" > "$d/renovado"
      [ "$quiet" = 1 ] || printf 'lock %s ja era meu (profundidade %s)\n' "$name" $(( depth + 1 ))
      return 0
    fi

    if is_stale "$d" "$ttl"; then
      steal "$d" "$ttl" && printf 'lock %s estava morto (dono %s), roubado\n' "$name" "${pid:-?}" >&2
      sleep "0.$(( RANDOM % 3 + 1 ))"
      continue
    fi

    if [ "$(now)" -ge "$deadline" ]; then
      printf 'TIMEOUT: lock %s continua com a sessao %s depois de %ss\n' "$name" "${pid:-?}" "$wait_s" >&2
      return 1
    fi
    sleep "0.$(( RANDOM % 7 + 2 ))"
  done
}

cmd_release() {
  local name="" force=0 quiet=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      --quiet) quiet=1; shift ;;
      -*) die "flag desconhecida: $1" ;;
      *)  [ -z "$name" ] && name="$1" || die "nome duplicado: $1"; shift ;;
    esac
  done
  [ -z "$name" ] && die "uso: vault-lock.sh release <nome>"

  local d pid depth
  d=$(lock_dir "$name")
  [ -d "$d" ] || { [ "$quiet" = 1 ] || printf 'lock %s ja estava livre\n' "$name"; return 0; }

  pid=$(owner_id "$d")
  if [ "$pid" != "$ME" ] && [ "$force" != 1 ]; then
    printf 'RECUSADO: lock %s pertence a %s, nao a %s (use --force)\n' "$name" "${pid:-?}" "$ME" >&2
    return 2
  fi

  depth=$(cat "$d/depth" 2>/dev/null || printf '1')
  if [ "$depth" -gt 1 ] && [ "$force" != 1 ]; then
    printf '%s\n' $(( depth - 1 )) > "$d/depth"
    [ "$quiet" = 1 ] || printf 'lock %s continua meu (profundidade %s)\n' "$name" $(( depth - 1 ))
    return 0
  fi
  rm -rf "$d"
  [ "$quiet" = 1 ] || printf 'lock %s liberado\n' "$name"
  return 0
}

cmd_run() {
  local name="" wait_s="$DEFAULT_WAIT" ttl="$DEFAULT_TTL"
  while [ $# -gt 0 ]; do
    case "$1" in
      --wait) wait_s="$2"; shift 2 ;;
      --ttl)  ttl="$2";    shift 2 ;;
      --)     shift; break ;;
      -*) die "flag desconhecida: $1" ;;
      *)  [ -z "$name" ] && name="$1" || die "nome duplicado: $1"; shift ;;
    esac
  done
  [ -z "$name" ] && die "uso: vault-lock.sh run <nome> -- cmd..."
  [ $# -eq 0 ] && die "faltou o comando depois do --"

  cmd_acquire "$name" --wait "$wait_s" --ttl "$ttl" --label "$*" --quiet || return 75

  # global, nao local: o trap so e avaliado quando dispara, e ai o escopo da
  # funcao pode ja ter ido embora (caso do EXIT).
  RUN_LOCK="$name"
  trap 'cmd_release "$RUN_LOCK" --quiet; exit 130' INT
  trap 'cmd_release "$RUN_LOCK" --quiet; exit 143' TERM
  trap 'cmd_release "$RUN_LOCK" --quiet' EXIT

  "$@"
  local rc=$?
  trap - EXIT INT TERM
  cmd_release "$name" --quiet
  return $rc
}

cmd_status() {
  local filter="${1:-}" d pid sess ts label depth
  [ -d "$LOCK_ROOT" ] || { printf 'nenhum lock ativo\n'; return 0; }
  local achou=0
  for d in "$LOCK_ROOT"/*.lock; do
    [ -d "$d" ] || continue
    local nome; nome=$(basename "$d" .lock)
    [ -n "$filter" ] && [ "$nome" != "$(slug "$filter")" ] && continue
    pid=$(owner_field "$d" 1); sess=$(owner_field "$d" 2)
    ts=$(owner_age_ts "$d"); label=$(owner_field "$d" 4)
    local oid; oid=$(owner_id "$d")
    depth=$(cat "$d/depth" 2>/dev/null || printf '?')
    local vivo="morta"
    kill -0 "${pid:-0}" 2>/dev/null && vivo="viva"
    [ -n "$oid" ] && [ "$oid" = "$ME" ] && vivo="esta sessao"
    printf '%-34s dono=%s pid=%s (%s) idade=%ss prof=%s  %s\n' \
      "$nome" "${oid:-?}" "${pid:-?}" "$vivo" "$(( $(now) - ${ts:-0} ))" "$depth" "${label:-}"
    achou=1
  done
  [ "$achou" = 0 ] && printf 'nenhum lock ativo\n'
  return 0
}

cmd_gc() {
  local ttl="$DEFAULT_TTL"
  while [ $# -gt 0 ]; do
    case "$1" in
      --ttl) ttl="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  [ -d "$LOCK_ROOT" ] || return 0
  rm -rf "$LOCK_ROOT"/.morto.* 2>/dev/null
  local d n=0
  for d in "$LOCK_ROOT"/*.lock; do
    [ -d "$d" ] || continue
    if is_stale "$d" "$ttl"; then steal "$d" "$ttl" && n=$(( n + 1 )); fi
  done
  [ "$n" -gt 0 ] && printf '%s lock(s) morto(s) recolhido(s)\n' "$n"
  return 0
}

sub="${1:-}"; shift 2>/dev/null
case "$sub" in
  acquire|lock)   cmd_acquire "$@" ;;
  release|unlock) cmd_release "$@" ;;
  run)            cmd_run "$@" ;;
  status|ls)      cmd_status "$@" ;;
  gc|reap)        cmd_gc "$@" ;;
  *) die "uso: vault-lock.sh {acquire|release|run|status|gc} ..." ;;
esac
