---
paths:
  - "integrations/ciss.py"
  - "integrations/sql/**"
  - "cargas_fusion/service.py"
---

# Consultas de carga no CISS (filtros, entrega entre filiais, busca por documento)

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

### Corte de data da busca de cargas

A busca de cargas (`get_cargas`) ignora tudo antes de
`2026-09-10 06:00:00`, filtrando por `DTALTERACAO` (a única das quatro
datas candidatas populada em toda a amostra testada, inclusive cargas
antigas). Cargas antes desse corte pertenciam à integração nativa do
próprio Fusion (CISSPoder ↔ Fusion sem passar por este serviço) — não são
do fluxo que este serviço gerencia, e têm dados inconsistentes
(`IDMOTORISTA` às vezes aponta pra um cadastro que não é de motorista;
`PLACATRANSP` em formato inconsistente) justamente por serem de outro
sistema, não por serem "dado ruim".

### Filtro por local de retirada com integração Fusion marcada

`LOCAL_RETIRADA.FLAGUTILIZAINTEGRACAOFUSION` — achado em produção: das
20523 cargas desde o corte de integração (ver acima), só ~10.6% vêm de um
local de retirada marcado `'T'` nessa coluna. Os outros ~89.4% são
locais nomeados `"FR CAIXA ..."` (frente de caixa — venda balcão, cliente
leva o produto na hora) — sem motorista, veículo ou entrega nenhuma,
nunca deveriam aparecer numa tela de roteirização. **Nenhuma carga desde
o corte mistura locais com flags diferentes entre seus itens — mas isso
não é garantido pelo schema, só pela prática atual** (ver filtro por item
abaixo).

`PRODUTO_RETIRADO.IDLOCALRETIRADA` é a chave pra carga real (a própria
`RETIRADA_PRODUTOS` não tem essa coluna, só o item). Pré-carga usa
`PRE_CARGA_PROD.IDPONTORETIRADA` — nome de coluna diferente, mas mesmo
espaço de id de `LOCAL_RETIRADA.IDLOCALRETIRADA` (confirmado comparando
amostras). `get_cargas`/`get_pre_cargas` filtram por padrão
(`apenas_fusion=True`, via `EXISTS` correlacionado — nunca `JOIN` direto,
que duplicaria linha por item) — `_FILTRO_FUSION_CARGA`/
`_FILTRO_FUSION_PRE_CARGA` em `integrations/ciss.py`. A tela expõe isso
como checkbox ("Só cargas com integração Fusion", marcado por padrão) —
desmarcar mostra tudo, pro caso de uma carga esperada não aparecer.

### Filtro por item: uma carga pode ter itens de locais diferentes

Achado em produção, histórico (`IDORCAMENTO` `50369`/`50508`, cargas
`1_6329109` e `8_6332886`): `PRODUTO_RETIRADO.IDLOCALRETIRADA` pode
variar **por item dentro da mesma carga, mesma NF** — ex. um item
retirado no balcão ("FR CAIXA", porque aquele produto já estava
disponível e o cliente levou na hora) junto de outros itens da mesma
venda que ficaram pendentes pra entrega de verdade, retirados depois sob
a mesma carga/retirada. Não achado desde o corte de integração (processo
atual parece não misturar mais), mas o schema não impede — é só prática
observada, não garantia.

Isso importa porque `_montar_payload` soma `VALTOTLIQUIDO`/peso de **todo
item que `get_itens_carga` devolver** pra aquele pedido — um item "FR
CAIXA" senderia valor/peso de algo que já foi entregue no balcão, nunca
carregado no caminhão desta carga, inflando o que o Fusion recebe como
"enviado". Por isso `get_itens_carga`/`get_itens_pre_carga` filtram por
item (`JOIN LOCAL_RETIRADA ... FLAGUTILIZAINTEGRACAOFUSION = 'T'`, não
`EXISTS` como o filtro de carga acima) — um item de local sem a
integração nunca aparece na lista de itens, nunca entra em
`entregas_servico`/`entrega[]`, nunca é somado em valor/peso/cubagem.

Importante: quando um mesmo pedido (`IDORCAMENTO`) é entregue em mais de
uma carga ao longo do tempo (redespacho, entrega parcial — confirmado em
produção, `IDORCAMENTO` `601424` em três cargas distintas), `valor`/`peso`
somados pra cada carga **já são só a fração daquele pedido que está
física nesta carga** — `get_itens_carga(id_empresa, id_planilha)` só
devolve as linhas de `PRODUTO_RETIRADO` daquela carga específica, nunca o
pedido inteiro. Isso é intencional: o que importa pro Fusion é quanto
está sendo enviado por este caminhão agora, não o valor total da venda
original.

## Entrega entre filiais: item pode estar sob um `IDEMPRESA` diferente do cabeçalho da carga

Achado em produção (carga `2_22144917`, reportada pelo usuário como "não
aparece na integração"): o cabeçalho da carga (`RETIRADA_PRODUTOS`) existe
sob `IDEMPRESA=2`, mas o único item (`PRODUTO_RETIRADO`) daquele
`IDPLANILHA` está gravado sob `IDEMPRESA=1` — sem nenhuma linha de
`PRODUTO_RETIRADO` sob `IDEMPRESA=2` pra essa carga. **Confirmado com o
usuário que isso é esperado** — entrega entre filiais, não erro de
cadastro: o item físico foi baixado do estoque de uma filial, mas a
viagem/carga pertence a outra. Não é raro — amostra desde o corte de
integração encontrou milhares de cargas nesse padrão (ex. cabeçalho
empresa 9 / item empresa 2: 1539 casos; cabeçalho 6 / item 1: 479 casos).

Toda consulta que faz `PRODUTO_RETIRADO.IDEMPRESA = <empresa do
cabeçalho>` escondia essas cargas inteiras (zero itens resolvidos) da
integração — `get_itens_carga`, `_FILTRO_FUSION_CARGA` (usado por
`get_cargas`), `get_cargas_com_pedido_resolvido`,
`get_origem_pre_cargas_da_carga`, `get_carga_por_pedido` e
`get_carga_por_nota`, todos em `integrations/ciss.py`.

`PRODUTO_RETIRADO.IDEMPRESABAIXAEST` (a empresa de onde o estoque foi
baixado) é a coluna que de fato liga o item ao cabeçalho nesses casos —
bate com `IDEMPRESA` do cabeçalho exatamente na carga `2_22144917`
(timestamps de `DTMOVIMENTO` do cabeçalho e do item batem a poucos
milissegundos), e em 71% de uma amostra de 3467 cargas cross-empresa
desde o corte de integração. Os outros 29% não foram investigados a
fundo — o fix aplicado (`PR.IDEMPRESA = ? OR PR.IDEMPRESABAIXAEST = ?`
em todo lugar que antes só tinha `PR.IDEMPRESA = ?`) cobre a maioria sem
piorar nada: nunca remove uma condição, só adiciona uma alternativa.

`get_carga_por_pedido`/`get_carga_por_nota` devolvem sempre o `IDEMPRESA`
do **cabeçalho** (`RP.IDEMPRESA`, resolvido via o mesmo `OR`), nunca o do
item (`PR.IDEMPRESA`) — devolver o do item quebraria a navegação
("busca por documento" apontaria pra um par `(IDEMPRESA, IDPLANILHA)`
sem cabeçalho nenhum em `RETIRADA_PRODUTOS`, 404 na tela de carga).

**Dívida técnica conhecida**: os ~29% de cargas cross-empresa onde nem
`IDEMPRESA` nem `IDEMPRESABAIXAEST` do item batem com o cabeçalho
continuam invisíveis. Não investigado qual é a ligação certa nesses
casos — pode ser um terceiro campo, pode ser timing (o item sendo
anexado à carga depois que a venda já mudou de contexto), ou pode ser
genuinamente outro padrão de negócio. Revisitar se mais relatos de
"carga não aparece" surgirem.

### O `OR IDEMPRESABAIXAEST` duplicava pedido quando `IDPLANILHA` colide entre empresas

Achado em produção, reportado pelo usuário: cargas `9_22160293` e
`2_22160293` mostravam o mesmo pedido (616672) duplicado. Confirmado por
query — os dois cabeçalhos são reais e independentes, criados a ~0.7s de
distância (`08:32:10.035` e `08:32:10.757`), que por coincidência de
sequência (per-empresa) acabaram com o mesmo número de `IDPLANILHA`. O
item de 616672 tem `IDEMPRESA=2, IDEMPRESABAIXAEST=9` — um match direto e
inequívoco com o cabeçalho `(2, 22160293)`, sem ambiguidade nenhuma. O
`OR IDEMPRESABAIXAEST` (pensado só pro caso de item órfão na própria
empresa, ver "Entrega entre filiais" acima) vazava esse mesmo item pro
cabeçalho `(9, 22160293)` também — uma carga completamente diferente que
só por acaso reusou o mesmo número.

Consequência real: como `pedido_erp` usa `id_planilha` da carga como
sufixo (`codigo_pedido`/`codigo_pedido_generico` em
`cargas_fusion/service.py`), os dois cabeçalhos gerariam o mesmo
`pedido_erp` (`"616672_22160293"`) mas `empresa_fat` diferente (`"9"` vs
`"2"`) — o upsert do Fusion por `(empresa_fat, pedido_orig)` não dedupia
isso, então o pedido seria enviado duas vezes como dois pedidos
distintos.

Correção: todo `OR PR.IDEMPRESA(BAIXAEST)? = ?` em `integrations/ciss.py`
(`_FILTRO_FUSION_CARGA`, `get_cargas_com_pedido_resolvido`,
`get_carga_por_pedido`, `get_carga_por_nota`, `get_itens_carga`,
`get_origem_pre_cargas_da_carga`) ganhou um `NOT EXISTS` — o fallback por
`IDEMPRESABAIXAEST` só vale quando o item **não tem** cabeçalho próprio
(`RETIRADA_PRODUTOS` por `PR.IDEMPRESA`/`PR.IDPLANILHA`) — nunca quando já
existe um match direto, mesmo que outro cabeçalho de outra empresa também
bata por `IDEMPRESABAIXAEST`. Não muda o caso original de entrega entre
filiais (`2_22144917`): lá o item genuinamente não tinha cabeçalho na
própria empresa, então o `NOT EXISTS` continua permitindo o fallback.

## Busca de carga por documento (código, pedido ou NF)

`GET /api/cargas/busca-documento?termo=...` acha a carga a partir de
qualquer um dos três jeitos de identificar ela, sem precisar saber o
período/empresa pra buscar na lista: o código (`"1_22144395"`), o pedido
real — `IDORCAMENTO`, não `IDPLANILHADOCORI` (D11) — sozinho (`"616139"`),
ou a NF real no formato `"numnota-serie"` (`"166105-2"`).
`cargas_fusion/service.py::localizar_carga_por_documento` escolhe o
formato pela marca que o distingue (`_`, `-`, só dígitos) — sem
ambiguidade real entre os três. `integrations/ciss.py::get_carga_por_pedido`/
`get_carga_por_nota` reusam a mesma cadeia de junção que
`get_itens_carga` já usa pra resolver pedido/NF reais (D11) — nunca
`IDPLANILHADOCORI` direto. Esta busca **não aplica** o filtro de
`FLAGUTILIZAINTEGRACAOFUSION` (acima) — acha a carga mesmo que o local de
retirada não tenha a integração marcada, porque quem está buscando já
sabe o documento específico que quer.
