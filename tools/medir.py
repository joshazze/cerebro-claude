#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
medir.py — mede o grafo de um vault e desenha as figuras.

Só biblioteca padrão: nada de pip, nada de matplotlib. Um vault é um grafo
pequeno (centenas de nós), e desenhar SVG à mão dá controle total sobre o
resultado impresso.

    python3 tools/medir.py --vault ~/Cerebro --out docs/figuras
    python3 tools/medir.py --vault ~/Cerebro --sem-anon        # rótulos reais
    python3 tools/medir.py --sintetico 180 --out /tmp/vault-teste
    python3 tools/medir.py --figuras-doc docs/medicoes.json --out docs/figuras

Anonimização é o padrão. Um grafo de vault com rótulos conta a vida de quem o
escreveu: nomes de projeto, de pessoas, de doenças. Publicar a figura sem
pensar é vazar tudo de uma vez.

As regras de extração de link são as MESMAS do vizinhos.sh:
  - só o corpo da nota conta (a leitura para em `## Vizinhos`);
  - alias depois de `|` é descartado; link com `#` é ignorado;
  - o caminho é reduzido ao basename, que é como o Obsidian resolve.
Medir com regra diferente da que o sistema usa produz número bonito e falso.
"""

import argparse
import json
import math
import os
import random
import re
import sys
from collections import Counter, defaultdict

# ---------------------------------------------------------------- paleta
# Instância validada da skill de dataviz (modo claro, que é o do papel).
SURFACE = "#fcfcfb"
INK = "#0b0b0b"
INK2 = "#52514e"
MUTED = "#8a8983"
GRID = "#e6e5e1"
BLUE = "#2a78d6"
ORANGE = "#eb6834"
AQUA = "#1baf7a"
# Rampa sequencial de azul (100 -> 700), para magnitude.
RAMP = ["#cde2fb", "#b7d3f6", "#9ec5f4", "#86b6ef", "#6da7ec", "#5598e7",
        "#3987e5", "#2a78d6", "#256abf", "#1c5cab", "#184f95", "#104281", "#0d366b"]

LINK_RE = re.compile(r"\[\[([^\]]+)\]\]")
VIZ_RE = re.compile(r"^##\s+Vizinhos\s*$", re.M)
CODE_BLOCK_RE = re.compile(r"^```.*?^```", re.M | re.S)
CODE_SPAN_RE = re.compile(r"`[^`\n]*`")
EXCLUDE_DEFAULT = [".obsidian", "gastos", "recibos", "_backup", "arquivo", ".trash", ".git"]


# ---------------------------------------------------------------- leitura
def ler_vault(vault, excluir):
    """Devolve (nos, arestas, fantasmas). nos: basename -> caminho relativo."""
    nos, arquivos = {}, []
    for raiz, dirs, files in os.walk(vault):
        dirs[:] = [d for d in dirs if d not in excluir]
        for f in files:
            if not f.endswith(".md"):
                continue
            caminho = os.path.join(raiz, f)
            rel = os.path.relpath(caminho, vault)
            if any(part in excluir for part in rel.split(os.sep)):
                continue
            arquivos.append((rel, caminho))
            nos.setdefault(f[:-3], rel)

    arestas, fantasmas = set(), Counter()
    for rel, caminho in arquivos:
        origem = os.path.basename(rel)[:-3]
        try:
            with open(caminho, encoding="utf-8", errors="ignore") as fh:
                texto = fh.read()
        except OSError:
            continue
        corpo = VIZ_RE.split(texto)[0]
        # Wikilink dentro de código não é ligação: o Obsidian não o resolve, e
        # é assim que a documentação cita a sintaxe sem criar nó fantasma.
        corpo = CODE_BLOCK_RE.sub("", corpo)
        corpo = CODE_SPAN_RE.sub("", corpo)
        for bruto in LINK_RE.findall(corpo):
            alvo = bruto.split("|")[0].strip()
            if "#" in alvo:
                continue
            alvo = alvo.split("/")[-1].strip()
            if not alvo or alvo == origem:
                continue
            if alvo in nos:
                arestas.add((origem, alvo))
            else:
                fantasmas[alvo] += 1
    return nos, sorted(arestas), fantasmas


# ---------------------------------------------------------------- métricas
def componentes(nos, adj):
    vistos, comps = set(), []
    for n in sorted(nos):
        if n in vistos:
            continue
        pilha, comp = [n], []
        vistos.add(n)
        while pilha:
            x = pilha.pop()
            comp.append(x)
            for y in adj[x]:
                if y not in vistos:
                    vistos.add(y)
                    pilha.append(y)
        comps.append(sorted(comp))
    comps.sort(key=len, reverse=True)
    return comps


def bfs(origem, adj):
    dist = {origem: 0}
    fila = [origem]
    while fila:
        prox = []
        for x in fila:
            for y in adj[x]:
                if y not in dist:
                    dist[y] = dist[x] + 1
                    prox.append(y)
        fila = prox
    return dist


def medir(nos, arestas):
    entrada = Counter(t for _, t in arestas)
    saida = Counter(s for s, _ in arestas)
    adj = defaultdict(set)
    for s, t in arestas:
        adj[s].add(t)
        adj[t].add(s)

    comps = componentes(nos, adj)
    gigante = set(comps[0]) if comps else set()

    # Caminho médio e excentricidade no componente gigante. Em vault dessa
    # ordem de grandeza dá para rodar BFS de todo mundo: o número sai exato.
    soma = pares = 0
    excentricidade = 0
    for n in gigante:
        d = bfs(n, adj)
        for k, v in d.items():
            if v > 0:
                soma += v
                pares += 1
        if d:
            excentricidade = max(excentricidade, max(d.values()))
    L = soma / pares if pares else 0.0

    # Agrupamento local médio (fração de vizinhos que também são vizinhos entre si).
    cc = []
    for n in gigante:
        viz = sorted(adj[n])
        if len(viz) < 2:
            continue
        ligados = sum(1 for i, a in enumerate(viz) for b in viz[i + 1:] if b in adj[a])
        cc.append(2 * ligados / (len(viz) * (len(viz) - 1)))
    C = sum(cc) / len(cc) if cc else 0.0

    # Grafo aleatório de mesmo tamanho e mesma densidade, para comparação.
    N = len(nos)
    E_und = len({frozenset((s, t)) for s, t in arestas})
    k_medio = 2 * E_und / N if N else 0
    C_rand = k_medio / N if N else 0
    L_rand = math.log(N) / math.log(k_medio) if N > 1 and k_medio > 1 else 0
    sigma = ((C / C_rand) / (L / L_rand)) if C_rand and L_rand and L else 0

    # Cobertura por saltos a partir do índice.
    cobertura = {}
    if "MASTER" in adj or "MASTER" in nos:
        d = bfs("MASTER", adj)
        for salto in (1, 2, 3, 4):
            cobertura[salto] = sum(1 for v in d.values() if 0 < v <= salto)

    return {
        "notas": N,
        "arestas_dirigidas": len(arestas),
        "arestas_nao_dirigidas": E_und,
        "grau_medio": round(k_medio, 2),
        "componentes": len(comps),
        "componente_gigante": len(gigante),
        "isolados": sum(1 for c in comps if len(c) == 1),
        "caminho_medio": round(L, 3),
        "excentricidade_max": excentricidade,
        "agrupamento": round(C, 3),
        "caminho_medio_aleatorio": round(L_rand, 3),
        "agrupamento_aleatorio": round(C_rand, 4),
        "sigma_mundo_pequeno": round(sigma, 1),
        "grau_entrada_max": max(entrada.values()) if entrada else 0,
        "hubs_5_ou_mais": sum(1 for v in entrada.values() if v >= 5),
        "cobertura_por_saltos": cobertura,
        "_entrada": entrada,
        "_saida": saida,
        "_adj": adj,
        "_gigante": gigante,
    }


def anonimizar(nos, entrada, ligado=True):
    """basename -> rótulo publicável. MASTER fica: é peça do framework, não da vida."""
    if not ligado:
        return {n: n for n in nos}
    estruturais = {"MASTER", "hubs"}
    ranking = [n for n, _ in entrada.most_common() if n not in estruturais]
    rotulos = {}
    for i, n in enumerate(ranking[:8]):
        rotulos[n] = "hub-%d" % (i + 1)
    resto = sorted(n for n in nos if n not in rotulos and n not in estruturais)
    for i, n in enumerate(resto):
        rotulos[n] = "nota-%03d" % (i + 1)
    for n in estruturais:
        if n in nos:
            rotulos[n] = n
    return rotulos


# ---------------------------------------------------------------- SVG
class Svg:
    def __init__(self, w, h, titulo=""):
        self.w, self.h = w, h
        self.p = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" '
                  'width="%d" height="%d" font-family="Inter, Helvetica, Arial, sans-serif">' % (w, h, w, h)]
        self.p.append('<rect width="%d" height="%d" fill="%s"/>' % (w, h, SURFACE))
        if titulo:
            self.texto(0, 0, "")  # placeholder para manter a assinatura simples

    def raw(self, s):
        self.p.append(s)

    def linha(self, x1, y1, x2, y2, cor=GRID, larg=1, opac=1.0, cap="round"):
        self.p.append('<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" stroke="%s" '
                      'stroke-width="%.2f" stroke-opacity="%.2f" stroke-linecap="%s"/>'
                      % (x1, y1, x2, y2, cor, larg, opac, cap))

    def ret(self, x, y, w, h, cor, r=4, opac=1.0, borda=None, blarg=2):
        extra = ' stroke="%s" stroke-width="%.1f"' % (borda, blarg) if borda else ""
        self.p.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.1f" fill="%s" '
                      'fill-opacity="%.2f"%s/>' % (x, y, max(w, 0), max(h, 0), r, cor, opac, extra))

    def circ(self, cx, cy, r, cor, borda=None, blarg=2, opac=1.0):
        extra = ' stroke="%s" stroke-width="%.1f"' % (borda, blarg) if borda else ""
        self.p.append('<circle cx="%.2f" cy="%.2f" r="%.2f" fill="%s" fill-opacity="%.2f"%s/>'
                      % (cx, cy, r, cor, opac, extra))

    def texto(self, x, y, s, tam=11, cor=INK2, anc="start", peso="400", it=False):
        if not s:
            return
        est = ' font-style="italic"' if it else ""
        self.p.append('<text x="%.2f" y="%.2f" font-size="%.1f" fill="%s" text-anchor="%s" '
                      'font-weight="%s"%s>%s</text>' % (x, y, tam, cor, anc, peso, est, esc(s)))

    def salvar(self, caminho):
        self.p.append("</svg>")
        with open(caminho, "w", encoding="utf-8") as fh:
            fh.write("\n".join(self.p))
        return caminho


def esc(s):
    return (str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def ticks_bonitos(vmax, alvo=4):
    """Passos redondos (1, 2, 2.5, 5, 10 x potência de dez) até cobrir vmax."""
    if vmax <= 0:
        return [0]
    bruto = vmax / alvo
    exp = math.floor(math.log10(bruto))
    base = bruto / (10 ** exp)
    passo = (1 if base <= 1 else 2 if base <= 2 else 2.5 if base <= 2.5 else 5 if base <= 5 else 10) * (10 ** exp)
    ts, v = [], 0.0
    while v <= vmax + passo * 0.001:
        ts.append(round(v, 10))
        v += passo
    return ts


def eixo_y(svg, x0, y0, y1, vmin, vmax, ticks, larg, fmt=lambda v: "%g" % v):
    """Grade horizontal recessiva com rótulos à esquerda."""
    for v in ticks:
        y = y1 - (v - vmin) / (vmax - vmin) * (y1 - y0)
        svg.linha(x0, y, x0 + larg, y, GRID, 1)
        svg.texto(x0 - 8, y + 4, fmt(v), 10, MUTED, "end")


# ---------------------------------------------------------------- figuras do vault
def fig_grafo(m, nos, rotulos, saida, semente=7):
    """Layout dirigido por força (Fruchterman-Reingold), determinístico."""
    W, H = 900, 620
    adj = m["_adj"]
    entrada = m["_entrada"]
    vs = sorted(nos)
    idx = {v: i for i, v in enumerate(vs)}
    n = len(vs)
    rnd = random.Random(semente)
    pos = [[rnd.uniform(0.1, 0.9) * W, rnd.uniform(0.1, 0.9) * H] for _ in vs]
    k = math.sqrt((W * H) / max(n, 1)) * 0.75
    arestas_u = sorted({tuple(sorted(p)) for p in
                        [(s, t) for s in adj for t in adj[s] if s in idx and t in idx]})

    temp = W / 8.0
    passos = 320
    for passo in range(passos):
        disp = [[0.0, 0.0] for _ in vs]
        for i in range(n):
            for j in range(i + 1, n):
                dx = pos[i][0] - pos[j][0]
                dy = pos[i][1] - pos[j][1]
                d2 = dx * dx + dy * dy
                if d2 < 0.01:
                    dx, dy, d2 = rnd.uniform(-1, 1), rnd.uniform(-1, 1), 1.0
                f = (k * k) / d2
                disp[i][0] += dx * f
                disp[i][1] += dy * f
                disp[j][0] -= dx * f
                disp[j][1] -= dy * f
        for a, b in arestas_u:
            i, j = idx[a], idx[b]
            dx = pos[i][0] - pos[j][0]
            dy = pos[i][1] - pos[j][1]
            d = math.hypot(dx, dy) or 0.01
            f = (d * d) / k / d
            disp[i][0] -= dx * f
            disp[i][1] -= dy * f
            disp[j][0] += dx * f
            disp[j][1] += dy * f
        for i in range(n):
            d = math.hypot(*disp[i]) or 1.0
            pos[i][0] += disp[i][0] / d * min(d, temp)
            pos[i][1] += disp[i][1] / d * min(d, temp)
            pos[i][0] = min(W - 40, max(40, pos[i][0]))
            pos[i][1] = min(H - 40, max(40, pos[i][1]))
        temp *= 0.97

    svg = Svg(W, H)
    for a, b in arestas_u:
        i, j = idx[a], idx[b]
        svg.linha(pos[i][0], pos[i][1], pos[j][0], pos[j][1], MUTED, 0.8, 0.28)
    gmax = max(entrada.values()) if entrada else 1
    for v in vs:
        i = idx[v]
        g = entrada.get(v, 0)
        r = 3.2 + 9 * math.sqrt(g / gmax) if gmax else 3.2
        cor = RAMP[min(len(RAMP) - 1, int((g / gmax) ** 0.5 * (len(RAMP) - 1)))] if gmax else RAMP[3]
        if v == "MASTER":
            cor = ORANGE
            r = max(r, 11)
        svg.circ(pos[i][0], pos[i][1], r, cor, SURFACE, 1.6)
    # Rótulo só nos oito maiores, para a figura continuar legível e anônima.
    # Colisão de rótulo é o defeito mais comum em grafo desenhado; empurra para
    # baixo enquanto houver conflito com um rótulo já colocado.
    postos = []
    for v, _ in entrada.most_common(9):
        if v not in idx:
            continue
        i = idx[v]
        lx_, ly_ = pos[i][0] + 13, pos[i][1] + 4
        for _ in range(12):
            if all(abs(ly_ - py) > 13 or abs(lx_ - px) > 95 for px, py in postos):
                break
            ly_ += 14
        postos.append((lx_, ly_))
        svg.texto(lx_, ly_, "%s (%d)" % (rotulos.get(v, v), entrada[v]), 11, INK, "start", "600")
    svg.texto(24, H - 18, "%d notas · %d ligações · componente gigante %d · tamanho do nó = grau de entrada"
              % (m["notas"], m["arestas_dirigidas"], m["componente_gigante"]), 11, MUTED)
    return svg.salvar(saida)


def fig_grau(m, saida):
    """Distribuição de grau de entrada, log-log, contra o esperado num grafo aleatório."""
    W, H = 760, 460
    ml, mr, mt, mb = 70, 30, 40, 60
    svg = Svg(W, H)
    entrada = m["_entrada"]
    N = m["notas"]
    dist = Counter(entrada.values())
    dist[0] = N - len(entrada)
    pontos = sorted((k, v) for k, v in dist.items() if k > 0 and v > 0)

    # Binomial B(N-1, p) com o mesmo grau médio, amostrada nos mesmos k.
    p = m["arestas_dirigidas"] / (N * (N - 1)) if N > 1 else 0
    def binom(k):
        nn = N - 1
        if k > nn:
            return 0.0
        logc = (math.lgamma(nn + 1) - math.lgamma(k + 1) - math.lgamma(nn - k + 1))
        if p <= 0 or p >= 1:
            return 0.0
        return N * math.exp(logc + k * math.log(p) + (nn - k) * math.log(1 - p))

    xs = [k for k, _ in pontos]
    ys = [v for _, v in pontos]
    xmax = max(xs) * 1.6
    ymax = max(ys) * 1.6
    lx = lambda k: ml + math.log10(max(k, 1)) / math.log10(xmax) * (W - ml - mr)
    ly = lambda v: H - mb - math.log10(max(v, 0.5)) / math.log10(ymax) * (H - mt - mb)

    for dec in [1, 2, 5, 10, 20, 50]:
        if dec > xmax:
            break
        x = lx(dec)
        svg.linha(x, mt, x, H - mb, GRID, 1)
        svg.texto(x, H - mb + 18, str(dec), 10, MUTED, "middle")
    for dec in [1, 2, 5, 10, 20, 50, 100, 200]:
        if dec > ymax:
            break
        y = ly(dec)
        svg.linha(ml, y, W - mr, y, GRID, 1)
        svg.texto(ml - 10, y + 4, str(dec), 10, MUTED, "end")

    esperado = [(k, binom(k)) for k in range(1, int(max(xs)) + 1)]
    esperado = [(k, v) for k, v in esperado if v >= 0.5]
    if len(esperado) > 1:
        d = " ".join("%s%.2f,%.2f" % ("M" if i == 0 else "L", lx(k), ly(v))
                     for i, (k, v) in enumerate(esperado))
        svg.raw('<path d="%s" fill="none" stroke="%s" stroke-width="2" stroke-dasharray="5 4" '
                'stroke-opacity="0.85"/>' % (d, MUTED))
        kx, kv = esperado[len(esperado) // 2]
        svg.texto(lx(kx) + 10, ly(kv) - 8, "grafo aleatório de mesma densidade", 11, MUTED)

    for k, v in pontos:
        svg.circ(lx(k), ly(v), 5, BLUE, SURFACE, 1.5)
    kmax = max(xs)
    svg.texto(W - mr, mt + 14, "cauda longa: o maior grau é %d" % kmax, 11, INK, "end", "600")
    svg.texto(W - mr, mt + 30, "onde o aleatório já não tem nenhum nó", 11, MUTED, "end")
    svg.texto(ml, mt - 16, "quantas notas têm cada grau de entrada", 12, INK, "start", "600")
    svg.texto((W + ml) / 2, H - 16, "grau de entrada (escala log)", 11, INK2, "middle")
    svg.raw('<text transform="translate(18,%.0f) rotate(-90)" font-size="11" fill="%s" '
            'text-anchor="middle">número de notas (escala log)</text>' % ((H - mb + mt) / 2, INK2))
    return svg.salvar(saida)


def fig_mundo_pequeno(m, saida):
    """Dois painéis independentes: agrupamento e caminho médio. Nunca dois eixos num gráfico só."""
    W, H = 760, 360
    svg = Svg(W, H)
    paineis = [
        ("agrupamento médio C", m["agrupamento"], m["agrupamento_aleatorio"], "%.3f"),
        ("caminho médio L (saltos)", m["caminho_medio"], m["caminho_medio_aleatorio"], "%.2f"),
    ]
    pw = W / 2
    for pi, (titulo, vault, rand, fmt) in enumerate(paineis):
        x0 = pi * pw + 80
        y0, y1 = 90, H - 70
        vmax = max(vault, rand) * 1.35 or 1
        svg.texto(pi * pw + 34, 44, titulo, 12, INK, "start", "600")
        larg = 74
        for bi, (rot, val, cor) in enumerate([("este vault", vault, BLUE), ("aleatório", rand, MUTED)]):
            bx = x0 + bi * (larg + 40)
            alt = (val / vmax) * (y1 - y0)
            svg.ret(bx, y1 - alt, larg, alt, cor, 4)
            svg.texto(bx + larg / 2, y1 - alt - 10, fmt % val, 13, INK, "middle", "600")
            svg.texto(bx + larg / 2, y1 + 20, rot, 11, INK2, "middle")
        svg.linha(x0 - 14, y1, x0 + 2 * larg + 54, y1, GRID, 1.5)
    svg.texto(34, H - 20,
              "mesma quantidade de notas e de ligações nos dois casos. σ = (C/C_r)/(L/L_r) = %.1f"
              % m["sigma_mundo_pequeno"], 11, MUTED)
    return svg.salvar(saida)


def fig_cobertura(m, saida):
    W, H = 760, 380
    svg = Svg(W, H)
    cob = m.get("cobertura_por_saltos") or {}
    if not cob:
        svg.texto(40, 60, "sem nó MASTER: cobertura não calculada", 12, MUTED)
        return svg.salvar(saida)
    N = m["notas"]
    ml, mt, mb = 70, 70, 70
    y0, y1 = mt, H - mb
    larg = 96
    svg.texto(ml - 30, 40, "notas alcançadas a partir do índice, por número de saltos", 12, INK, "start", "600")
    for i, salto in enumerate([1, 2, 3, 4]):
        v = cob.get(salto, 0)
        pct = 100.0 * v / N
        alt = (pct / 100.0) * (y1 - y0)
        bx = ml + i * (larg + 46)
        svg.ret(bx, y1 - alt, larg, alt, BLUE if salto <= 2 else RAMP[3], 4)
        svg.texto(bx + larg / 2, y1 - alt - 10, "%.0f%%" % pct, 13, INK, "middle", "600")
        svg.texto(bx + larg / 2, y1 + 20, "%d salto%s" % (salto, "" if salto == 1 else "s"), 11, INK2, "middle")
        svg.texto(bx + larg / 2, y1 + 36, "%d notas" % v, 10, MUTED, "middle")
    svg.linha(ml - 14, y1, ml + 4 * (larg + 46), y1, GRID, 1.5)
    svg.texto(ml - 30, H - 22,
              "o teto de duas leituras por turno alcança %.0f%% do vault" % (100.0 * cob.get(2, 0) / N),
              11, MUTED)
    return svg.salvar(saida)


# ---------------------------------------------------------------- figuras do documento
def fig_recall(dados, saida):
    """Dois painéis: a escala real do corte, e o zoom no que sobrou."""
    series = dados["recall"]          # [{rotulo, bytes, antes?}]
    tok = dados.get("tokens_por_kb", 256)
    W = 760
    H = 96 + 44 * len(series) + 46
    svg = Svg(W, H)
    ml, mt = 210, 74
    y = mt
    vmax = max(s["bytes"] for s in series)
    svg.texto(30, 36, "bytes de recall injetados no início de cada sessão", 12, INK, "start", "600")
    svg.texto(30, 54, "o mesmo número em tokens à direita: é o que se paga em TODO turno da conversa",
              11, MUTED, "start")
    for s in series:
        larg = (s["bytes"] / vmax) * (W - ml - 190)
        cor = ORANGE if s.get("antes") else BLUE
        svg.ret(ml, y, max(larg, 3), 26, cor, 4)
        svg.texto(ml - 12, y + 18, s["rotulo"], 11, INK2, "end")
        kb = s["bytes"] / 1024.0
        svg.texto(ml + max(larg, 3) + 10, y + 18,
                  "%.1f KB  ·  ~%s tokens" % (kb, fmt_milhar(round(kb * tok))), 11, INK, "start", "600")
        y += 44
    svg.linha(ml, mt - 10, ml, y - 18, GRID, 1.5)
    razao = series[0]["bytes"] / series[-1]["bytes"]
    svg.texto(30, H - 22, "corte de %.0f vezes entre a primeira barra e a última." % razao, 11, MUTED)
    return svg.salvar(saida)


def fmt_milhar(n):
    return "{:,}".format(int(n)).replace(",", ".")


def fig_complexidade(dados, saida):
    """Tempo de execução medido, laço O(N²) contra passada única."""
    W, H = 760, 420
    ml, mr, mt, mb = 70, 40, 50, 60
    svg = Svg(W, H)
    séries = dados["complexidade"]
    todos = [p for s in séries for p in s["pontos"]]
    xmax = max(p[0] for p in todos) * 1.08
    ymax = max(p[1] for p in todos) * 1.15
    ty = ticks_bonitos(ymax)
    tx = ticks_bonitos(xmax)
    ymax = max(ymax, ty[-1])
    xmax = max(xmax, tx[-1])
    px = lambda v: ml + v / xmax * (W - ml - mr)
    py = lambda v: H - mb - v / ymax * (H - mt - mb)
    fmt = "%.1fs" if ymax < 3 else "%.0fs"
    for v in ty:
        yy = py(v)
        svg.linha(ml, yy, W - mr, yy, GRID, 1)
        svg.texto(ml - 10, yy + 4, fmt % v, 10, MUTED, "end")
    for v in tx:
        svg.linha(px(v), mt, px(v), H - mb, GRID, 1)
        svg.texto(px(v), H - mb + 18, "%.0f" % v, 10, MUTED, "middle")
    for i, s in enumerate(séries):
        cor = ORANGE if i == 0 else BLUE
        d = " ".join("%s%.2f,%.2f" % ("M" if j == 0 else "L", px(x), py(y))
                     for j, (x, y) in enumerate(s["pontos"]))
        svg.raw('<path d="%s" fill="none" stroke="%s" stroke-width="2"/>' % (d, cor))
        for x, y in s["pontos"]:
            svg.circ(px(x), py(y), 4.5, cor, SURFACE, 1.5)
        lx, ly_ = s["pontos"][-1]
        svg.texto(px(lx) - 6, py(ly_) - 12, s["rotulo"], 11, INK, "end", "600")
    svg.texto((W + ml) / 2, H - 16, "notas no vault", 11, INK2, "middle")
    svg.raw('<text transform="translate(18,%.0f) rotate(-90)" font-size="11" fill="%s" '
            'text-anchor="middle">segundos por passada</text>' % ((H - mb + mt) / 2, INK2))
    svg.texto(ml, mt - 16, "atualização completa dos backlinks", 12, INK, "start", "600")
    return svg.salvar(saida)


def fig_latencia(dados, saida):
    itens = dados["latencia"]
    W = 800
    H = 70 + 42 * len(itens) + 50
    svg = Svg(W, H)
    ml, mt = 262, 70
    vmax = max(i["ms"] for i in itens)
    svg.texto(30, 40, "custo em tempo de parede dos ganchos, por disparo", 12, INK, "start", "600")
    y = mt
    for it in itens:
        larg = (it["ms"] / vmax) * (W - ml - 140)
        svg.ret(ml, y, max(larg, 2), 26, BLUE, 4)
        svg.texto(ml - 12, y + 18, it["rotulo"], 11, INK2, "end")
        svg.texto(ml + max(larg, 2) + 10, y + 18, "%d ms" % it["ms"], 11, INK, "start", "600")
        y += 42
    svg.linha(ml, mt - 10, ml, y - 16, GRID, 1.5)
    svg.texto(30, H - 20,
              "os três primeiros rodam uma vez por sessão, em segundo plano. O último roda a cada prompt.",
              11, MUTED)
    return svg.salvar(saida)


# ---------------------------------------------------------------- vault sintético
def gerar_sintetico(destino, n, semente=11):
    """Vault de teste com lei de potência aproximada, para banco de prova e demo."""
    rnd = random.Random(semente)
    os.makedirs(destino, exist_ok=True)
    nomes = ["MASTER"] + ["nota-%03d" % i for i in range(1, n)]
    graus = {}
    for i, nome in enumerate(nomes):
        graus[nome] = max(1, int(28 / (i + 1) ** 0.9)) if i else 0
    for i, nome in enumerate(nomes):
        alvos = set()
        if nome != "MASTER":
            alvos.add("MASTER")
        # Ligação preferencial: quem já é citado é citado de novo.
        for _ in range(rnd.randint(1, 5)):
            escolha = rnd.choices(nomes, weights=[graus[m] + 1 for m in nomes], k=1)[0]
            if escolha != nome:
                alvos.add(escolha)
        corpo = ["# %s" % nome, "", "Nota de teste gerada por medir.py.", ""]
        corpo.append(" ".join("[[%s]]" % a for a in sorted(alvos)))
        corpo.append("")
        with open(os.path.join(destino, nome + ".md"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(corpo))
    return destino


# ---------------------------------------------------------------- cli
def main():
    ap = argparse.ArgumentParser(description="Mede o grafo do vault e desenha as figuras.")
    ap.add_argument("--vault", help="caminho do vault (padrão: CEREBRO_VAULT do cerebro.env)")
    ap.add_argument("--out", default="figuras", help="pasta de saída")
    ap.add_argument("--sem-anon", action="store_true", help="usar os nomes reais das notas")
    ap.add_argument("--sintetico", type=int, metavar="N", help="gerar vault de teste com N notas em --out")
    ap.add_argument("--figuras-doc", metavar="JSON", help="desenhar as figuras de medição do documento")
    ap.add_argument("--json", metavar="ARQ", help="onde gravar as métricas (padrão: <out>/metricas.json)")
    args = ap.parse_args()

    if args.sintetico:
        destino = gerar_sintetico(args.out, args.sintetico)
        print("vault sintético com %d notas em %s" % (args.sintetico, destino))
        return 0

    os.makedirs(args.out, exist_ok=True)

    if args.figuras_doc:
        with open(args.figuras_doc, encoding="utf-8") as fh:
            dados = json.load(fh)
        for f in (fig_recall(dados, os.path.join(args.out, "recall.svg")),
                  fig_complexidade(dados, os.path.join(args.out, "complexidade.svg")),
                  fig_latencia(dados, os.path.join(args.out, "latencia.svg"))):
            print("figura:", f)
        return 0

    vault = args.vault
    if not vault:
        env = os.path.expanduser("~/.claude/cerebro.env")
        if os.path.exists(env):
            for linha in open(env, encoding="utf-8"):
                if linha.startswith("CEREBRO_VAULT="):
                    vault = os.path.expandvars(linha.split("=", 1)[1].strip().strip('"'))
    if not vault or not os.path.isdir(vault):
        print("vault não encontrado. Use --vault CAMINHO", file=sys.stderr)
        return 2

    nos, arestas, fantasmas = ler_vault(vault, EXCLUDE_DEFAULT)
    if not nos:
        print("nenhuma nota encontrada em %s" % vault, file=sys.stderr)
        return 2
    m = medir(nos, arestas)
    m["alvos_fantasma"] = len(fantasmas)
    rotulos = anonimizar(nos, m["_entrada"], ligado=not args.sem_anon)

    publico = {k: v for k, v in m.items() if not k.startswith("_")}
    publico["top_hubs"] = [[rotulos.get(n, n), c] for n, c in m["_entrada"].most_common(10)]
    publico["anonimizado"] = not args.sem_anon
    destino_json = args.json or os.path.join(args.out, "metricas.json")
    with open(destino_json, "w", encoding="utf-8") as fh:
        json.dump(publico, fh, ensure_ascii=False, indent=2)

    print(json.dumps(publico, ensure_ascii=False, indent=2))
    for f in (fig_grafo(m, nos, rotulos, os.path.join(args.out, "grafo.svg")),
              fig_grau(m, os.path.join(args.out, "grau.svg")),
              fig_mundo_pequeno(m, os.path.join(args.out, "mundo-pequeno.svg")),
              fig_cobertura(m, os.path.join(args.out, "cobertura.svg"))):
        print("figura:", f)
    if not args.sem_anon:
        print("\nrótulos anonimizados. Para publicar com nomes reais, --sem-anon (pense duas vezes).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
