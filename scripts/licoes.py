#!/usr/bin/env python3
"""Ledger de erro pago do Cerebro. Zero token: toda manutencao roda aqui.

O laco: erro entra no degrau 1, sobe a cada reincidencia, e no degrau 3 vira
trava executavel (hook PreToolUse ou check no validador do projeto).

  degrau 1  anotado   1 hit    so no ledger, custo zero por sessao
  degrau 2  lembrado  2 hits   entra no bloco quente do recall (~60 bytes)
  degrau 3  impedido  3+ hits  trava que nega; sai da injecao, custo zero

Fonte da verdade e o proprio licoes.md do vault (o Codex so le o vault), numa
tabela de pipes. Escrita concorrente e problema de quem chama: usar licoes.sh,
que embrulha tudo em vault-lock.sh.
"""
import argparse
import datetime
import os
import re
import sys

# Nenhum caminho de maquina fica escrito no codigo: o vault vem do
# ~/.claude/cerebro.env que o install.sh escreveu, ou de CEREBRO_VAULT.
def _vault_do_env():
    env = os.path.expanduser(os.environ.get("CEREBRO_ENV", "~/.claude/cerebro.env"))
    try:
        with open(env, encoding="utf-8") as fh:
            for linha in fh:
                linha = linha.strip()
                if linha.startswith("CEREBRO_VAULT="):
                    valor = linha.split("=", 1)[1].strip().strip('"').strip("'")
                    return os.path.expanduser(os.path.expandvars(valor))
    except OSError:
        pass
    return ""


VAULT = os.environ.get("CEREBRO_VAULT") or _vault_do_env() or os.path.expanduser("~/Cerebro")
# Env override existe para teste isolado; em uso normal e sempre o ledger do vault.
LEDGER = os.environ.get("LICOES_LEDGER") or os.path.join(VAULT, "licoes.md")

COLS = ["slug", "area", "degrau", "hits", "nascida", "ultimo", "travada",
        "trava", "quebrou", "regra"]
CABECALHO = ("| slug | área | degrau | hits | nascida | último | travada | "
             "trava | o que quebrou | a regra |")
SEPARADOR = "|" + "---|" * len(COLS)
MARCA = "## Lições"
FRIA_DIAS = 60          # sem reincidir por tanto tempo, sai do bloco quente
QUENTES_BYTES = 900     # teto default do bloco injetado no recall

CABECA = """# licoes

Ledger de erro pago. Uma linha por erro que ja custou tempo, chapa, token ou paciencia, com o degrau em que ele esta e a trava que passou a impedir. Eixo em [[stack]]. Ver [[regras]] e [[MASTER]].

A escada tem tres degraus e subir custa mais caro de proposito, entao so sobe quem reincide. **1 anotado**: mora aqui e nao gasta nada. **2 lembrado**: vira linha em [[regras]] e entra no bloco quente que o `cerebro-recall.sh` injeta no SessionStart. **3 impedido**: vira hook `PreToolUse` que nega ou check no validador do projeto, sai da injecao e passa a custar zero token.

Fronteira com a auto-memoria do Claude Code, para nao virarem duas copias da mesma coisa: a memoria em `~/.claude/projects/<projeto>/memory/` guarda o que voce me disse; este ledger guarda o que **eu** errei e o que passou a impedir.

Manutencao por `~/.claude/cerebro/licoes.sh` (add, hit, trava, quentes, status). Nunca editar a tabela a mao: o `hit` e quem promove o degrau e quem imprime o que construir.

"""

RODAPE = """
## Vizinhos
_backlinks (auto):_ [[MASTER]] · [[regras]] · [[stack]]
"""

RECEITA = {
    2: """degrau 2 (lembrado): escreva a regra em regras.md como secao H2 curta.
   A partir do proximo SessionStart ela entra no bloco quente do recall.""",
    3: """degrau 3 (impedido): a regra falhou duas vezes, entao lembrete nao resolve.
   Construa a trava AGORA, antes de fechar o trabalho, e registre onde ela ficou:

     erro de caminho/arquivo  -> entrada em ~/.claude/licoes-guard.json
                                 (hook PreToolUse ja instalado, nega com a frase da licao)
     erro de geometria/dado   -> check no validador do projeto + teste que prova que pega
     erro de processo         -> passo obrigatorio no comando (~/.claude/commands/*.md)

   Depois: ~/.claude/licoes.sh trava <slug> "<caminho da trava>" """,
}


def hoje():
    return datetime.date.today().isoformat()


def esc(s):
    return (s or "").replace("|", "\\|").replace("\n", " ").strip()


def desesc(s):
    return s.replace("\\|", "|").strip()


def ler():
    """Devolve (cabeca, linhas, rodape). Cria o esqueleto se o arquivo nao existe."""
    if not os.path.exists(LEDGER):
        return CABECA, [], RODAPE
    txt = open(LEDGER, encoding="utf-8").read()
    if MARCA not in txt:
        return txt.rstrip() + "\n\n", [], RODAPE
    antes, resto = txt.split(MARCA, 1)
    linhas, sobra = [], []
    dentro = False
    for ln in resto.split("\n"):
        cru = ln.strip()
        if cru.startswith("|") and set(cru) <= set("|- :"):
            dentro = True
            continue
        if cru.startswith("|") and "slug" in cru and "degrau" in cru:
            continue
        if dentro and cru.startswith("|"):
            # Split que RESPEITA o escape. `esc()` escreve `\|` no texto, e
            # split("|") cru quebra justamente ali: a linha ganha um campo a
            # mais, deixa de casar com COLS e a licao some do `status` sem sumir
            # do arquivo. Escape escrito e nao honrado na leitura e pior que
            # escape nenhum, porque falha em silencio.
            campos = [desesc(c) for c in re.split(r"(?<!\\)\|", cru.strip("|"))]
            # Schema v1 nao tinha `travada` (a data em que a licao ganhou trava).
            # Migrar e INSERIR a coluna na posicao certa, nao completar no fim:
            # completar no fim desloca trava/quebrou/regra uma casa e corrompe a
            # linha em silencio.
            if len(campos) == len(COLS) - 1:
                campos.insert(COLS.index("travada"), "")
            if len(campos) == len(COLS):
                linhas.append(dict(zip(COLS, campos)))
                continue
        if dentro and not cru.startswith("|") and cru:
            dentro = False
        if not dentro and cru:
            sobra.append(ln)
    rodape = "\n".join(sobra)
    if "## Vizinhos" not in rodape:
        rodape = (rodape + "\n" + RODAPE).strip() + "\n"
    return antes, linhas, "\n" + rodape.strip() + "\n"


def gravar(cabeca, linhas, rodape, base=None):
    """Grava o ledger fazendo MERGE com o que estiver no disco agora.

    LICAO ledger-perde-escrita-concorrente (02/09): quem usa o cerebro trabalha com varios
    chats abertos. Ler o arquivo, modificar em memoria e sobrescrever perde a
    linha que outra sessao escreveu no meio, e o lock so protege quem passa por
    `licoes.sh`: chamada direta ao `licoes.py` passa por fora. Uma licao sumiu
    assim, escrita e some no mesmo minuto.

    Merge por slug, imediatamente antes do replace: quem eu toquei nesta chamada
    (`base` traz o estado que eu li) ganha; slug que apareceu no disco depois da
    minha leitura entra junto em vez de morrer.
    """
    if os.path.exists(LEDGER):
        _c, disco, _r = ler()
        meus = {r["slug"] for r in linhas}
        conhecidos = {r["slug"] for r in (base or [])}
        for r in disco:
            # slug que nao estava na minha leitura e nao e meu: nasceu no meio,
            # preservar. Slug que eu conheco e nao esta mais em `linhas` foi
            # removido de proposito por mim.
            if r["slug"] not in meus and r["slug"] not in conhecidos:
                linhas.append(r)

    linhas = sorted(linhas, key=lambda r: (-int(r["degrau"]), r["area"], r["slug"]))
    corpo = [MARCA, "", CABECALHO, SEPARADOR]
    for r in linhas:
        corpo.append("| " + " | ".join(esc(r.get(c, "")) for c in COLS) + " |")
    txt = cabeca.rstrip() + "\n\n" + "\n".join(corpo) + "\n" + rodape
    tmp = LEDGER + ".tmp.%d" % os.getpid()
    os.makedirs(os.path.dirname(LEDGER), exist_ok=True)
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(txt)
    os.replace(tmp, LEDGER)


def acha(linhas, slug):
    for r in linhas:
        if r["slug"] == slug:
            return r
    return None


def degrau_de(hits):
    return 1 if hits <= 1 else (2 if hits == 2 else 3)


def dias(d):
    try:
        return (datetime.date.today() - datetime.date.fromisoformat(d)).days
    except Exception:
        return 9999


# ------------------------------------------------------------------ comandos

def cmd_add(a):
    cabeca, linhas, rodape = ler()
    if acha(linhas, a.slug):
        print("ja existe: %s (use `hit` para contar reincidencia)" % a.slug,
              file=sys.stderr)
        return 1
    base = list(linhas)
    linhas.append(dict(slug=a.slug, area=a.area, degrau=str(a.degrau),
                       hits=str(a.hits), nascida=hoje(), ultimo=hoje(),
                       travada=hoje() if a.trava else "",
                       trava=a.trava or "", quebrou=a.quebrou, regra=a.regra))
    gravar(cabeca, linhas, rodape, base)
    print("nasceu no degrau %d: %s [%s]" % (a.degrau, a.slug, a.area))
    if a.degrau >= 2:
        print(RECEITA[min(a.degrau, 3)])
    return 0


def cmd_hit(a):
    cabeca, linhas, rodape = ler()
    r = acha(linhas, a.slug)
    if not r:
        print("nao existe: %s (use `add` primeiro)" % a.slug, file=sys.stderr)
        return 1
    antes = int(r["degrau"])
    r["hits"] = str(int(r["hits"]) + 1)
    r["ultimo"] = hoje()
    novo = max(antes, degrau_de(int(r["hits"])))
    r["degrau"] = str(novo)
    gravar(cabeca, linhas, rodape, linhas)
    print("%s: %s hits, degrau %d%s" % (a.slug, r["hits"], novo,
                                        " (era %d)" % antes if novo != antes else ""))
    print("   quebrou: %s" % r["quebrou"])
    print("   regra:   %s" % r["regra"])
    if novo != antes and novo in RECEITA:
        print()
        print(RECEITA[novo])
    elif novo == 3 and r["trava"]:
        print("   trava:   %s  <- reincidiu MESMO com trava; a trava esta furada,"
              " conserte a trava" % r["trava"])
    return 0


def cmd_trava(a):
    cabeca, linhas, rodape = ler()
    r = acha(linhas, a.slug)
    if not r:
        print("nao existe: %s" % a.slug, file=sys.stderr)
        return 1
    r["trava"] = a.onde
    if not r.get("travada"):
        r["travada"] = hoje()
    gravar(cabeca, linhas, rodape, linhas)
    print("%s: trava em %s" % (a.slug, a.onde))
    return 0


def cmd_quentes(a):
    _, linhas, _ = ler()
    q = [r for r in linhas
         if int(r["degrau"]) == 2 and dias(r["ultimo"]) <= FRIA_DIAS]
    q.sort(key=lambda r: r["ultimo"], reverse=True)
    if not q:
        return 0
    saida, usado = [], 0
    for r in q[:a.linhas]:
        ln = "- [%s] %s" % (r["area"], r["regra"])
        b = len(ln.encode("utf-8")) + 1
        if usado + b > a.bytes:
            break
        saida.append(ln)
        usado += b
    if saida:
        print("\n".join(saida))
    return 0


def cmd_status(a):
    _, linhas, _ = ler()
    if not linhas:
        print("ledger vazio")
        return 0
    por_degrau = {1: [], 2: [], 3: []}
    for r in linhas:
        por_degrau[int(r["degrau"])].append(r)
    nomes = {1: "anotado", 2: "lembrado", 3: "impedido"}
    print("licoes: %d  (1 anotado %d · 2 lembrado %d · 3 impedido %d)" % (
        len(linhas), len(por_degrau[1]), len(por_degrau[2]), len(por_degrau[3])))
    print()
    for d in (3, 2, 1):
        if not por_degrau[d]:
            continue
        print("degrau %d %s" % (d, nomes[d]))
        for r in sorted(por_degrau[d], key=lambda r: (r["area"], r["slug"])):
            fria = " · fria (%dd)" % dias(r["ultimo"]) if (
                d == 2 and dias(r["ultimo"]) > FRIA_DIAS) else ""
            furada = ""
            if d == 3 and r["trava"] and int(r["hits"]) > 3:
                furada = " · TRAVA FURADA (reincidiu %sx)" % r["hits"]
            sem = " · SEM TRAVA" if d == 3 and not r["trava"] else ""
            print("  %-34s %-8s %sx  %s%s%s%s" % (
                r["slug"], r["area"], r["hits"], r["trava"] or "-",
                fria, furada, sem))
        print()
    # Quanto tempo o erro ficou solto entre nascer e ganhar trava. Encurtar isso
    # e o cerebro ficando mais rapido em APRENDER, nao so em executar.
    travadas = [r for r in linhas if r["trava"] and r.get("travada")]
    if travadas:
        atrasos = [dias(r["nascida"]) - dias(r["travada"]) for r in travadas]
        atrasos = [x for x in atrasos if x >= 0]
        if atrasos:
            print("tempo medio entre nascer e ganhar trava: %.0f dias (n=%d)" % (
                sum(atrasos) / len(atrasos), len(atrasos)))
    sem_trava = [r for r in linhas if int(r["degrau"]) == 3 and not r["trava"]]
    if sem_trava:
        print("degrau 3 SEM trava (divida): %s" % ", ".join(r["slug"] for r in sem_trava))
    reincidiu = [r for r in linhas if int(r["hits"]) > 1]
    print("reincidencia: %d de %d licoes ja voltaram" % (len(reincidiu), len(linhas)))
    return 0


def cmd_list(a):
    _, linhas, _ = ler()
    for r in linhas:
        if a.area and r["area"] != a.area:
            continue
        print("%s\t%s\td%s\t%sx\t%s" % (r["slug"], r["area"], r["degrau"],
                                        r["hits"], r["quebrou"]))
    return 0



def cmd_autoteste(a):
    """Prova que o merge preserva escrita concorrente.

    E a trava da licao ledger-perde-escrita-concorrente: se alguem trocar o
    gravar() de volta por sobrescrita, este teste cai.
    """
    import subprocess
    import tempfile
    global LEDGER
    guardado = LEDGER
    tmp = tempfile.mkdtemp()
    LEDGER = os.path.join(tmp, "licoes.md")
    env = dict(os.environ, LICOES_LEDGER=LEDGER)
    eu = os.path.abspath(__file__)
    try:
        subprocess.run([sys.executable, eu, "add", "a1", "--area", "x",
                        "--quebrou", "q", "--regra", "r"], env=env,
                       capture_output=True, check=True)
        cab, linhas, rod = ler()                       # minha leitura
        subprocess.run([sys.executable, eu, "add", "b1", "--area", "y",
                        "--quebrou", "q2", "--regra", "r2"], env=env,
                       capture_output=True, check=True)   # outra sessao entra
        base = list(linhas)
        linhas.append(dict(slug="c1", area="z", degrau="1", hits="1",
                           nascida=hoje(), ultimo=hoje(), travada="",
                           trava="", quebrou="q3", regra="r3"))
        gravar(cab, linhas, rod, base)                 # eu gravo depois
        _c, fim, _r = ler()
        slugs = {r["slug"] for r in fim}
        falta = {"a1", "b1", "c1"} - slugs
        if falta:
            print("FALHOU: sumiu %s (o gravar() voltou a sobrescrever)"
                  % ", ".join(sorted(falta)), file=sys.stderr)
            return 1
        # Licao escape-escrito-nao-honrado: texto com pipe tem que sobreviver
        # a ida e volta. Se o split voltar a ser cru, este teste cai.
        subprocess.run([sys.executable, eu, "add", "d1", "--area", "w",
                        "--quebrou", "texto com | pipe no meio",
                        "--regra", "regra com | outro pipe"], env=env,
                       capture_output=True, check=True)
        _c2, fim2, _r2 = ler()
        d1 = [r for r in fim2 if r["slug"] == "d1"]
        if not d1:
            print("FALHOU: linha com pipe sumiu do parse (o split ignorou o "
                  "escape)", file=sys.stderr)
            return 1
        if "|" not in d1[0]["quebrou"] or d1[0]["area"] != "w":
            print("FALHOU: linha com pipe voltou corrompida: %r" % d1[0],
                  file=sys.stderr)
            return 1
        print("ok: texto com pipe sobrevive a ida e volta")
        print("ok: merge preserva escrita concorrente (a1, b1, c1 vivos)")
        return 0
    finally:
        LEDGER = guardado
        import shutil
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    p = argparse.ArgumentParser(prog="licoes", description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("add", help="registra licao nova (degrau 1)")
    s.add_argument("slug")
    s.add_argument("--area", required=True)
    s.add_argument("--quebrou", required=True)
    s.add_argument("--regra", required=True)
    s.add_argument("--trava", default="")
    s.add_argument("--degrau", type=int, default=1)
    s.add_argument("--hits", type=int, default=1)
    s.set_defaults(f=cmd_add)

    s = sub.add_parser("hit", help="conta reincidencia e promove o degrau")
    s.add_argument("slug")
    s.set_defaults(f=cmd_hit)

    s = sub.add_parser("trava", help="registra onde a trava ficou")
    s.add_argument("slug")
    s.add_argument("onde")
    s.set_defaults(f=cmd_trava)

    s = sub.add_parser("quentes", help="bloco para o recall injetar")
    s.add_argument("--bytes", type=int, default=QUENTES_BYTES)
    s.add_argument("--linhas", type=int, default=8)
    s.set_defaults(f=cmd_quentes)

    s = sub.add_parser("status", help="degraus, reincidencia e travas furadas")
    s.set_defaults(f=cmd_status)

    s = sub.add_parser("autoteste", help="prova que o merge nao perde escrita concorrente")
    s.set_defaults(f=cmd_autoteste)

    s = sub.add_parser("list", help="uma linha por licao")
    s.add_argument("--area", default="")
    s.set_defaults(f=cmd_list)

    a = p.parse_args()
    sys.exit(a.f(a))


if __name__ == "__main__":
    main()
