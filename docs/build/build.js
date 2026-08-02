// build.js — monta o index.html do documento técnico a partir do teoria.md.
//
//   node docs/build/build.js
//
// O que ele faz, e por quê:
//   1. chama o pandoc para converter markdown em HTML estrutural;
//   2. EMBUTE cada SVG no lugar do <img>, porque figura embutida sempre imprime
//      (referência a arquivo externo em file:// é uma loteria);
//   3. monta o sumário a partir dos h1 e h2, com número de página resolvido
//      pelo paged.js via target-counter;
//   4. marca como legenda o parágrafo que começa com "Tabela";
//   5. costura tudo com o CSS INLINE (link externo é bloqueado pelo Chrome em
//      file:// e o paged.js nunca termina de paginar).
//
// A saída é docs/build/index.html. Quem transforma em PDF é o print.js.

const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const DOCS = path.resolve(__dirname, "..");
const BUILD = __dirname;
const MD = path.join(DOCS, "teoria.md");
const FIGS = path.join(DOCS, "figuras");
const OUT = path.join(BUILD, "index.html");

const TITULO = "Memória permanente para um agente de IA";
const SUB = "Grafo navegável, orçamento de contexto e rotinas de custo zero: descrição, medições e fundamentos de um cérebro externo para assistentes de linha de comando.";

// --- 1. markdown -> html ---------------------------------------------------
let html = execFileSync("pandoc", ["-f", "gfm", "-t", "html5", MD], { encoding: "utf8" });

// --- 2. embutir os SVGs ----------------------------------------------------
let embutidas = 0;
html = html.replace(/<img[^>]*src="figuras\/([^"]+\.svg)"[^>]*>/g, (m, arquivo) => {
  const p = path.join(FIGS, arquivo);
  if (!fs.existsSync(p)) {
    console.error("  figura ausente:", arquivo);
    return m;
  }
  embutidas++;
  return fs.readFileSync(p, "utf8")
    .replace(/<\?xml[^>]*\?>/g, "")
    .replace(/<svg /, '<svg preserveAspectRatio="xMidYMid meet" ');
});

// --- 3. seções: separar resumo, corpo e referências ------------------------
// O pandoc devolve tudo plano. O primeiro h1 é o título do documento (que vai
// para a capa) e o segundo é a seção 1: o corte é ali.
const primeiroH1 = html.indexOf("<h1");
const segundoH1 = html.indexOf("<h1", primeiroH1 + 3);
const cabecalho = html.slice(0, segundoH1);   // título, resumo, palavras-chave
let corpo = html.slice(segundoH1);

// Referências viram uma seção com recuo pendente.
corpo = corpo.replace(/<h1([^>]*)>Referências<\/h1>/, '</div><div class="referencias"><h1$1>Referências</h1>');
corpo = '<div class="corpo">' + corpo + "</div>";

// --- 4. legendas de tabela -------------------------------------------------
corpo = corpo.replace(/<p>(Tabela \d+:)/g, '<p class="legenda-tabela">$1');

// --- 5. sumário ------------------------------------------------------------
// O id vem sempre daqui, nunca do pandoc: ele gera "1-o-problema", e um
// seletor CSS não pode começar com dígito. O paged.js resolve target-counter
// com querySelector, então um id assim derruba a paginação inteira na página 3.
const itens = [];
let contador = 0;
// A flag s importa: o pandoc quebra a linha dentro do <h2> quando o título é
// longo, e sem ela metade dos títulos escapa da varredura (e fica com o id
// numérico do pandoc, que derruba o paged.js).
corpo = corpo.replace(/<(h1|h2)([^>]*)>(.*?)<\/\1>/gs, (m, tag, attrs, texto) => {
  const limpo = texto.replace(/<[^>]+>/g, "").trim();
  const id = "sec" + (++contador);
  attrs = attrs.replace(/\s*id="[^"]*"/, "") + ` id="${id}"`;
  if (limpo && !/^Resumo$/i.test(limpo)) itens.push({ nivel: tag, id, texto: limpo });
  return `<${tag}${attrs}>${texto}</${tag}>`;
});
const toc = itens.map(i =>
  `<li class="${i.nivel === "h1" ? "n1" : "n2"}"><a href="#${i.id}">${i.texto}</a></li>`
).join("\n");

// --- 6. capa e resumo ------------------------------------------------------
const hoje = new Date().toISOString().slice(0, 10);
const capa = `
<section class="capa">
  <div class="selo">Documento técnico</div>
  <h1>${TITULO}</h1>
  <div class="regua"></div>
  <p class="sub">${SUB}</p>
  <div class="meta">
    Versão 1.0<br>
    ${hoje}<br>
    Código, medições e figuras reproduzíveis em<br>
    github.com/joshazze/cerebro-claude
  </div>
</section>`;

// Tira o título (que já está na capa), o próprio "Resumo" (que vira h1 da
// seção pré-textual) e a régua final.
const resumoLimpo = cabecalho
  .replace(/<h1[^>]*>.*?<\/h1>/gs, "")
  .replace(/<h2[^>]*>\s*Resumo\s*<\/h2>/is, "")
  .replace(/<hr\s*\/?>\s*$/i, "")
  .trim();

const doc = `<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<title>${TITULO}</title>
<style>
${fs.readFileSync(path.join(BUILD, "estilo.css"), "utf8")}
</style>
<script>
  window.PagedConfig = { auto: true, after: () => { window.__PAGED_DONE__ = true; } };
</script>
</head>
<body>
${capa}
<section class="resumo">
  <h1 class="sem-quebra">Resumo</h1>
  ${resumoLimpo}
</section>
<section class="sumario">
  <h1 class="sem-quebra">Sumário</h1>
  <ul class="toc">
${toc}
  </ul>
</section>
<main>
${corpo}
</main>
<script src="paged.polyfill.js"></script>
</body>
</html>`;

fs.writeFileSync(OUT, doc);
console.log(`  index.html: ${(doc.length / 1024).toFixed(0)} KB · ${embutidas} figuras embutidas · ${itens.length} entradas no sumário`);
