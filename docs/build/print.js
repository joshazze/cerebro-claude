// print.js — gera o PDF dirigindo o Chrome pelo DevTools Protocol.
//
//   node docs/build/print.js docs/build/index.html docs/teoria.pdf [porta]
//
// Por que não `chrome --headless --print-to-pdf`: o modo nativo imprime antes
// de o paged.js terminar de paginar, e o resultado é um PDF de duas páginas sem
// numeração. Aqui o driver espera o hook `window.__PAGED_DONE__`, confere a
// contagem de páginas e só então manda imprimir.
//
// Node 22+ tem WebSocket e fetch globais.

const { spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const CHROME = process.env.CHROME_BIN ||
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const IN = path.resolve(process.argv[2]);
const OUT = path.resolve(process.argv[3]);
const PORT = parseInt(process.argv[4] || "9333", 10);
const FILE = "file://" + IN;
const PROFILE = path.join(os.tmpdir(), "chrome-pdf-cerebro-" + PORT);
const TIMEOUT_MS = parseInt(process.env.PAGED_TIMEOUT || "240000", 10);
const sleep = ms => new Promise(r => setTimeout(r, ms));

(async () => {
  const chrome = spawn(CHROME, [
    "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
    "--allow-file-access-from-files",
    "--user-data-dir=" + PROFILE, "--remote-debugging-port=" + PORT, "about:blank"
  ], { stdio: "ignore" });

  let browserWS = null;
  for (let i = 0; i < 60; i++) {
    try {
      const v = await (await fetch(`http://127.0.0.1:${PORT}/json/version`)).json();
      browserWS = v.webSocketDebuggerUrl;
      if (browserWS) break;
    } catch (e) { /* ainda subindo */ }
    await sleep(250);
  }
  if (!browserWS) { console.error("  devtools não respondeu"); chrome.kill(); process.exit(1); }

  const ws = new WebSocket(browserWS);
  const pending = new Map();
  let idc = 0;
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const id = ++idc;
    pending.set(id, { resolve, reject });
    const msg = { id, method, params };
    if (sessionId) msg.sessionId = sessionId;
    ws.send(JSON.stringify(msg));
  });
  const erros = [];
  ws.addEventListener("message", ev => {
    const m = JSON.parse(ev.data);
    if (m.id && pending.has(m.id)) {
      const { resolve, reject } = pending.get(m.id);
      pending.delete(m.id);
      if (m.error) reject(new Error(JSON.stringify(m.error))); else resolve(m.result);
      return;
    }
    if (m.method === "Runtime.exceptionThrown") {
      const d = m.params.exceptionDetails;
      erros.push((d.exception && d.exception.description) || d.text);
    }
  });
  await new Promise((res, rej) => {
    ws.addEventListener("open", res);
    ws.addEventListener("error", rej);
  });

  const { targetId } = await send("Target.createTarget", { url: "about:blank" });
  const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
  await send("Page.enable", {}, sessionId);
  await send("Runtime.enable", {}, sessionId);
  await send("Page.navigate", { url: FILE }, sessionId);

  const evalJs = async expr => {
    const r = await send("Runtime.evaluate", { expression: expr, returnByValue: true }, sessionId);
    return r.result ? r.result.value : undefined;
  };

  const t0 = Date.now();
  let done = false, pages = 0, ultima = -1, parado = 0;
  while (Date.now() - t0 < TIMEOUT_MS) {
    done = await evalJs("window.__PAGED_DONE__===true");
    pages = (await evalJs("document.querySelectorAll('.pagedjs_page').length")) || 0;
    if (done) break;
    if (pages === ultima) {
      parado++;
      // muitas sondagens sem página nova, com paginação já iniciada: travou.
      if (parado > 40 && pages > 0) { console.error(`\n  paged.js parado em ${pages} páginas`); break; }
    } else {
      parado = 0;
      process.stdout.write(`\r  paginando: ${pages} páginas (${((Date.now() - t0) / 1000).toFixed(0)}s)   `);
    }
    ultima = pages;
    await sleep(400);
  }
  await sleep(600);
  pages = (await evalJs("document.querySelectorAll('.pagedjs_page').length")) || pages;
  process.stdout.write("\r");
  console.log(`  paged.js: done=${done} PAGINAS=${pages} em ${((Date.now() - t0) / 1000).toFixed(1)}s`);
  if (erros.length) console.error("  exceções na página:", erros.slice(0, 3));

  const pdf = await send("Page.printToPDF", {
    printBackground: true,
    preferCSSPageSize: true,
    marginTop: 0, marginBottom: 0, marginLeft: 0, marginRight: 0,
    transferMode: "ReturnAsBase64"
  }, sessionId);
  fs.writeFileSync(OUT, Buffer.from(pdf.data, "base64"));
  console.log(`  PDF: ${OUT} (${(fs.statSync(OUT).size / 1024).toFixed(0)} KB)`);

  try { await send("Target.closeTarget", { targetId }); } catch (e) { /* já foi */ }
  ws.close();
  chrome.kill();
  process.exit(done ? 0 : 2);
})().catch(e => { console.error("ERRO:", e.message); process.exit(1); });
