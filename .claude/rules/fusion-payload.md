---
paths:
  - "cargas_fusion/service.py"
  - "cargas_fusion/routes.py"
  - "integrations/fusion.py"
  - "integrations/fusion_portal.py"
  - "frontend/src/tools/cargas_fusion/**"
---

# Montagem do payload do Fusion (saveCarga / saveEntregaServico)

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

### `dt_saida` — regra fixa, não derivada do CISS

`dt_saida` do `saveCarga` nunca vem de nenhuma coluna do CISS — é sempre
`<dia atual + 1> 07:00:00`, calculado no momento do envio
(`_dt_saida_padrao` em `cargas_fusion/service.py`). Confirmado em
produção: uma carga sem `dt_saida` não aparece em nenhuma consulta por
data (`t10_data_saida` fica `0000-00-00`) nem na tela do Fusion.

**`dt_saida` só "pega" na chamada de `saveCarga` que cria a carga pela
primeira vez.** Reenviar `saveCarga` para um `codigo_erp` que já existe
não atualiza o campo, mesmo com `dt_saida` diferente — atualizar isso
depois é o que `atualizaCarga` faria (não implementado, schema
incompleto). Consequência: se um envio falhar e for reenviado, `dt_saida`
precisa estar certo desde a primeira tentativa que de fato cria a carga.

### A arquitetura de duas chamadas: `saveEntregaServico` antes de `saveCarga`

`saveCarga.entrega[]` **não tem onde carregar item de produto** — a doc
do método não tem nenhum campo `itens[]` ali dentro. Quem registra o
pedido com os itens de verdade é `saveEntregaServico`. O fluxo correto,
confirmado de ponta a ponta contra produção:

1. `save_entrega_servico` registra o pedido (`itens[]`, um por linha de
   `PRODUTO_RETIRADO` agrupada por `IDPLANILHADOCORI`). Upsert por
   `(empresa_fat, pedido_orig)`.
2. `save_carga` referencia esse pedido já registrado — `entregas_carga[]`
   aponta pro `pedido_erp`, e o `entrega[]` do próprio `saveCarga` vira um
   **stub mínimo**, não o pedido completo.

`_montar_payload` em `cargas_fusion/service.py` monta os dois payloads
juntos (`payload_carga`, `entregas_servico`); `processar_envio` decide a
ordem de chamada — `saveEntregaServico` tem que rodar primeiro.

**Os nomes de campo não são os mesmos entre os dois métodos** para o mesmo
conceito — não dá pra reaproveitar um dict de filial/cliente entre eles:

| Conceito | `saveEntregaServico` | `saveCarga` (`entrega[]`/`cliente{}`) |
|---|---|---|
| Filial fat./log./digit. | `empresa_fat`/`empresa_log`/`empresa_digit` | `codigo_erp_filial_fat`/`_log`/`_digit` |
| Praça do cliente | `praca_cod_erp`/`praca_descricao` (nível pedido) | `cliente_cod_praca_erp`/`cliente_descricao_praca` (dentro de `cliente{}`) |

### O stub mínimo de `entrega[]` dentro do `saveCarga`

`entrega[]` precisa existir e não pode ser vazio — vazio ou ausente gera o
erro genérico `"O Array de Dados do saveCarga tem que ser um array"`, que
não aponta pra causa real. O mínimo que passa validação, achado por
eliminação:

```json
{
  "pedido_erp": "<mesmo código do stub de entregas_carga>",
  "codigo_erp_filial_fat": "<IDEMPRESA>",
  "codigo_erp_filial_log": "<IDEMPRESA>",
  "codigo_erp_filial_digit": "<IDEMPRESA>",
  "cliente": {
    "filial_padrao": "<IDEMPRESA>",
    "codigo_cliente": "<codigo do cliente>"
  }
}
```

Sem o objeto `cliente` (mesmo que só com `filial_padrao`), o erro genérico
de filial acontece de novo — o `saveCarga` lê `cliente.filial_padrao` como
parte da checagem de filial, não só `codigo_erp_filial_*`.

### Praça e rota — sem fonte real no CISS

O Fusion rejeita uma entrega sem `praca_cod_erp`/`cliente_cod_praca_erp`
preenchido (erro: `"Praca do Cliente[...] nao cadastrada... e Praca do
Pedido[...] nao informada"`), mas a tool não rastreia praça/rota reais —
usa sempre o placeholder (`"1"`/`"."`). Se um cliente real precisar de
praça/rota de verdade no Fusion, falta achar de onde viria no CISS; hoje
não bloqueia porque qualquer valor "preenchido" satisfaz a validação.

### Motorista e veículo: lidos ao vivo do Fusion, sem cadastro local

Nenhum dos dois tem tabela própria. Cada um expõe o mesmo trio de funções
em `cargas_fusion/service.py` — `*_sugerido` (casa automaticamente com o
dado da carga: `IDMOTORISTA`/`PLACATRANSP`), `*_por_codigo_erp` (escolha
manual na tela) e `buscar_*_fusion` (busca por termo, picker) — todos
delegando para `integrations/fusion_portal.py`
(`FusionPortalClient.motorista_por_codigo_erp`/`buscar_motoristas` e
`veiculo_por_placa`/`veiculo_por_codigo_erp`/`buscar_veiculos`), que fala
com o **portal web**, não o SOAP.

- **Motorista**: não existe `consultarMotorista` no WSDL — por isso o
  portal é a única fonte de leitura, e `send_motoristas` (quando algo
  precisa empurrar, ex. ajudante) continua sendo upsert cego.
- **Veículo**: o SOAP tem `consultarVeiculo`/`consultarTodosVeiculos`
  (ver acima), mas o portal (`fusion-py`, `VeiculosService.buscar` contra
  `get_transportes.php`) cobre o mesmo caso sem precisar de outro cliente
  — por isso a tool usa só o portal aqui também, pela mesma simetria com
  motorista. Sem campo de filtro confirmado na grade do portal
  (`buscar_veiculos` lista tudo com `campo`/`valor` vazios): toda busca
  por placa/termo em `FusionPortalClient` lista e filtra em Python, não
  no servidor.
- **Cliente**: `_sincronizar_clientes_pendentes` tenta primeiro checar via
  portal web (`FusionPortalClient.cliente_cadastrado`, quando configurado)
  se o cliente já existe por fora; só cai pro `send_clientes` cego quando
  o portal não confirma ou não está configurado.

A grade do portal para veículo (`get_transportes.php`) não traz
`peso_max_entregas`/`volume_max_entregas`/`qtd_pallets_veiculo` — nunca
houve fonte melhor que placeholder pra esses campos (nem quando vinham do
extinto cadastro local, semeado do CISS). Mandar esses três como número
`0` cru (em vez da string `"0.000"`) é a mesma quirk do PHP `empty()`
tratando zero numérico como "não informado" (ver a quirk do "0" acima) —
sem fonte real nunca houve valor não-zero pra eles de qualquer forma, mas
`veiculo_local_para_envio_fusion` passa os três por `_numero_informado`
por precaução, nunca `.get(...) or 0` cru. **Isso não é a causa do erro
de aspas abaixo** — foi corrigido na mesma sessão, mas bisecionado contra
produção e descartado como explicação do `"Error ao no array_dados
informado..."` (ver `_sem_aspas_duplas`).

### Cliente: o cadastro precisa existir antes do pedido

O `cliente{}` embutido no stub de `entrega[]`/`saveCarga` **não cria** o
cadastro no Fusion, só referencia um já existente — sem `sendClientes`
antes, a entrega é rejeitada com `"Cliente ... nao foi localizado"`.
`fusion_clientes_sincronizados` marca quem já foi empurrado, pra não
reenviar o cadastro em todo envio. O shape de `sendClientes` não é o mesmo
do `cliente{}` do stub — ver `_cliente_para_sendclientes` vs.
`_cliente_stub_para_fusion` (a exceção de nome é `cnpj_cpf_cliente` vs.
`CNPJ_CLIENTE`).

### Pedido sem orçamento vinculado não entra no envio

Cada "entrega" dentro de uma carga é um pedido inteiro (agrupado por
`IDPLANILHADOCORI`), não uma linha de produto. O `pedido_erp` usa
`IDORCAMENTO` (o orçamento real, resolvido via `ORCAMENTO_PRE_NOTA`) como
número de pedido, não `IDPLANILHADOCORI` (que é a pré-nota interna, não o
pedido nem a NF real que o cliente recebe). Quando `IDORCAMENTO` vem
`NULL` — pedido sem orçamento vinculado — a entrega fica de fora do envio
inteiro (nem `saveCarga`, nem `saveEntregaServico`), com aviso não
bloqueante; o resto da carga segue normalmente.

Convenção de código, fixada: `pedido_erp` = `f"{IDORCAMENTO}_{sufixo}"`,
onde o sufixo é `id_planilha` da carga (carga real) ou um código próprio
de pré-carga — resolve a ambiguidade de um mesmo pedido reaparecer em mais
de uma carga ao longo do tempo (redespacho). O mesmo código precisa ser
usado em `saveEntregaServico` e no stub de `saveCarga` para os três lados
baterem (`codigo_pedido`/`codigo_pedido_generico` em
`cargas_fusion/service.py`).

### Peso dos itens: `ESTOQUE_ANALITICO.PESOBRUTO` quase nunca tem valor

`PESOBRUTO` (o peso do movimento/venda, usado desde a spec original)
vinha `0` em **toda** linha de uma carga real testada (`1_22142248`, 10
itens) — amostra de 500k linhas de `ESTOQUE_ANALITICO` nesta base: só
~3.6% têm `PESOBRUTO` não-zero. Não é "produto sem peso cadastrado" como
a spec original assumiu — é a coluna certa estar vazia quase sempre.
`PRODUTO_GRADE.PESOBRUTO` (`PRODUTO_PESOBRUTO` no retorno de
`get_itens_carga`/`get_itens_pre_carga`) é o peso de catálogo, **por
unidade** da grade — precisa de `× QTDPRODUTO` pra virar peso de linha,
mesmo tratamento que `LARGURA`/`ALTURA`/`COMPRIMENTO` (mesma tabela) já
recebem no cálculo de cubagem. `_peso_item` em `cargas_fusion/service.py`
usa `PESOBRUTO` do movimento quando não é zero (é dado real de uma
transação, teria prioridade), senão cai pro catálogo × quantidade. O
frontend replica o mesmo cálculo (`pesoEfetivo` em
`BuscaCargasSection.tsx`) só pra exibir o peso coerente com o que
realmente vai no payload — nunca lê `PESOBRUTO` cru pra mostrar peso.

### Cliente da entrega e destino com nome do cliente

`get_itens_carga`/`get_itens_pre_carga` ganham `NOME_CLIENTE` via `LEFT
JOIN CLIENTE_FORNECEDOR` por `COALESCE(IDCLIFORENTREGA, IDCLIFOR)` — o
mesmo cliente que `_cliente_stub_para_fusion`/`sendClientes` já resolvem,
só que exposto por item pra tela mostrar de quem é cada pedido.

Quando todo pedido de uma carga é do mesmo cliente (caso comum — uma
única entrega, ou várias entregas da mesma obra), `_montar_payload`
anexa o nome ao `destino` do `saveCarga`: `"TRIUNFO/PE - JAF CONSTRUCAO E
CONSULTORIA EIRELI"`. Mais de um cliente na carga não tem nome único pra
anexar — o destino fica só cidade/UF, como antes. `RAZAO_CLIENTE`
(`CLIENTE_FORNECEDOR.NOME`) é a fonte do nome, mesma usada em
`_cliente_para_sendclientes`.

**Confirmado em produção: `t10_destino` trunca em exatamente 45
caracteres, sem erro.** Testado com uma carga de teste
(`TESTE_CLAUDE_DESTINO_CARGA_001`, id interno `813904`, inerte — na época
o schema de `cancelaCarga` não estava mapeado; hoje está, ver "Cancelar e
apagar carga já enviada"): mandei 221 caracteres de `destino`,
`detalheCarga` devolveu só os 45 primeiros, sem aviso nem erro — Fusion
simplesmente descarta o resto. Isso significa que `"TRIUNFO/PE - JAF
CONSTRUCAO E CONSULTORIA EIRELI"` (48 caracteres) chegaria cortado como
`"TRIUNFO/PE - JAF CONSTRUCAO E CONSULTORIA EIR"` — perde o fim do nome
sem ninguém saber, a não ser abrindo a carga no Fusion. Esta tool não
faz truncamento nem priorização própria entre cidade e nome do cliente
hoje — fica para quem decidir qual das duas partes importa mais quando
não cabem as duas.

### Ajudante: não existe vínculo carga↔ajudante no CISS

`codajudante1..4` do `saveCarga` fica sempre vazio do lado desta tool — o
CISS genuinamente não rastreia esse papel (nenhuma tabela liga
`RETIRADA_PRODUTOS` a um ajudante). Não é lacuna de levantamento, é fato
do schema. Ajudante só existe como cadastro local
(`fusion_ajudantes`) + `send_motoristas([...], tipo="Ajudante")` — se
atribuição de ajudante importar de verdade, provavelmente é feita dentro
do próprio Fusion, fora do escopo deste serviço.

### Aviso bloqueante vs. informativo — não travar a carga toda por um pedido já coberto

Pergunta que motivou isto: se uma pré-carga já foi enviada manualmente e
depois o CISS forma a carga de verdade a partir dela, a carga vai
aparecer pra reenviar e duplicar no Fusion? Resposta curta: o pedido não
duplica — `pedidos_cobertos_por_pre_carga`/`get_origem_pre_cargas_da_carga`
já resolviam isso achando o `IDPRECARGA` original via
`PRE_CARGA_PROD.IDPLANILHARETIRADA` e passando os `IDPLANILHADOCORI`
correspondentes como `pedidos_excluidos` pra `montar_payload_carga` — um
pedido excluído nunca entra em `entrega[]`/`entregas_servico`, então
nunca vira uma segunda chamada de `saveCarga`/`saveEntregaServico` pro
mesmo pedido.

O problema era outro, e só importa pro **envio automático** (pré-carga
continua manual): `_montar_payload` tratava **qualquer** aviso não vazio
como bloqueio total do envio, inclusive o aviso puramente informativo
`"Pedido {id} já enviado ao Fusion como pré-carga — não reenviado."` (e o
já existente de pedido sem orçamento). Duas consequências ruins:

1. Uma carga com cobertura **parcial** (um pedido já foi na pré-carga,
   outro é novo) nunca enviava nem o pedido genuinamente novo — o aviso
   do pedido já coberto travava a carga inteira.
2. Uma carga **100% coberta** por pré-carga ficava presa em `PENDENTE`
   pra sempre, incrementando `tentativas` a cada reprocessamento — nada
   de errado está acontecendo (tudo que havia pra mandar já foi mandado
   por outro canal), mas um sender automático reprocessaria isso
   indefinidamente como falha.

A correção: `_montar_payload` agora devolve um quarto valor,
`avisos_bloqueantes` (subconjunto de `avisos`), via um helper interno
`_aviso(texto, *, bloqueante=True)`. Só dois avisos são
`bloqueante=False`: pedido já coberto por pré-carga, e pedido sem
orçamento vinculado (D11, já era não bloqueante na intenção, nunca na
implementação). A checagem de motorista/veículo ausente também passou a
só rodar quando `entrega_stubs` não está vazio — sem nada pra anexar
motorista/veículo, a ausência deles não é um problema de verdade.

`processar_envio`/`processar_envio_pre_carga` ganharam um parâmetro
`avisos_bloqueantes` e trocaram o gate de `if avisos:` para `if
avisos_bloqueantes:` (a lista completa de `avisos` continua guardada na
fila/motivo pra quem for olhar o que aconteceu). Logo depois do gate, um
atalho novo: se `payload_carga["entrega"]` ficou vazio (nada pra mandar,
e nada bloqueante), marca `ENVIADA` direto — `_marcar_enviada_na_fila`/
`_marcar_enviada_na_fila_pre_carga` — sem chamar o Fusion nenhuma vez.

Esse atalho só rodava quando alguém chamava `processar_envio` de verdade
— ou seja, só depois de abrir a carga e clicar "enviar" manualmente. Uma
carga 100% coberta por pré-carga continuava aparecendo como pendente na
listagem (`GET /api/cargas`) até alguém fazer esse clique, mesmo não
havendo nada de fato pra decidir. `marcar_carga_coberta_automaticamente`
(`cargas_fusion/service.py`) resolve isso na própria listagem: pra cada
carga ainda não marcada `ENVIADA`, busca os itens de verdade e a origem
de pré-carga, monta o payload (com `clientes_por_idclifor={}` e
motorista/veículo `None` — seguro aqui porque essas checagens só rodam
pra um pedido que não foi pulado; se `entrega` ficar vazio, nenhum pedido
chegou lá) e, só se `entrega` vazio e nada bloqueante, chama
`processar_envio` (com `fusion_client=None`, também seguro: o atalho de
"nada pra enviar" roda antes de qualquer checagem que precisasse do
client de verdade) pra marcar `ENVIADA` e tirar a carga da lista sem
esperar ação manual. Nunca dispara envio real ao Fusion a partir da
listagem — só decide o caso em que não há nada genuíno pra enviar.

## Preço dos itens: `preco` (unitário) vs. `subtotal` (líquido da linha)

Resolvida a pendência que existia aqui (`preco` derivado de
`VALTOTLIQUIDO / QTDPRODUTO`, sem fonte unitária confirmada): existe uma
coluna de preço unitário de verdade em `ESTOQUE_ANALITICO` —
`VALUNITBRUTO`, confirmada contra o catálogo do DB2 e contra produção
(carga `1_22142248`). `_preco_item` (`cargas_fusion/service.py`) usa essa
coluna pra `preco`; `subtotal` continua vindo de `VALTOTLIQUIDO`, como
antes.

**Os dois vêm de bases diferentes — bruto vs. líquido — de propósito.**
`VALUNITBRUTO` é o preço de catálogo (antes do desconto da venda);
`VALTOTLIQUIDO` é o valor líquido de fato cobrado na linha. Confirmado em
produção que a diferença é sistemática (desconto de ~10% em toda a
amostra testada, não ruído) — `preco × qtd` não bater com `subtotal`
quando há desconto é esperado, do mesmo jeito que numa nota fiscal
comum. Fallback pro cálculo antigo (`VALTOTLIQUIDO / QTDPRODUTO`) quando
`VALUNITBRUTO` vem `NULL`/zero — confirmado que isso acontece numa fração
pequena das linhas (~0.45% de uma amostra de 10.7M linhas de
`ESTOQUE_ANALITICO`, mesma taxa de ausência de `VALTOTLIQUIDO`).

## `obs` de `saveEntregaServico` — observação do pedido, não da carga

O campo "Observação" que o Fusion mostra na tela de entrega (pedido),
diferente do "obs" da carga (`saveCarga`, já populado por
`RETIRADA_PRODUTOS.OBSERVACAO`), ficava sempre vazio — `entregas_servico`
nunca mandava nada parecido. Testado isoladamente contra produção
(pedido descartável, filial e cliente de teste): mandando `"obs"` e
`"observacao"` juntos num mesmo item, só `"obs"` apareceu na tela —
`"observacao"` não tem efeito nenhum (chave ignorada, a chamada não
rejeita chaves desconhecidas).

Fonte confirmada contra o catálogo do DB2: `ORCAMENTO.OBSERVACAO` (a nota
digitada no CISS na hora da venda, no nível do pedido/orçamento, não da
carga) — `get_itens_carga`/`get_itens_pre_carga` ganharam um
`LEFT JOIN ORCAMENTO ORC ON ORC.IDORCAMENTO = OPN.IDORCAMENTO` (mesmo
`IDORCAMENTO` que já resolviam via `ORCAMENTO_PRE_NOTA`), expondo
`ORCAMENTO_OBSERVACAO`; `_montar_payload` manda isso como `"obs"` de cada
item de `entregas_servico`. Pedido sem observação cadastrada manda `""`,
nunca falta o campo.

## NF/cliente/valor de um pedido sem orçamento — `PRODUTO_RETIRADO_NOTAS` nunca tem linha pra esse caso

Achado em produção, reportado pelo usuário como "carga incoerente entre o
ERP e o sistema" (carga `1_22263328`, pré-nota `22260586`): a entrega sem
`IDORCAMENTO` aparecia na tela como `"Pré-nota 22260586 · sem orçamento ·
Cliente não identificado · R$ 0,00"`, mas a nota fiscal (167089,
"PREFEITURA MUNICIPAL DE TRIUNFO", R$ 2.387,28) existia de verdade e
aparecia normalmente na tela do próprio ERP (CISS).

Causa: a cadeia de `JOIN` que resolve NF/cliente/valor em
`get_itens_carga` (`N`/`NES`/`EA`) é toda ancorada em
`PRODUTO_RETIRADO_NOTAS` (`PRN.IDPLANILHANOTA`/`PRN.IDEMPRESANOTA`/
`PRN.NUMSEQUENCIANOTA`) — e `PRN` **nunca tem linha nenhuma** pra um
pedido sem orçamento, confirmado contra uma amostra completa desde o
corte de integração: 32276 de 32276 pré-notas sem orçamento têm zero
linhas em `PRODUTO_RETIRADO_NOTAS`. Sem `PRN`, `N`/`NES`/`EA` saem `NULL`
sempre — não é que a NF não exista, é que o caminho de junção usado pra
achar ela não se aplica a esse caso.

A NF de verdade mora em outro lugar pra esse caso específico: `NOTAS`/
`NOTAS_ENTRADA_SAIDA`/`ESTOQUE_ANALITICO` têm uma linha com
`IDPLANILHA = PR.IDPLANILHADOCORI` **direto** (não via `PRN`) —
`ESTOQUE_ANALITICO` inclusive com `NUMSEQUENCIA = PR.NUMSEQUENCIA`
direto, sem indireção nenhuma. `get_itens_carga` ganhou um segundo grupo
de `LEFT JOIN` (`N2`/`NES2`/`EA2`) por esse caminho direto, usado via
`COALESCE` só quando o caminho via `PRN` não achou nada.

**O guard que importa**: um pedido *com* orçamento também tem uma linha
em `NOTAS` por esse mesmo join direto (`NOTAS.IDPLANILHA` igualando a
pré-nota) — mas é um registro interno de PDV (`SERIENOTA = 'PDV'`,
`NUMNOTA` igual ao próprio `IDPLANILHA`, não uma NF de verdade). Sem
filtrar `N2.SERIENOTA <> 'PDV'`, o fallback substituiria a NF real (já
resolvida certo pelo caminho via `PRN`) por esse registro interno errado
pra todo pedido *com* orçamento — por isso o fallback só contribui
quando o caminho primário (`PRN`) não achou nada pra começo de conversa.
