# Cérebro

Memória permanente de {{OWNER}}. Criado em {{DATA}}.

Este arquivo é injetado **inteiro** em toda sessão. Ele é o índice, não o conteúdo: uma linha por
nota, com um gancho curto que baste para decidir se vale abrir. Se ele passar de umas 60 linhas,
está virando conteúdo, e conteúdo custa em todo turno da conversa.

## Mapa

- [[perfil]] — quem é o dono: contexto, objetivos, preferências
- [[regras]] — regras que mudam o comportamento do assistente
- [[stack]] — eixo do anel de ferramentas e técnicas (`ferramentas/`)
- [[hubs]] — notas mais citadas do vault (autogerado)
- `projetos/` — uma subpasta por projeto ativo: hub `<nome>.md` e changelog `<nome>-historico.md`
- `ferramentas/` — uma nota por ferramenta ou técnica que reaparece entre projetos

### Projetos ativos

_(uma linha por projeto: nome, o que é, onde está)_

### Encerrados

_(projetos que pararam; ficam listados para o histórico não sumir)_

## Automações

- **Recall** — no início da sessão, injeta este arquivo e um índice do que mudou em 24h. Só
  caminhos, nunca conteúdo. Teto de 20KB.
- **Vizinhos** — cada nota ganha uma seção `## Vizinhos` com quem aponta para ela. Shell puro,
  zero token, roda em segundo plano.
- **Hubs** — `hubs.md` lista as notas com 5 ou mais citações. Hub não se decreta, se descobre.
- **Gastos** — custo por sessão em `gastos/`, escrito pela statusline. Zero token.

## Regras do vault

- Atualizar, não acumular.
- Só o que não é derivável do código ou do git.
- Toda nota nova precisa de pelo menos uma citação vindo de outra nota.
- Wikilink com caminho completo (`[[projetos/x/x|x]]`) sobrevive a renomeação.
