#!/usr/bin/env python3
"""Desfaz hard wrap de parágrafos em .md do Obsidian.

Junta linhas de continuação (quebra dura de ~100 colunas) numa linha só,
preservando frontmatter, code fences, blocos $$, tabelas, listas, callouts,
HTML, headings e quebras intencionais (dois espaços no fim / barra invertida).
"""
import os
import re
import sys

MIN_LEN = 60      # linha curta = quebra intencional, não mexe
MIN_WIDTH = 70    # largura de wrap plausivel; abaixo disso nao ha wrap de maquina
MAX_WIDTH = 120   # acima disso a linha longa e prosa ja corrida, nao quebra de maquina
BAND = 20         # tolerancia da faixa de quebra
MIN_IN_BAND = 0.6 # fracao das linhas continuadas que precisa cair na faixa
MIN_PROSE = 0.40  # fracao de quebras no meio de frase pra considerar o arquivo prosa
MAX_JOIN = 130    # linha maior que isso ja e paragrafo corrido, nao veio de wrap

RE_HEADING = re.compile(r'^\s{0,3}#{1,6}\s')
RE_HR = re.compile(r'^\s{0,3}(?:-{3,}|\*{3,}|_{3,})\s*$')
RE_LIST = re.compile(r'^(\s*)([-*+]|\d+[.)])\s+')
RE_FENCE = re.compile(r'^\s*(```|~~~)')
RE_TABLE = re.compile(r'^\s*\|')
RE_HTML = re.compile(r'^\s*<')
RE_QUOTE = re.compile(r'^(\s*>+\s?)')
RE_FOOTREF = re.compile(r'^\s*\[\^[^\]]+\]:')
RE_ENUM = re.compile(r'^\s*(?:[*_]{1,2})?\(?(?:[a-zA-Z]|[ivxIVX]{1,4}|\d{1,3})[.)]')
RE_LABEL = re.compile(r'^\s*\*\*[^*\n]{1,60}?[:.]\*\*')  # linha de rotulo: **Origem:** ...
RE_MATH = re.compile(r'^\s*\$\$')
RE_INDENT_CODE = re.compile(r'^(?: {4,}|\t)')


def is_structural(line):
    """Linha que nunca pode ser absorvida por outra nem absorver a seguinte."""
    s = line.strip()
    if not s:
        return True
    return bool(
        RE_HEADING.match(line) or RE_HR.match(line) or RE_FENCE.match(line)
        or RE_TABLE.match(line) or RE_HTML.match(line) or RE_MATH.match(line)
        or RE_INDENT_CODE.match(line) or RE_FOOTREF.match(line)
    )


def starts_new_block(line):
    """Linha que começa um bloco novo: não serve de continuação da anterior."""
    return (is_structural(line) or bool(RE_LIST.match(line))
            or bool(RE_ENUM.match(line)) or bool(RE_LABEL.match(line)))


def looks_continued(tail):
    """Comeco de linha que so faz sentido como continuacao de frase."""
    t = tail.lstrip('*_`~')
    return bool(t) and t[0].islower()


def keeps_break(line):
    """Quebra intencional: dois espaços no fim ou barra invertida."""
    return line.endswith('  ') or line.endswith('\\')


def unwrap(text):
    width = wrap_width(text)
    lines = text.split('\n')
    out = []
    i = 0
    n = len(lines)

    # frontmatter YAML: copia verbatim
    if n and lines[0].strip() == '---':
        j = 1
        while j < n and lines[j].strip() != '---':
            j += 1
        if j < n:
            out.extend(lines[:j + 1])
            i = j + 1

    fence = None      # marcador da fence aberta (``` ou ~~~)
    in_math = False

    while i < n:
        line = lines[i]

        # dentro de code fence / bloco de math: verbatim
        if fence is not None:
            out.append(line)
            if line.strip().startswith(fence):
                fence = None
            i += 1
            continue
        if in_math:
            out.append(line)
            if RE_MATH.match(line):
                in_math = False
            i += 1
            continue

        m = RE_FENCE.match(line)
        if m:
            fence = m.group(1)
            out.append(line)
            i += 1
            continue
        if RE_MATH.match(line):
            s = line.strip()
            # `$$...$$` fechado na mesma linha nao abre bloco
            in_math = not (len(s) > 4 and s.endswith('$$'))
            out.append(line)
            i += 1
            continue

        if is_structural(line):
            out.append(line)
            i += 1
            continue

        # prefixo de citação/callout: só junta com linhas do mesmo prefixo
        q = RE_QUOTE.match(line)
        qprefix = q.group(1) if q else None

        cur = line.rstrip() if not keeps_break(line) else line
        # a decisao olha sempre a ULTIMA linha fisica consumida, nao o acumulado:
        # e ela que foi quebrada pelo wrap
        last = line.rstrip()
        while (not keeps_break(last)
               and MIN_LEN <= len(last) <= MAX_JOIN
               and i + 1 < n):
            nxt = lines[i + 1]
            if not nxt.strip() or starts_new_block(nxt):
                break
            nq = RE_QUOTE.match(nxt)
            nprefix = nq.group(1) if nq else None
            if (qprefix is None) != (nprefix is None):
                break
            tail = nxt[len(nprefix):].strip() if nprefix else nxt.strip()
            if not tail or (nprefix and starts_new_block(tail)):
                break
            # duas assinaturas de quebra automatica: a primeira palavra da
            # linha seguinte nao caberia na largura do arquivo, ou a frase
            # simplesmente continua (proxima linha comeca em minuscula)
            fits = (width
                    and len(last) <= width
                    and len(last) + 1 + len(tail.split()[0]) > width)
            open_sentence = not last.rstrip().endswith(('.', ':', ';', '!', '?'))
            if not fits and not (open_sentence and looks_continued(tail)):
                break
            cur = cur.rstrip() + ' ' + tail
            i += 1
            last = nxt.rstrip()
        out.append(cur)
        i += 1

    return '\n'.join(out)


def norm(t):
    """Texto comparavel: sem marcador de citacao repetido e sem espaco redundante."""
    t = re.sub(r'(?m)^\s*>+\s?', '', t)
    return re.sub(r'\s+', ' ', t).strip()


def prose_lines(lines):
    """Itera (i, linha) so nas linhas de prosa: fora de frontmatter, fence e math."""
    n = len(lines)
    i = 0
    if n and lines[0].strip() == '---':
        j = 1
        while j < n and lines[j].strip() != '---':
            j += 1
        if j < n:
            i = j + 1
    fence = None
    in_math = False
    while i < n:
        line = lines[i]
        if fence is not None:
            if line.strip().startswith(fence):
                fence = None
            i += 1
            continue
        if in_math:
            if RE_MATH.match(line):
                in_math = False
            i += 1
            continue
        m = RE_FENCE.match(line)
        if m:
            fence = m.group(1)
            i += 1
            continue
        if RE_MATH.match(line):
            s = line.strip()
            in_math = not (len(s) > 4 and s.endswith('$$'))
            i += 1
            continue
        yield i, line
        i += 1


def wrap_width(text):
    """Infere a coluna em que o arquivo foi quebrado, ou 0 se ele nao tem wrap.

    Duas assinaturas precisam bater. Primeira: as linhas que tem continuacao se
    amontoam numa faixa estreita de largura, porque wrap de maquina quebra
    sempre perto da mesma coluna. Segunda: a maioria dessas quebras cai no meio
    de uma frase. Despejo de PDF (calendario, grade de horario, slide) pode ate
    ter largura parecida, mas quebra entre nomes proprios e codigos, nao no meio
    da frase, e ali a quebra carrega layout e nao pode ser desfeita.
    """
    lines = text.split('\n')
    prose = set(i for i, _ in prose_lines(lines))
    lens = []
    mid_sentence = 0
    for i in sorted(prose):
        ln = lines[i]
        if i + 1 not in prose or not ln.strip():
            continue
        if is_structural(ln) or keeps_break(ln):
            continue
        nxt = lines[i + 1]
        if not nxt.strip() or starts_new_block(nxt):
            continue
        if len(ln.rstrip()) < MIN_LEN:   # curta demais pra ter vindo de wrap
            continue
        lens.append(len(ln.rstrip()))
        q = RE_QUOTE.match(nxt)
        tail = nxt[len(q.group(1)):].strip() if q else nxt.strip()
        if looks_continued(tail):
            mid_sentence += 1
    if len(lens) < 2:
        return 0
    if mid_sentence / len(lens) < MIN_PROSE:
        return 0
    lens.sort()
    # faixa mais densa: topo dela e a largura de quebra do arquivo
    best_count, w = 0, 0
    for i, lo in enumerate(lens):
        j = i
        while j < len(lens) and lens[j] <= lo + BAND:
            j += 1
        if j - i > best_count:
            best_count, w = j - i, lens[j - 1]
    if w < MIN_WIDTH or w > MAX_WIDTH:
        return 0
    if best_count / len(lens) < MIN_IN_BAND:
        return 0
    return w


def main():
    apply = '--apply' in sys.argv
    targets = [a for a in sys.argv[1:] if not a.startswith('--')]
    changed = failed = 0
    for path in targets:
        with open(path, encoding='utf-8') as f:
            src = f.read()
        dst = unwrap(src)
        if dst == src:
            continue
        if norm(src) != norm(dst):
            print(f'!! CONTEUDO DIVERGE, pulando: {path}')
            failed += 1
            continue
        changed += 1
        before = len(src.split('\n'))
        after = len(dst.split('\n'))
        print(f'{before - after:5d} linhas juntadas  {path}')
        if apply:
            with open(path, 'w', encoding='utf-8') as f:
                f.write(dst)
    print(f'\n{changed} arquivos {"reescritos" if apply else "a reescrever"}, {failed} com divergencia')


if __name__ == '__main__':
    main()
