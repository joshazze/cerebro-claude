# Pipeline do documento técnico

```bash
./docs/build/gerar.sh                      # figuras de medição, html, PDF, metadados
./docs/build/gerar.sh --figuras ~/Cerebro  # remede um vault antes e redesenha a topologia
```

Saída: `docs/teoria.pdf`.

## As peças

| Arquivo | Papel |
|:--|:--|
| `../teoria.md` | o texto, em markdown |
| `../medicoes.json` | números das figuras de recall, complexidade e latência |
| `../figuras/*.svg` | figuras: três desenhadas à mão, sete geradas por `tools/medir.py` |
| `build.js` | pandoc, embute os SVGs, monta o sumário e costura o CSS inline |
| `estilo.css` | A4, capa, pré-textuais sem número, sumário com `target-counter` |
| `print.js` | dirige o Chrome pelo DevTools Protocol e espera o paged.js terminar |
| `paged.polyfill.js` | paged.js 0.4.3, local |

## Quatro armadilhas que custaram tempo

**O modo nativo imprime cedo demais.** `chrome --headless --print-to-pdf` não espera o paged.js
paginar: sai um PDF de duas páginas, sem numeração e às vezes sem imagem. Por isso o `print.js`
dirige o navegador pelo protocolo de depuração, espera o hook `window.__PAGED_DONE__`, confere a
contagem de `.pagedjs_page` e só então manda imprimir.

**CSS linkado não carrega em `file://`.** O Chrome bloqueia o XHR que o paged.js faz para ler o
`<link rel="stylesheet">`; ele carrega, nunca cria as páginas, e o PDF sai com 1 KB. O `build.js`
embute o CSS num `<style>`.

**Id de seção começando com dígito derruba a paginação.** O pandoc gera `id="1-o-problema"`, e o
`target-counter` do sumário faz `querySelector('#1-o-problema')`, que é seletor inválido. A exceção
mata o `afterPageLayout` e a paginação para na terceira página. O `build.js` reescreve todos os ids
para `sec1`, `sec2` e assim por diante.

**O paged.js estica a última linha.** Ele marca o que parte com `text-align-last: justify` para o
fragmento continuar até a borda, e a marca vaza para títulos, legendas e células, que aparecem com
as palavras espalhadas. O `estilo.css` reverte isso no fim do arquivo.

Uma quinta, menor: um Chrome órfão de uma execução anterior segura a porta de depuração e a próxima
execução espera para sempre. O `gerar.sh` mata o processo antes de começar.

## Figuras

As três desenhadas à mão (`arquitetura`, `sessao`, `camadas-persona`) são SVG escrito diretamente,
sem ferramenta de diagrama: o resultado é leve, versionável em diff e imprime nítido em qualquer
escala. As outras sete saem do `tools/medir.py`, que traz um gerador de SVG mínimo e usa a paleta
validada da skill de dataviz.
