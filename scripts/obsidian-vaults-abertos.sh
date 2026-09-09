#!/bin/bash
# Quais cofres do Obsidian estao CARREGADOS numa janela agora (sinal ao vivo).
#
# Uso:
#   obsidian-vaults-abertos.sh                  # lista os cofres carregados, um por linha
#   obsidian-vaults-abertos.sh Cerebro          # exit 0 carregado, 1 nao carregado, 2 indeterminado
#   obsidian-vaults-abertos.sh --fechar-seletor # fecha a janela do seletor de cofres, se estiver na tela
#
# Por que existe: o CLI `obsidian vault=X ...` nao escreve headless, ele manda o app CARREGAR o
# cofre. Chamar o CLI com o cofre fechado abre o seletor de cofres + uma janela nova, que e o
# incomodo que este script existe pra evitar. Regra: CLI so em cofre ja carregado; cofre fechado
# recebe Write/Edit direto no disco (backup no scratchpad antes, grep no disco depois).
#
# Deteccao por titulo de janela: `<aba ativa> - <VAULT> - Obsidian <versao>`. O seletor de cofres
# tem titulo puro `Obsidian` e e ignorado. A flag `open` do obsidian.json NAO serve (fica
# desatualizada) e `lsof` nos pids do app tambem nao (ele usa FSEvents, sem fd aberto no cofre).

set -uo pipefail

alvo="${1:-}"

pgrep -x Obsidian >/dev/null 2>&1 || exit 1

# O app tambem mostra o seletor por conta propria (fechar a ultima janela de cofre, por exemplo).
if [ "$alvo" = "--fechar-seletor" ]; then
	osascript <<'APPLESCRIPT' >/dev/null 2>&1
tell application "System Events" to tell process "Obsidian"
	repeat with w in (every window whose name is "Obsidian")
		try
			click button 1 of w
		end try
	end repeat
end tell
APPLESCRIPT
	exit 0
fi

titulos=$(osascript <<'APPLESCRIPT' 2>/dev/null
tell application "System Events"
	if not (exists process "Obsidian") then return ""
	tell process "Obsidian"
		set saida to ""
		repeat with w in windows
			set saida to saida & (name of w) & linefeed
		end repeat
		return saida
	end tell
end tell
APPLESCRIPT
)

# osascript falhou (sem permissao de Acessibilidade, app saindo): indeterminado.
[ $? -eq 0 ] || exit 2

cofres=$(printf '%s\n' "$titulos" \
	| sed -nE 's/^.* - (.+) - Obsidian [0-9][0-9.]*$/\1/p' \
	| awk 'NF && !vistos[$0]++')

if [ -z "$alvo" ]; then
	[ -n "$cofres" ] || exit 1
	printf '%s\n' "$cofres"
	exit 0
fi

printf '%s\n' "$cofres" | grep -qxF "$alvo"
