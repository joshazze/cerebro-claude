# Memória permanente para um agente de IA: grafo, orçamento de contexto e rotinas de custo zero

## Resumo

Um assistente de IA baseado em modelo de linguagem é, por construção, uma função sem estado: cada
sessão começa do zero, e tudo que a anterior descobriu evaporou. A resposta usual para isso é
despejar mais texto no contexto, o que troca amnésia por conta alta, porque o contexto é recontado
a cada turno da conversa. Este documento descreve e mede uma alternativa: um vault de arquivos
markdown organizado como grafo navegável, um índice injetado no início da sessão que carrega
caminhos e não conteúdo, e um conjunto de rotinas em shell que mantêm a estrutura arrumada sem
gastar um token sequer. Sobre um vault em produção com 183 notas e 663 ligações, o sistema medido
apresenta caminho médio de 2,70 saltos, coeficiente de agrupamento de 0,585 contra 0,030 esperado
num grafo aleatório de mesma densidade, e alcance de 97% do acervo em dois saltos a partir do
índice. A migração de um recall que despejava conteúdo para um que entrega índice reduziu o custo
fixo por sessão de 426 KB para 4,3 KB, um fator de 99. A rotina de manutenção de backlinks passou
de um laço quadrático para uma passada única, com ganho medido de 85 vezes em 260 notas e tempo
constante na faixa testada. O texto formaliza o modelo, apresenta as medições, mapeia cada decisão
de projeto ao trabalho clássico que a fundamenta, e cataloga os modos de falha observados em oito
meses de operação.

**Palavras-chave:** memória de agente, grafo de conhecimento, orçamento de contexto, mundo pequeno,
divulgação progressiva, idempotência.

---

# 1. O problema

## 1.1 O agente esquece, e esquecer é caro

Um modelo de linguagem não guarda nada entre chamadas. O que parece memória durante uma conversa é
o histórico sendo reenviado a cada turno. Quando a sessão fecha, some. Na sessão seguinte, o
assistente não sabe qual decisão de arquitetura foi tomada ontem, qual erro já custou três horas,
nem que o dono da máquina detesta que perguntem duas vezes a mesma coisa.

A saída ingênua é escrever um arquivo de instruções grande e mandar tudo em toda sessão. Funciona
por uma semana. Depois o arquivo tem trinta mil bytes, metade dele é irrelevante para a conversa de
hoje, e o custo aparece em dois lugares ao mesmo tempo: no dinheiro, porque cada token de entrada é
cobrado, e na qualidade, porque um contexto entupido degrada a atenção do modelo sobre o que
importa. Liu et al. (2023) mostraram que modelos recuperam pior a informação que está no meio de um
contexto longo do que a que está nas pontas, um efeito que eles batizaram de *lost in the middle*.
Contexto não é memória: é uma janela com atenção desigual e preço por byte.

## 1.2 O contexto é recontado, e é isso que muda tudo

O detalhe que reorganiza todo o projeto é este: **o conteúdo injetado no início da sessão é
reenviado em cada turno** até que o runtime resolva compactar. Um bloco de 400 KB no início da
sessão não custa 400 KB. Numa conversa de trinta turnos, custa até trinta vezes isso em tokens de
entrada.

Isso transforma a pergunta "o que o assistente precisa saber?" em uma pergunta de engenharia de
sistemas: **qual é o menor objeto que permite decidir o que ler?** A resposta é velha e tem nome:
um índice.

## 1.3 O que este documento cobre

As seções seguintes descrevem o sistema em cinco camadas (seção 2), formalizam o vault como grafo e
apresentam as medições de topologia (seção 3), tratam o orçamento de contexto com o vocabulário de
memória virtual (seção 4), medem o que se ganha empurrando trabalho para o shell (seção 5),
descrevem as primitivas de correção sob concorrência (seção 6), mostram como fazer comportamento
persistir em três camadas (seção 7), tratam o ciclo de vida da nota (seção 8), catalogam os modos de
falha observados (seção 9) e explicam como reproduzir tudo (seção 10).

---

# 2. Arquitetura

## 2.1 Cinco camadas

O sistema se organiza em cinco camadas, e a regra que as separa é o custo. Só uma delas cobra por
uso.

<figure>
<img src="figuras/arquitetura.svg" alt="Cinco camadas: vault, shell, ganchos, contexto, agente">
<figcaption>Figura 1: as cinco camadas. Só a camada 5 custa por token; as camadas 1 e 2 são de graça, e é para lá que todo trabalho possível é empurrado.</figcaption>
</figure>

**Camada 1, o vault.** Arquivos markdown num diretório, versionados em git. Sem banco de dados, sem
formato proprietário, sem servidor. A escolha não é nostalgia: markdown em disco é legível pelo
humano, editável por qualquer programa, diffável, e sobrevive ao desaparecimento de qualquer
ferramenta da pilha. O Obsidian é um visualizador conveniente, não uma dependência.

**Camada 2, o shell.** Scripts que leem e escrevem o vault sem passar pelo modelo: contagem de
backlinks, descoberta de hubs, montagem do índice, registro de custo. Tudo que puder ser resolvido
aqui deve ser resolvido aqui, porque aqui é de graça.

**Camada 3, os ganchos.** Pontos onde o runtime do agente permite executar código: no início da
sessão, a cada prompt do usuário, e antes de cada uso de ferramenta. É a única forma de garantir
que algo aconteça: instrução em prosa é sugestão, gancho é execução.

**Camada 4, o contexto.** A janela da sessão. Escassa, cara, recontada. Recebe o resultado da
camada 2 e nada mais.

**Camada 5, o agente.** Lê o que o índice indicou, decide, escreve de volta na camada 1.

## 2.2 O que acontece ao abrir a sessão

<figure>
<img src="figuras/sessao.svg" alt="Linha do tempo do início de sessão">
<figcaption>Figura 2: o início de sessão. Backlinks e hubs rodam em segundo plano e não atrasam o primeiro prompt; o resultado deles é arquivo em disco, colhido pela sessão seguinte.</figcaption>
</figure>

O gancho de início de sessão faz quatro coisas, nesta ordem: fecha as linhas de custo que a sessão
anterior deixou abertas, dispara a atualização do grafo em segundo plano, dispara a descoberta de
hubs em segundo plano, e imprime o índice. Só a última está no caminho crítico.

Colocar a atualização do grafo em segundo plano parece perda: a sessão que a disparou não usa o
resultado. Não é. O resultado é **arquivo em disco**, não contexto, e a próxima sessão o encontra
pronto. Bloquear o primeiro prompt por 1,6 segundo para produzir algo que só será lido daqui a uma
hora seria trocar latência por nada.

---

# 3. O vault como grafo

## 3.1 Formalização

Seja o vault um conjunto de notas *V*, cada uma um arquivo markdown. Um wikilink `[[alvo]]` no corpo
de uma nota *u* cuja resolução é a nota *v* define uma aresta dirigida (*u*, *v*). O grafo é
*G* = (*V*, *E*), com |*V*| = *n* notas e |*E*| = *m* ligações.

Quatro decisões de medição importam, e todas já custaram um número errado antes de virarem
regra:

1. **Só o corpo conta.** A leitura para na seção `## Vizinhos`, que é gerada automaticamente. Contar
   o backlink automático como citação fecha um laço de realimentação: a citação de ontem vira a
   citação de hoje e o grafo converge para o completo.
2. **O alias é descartado.** `[[projetos/x/x|x]]` é uma aresta para `x`, não para `projetos/x/x`.
3. **Link que não resolve não é aresta.** Ele é contado à parte, como *alvo fantasma*, porque é um
   defeito, não uma ligação.
4. **Link dentro de código não é aresta.** O Obsidian não resolve wikilink em `código inline` nem em
   bloco de código, e é assim que a documentação cita a sintaxe sem sujar o grafo. Contar esses
   inflava a contagem de nós fantasma do vault de referência de 12 para 28: mais da metade do
   "defeito" era o próprio texto explicando o que é um link.

A ferramenta de medição (`tools/medir.py`) implementa exatamente as mesmas regras que o script
de manutenção (`vizinhos.sh`). Medir com regra diferente da que o sistema usa produz número bonito
e falso.

## 3.2 O que foi medido

Sobre um vault em produção, oito meses de uso, todos os rótulos anonimizados:

| Métrica | Valor |
|:--|--:|
| notas (*n*) | 183 |
| ligações dirigidas (*m*) | 663 |
| ligações não dirigidas | 506 |
| grau médio ⟨k⟩ | 5,53 |
| componentes conexos | 3 |
| componente gigante | 181 (98,9%) |
| notas isoladas | 2 |
| caminho médio *L* | 2,70 saltos |
| excentricidade máxima | 6 |
| agrupamento médio *C* | 0,585 |
| maior grau de entrada | 54 |
| notas com grau de entrada ≥ 5 | 31 |
| alvos fantasma | 12 |

Tabela 1: topologia do vault de referência, medida com `tools/medir.py`. Caminho médio e agrupamento
são exatos (busca em largura a partir de cada nó do componente gigante), não amostrados.

## 3.3 O grafo tem estrutura de mundo pequeno

Os dois números que importam são *L* = 2,70 e *C* = 0,585. Sozinhos não dizem nada; o que diz é
a comparação com o grafo aleatório de Erdős e Rényi (1959) com o mesmo *n* e o mesmo *m*, onde
*C*(aleat) ≈ ⟨k⟩ / *n* = 0,030 e *L*(aleat) ≈ ln *n* / ln ⟨k⟩ = 3,05.

<figure>
<img src="figuras/mundo-pequeno.svg" alt="Agrupamento e caminho médio, vault contra aleatório">
<figcaption>Figura 3: o vault tem caminho médio ligeiramente menor que o aleatório equivalente e agrupamento vinte vezes maior. É a assinatura de mundo pequeno.</figcaption>
</figure>

Watts e Strogatz (1998) definiram como *mundo pequeno* exatamente essa combinação: caminho médio da
ordem do aleatório, agrupamento muito acima dele. Pelo coeficiente de Humphries e Gurney (2008),

<div class="formula">σ = (<em>C</em> / <em>C</em><sub>aleat</sub>) ÷ (<em>L</em> / <em>L</em><sub>aleat</sub>) = 19,4 ÷ 0,89 = <strong>21,9</strong></div>

e qualquer σ > 1 já caracteriza a estrutura. O valor alto tem explicação prosaica: notas do
mesmo projeto se citam entre si (agrupamento local), e todas citam o índice (atalho global). É a
topologia de Watts e Strogatz reproduzida sem intenção, por uma convenção de escrita.

A consequência prática é a que interessa. Num grafo com essa forma, **qualquer nota está a três
saltos de qualquer outra**, e o índice está a um salto de metade do acervo.

## 3.4 Distribuição de grau: cauda pesada, sem fingir lei de potência

<figure>
<img src="figuras/grau.svg" alt="Distribuição de grau de entrada em escala log-log">
<figcaption>Figura 4: distribuição de grau de entrada. Os pontos são o vault; a curva tracejada é o esperado num grafo aleatório de mesma densidade, que morre em k igual a 9.</figcaption>
</figure>

A distribuição empírica tem cauda longa: existem nós com grau 54, 41, 32 e 31 num grafo onde o grau
médio é 5,53. Num grafo aleatório de mesma densidade, a probabilidade de existir um nó de grau 54 é
indistinguível de zero: a binomial já não coloca nenhum nó acima de grau 9.

A tentação aqui é anunciar uma lei de potência e citar Barabási e Albert (1999). O mecanismo deles
até se aplica qualitativamente, porque o vault cresce por ligação preferencial (nota nova cita o
hub do projeto, e o hub fica mais citado ainda). Mas Clauset, Shalizi e Newman (2009) mostraram que
ajuste de lei de potência com poucas centenas de pontos é estatisticamente frágil, e 183 nós é
pouco. O que se pode afirmar com honestidade: **a cauda é pesada, incompatível com o modelo
aleatório, e compatível com crescimento por ligação preferencial.** O mecanismo é plausível; o
expoente não é medível aqui.

## 3.5 Hubs: grau de entrada como aproximação de autoridade

<figure>
<img src="figuras/grafo.svg" alt="Grafo do vault, layout dirigido por força">
<figcaption>Figura 5: o vault inteiro. Tamanho do nó proporcional ao grau de entrada, cor pela mesma escala, layout por Fruchterman e Reingold (1991). Rótulos anonimizados e apenas nos nove maiores.</figcaption>
</figure>

O script `hubs.sh` lista as notas com grau de entrada maior ou igual a cinco. É deliberadamente a
métrica mais burra possível, e a escolha tem justificativa.

Kleinberg (1999) separou duas noções num grafo de hipertexto: *autoridade* (a página que muita gente
boa cita) e *hub* (a página que cita muita autoridade), definidas por um par de equações de ponto
fixo. Page e Brin (1998) definiram relevância como probabilidade estacionária de um passeio
aleatório. As duas são melhores que contar arestas, e as duas exigem iterar até convergir.

Num grafo de 183 nós com um índice que aponta para tudo, a diferença de ordenação entre grau de
entrada e as métricas iterativas é pequena, e o custo é a diferença entre um `awk` de uma passada e
um laço de multiplicação de matriz em shell. A decisão foi ficar com o grau de entrada e documentar
a aproximação. Se o vault chegar a alguns milhares de notas com estrutura de comunidades
verdadeiramente distintas, PageRank passa a valer o esforço.

A ideia por trás disso é mais velha que a web: **hub não se decreta, se descobre**. Quem escreve
não sabe quais são os centros do próprio conhecimento; a contagem sabe.

## 3.6 Navegação: por que duas leituras bastam

Cada nota carrega, ao final, uma seção gerada automaticamente com a lista de quem a cita. Abrir uma
nota devolve, junto com o conteúdo, uma lista de rotas. Em termos de estruturas de dados, é uma
**lista de adjacência materializada dentro do próprio dado**, atualizada fora do caminho crítico.

<figure>
<img src="figuras/cobertura.svg" alt="Cobertura por número de saltos a partir do índice">
<figcaption>Figura 6: alcance a partir do índice. Um salto cobre metade do vault; dois cobrem 97%.</figcaption>
</figure>

Daí sai a regra operacional mais econômica do sistema, o **teto de duas leituras de vault por
turno**. Não é frugalidade arbitrária: é o número que a topologia justifica. Com 97% do acervo a
dois saltos, abrir um terceiro arquivo quase sempre significa que o agente está vasculhando, não
navegando.

O teto tem um segundo efeito, menos óbvio e mais valioso: proíbe reabrir o que já está no contexto.
Como o contexto é recontado a cada turno, reler um arquivo que já foi lido cobra o mesmo conteúdo
duas vezes na mesma conversa.

---

# 4. O orçamento de contexto

## 4.1 O sistema é um gerenciador de memória virtual

O mapeamento é quase termo a termo, e não é analogia decorativa: é de onde saíram as decisões.

| Sistema operacional | Cérebro do agente |
|:--|:--|
| memória principal, rápida e escassa | contexto da sessão |
| disco, lento e barato | vault em markdown |
| tabela de páginas | índice (`MASTER.md`) |
| falta de página | o agente decide ler um arquivo |
| pré-busca | injetar conteúdo "que talvez seja útil" |
| conjunto de trabalho (Denning, 1968) | teto de duas leituras por turno |
| linha de cache | uma nota |
| bit de sujeira | `mtime` do arquivo |

Denning (1968) definiu conjunto de trabalho como o conjunto de páginas que um processo referencia
numa janela de tempo, e mostrou que manter esse conjunto residente evita o colapso por paginação
excessiva. O teto de duas leituras é a mesma ideia com o sinal invertido: em vez de garantir
residência, limita o tamanho do conjunto para que ele caiba na janela sem expulsar a conversa.

Belady (1966) provou que a política ótima de substituição exige conhecer o futuro. Nenhum sistema
real tem isso, e o nosso também não: por isso a decisão do que ler é do agente, no momento em que
ele já sabe o assunto do turno, e não do script, que teria que adivinhar antes.

## 4.2 Puxar em vez de empurrar

O recall injeta duas coisas: o índice inteiro, e uma linha por arquivo modificado nas últimas 24
horas (caminho, hora, tamanho, primeiro título). Não injeta conteúdo nenhum.

A versão anterior injetava as primeiras cinquenta linhas de cada arquivo modificado. Parecia
generosidade. Era desastre, por um motivo que só apareceu na medição: o script de backlinks
carimbava o `mtime` de todas as notas a cada execução, então o filtro "modificado nas últimas 24
horas" casava com o vault inteiro, todo dia. O recall chegou a 426 KB por sessão. Com a conversão
conservadora de quatro bytes por token, algo como 109 mil tokens de entrada, em cada turno, para
não dizer nada de útil.

<figure>
<img src="figuras/recall.svg" alt="Tamanho do recall antes e depois">
<figcaption>Figura 7: o custo fixo por sessão antes e depois da mudança de política. A conversão para tokens usa quatro bytes por token, otimista para português acentuado.</figcaption>
</figure>

| Política | Bytes | Tokens aproximados | Fator |
|:--|--:|--:|--:|
| despejo de conteúdo | 436.285 | 109.071 | 1x |
| índice, dia cheio | 13.700 | 3.425 | 32x menor |
| índice, dia calmo | 4.400 | 1.100 | 99x menor |

Tabela 2: custo fixo por sessão. O teto configurado corta em 20.000 bytes e avisa.

Duas lições ficaram. A primeira, específica: **conteúdo no recall é sempre um erro**, porque quem
decide o que é relevante é o assunto do turno, que o script não conhece. A segunda, geral: a
pré-busca só ganha quando a taxa de acerto é alta. Aqui ela era baixíssima, e cada erro custava o
arquivo inteiro.

## 4.3 Divulgação progressiva aplicada a instruções

O mesmo princípio vale para as instruções do agente. O arquivo global carregado em toda sessão tinha
32,7 KB e continha a especificação completa de cada comportamento. Hoje tem 8,4 KB e contém apenas
ativação e contrato mínimo: quando uma especificação completa é necessária, ela mora em arquivo
próprio, lido sob demanda.

É divulgação progressiva (Nielsen, 2006) aplicada não à interface do humano, mas à do modelo:
mostrar o pouco que orienta a decisão, e manter o resto a um passo de distância. Parnas (1972) já
tinha dito a mesma coisa em outro vocabulário: o critério de decomposição de um módulo não é o
fluxo de execução, é esconder a decisão que pode mudar. Aqui, o que se esconde é o detalhe que só
vale nos 5% de sessões em que o comportamento é acionado.

## 4.4 Uma nota sobre busca vetorial

A alternativa óbvia seria indexar tudo em um banco vetorial e recuperar por similaridade, no padrão
descrito por Lewis et al. (2020). Para este caso, um índice escrito à mão é melhor, por três razões
concretas:

1. **Escala.** Duzentas notas cabem em um índice de sessenta linhas. Busca vetorial resolve o
   problema de não caber, que aqui não existe.
2. **Precisão semântica.** Similaridade de embedding recupera o que *parece* relacionado. Um índice
   escrito à mão diz o que *é* relacionado, incluindo as relações que o texto não torna óbvias.
3. **Auditabilidade.** O índice é markdown. O dono lê, corrige, apaga. Um espaço vetorial não se
   corrige com um editor de texto.

A escolha se inverte por volta de alguns milhares de notas, ou quando a memória deixa de ser de uma
pessoa só. Até lá, o índice escrito à mão ganha em todos os eixos que importam.

---

# 5. Computação de custo zero

## 5.1 A pergunta que separa as camadas

Antes de escrever qualquer rotina nova, uma pergunta: **isto precisa de um modelo de linguagem?**
Contar quem cita quem, ordenar por contagem, montar uma lista, medir o custo de uma sessão, tudo
isso é processamento de texto determinístico. Um agente pode fazer, e fará mal e caro.

A divisão que ficou: o shell mantém a **estrutura**; o modelo produz **conteúdo e julgamento**.

## 5.2 De quadrático para linear

A primeira versão do mantenedor de backlinks fazia o óbvio: para cada nota, procurar em todas as
outras quem a cita. Isso é *O*(*n*) invocações de `grep`, cada uma varrendo *O*(*n*) arquivos: *O*(*n*²)
em processos e em bytes lidos. Num vault de 153 notas, minutos.

A versão atual faz uma passada única: um `awk` sobre todos os arquivos de uma vez, emitindo pares
(alvo, fonte), seguido de uma ordenação e um agrupamento. Custo dominado pelo tamanho total do
texto, *O*(*b*) com *b* igual ao total de bytes, mais *O*(*m* log *m*) da ordenação.

<figure>
<img src="figuras/complexidade.svg" alt="Tempo de execução das duas implementações">
<figcaption>Figura 8: as duas implementações, medidas em vaults sintéticos de 40 a 260 notas com <code>tools/bench.sh</code>. A curva laranja é o laço com um grep por nota; a azul é a passada única.</figcaption>
</figure>

| Notas | Laço com grep por nota | Passada única | Razão |
|--:|--:|--:|--:|
| 40 | 0,146 s | 0,017 s | 8x |
| 80 | 0,335 s | 0,018 s | 18x |
| 120 | 0,584 s | 0,018 s | 31x |
| 160 | 0,898 s | 0,019 s | 45x |
| 200 | 1,277 s | 0,021 s | 58x |
| 260 | 1,964 s | 0,022 s | 85x |

Tabela 3: banco de prova reproduzível (`tools/bench.sh`), vaults sintéticos gerados na hora. A razão
cresce com o tamanho, que é o comportamento esperado quando se troca *O*(*n*²) por algo dominado por
um termo linear.

O ganho não é acadêmico. Uma rotina que leva minutos ou não roda a cada sessão, ou atrasa o
primeiro prompt. Uma que leva vinte milissegundos pode rodar sempre e ninguém percebe.

## 5.3 O modelo do make, e o bit de sujeira

Feldman (1979) resolveu recompilação incremental com uma regra de uma linha: refazer o alvo se ele
for mais velho que a dependência. O `mtime` como bit de sujeira.

As rotinas aqui usam o mesmo princípio em duas frentes:

- **Não escrever o que não mudou.** A linha de backlinks é calculada, comparada com a que já está no
  arquivo, e se forem iguais o arquivo não é aberto para escrita. Numa passada em que nada mudou,
  zero arquivos são reescritos.
- **Preservar o `mtime` quando a escrita não é conteúdo.** Atualizar um backlink não é editar a
  nota. Se o `mtime` subir, o filtro de 24 horas do recall passa a enxergar a nota como modificada.

A segunda regra parece paranoia até se ver a conta: foi exatamente a ausência dela que produziu o
recall de 426 KB da seção 4.2. O sistema se auto-invalidava. Toda vez que o mantenedor rodava,
todo o vault virava "recente", e o recall despejava tudo.

Vale nomear o padrão, porque ele reaparece: **efeito colateral de manutenção que aciona a
invalidação de cache é um laço de realimentação positiva**. O sintoma é crescimento que ninguém
consegue explicar por uso.

## 5.4 Idempotência como propriedade de projeto

Toda rotina do sistema é idempotente: rodar duas vezes seguidas produz o mesmo estado que rodar uma.
Backlinks não duplicam, hubs são regenerados por completo, o instalador não repete blocos nem
ganchos.

Burgess (1995), ao projetar o CFEngine, formulou isso como *convergência*: em vez de descrever uma
sequência de passos, descreve-se o estado desejado, e o operador se aplica repetidamente até chegar
ao ponto fixo. Configuração convergente pode ser interrompida no meio, repetida, agendada, e ainda
assim chega ao mesmo lugar. Numa rotina que roda em segundo plano a cada abertura de sessão, com o
usuário fechando o terminal quando bem entende, é a única propriedade que torna o sistema
confiável.

## 5.5 O que sobra de custo

Trocado o token por tempo de relógio, resta saber quanto de relógio.

<figure>
<img src="figuras/latencia.svg" alt="Latência de cada rotina">
<figcaption>Figura 9: custo por disparo de cada rotina, medido num vault de 183 notas em que todas as notas mudaram, que é o pior caso. As três primeiras rodam uma vez por sessão, em segundo plano.</figcaption>
</figure>

Três observações sobre esses números. O recall custa 827 milissegundos no pior caso porque precisa
consultar metadado de cada arquivo modificado; num dia normal, com três ou quatro notas mexidas, cai
para dezenas de milissegundos. A passada de backlinks que não encontra mudança ainda custa 700
milissegundos, porque **detectar que nada mudou também é trabalho**: é preciso ler tudo para saber.
E o lembrete por turno custa 17 milissegundos, que é a diferença entre uma regra que vale sempre e
uma regra que valia no começo da conversa.

---

# 6. Correção sob concorrência

## 6.1 Duas sessões, um vault

Nada impede o dono de abrir três terminais. As rotinas de segundo plano de três sessões podem tentar
reescrever a mesma nota no mesmo instante. Isso não é hipótese: em maio de 2026, duas execuções
simultâneas com arquivo temporário de nome fixo corromperam treze notas de uma vez.

O conserto tem duas partes, e as duas são primitivas clássicas.

## 6.2 Exclusão mútua com `mkdir`

O sistema precisa de um lock que funcione em macOS e Linux, sem depender de `flock` (que o macOS não
traz). A solução:

```bash
mkdir "$LOCKDIR" 2>/dev/null || exit 0
```

`mkdir` é atômico e falha se o diretório existe: é um *test-and-set* pronto, garantido pelo sistema
de arquivos. Quem cria, entrou; quem falha, sai sem tocar em nada. É a mesma primitiva que Dijkstra
(1965) e Lamport (1974) discutiram para exclusão mútua, com a diferença de que a atomicidade aqui é
fornecida pelo POSIX em vez de construída sobre leitura e escrita de variáveis.

Uma execução que morre segurando o lock deixaria o vault sem manutenção para sempre, então o lock
tem prazo: um diretório de lock com mais de quinze minutos é recolhido antes da próxima tentativa.
É uma concessão temporizada, no sentido usado em sistemas distribuídos, com a vantagem de que aqui
não há relógio remoto para desconfiar.

A política em caso de conflito é **sair, não esperar**. Se outra sessão já está atualizando o grafo,
esta não tem nada a fazer: o trabalho vai ser feito, e o resultado é o mesmo. Fila só faria sentido
se cada execução tivesse trabalho próprio.

## 6.3 Substituição atômica

Toda escrita de nota segue o mesmo padrão:

```bash
tmp=$(mktemp "$(dirname "$alvo")/.cerebro.XXXXXX")
... produz o conteúdo novo em "$tmp" ...
mv -f "$tmp" "$alvo"
```

Três detalhes fazem isso funcionar:

1. **`mktemp`**, não nome fixo. Nome fixo em `/tmp` foi a causa raiz da corrupção de maio.
2. **Mesmo diretório do alvo.** `rename(2)` só é atômico dentro do mesmo sistema de arquivos. Um
   temporário em `/tmp` com o alvo em outro volume vira cópia, e cópia pode ser interrompida no meio.
3. **`mv -f`.** A troca é uma operação só: quem lê o arquivo durante a escrita vê a versão velha
   inteira ou a nova inteira, nunca metade das duas.

É a versão minúscula da propriedade de atomicidade descrita por Gray (1981): o efeito é tudo ou
nada. Sem transação, sem log de escrita antecipada, apenas a garantia que o sistema de arquivos já
oferece de graça e que quase todo script ignora.

## 6.4 Sincronização de nuvem é um escritor concorrente

Um vault dentro de uma pasta sincronizada tem um segundo escritor que ninguém convidou. Se o
aplicativo de notas está aberto com o arquivo carregado, ele pode reescrever por cima do que o
script acabou de gravar, e a sincronização pode resolver o conflito escolhendo a versão errada.

A contramedida é operacional, não algorítmica: com o aplicativo aberto, escrever pela interface dele
(que tem uma linha de comando própria) em vez de escrever direto no arquivo; sempre versionar o
vault em git, porque é a única forma de recuperar uma nota que já foi sobrescrita e sincronizada.

---

# 7. Fazer comportamento persistir

## 7.1 O problema não é o que o agente sabe, é quem ele é

Memória resolve conhecimento. Não resolve comportamento. "Nunca escreva a solução quando eu estiver
estudando" é uma regra que precisa valer no turno quarenta de uma conversa longa, e não vai valer se
estiver apenas escrita num arquivo carregado no começo.

<figure>
<img src="figuras/camadas-persona.svg" alt="Três camadas de persistência de comportamento">
<figcaption>Figura 10: as três camadas, e a escala de tempo em que cada uma age. O gatilho da persona determina de quais camadas ela precisa.</figcaption>
</figure>

## 7.2 Camada 1: especificação

Um bloco no arquivo de instruções globais, carregado em toda sessão. Diz quem é a persona, qual a
obsessão única, e onde fica a fronteira. É necessário e nunca suficiente para regra que precisa
sobreviver a contexto longo.

## 7.3 Camada 2: reforço e guarda

**Reforço** é um gancho de prompt que reinjeta a regra a cada turno. Custa 17 milissegundos e um
punhado de tokens, e é a resposta direta ao *lost in the middle* de Liu et al. (2023): se a atenção
sobre o meio do contexto é fraca, a regra não pode estar só no começo. Ela precisa reaparecer perto
da borda recente, todo turno.

**Guarda** é um gancho antes do uso de ferramenta, que inspeciona a ação pretendida e pode negá-la.
A diferença entre pedir e impedir é a diferença entre política e mecanismo. Saltzer e Schroeder
(1975) chamaram de **mediação completa** o princípio de que todo acesso a todo objeto deve ser
verificado, e Anderson (1972) descreveu o *monitor de referência* que implementa isso: pequeno,
inviolável, sempre invocado. Um gancho de ferramenta é literalmente um monitor de referência para as
ações do agente. Ele é chamado antes de toda escrita, decide por código, e o modelo não tem como
contorná-lo, mesmo sem má intenção.

O caso concreto: numa configuração de estudo, o gancho nega escrita em arquivo de código de
exercício. O agente pode explicar, desenhar o esqueleto, apontar o erro. Digitar a solução, não.
Nenhuma redação de prompt garante isso; dezessete linhas de shell garantem.

## 7.4 Camada 3: memória entre sessões

O registro durável, com ponteiro no índice, para que a correção feita hoje não precise ser repetida
amanhã. É a camada 1 alimentada pela camada de memória do sistema, fechando o ciclo.

## 7.5 O gatilho escolhe as camadas

| Gatilho da persona | Camadas necessárias | Por quê |
|:--|:--|:--|
| convocada pelo nome | 1 | quem chama é o usuário; não precisa lembrete |
| ambiente, sempre ligada | 1 + 2 (reforço) | sem reforço por turno, dilui em contexto longo |
| guarda, precisa impedir | 1 + 2 (guarda) | prosa não impede ação; gancho impede |
| corrigida pelo uso | 1 + 3 | o aprendizado precisa sobreviver à sessão |

Tabela 4: escolha de mecanismo por gatilho. Errar essa escolha é o defeito mais comum em tentativas
de dar personalidade estável a um assistente: escreve-se a especificação (camada 1) e espera-se que
ela se comporte como garantia (camada 2).

Cada persona é estreita de propósito: uma obsessão, uma fronteira explícita do que ela não faz. É
o argumento de Parnas (1972) aplicado a comportamento: módulos separados por decisão escondida, não
por etapa do fluxo. Um assistente que tenta ser bom em tudo ao mesmo tempo vaza a regra de um
contexto no outro, e é assim que a trava de estudo aparece no meio do trabalho de produção.

---

# 8. Ciclo de vida da nota

## 8.1 Capturar e organizar são trabalhos diferentes

Capturar é do humano, em tempo real, sem formatação. Organizar é do agente, depois, sem perder uma
palavra. Misturar os dois destrói o primeiro: quem para para formatar durante a aula perde a aula.

O fluxo tem três estados e uma fila. A nota nasce crua e marcada como desorganizada, e uma linha
entra numa fila. Depois, o agente processa a fila nota por nota, e o processamento é de arquivista:
fidelidade total ao vocabulário de quem escreveu, elaboração dos tópicos curtos até ficarem
compreensíveis sozinhos, correção de digitação e pontuação, enriquecimento visual, e nada de
resumir. Ao final, a nota muda de nome e de marca, e a linha sai da fila.

A fila é o que transforma um monte de rascunhos numa pilha de trabalho com estado. Sem ela, saber o
que falta organizar exige varrer o vault inteiro; com ela, exige ler um arquivo.

## 8.2 Hub e histórico: estado atual e registro de eventos

Cada projeto tem dois arquivos, e a separação não é estética:

- o **hub** responde "o que vale hoje" e é reescrito;
- o **histórico** responde "o que mudou e quando", e só recebe acréscimo, com data.

É a distinção entre visão materializada e registro de eventos (Fowler, 2005). O registro é a fonte
da verdade sobre o passado; a visão é a leitura rápida do presente. O agente lê o hub em quase toda
sessão e o histórico quase nunca, e é por isso que o par funciona: o custo de leitura fica
proporcional ao que é usado, não ao que é guardado.

A regra de escrita que sustenta isso: **atualizar, não acumular**. Fato que mudou é reescrito no
hub. Quem quiser saber o que era antes, procura no histórico.

## 8.3 Higiene do grafo

Três regras, cada uma nascida de um defeito observado:

1. **Toda nota precisa de pelo menos uma citação.** Nota que ninguém cita não aparece em nenhuma
   navegação: existe no disco e não existe no grafo.
2. **Wikilink que não resolve é defeito, não intenção.** Ele aparece como nó fantasma no
   visualizador e polui a navegação. Se o alvo não é uma nota, a referência vai como código inline.
   O vault medido tem 12 desses.
3. **Agrupamentos que não devem se tocar não trocam link.** Assuntos independentes (trabalho,
   estudo, pessoal) ficam como componentes separados de propósito. Menção entre eles vai em texto
   puro. O resultado aparece na Tabela 1: três componentes, sendo dois de uma nota só.

---

# 9. Modos de falha observados

Oito meses de operação, e a lista abaixo é o que de fato quebrou. Cada linha tem sintoma
observável, causa e contramedida, porque erro documentado é a única memória que não se perde.

| Falha | Sintoma | Causa | Contramedida |
|:--|:--|:--|:--|
| Laço de realimentação do `mtime` | recall cresce sem explicação até centenas de KB | manutenção carimba `mtime`, invalidando o filtro de 24h | preservar `mtime` na escrita automática |
| Corrupção por concorrência | notas truncadas ou misturadas | temporário de nome fixo, duas execuções simultâneas | `mktemp` no diretório do alvo mais lock por `mkdir` |
| Sobrescrita pela nuvem | edição do script some minutos depois | aplicativo aberto reescreve o arquivo carregado | escrever pela interface do app; versionar em git |
| Nós fantasma | bolinhas soltas no grafo, navegação suja | wikilink para identificador que não é nota | código inline em vez de wikilink |
| Notas órfãs | nota existe e nunca é encontrada | nasceu sem citação de ninguém | hub do projeto cita na primeira menção |
| Índice virando conteúdo | recall sobe de 4 KB para 14 KB em semanas | o índice ganha explicação em vez de gancho | uma linha por nota, teto de 60 linhas |
| Contaminação entre agrupamentos | grafo vira uma bola só | wikilink casual entre assuntos independentes | menção em texto puro entre agrupamentos |
| Agente que resume | informação some da nota sem aviso | protocolo de arquivamento sem proibição explícita | contrato de fidelidade, nunca resumir |

Tabela 5: catálogo de falhas. Metade delas é a mesma classe de problema: uma rotina de manutenção
com efeito colateral que outra rotina interpreta como sinal.

---

# 10. Reprodução

## 10.1 Instalar

Dois caminhos, mesmo resultado. O determinístico:

```bash
git clone https://github.com/joshazze/cerebro-claude.git
cd cerebro-claude && ./install.sh --com-heteronimos
```

O agêntico: abrir o assistente numa pasta qualquer e pedir que ele leia `INSTALAR.md` e execute. O
arquivo é um roteiro de doze passos com critério de aceite em cada um, e é **gerado** a partir dos
mesmos scripts que o instalador copia, então roteiro e código não divergem.

O instalador é não destrutivo por construção: mescla o arquivo de configuração com `jq` em vez de
sobrescrever, faz backup datado antes de qualquer escrita, e nunca toca em arquivo existente no
vault. `./install.sh --desinstalar` remove ganchos, bloco de instruções e scripts, e não encosta no
vault, porque o vault é da pessoa.

## 10.2 Medir o próprio vault

```bash
python3 tools/medir.py --vault ~/Cerebro
```

Sai um JSON com todas as métricas da Tabela 1 e quatro figuras equivalentes às deste documento. Só
biblioteca padrão: nada de instalar dependência para medir um grafo de duzentos nós. O layout usa
Fruchterman e Reingold (1991) em Python puro, com semente fixa, então a mesma entrada produz sempre
o mesmo desenho.

A anonimização está ligada por padrão, e isso é uma decisão de projeto, não uma opção. **Um grafo de
vault com rótulos conta a vida de quem o escreveu**: nomes de projeto, de clientes, de pessoas.
Publicar a figura sem pensar vaza tudo de uma vez. Para desligar é preciso pedir explicitamente.

## 10.3 O banco de prova

```bash
./tools/bench.sh
```

Gera vaults sintéticos de tamanhos crescentes, com ligação preferencial para imitar a distribuição
de grau real, e mede as duas implementações da Tabela 3 mais a latência de cada rotina. Nenhum dado
real entra no banco de prova, o que o torna reproduzível em qualquer máquina.

## 10.4 Limites do que foi medido

Honestidade sobre o alcance destes números:

- **Um vault.** As medições de topologia vêm de um único acervo, de uma pessoa, com um estilo de
  escrita. Outro dono, outra topologia. O método de medição é que se transfere, não os valores.
- **Uma máquina.** Os tempos foram medidos num laptop com disco local rápido. Vault em pasta
  sincronizada, disco de rede ou máquina modesta mudam os números, embora não a razão entre as duas
  implementações, que é dominada pela complexidade.
- **A conversão para tokens é aproximada.** Quatro bytes por token é uma regra de bolso, e para
  português acentuado ela é otimista. Os fatores de redução, que é o que interessa, não dependem
  dela.
- **Oito meses.** Tempo suficiente para os modos de falha da seção 9 aparecerem, insuficiente para
  saber como o sistema se comporta com mil notas.

---

# 11. O que isto tudo quer dizer

Nada aqui é novo. Índice é de Bush (1945) e do fichário de Luhmann. Puxar em vez de empurrar é
paginação por demanda, de 1968. Não refazer o que não mudou é o `make`, de 1979. Trocar com
`rename` é POSIX. Negar a ação antes de executá-la é monitor de referência, de 1972. Contar quem
cita quem para achar o centro é anterior à web.

A contribuição, se existe, é de composição: perceber que o contexto de um agente de IA é uma
hierarquia de memória com preço por byte e recontagem por turno, e que quase todo problema prático
que aparece nesse regime já tem solução datada em outra área. O grafo dá navegação em dois saltos. O
índice dá decisão barata. O shell dá manutenção de graça. Os ganchos dão garantia onde a prosa só
dava pedido.

E resta o pedaço que nenhuma dessas coisas resolve, que é escrever a nota. O sistema pode manter o
grafo arrumado, medir seu próprio custo, descobrir os próprios centros e recusar as próprias
tentações. O que ele guarda ainda depende de alguém ter achado que valia guardar.

---

# Referências

ANDERSON, J. P. **Computer Security Technology Planning Study**. ESD-TR-73-51, Air Force Electronic
Systems Division, 1972.

AHRENS, S. **How to Take Smart Notes**. CreateSpace, 2017.

BARABÁSI, A.-L.; ALBERT, R. Emergence of scaling in random networks. **Science**, v. 286, n. 5439,
p. 509-512, 1999.

BELADY, L. A. A study of replacement algorithms for a virtual-storage computer. **IBM Systems
Journal**, v. 5, n. 2, p. 78-101, 1966.

BLOOM, B. H. Space/time trade-offs in hash coding with allowable errors. **Communications of the
ACM**, v. 13, n. 7, p. 422-426, 1970.

BURGESS, M. A site configuration engine. **Computing Systems**, v. 8, n. 3, p. 309-337, 1995.

BUSH, V. As we may think. **The Atlantic Monthly**, jul. 1945.

CLAUSET, A.; SHALIZI, C. R.; NEWMAN, M. E. J. Power-law distributions in empirical data. **SIAM
Review**, v. 51, n. 4, p. 661-703, 2009.

DENNING, P. J. The working set model for program behavior. **Communications of the ACM**, v. 11,
n. 5, p. 323-333, 1968.

DENNING, P. J. Virtual memory. **ACM Computing Surveys**, v. 2, n. 3, p. 153-189, 1970.

DIJKSTRA, E. W. Solution of a problem in concurrent programming control. **Communications of the
ACM**, v. 8, n. 9, p. 569, 1965.

ENGELBART, D. C. **Augmenting Human Intellect: A Conceptual Framework**. SRI Summary Report
AFOSR-3223, 1962.

ERDŐS, P.; RÉNYI, A. On random graphs I. **Publicationes Mathematicae**, v. 6, p. 290-297, 1959.

FELDMAN, S. I. Make, a program for maintaining computer programs. **Software: Practice and
Experience**, v. 9, n. 4, p. 255-265, 1979.

FORTE, T. **Building a Second Brain**. Atria Books, 2022.

FOWLER, M. **Event Sourcing**. martinfowler.com, 2005.

FRUCHTERMAN, T. M. J.; REINGOLD, E. M. Graph drawing by force-directed placement. **Software:
Practice and Experience**, v. 21, n. 11, p. 1129-1164, 1991.

GRAY, J. The transaction concept: virtues and limitations. In: **Proceedings of the 7th
International Conference on Very Large Data Bases (VLDB)**, p. 144-154, 1981.

HUMPHRIES, M. D.; GURNEY, K. Network 'small-world-ness': a quantitative method for determining
canonical network equivalence. **PLoS ONE**, v. 3, n. 4, e0002051, 2008.

KLEINBERG, J. M. Authoritative sources in a hyperlinked environment. **Journal of the ACM**, v. 46,
n. 5, p. 604-632, 1999.

LAMPORT, L. A new solution of Dijkstra's concurrent programming problem. **Communications of the
ACM**, v. 17, n. 8, p. 453-455, 1974.

LEWIS, P. et al. Retrieval-augmented generation for knowledge-intensive NLP tasks. In: **Advances in
Neural Information Processing Systems (NeurIPS)**, 2020.

LIU, N. F. et al. Lost in the middle: how language models use long contexts. **Transactions of the
Association for Computational Linguistics**, v. 12, p. 157-173, 2024.

LUHMANN, N. Kommunikation mit Zettelkästen. In: BAIER, H. et al. (org.). **Öffentliche Meinung und
sozialer Wandel**. Westdeutscher Verlag, 1981.

MANNING, C. D.; RAGHAVAN, P.; SCHÜTZE, H. **Introduction to Information Retrieval**. Cambridge
University Press, 2008.

MILGRAM, S. The small-world problem. **Psychology Today**, v. 1, n. 1, p. 61-67, 1967.

MILLER, G. A. The magical number seven, plus or minus two. **Psychological Review**, v. 63, n. 2,
p. 81-97, 1956.

NELSON, T. H. Complex information processing: a file structure for the complex, the changing and
the indeterminate. In: **Proceedings of the 20th ACM National Conference**, p. 84-100, 1965.

NEWMAN, M. E. J. The structure and function of complex networks. **SIAM Review**, v. 45, n. 2,
p. 167-256, 2003.

NIELSEN, J. **Progressive Disclosure**. Nielsen Norman Group, 2006.

PAGE, L.; BRIN, S.; MOTWANI, R.; WINOGRAD, T. **The PageRank Citation Ranking: Bringing Order to
the Web**. Stanford InfoLab Technical Report, 1999.

PARNAS, D. L. On the criteria to be used in decomposing systems into modules. **Communications of
the ACM**, v. 15, n. 12, p. 1053-1058, 1972.

SALTON, G.; WONG, A.; YANG, C. S. A vector space model for automatic indexing. **Communications of
the ACM**, v. 18, n. 11, p. 613-620, 1975.

SALTZER, J. H.; SCHROEDER, M. D. The protection of information in computer systems. **Proceedings
of the IEEE**, v. 63, n. 9, p. 1278-1308, 1975.

SCHMIDT, J. F. K. Niklas Luhmann's card index: the fabrication of serendipity. **Sociologica**,
v. 12, n. 1, p. 53-60, 2018.

SHANNON, C. E. A mathematical theory of communication. **Bell System Technical Journal**, v. 27,
n. 3, p. 379-423, 1948.

SMITH, A. J. Cache memories. **ACM Computing Surveys**, v. 14, n. 3, p. 473-530, 1982.

WATTS, D. J.; STROGATZ, S. H. Collective dynamics of 'small-world' networks. **Nature**, v. 393,
p. 440-442, 1998.

ZIPF, G. K. **Human Behavior and the Principle of Least Effort**. Addison-Wesley, 1949.
