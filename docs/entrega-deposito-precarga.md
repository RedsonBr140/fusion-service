# Entrega Depósito (CISSPoder) — geração de pré-carga

Engenharia reversa da aba **Entrega Depósito** da tela "Logística de Entrega de
Mercadoria" do CISSPoder, só o caminho de **pré-carga**. Objetivo: reproduzir
1:1 no fusion-service (filtros + gravação), escrevendo direto nas tabelas do
ERP (decisão do usuário, 2026-12-02).

Cada afirmação está marcada com a fonte:

- **[PBD]** — `C:\Program Files (x86)\CISS\logistica.pbd` (PowerBuilder 2022,
  build 22.2.0.3356). Container extraído por `ENT*`/`DAT*`; código é P-code
  compilado, então dele saem nomes de função, variáveis e literais na ordem do
  pool, não o fluxo de controle.
- **[CACHE]** — SQL que o CISSPoder de fato executou, lido do package cache do
  DB2 (`MON_GET_PKG_CACHE_STMT`, somente leitura) em 2026-12-02 com a tela em
  uso. É o texto real, com os filtros aplicados.
- **[DADOS]** — consultas de leitura sobre as 1262 pré-cargas manuais
  (`FLAGAUTOMATICO='F'`) gravadas desde 2026-11-01.
- **[AGENT]** — código Java decompilado do CISS Agent 2.6.6
  (`ReverseEngineering/ciss-agent-patches`, módulos `precarga`,
  `precarga-automatica`, `fusion`): reimplementação do próprio fornecedor da
  mesma gravação, em SQL legível.

- **[DW]** — SQL base dos DataWindows, decifrado do PBD. Vem como
  `cloud;<base64 de um timestamp>;<base64 do texto cifrado>`: AES-256-CBC, chave
  fixa de 32 bytes no `pbdwe.dll` (construtor de
  `DesktopCloudApp::Runtime::CCrypter`, `0x1153d630`), IV = o timestamp do
  primeiro campo completado com `'0'` até 16 bytes, padding PKCS7. Os 278
  DataWindows de `logistica.pbd` decifram sem erro. Os relevantes estão em
  `docs/entrega-deposito-sql/dw/`. Os parâmetros de retrieval (`:arg`) não
  aparecem no texto decifrado: ficam em branco (`IDPLANILHA = `).

**[DW] × [CACHE] batem.** Normalizando espaços e comentários, a pesquisa que
roda no OK do grupo de filtros é `d_carga_pesquisa` palavra por palavra (96,5%
de similaridade; toda diferença é o slot `1=1` trocado pelo filtro base e
comentários `--` removidos). A grade de produtos é `d_carga_produtos` (98,7%;
diferenças = argumentos de retrieval `empresa`, `pré-nota`, tipo `'N'` e o slot
`4=4` trocado por `IDLOCALRETIRADA IN (...)`). Ou seja, o PowerScript só
substitui slots `N=N` por fragmentos e passa argumentos; o SQL é o do DW.

## Objetos

| Objeto | Papel |
|---|---|
| `w_logistica` | janela; abas Entrega Pacote, **Entrega Depósito**, Conferência de Carregamento, Fechamento de Carga, Manutenção de Carga |
| `uo_preparacao_carga` | a aba Entrega Depósito: filtros (`of_pesquisa`), grade de documentos, grade de produtos, `of_grava_precarga` |
| `uo_movimentacao_logistica` | pesquisa de documentos compartilhada (região, frete, vendedor, reservados, pedido cópia) |
| `d_carga_pesquisa` / `d_carga_pesquisa_separacao` / `_pendentes` | DataWindow da grade de documentos (local com ou sem separação) |
| `d_carga_produtos` / `d_carga_produtos_separacao` | grade de produtos do documento |
| `d_carga_grava_pre_carga` / `d_carga_grava_pre_carga_prod` | DataWindows de gravação (`PRE_CARGA` / `PRE_CARGA_PROD`) |
| `w_descricao_pre_carga` | popup que pede a descrição (e motorista/veículo, ver abaixo) |

## 1. Pesquisa de documentos (filtros)

Template: `docs/entrega-deposito-sql/dw/d_carga_pesquisa.sql` [DW] (slots
`0`–`8`); local que gera separação usa `d_carga_pesquisa_separacao` (slots
`0,1,2,6,7,8`); as variantes `_pendentes` só têm o slot `1`. Exemplo
executado, com filtros: `docs/entrega-deposito-sql/pesquisa_documentos.sql`
[CACHE]. Estrutura:

```
SELECT DISTINCT ... FROM (
  SELECT ... SUM(QTDSALDO) AS TOTSALDO, SUM(QTDPRECARGA) AS QTDPRECARGA, ... FROM (
      <ramo NOTA/CUPOM>   FROM PRODUTO_RETIRAR_SALDOS_VIEW PR + NOTAS/NOTAS_ENTRADA_SAIDA ...
                          WHERE <base> AND 3=3 AND 0=0 AND 6=6 AND 8=8
      UNION ALL
      <ramo CONDICIONAL>  FROM PRODUTO_RETIRAR_SALDOS_VIEW PR + CONDICIONAL ...
                          WHERE PR.QTDSALDO > 0 AND <base> AND 4=4 AND 0=0 AND 6=6
      UNION ALL
      <ramo PEDIDO DE VENDA (PDV)> FROM PRODUTO_RETIRAR PR + ORCAMENTO_PRE_NOTA + ORCAMENTO ...
                          WHERE PR.FLAGENTREGUE='F' AND <base> AND 5=5 AND 0=0 AND 6=6 AND 7=7 AND 8=8
                          (saldo = PR.QTDPRODUTO - SUM(PRODUTO_RETIRADO.QTDPRODUTO), só > 0)
  ) GROUP BY ...
) AS TUDO
WHERE (TOTSALDO - QTDPRECARGA) > 0 AND 2=2 ORDER BY IDDOCUMENTO
```

`QTDPRECARGA` em todos os ramos = soma de `PRE_CARGA_PROD.QTDPRODUTO` do item
com `IDPLANILHARETIRADA IS NULL` (pré-carga ainda não virou carga).

**`<base>`** (sempre presente) [PBD literais + CACHE]:

```
PR.idempresabaixaest in (<empresas de estoque>)
and COALESCE(OPN.IDEMPRESA,PR.IDEMPRESA) in (<empresas de venda/origem>)
and <período>
and PR.idlocalretirada in (<pontos de retirada>)      -- obrigatório: "Favor informar o ponto de retirada para a pesquisa!"
[and PR.idseparar > 0]                                -- locais que geram separação
```

`<período>` conforme `tipo_busca`:
- emissão: `PR.dtmovimento <= today() and PR.dtmovimento between Date('i') and Date('f')`
- previsão de entrega: `PR.dtpreventrega between 'i 00:00:00' and 'f ...'` ou
  `between dba.dtini('i') and dba.dtfim('f')`

**Slots `N=N`** — trocados pelo fragmento quando o filtro está preenchido;
mapeamento pelo ramo onde cada slot aparece no [CACHE] + ordem dos literais no
[PBD]:

| Slot | Onde | Filtro | Fragmento |
|---|---|---|---|
| `2=2` | externo (`TUDO`) | tipo de doc., cliente, nº doc./caixa, região, bairro, endereço, lista de presente, CEP, cidade | `tipodocumento = 'X'`, `idclifor = n`, `iddocumento = n`, `idcaixa = n`, `IDREGIAO IN(...)`/`= n`, `Upper(bairro) like ('%x%')`, `Upper(endereco) like ('%x%')`, `idlistapresente in (...)`, `TUDO.IDCEP between a and b`, `TUDO.IDCIDADE IN(...)` |
| `3=3` | ramo nota | número da nota/cupom | `(( PR.NUMCUPOMFISCAL = n AND LEFT(PR.SERIENOTA,1) = 'E' ) OR ( PR.NUMNOTA = n AND LEFT(PR.SERIENOTA,1) <> 'E' ))` |
| `4=4` | ramo condicional | nº condicional | `CONDICIONAL.IDCONDICIONAL = n` |
| `5=5` | ramo pedido | nº pedido | `ORCAMENTO.IDORCAMENTO = n` |
| `6=6` | todos | produto / perfil | `(PR.IDSUBPRODUTO IN (...))`, `PRODUTO_GRADE.IDPERFIL = n` |
| `7=7` | ramo pedido | tipo de movimento | `ORCAMENTO.TIPOMOVIMENTO = n` |
| `0=0` | todos | manifesto | `EXISTS (SELECT 1 FROM PRODUTO_RETIRAR_MANIFESTO ...)` |
| `8=8` | nota, pedido | forma de pagamento | `of_filtro_forma_pagamento` (crediário: `FORMA_PAGREC TIPOCONDICAOPGTO='L' AND FLAGCREDIARIO='T'`) |

Filtros de `uo_movimentacao_logistica` [PBD]: "Somente reservados"
(`AND( RESERVA.QTDPRODUTO > 0)`), "Exibir Pedido Cópia" (sem ele:
`and flagpedidocopia ='F'`), "Possui Frete" Todos/Sim/Não (`valfrete > 0` /
`= 0`), vendedor (`EA.IDVENDEDOR` / `OP.IDVENDEDOR`), região, canal de venda,
"Pend. Movimentações".

Locais que geram e que não geram separação não podem ser pesquisados juntos
("Não pode haver locais de retirada que geram e não geram separação na pesquisa
ao mesmo tempo") — a tela troca o DataWindow (`d_carga_pesquisa` vs.
`d_carga_pesquisa_separacao`).

Grade de documentos (colunas visíveis do [CACHE]): documento, empresa, data,
cliente/endereço/bairro/cidade, série, região, tipo de doc., peso a retirar
(`SUM((QTDSALDO - QTDPRECARGA) * PESOBRUTO)`), status do manifesto,
transportadora, entrega programada, atraso (`CONFIG_CONTROLE_ENTREGA.TEMPOCONSIDERAATRASO`).

## 2. Produtos do documento (quantidade disponível)

Texto completo: `docs/entrega-deposito-sql/produtos_documento.sql` [CACHE].
Por item de `PRODUTO_RETIRAR` (+ `PRODUTO_SEPARACAO_SALDO`, `LOCAL_RETIRADA`):

```
QTDSALDOENTREGAR =
  CASE WHEN PSS.SALDOSEPARAR = 0 THEN PSS.SALDORETIRAR
       WHEN SERIENOTA = 'PDV'   THEN PSS.SALDOSEPARAR + PSS.SALDORETIRAR
       ELSE PSS.SALDORETIRAR END
QTDSALDODISP = QTDPRODUTO (sugerida) = QTDSALDOENTREGAR - QTDPRECARGA   -- só se > 0
```

Filtro final: `idlocalretirada in (...) and (FLAGPERMITEPRECARGASEMSEPARA = 'T')
AND (QTDSALDOENTREGAR - QTDPRECARGA) > 0` (há um segundo ramo `UNION ALL` para
locais sem separação, com `QTDSALDO - QTDPRECARGA`).

Mesma regra de saldo, escrita pelo fornecedor em SQL legível [AGENT,
`PreCargaAutomaticaLogisticaSql`]:

```
saldo = CASE WHEN LR.FLAGGERASEPARACAO='T'
             THEN PRODUTO_SEPARACAO_SALDO.SALDORETIRAR       (por IDEMPRESABAIXAEST, produto, NUMSEQUENCIAORIGEM, local, IDSEPARAR)
             ELSE PR.QTDPRODUTO - SUM(PRODUTO_RETIRADO.QTDPRODUTO) END
disponível = saldo - SUM(PRE_CARGA_PROD.QTDPRODUTO WHERE IDPLANILHARETIRADA IS NULL)
+ exclui item com DEVOLUCAO_PRE_CARGA_PROD.IDPRECARGADEVOLUCAO preenchido
+ exclui pedido com CHKPOINT 'ALTERAÇÃO_TIPO_ENTREGA'||empresa||orcamento
+ venda futura: só com nota antecipada emitida (ORCAMENTO_PROD_NOTA_ANTECIPADA)
```

## 3. Validações antes de gravar [PBD, mensagens]

Bloqueiam a gravação:
- nenhum produto selecionado / "Nenhuma quantidade informada!" / item
  selecionado com quantidade 0 → "Gravação abortada!";
- "Quantidade digitada é superior a quantidade disponível!" / "A Quantidade
  informada + Quantidade Entregue + Cancelamento Entrega + Devolução com Haver +
  Pré-Carga é maior que a Quantidade Vendida.";
- quantidade fora da embalagem de venda (`PRODUTO_GRADE.VALMULTIVENDAS`,
  `PRODUTO_GRADE_CODBARCX.QTDMULTIPLA`);
- `FLAGENTREGABLOQUEADA` — "valores financeiros pendentes";
- produto aguardando liberação no crediário
  (`DOCUMENTO_ANALISE_LOGISTICA` com `STATUS='A'`);
- produtos em processo de cancelamento/devolução;
- WMS FullSoft: itens em processamento/separados (`EMPRESA.FLAGUTILIZAWMSFULLSOFT`,
  `WMS.TB_WMS_*`);
- local que gera separação sem `FLAGPERMITEPRECARGASEMSEPARA='T'`
  (`of_permite_precarga_sem_separacao`; PDV tratado à parte);
- "Não é possível alterar pedidos roteirizados pela Fusion"
  (`uf_valida_status_fusion`);
- "Não é possível agrupar pedidos de venda com tipos de vendas diferentes" /
  COIs diferentes;
- bloqueio de entrega parcial (configurável por documento/empresa);
- data retroativa (`CONFIG_CONTROLE_ENTREGA.DTBLOQUEIOENTREGA`);
- capacidade do veículo ("Carga acima da capacidade do veículo").

## 4. Gravação (`of_grava_precarga`)

Sequência pelos literais [PBD] e confirmada nas linhas gravadas [DADOS].
**Capturada literalmente [CACHE]** com a tela gravando as pré-cargas
797877–797880 (dois usuários, empresas 2 e 11) em 2026-12-02:
`docs/entrega-deposito-sql/gravacao_capturada.sql`. Ordem exata numa gravação
(~170 ms):

1. `SELECT count(*) FROM DBA.config_contador WHERE descrcontador='CTDPRECARGA'`
2. `update dba.config_contador SET descrcontador='CTDPRECARGA' WHERE descrcontador='CTDPRECARGA'` (trava a linha)
3. `SELECT descrcontador, idcontador FROM config_contador WHERE descrcontador='CTDPRECARGA'` → `n`
4. `update config_contador set idcontador=<n+1>, DescrLabel='CONTADOR DE PRÉ-CARGA' where descrcontador='CTDPRECARGA'`
5. por item: `SELECT MAX(NUMSEQUENCIA) FROM HISTORICO_LOGISTICA_MOVIMENTO WHERE IDMOVLOGISTICA=<id>`
6. `INSERT INTO pre_carga (IDPRECARGA, DESCRPRECARGA, IDEMPRESA, IDUSUARIO, DTMOVIMENTO, FLAGCONFERIDA, DTALTERACAO)` — `DTMOVIMENTO`/`DTALTERACAO` literais do relógio do cliente, ~3–6 ms de diferença
7. por item: `INSERT INTO DBA.PRE_CARGA_PROD (IDPRECARGA, IDPRODUTO, IDSUBPRODUTO, QTDPRODUTO, IDPLANILHAVENDA, NUMSEQUENCIAVENDA, IDPONTORETIRADA, IDEMPRESAVENDA, IDEMPRESABAIXAEST, ORDEMLANCAMENTO)`
8. por item: `INSERT INTO PRECARGA_LOGISTICA_MOVIMENTO (idprecarga, idempresavenda, idplanilhavenda, numsequenciavenda, idproduto, idsubproduto, idmovlogistica)`
9. por item: `INSERT INTO DBA.HISTORICO_LOGISTICA_MOVIMENTO (IDMOVLOGISTICA, NUMSEQUENCIA, IDEMPRESA, IDDOCUMENTO, ORIGEMMOVIMENTO, IDPRODUTO, IDSUBPRODUTO, NUMSEQUENCIAPROD, QUANTIDADE, DTMOVIMENTO, NUMSEQUENCIAORIGEM)` com `DTMOVIMENTO` = o mesmo literal do `pre_carga`
10. releitura do histórico (a checagem "Não gravou o historico")

Os detalhes de cada passo:

1. Trava de sessão (`n_checkpoint_logistica` → `DBA.CHKPOINT`) e trava suave
   dos itens (`of_alteraflagexportado`: `PRODUTO_RETIRAR.FLAGEXPORTADO` /
   `IDUSUARIOEXPORTACAO` enquanto a tela trabalha; volta a `'F'` ao final —
   [DADOS]: 3 de 59826 itens dos últimos 30 dias com `'T'`, todos em uso
   no momento).
2. Popup `w_descricao_pre_carga`: descrição (`DESCRPRECARGA`, até 30) e,
   opcionalmente, motorista/veículo ("Motorista/Veículo Pré-Carga", "Favor
   Informar o Motorista!"). [DADOS]: 0 de 1301 pré-cargas manuais de novembro
   têm `IDTRANSPORTADOR`/`IDVEICULO` — a etapa existe mas não é usada aqui.
3. Para cada produto selecionado com quantidade > 0, linha em
   `dw_pre_carga_prod`.
4. Número: contador `CTDPRECARGA` em `CONFIG_CONTADOR` (`of_add_contador`).
   Padrão do CISSPoder [CACHE, mesmo padrão em outros contadores]:
   `UPDATE config_contador SET descrcontador=X WHERE descrcontador=X` (trava a
   linha) → `SELECT idcontador` → `UPDATE config_contador SET idcontador=<n+1>,
   DescrLabel='Contador de Pré-Carga' WHERE descrcontador=X`; usa `<n>`.
   `IDCONTADOR` guarda o **próximo** número ([DADOS]: 797877 = MAX(IDPRECARGA)+1).
   O PB não atualiza `DTALTERACAO` (parado em 2026-10-13); o agent atualiza.
5. `INSERT PRE_CARGA` [DADOS, valores de pré-cargas reais]:

   | Coluna | Valor |
   |---|---|
   | `IDPRECARGA` | contador |
   | `DESCRPRECARGA` | texto do popup (≤ 30) |
   | `IDEMPRESA` | empresa logada = `IDEMPRESABAIXAEST` dos itens (1250 de 1263; não a empresa da venda) |
   | `DTMOVIMENTO` | agora (relógio do cliente) |
   | `DTALTERACAO` | agora (+~4 ms) |
   | `IDUSUARIO` | usuário logado |
   | `FLAGCONFERIDA` | `'F'` |
   | `IDUSUARIOCONFERENTE` | conferente, se houver |
   | `IDTRANSPORTADOR`/`IDVEICULO` | popup (nulos na prática) |
   | `TIPOEMBALAGEMGRAVADA`, `FLAGTRANSFERENCIA`, `FLAGSEPARADO`, `FLAGCONTROLE`, `FLAGAUTOMATICO`, `IDSTATUS` | defaults da tabela: `'E'`, `'F'`, `'F'`, `'F'`, `'F'`, `0` |

6. `INSERT PRE_CARGA_PROD`, um por item:

   | Coluna | Valor |
   |---|---|
   | `IDPRECARGA` | idem |
   | `IDEMPRESAVENDA`, `IDPLANILHAVENDA` | `PRODUTO_RETIRAR.IDEMPRESA`, `.IDPLANILHA` (pré-nota) |
   | `IDPRODUTO`, `IDSUBPRODUTO` | do item |
   | `NUMSEQUENCIAVENDA` | `PRODUTO_RETIRAR.NUMSEQUENCIA` |
   | `IDPONTORETIRADA` | `PRODUTO_RETIRAR.IDLOCALRETIRADA` |
   | `IDEMPRESABAIXAEST` | `PRODUTO_RETIRAR.IDEMPRESABAIXAEST` |
   | `QTDPRODUTO` | quantidade escolhida (≤ disponível) |
   | `ORDEMLANCAMENTO` | `1` na criação (2/3 quando itens são acrescentados depois — 34 de 2875) |
   | demais | defaults/nulos (`SITCONFERENCIA='N'`, `QTDCONFERENCIA=0`, `QTDPRODUTOORIGINAL=0`) |

7. `INSERT PRECARGA_LOGISTICA_MOVIMENTO` por item (`of_precarga_logistica_movimento`):
   `(IDPRECARGA, IDEMPRESAVENDA, IDPLANILHAVENDA, NUMSEQUENCIAVENDA, IDPRODUTO,
   IDSUBPRODUTO, IDMOVLOGISTICA)`. `IDMOVLOGISTICA` vem de
   `PRENOTA_LOGISTICA_MOVIMENTO` (por empresa + `IDORCAMENTO` + produto +
   sequência; pedido de venda) ou `NOTA_LOGISTICA_MOVIMENTO` (nota). Um
   `IDMOVLOGISTICA` por pedido, compartilhado pelos itens. [DADOS]: 2873 de
   2873 itens têm a linha.
8. `INSERT HISTORICO_LOGISTICA_MOVIMENTO` por item (`of_precarga_historico_logistica`):

   | Coluna | Valor |
   |---|---|
   | `IDMOVLOGISTICA` | idem |
   | `NUMSEQUENCIA` | `MAX(NUMSEQUENCIA)+1` daquele `IDMOVLOGISTICA` [CACHE] (a `PRE` da venda ocupa 1..n) |
   | `IDRAMIFICACAO` | `1` (default) — o agent grava a empresa, a tela não |
   | `IDEMPRESA` | empresa da venda |
   | `IDDOCUMENTO` | `IDPRECARGA` |
   | `ORIGEMMOVIMENTO` | `'PRC'` |
   | `IDPRODUTO`, `IDSUBPRODUTO`, `NUMSEQUENCIAPROD` | do item (`NUMSEQUENCIAPROD` = `NUMSEQUENCIAVENDA`) |
   | `QUANTIDADE` | `QTDPRODUTO` |
   | `DTMOVIMENTO` | **o mesmo** `PRE_CARGA.DTMOVIMENTO` (2868 de 2868) |
   | `NUMSEQUENCIAORIGEM` | `NUMSEQUENCIAORIGEMML` (`ORCAMENTO_ROTEIRO_PROD.NUMSEQUENCIAORIGEM`, senão `PR.NUMSEQUENCIAORIGEM`) |
   | `IDUSUARIO` | **nulo** na tela (2868 de 2868) — o agent preenche |
   | `DTALTERACAO` | trigger `TR_DTICOM_89662` |

   Por que `IDRAMIFICACAO`/`IDUSUARIO` ficam no default: o DataWindow que
   grava o histórico, `d_historico_logistica_movimento_origem` [DW], só tem
   `IDMOVLOGISTICA, NUMSEQUENCIA, IDEMPRESA, IDDOCUMENTO, ORIGEMMOVIMENTO,
   IDPRODUTO, IDSUBPRODUTO, NUMSEQUENCIAPROD, QUANTIDADE, DTMOVIMENTO,
   NUMSEQUENCIAORIGEM` — as duas colunas nem existem nele. Do mesmo jeito,
   `d_carga_grava_pre_carga` [DW] só tem `idprecarga, descrprecarga,
   idtransportador, idempresa, idusuario, dtcarregamento, idveiculo,
   dtmovimento, flagconferida, dtalteracao, idusuarioconferente` (o resto do
   `PRE_CARGA` vem de default), e o popup lista motoristas por
   `CLIENTE_FORNECEDOR.TIPOCADASTRO = 'M'` (`d_motoristas`) e veículos por
   `VEICULO.FLAGINATIVO <> 'T'` (`d_carga_select_veiculo`).

   Depois do update a tela confere (`find` com `origemmovimento = 'PRC'`) e
   acusa "ERRO PRE-CARGA … Não gravou o historico". [DADOS]: 7 de 2875 itens
   sem histórico — falha rara do próprio CISS.
9. `of_update` + `COMMIT`; destrava `FLAGEXPORTADO`/`CHKPOINT`; opcionalmente
   imprime relatório/listagem cega.

**Não toca**: `PRODUTO_RETIRAR` (fora a trava suave), `RETIRADA_PRODUTOS`,
`PRODUTO_RETIRADO`, `PRODUTO_SEPARACAO_SALDO`, estoque. `ROTA_ENTREGAS` só com
o recurso de rotas (5 linhas na base inteira). A carga real só nasce depois, no
**Fechamento de Carga**, que preenche `PRE_CARGA_PROD.IDPLANILHARETIRADA`.

## 5. Formato real das pré-cargas manuais [DADOS]

1262 pré-cargas manuais (2026-11-01 → 2026-12-02): **1251 com um único
pedido**, 9 com dois, 2 com três. Ou seja, "uma pré-carga por pedido" já é o
uso corrente — o agrupamento em viagem hoje não está na pré-carga do CISS.

## 6. Referência do próprio fornecedor: romaneio Fusion → pré-carga CISS

O CISS Agent já tem esse fluxo (`ciss-agent-processor-fusion`,
`ProcessaRetornoService`, serviço `FSI`): lê `FUSIONT.FUSIONTRAK_INT_CARGA(_ENT)`
(alimentadas pelo `getIntErp` do integrador nativo), resolve cada entrega por
`T32_NUM_PED_CONF` (orçamento → `ORCAMENTO_PRE_NOTA`) ou NF (`NOTAS.NUMNOTA`) e
grava a pré-carga com as mesmas 4 tabelas acima. Diferenças em relação à tela:

- uma pré-carga por romaneio (ou por documento, se a configuração 363
  `GERAR_PRE_CARGA_POR_DOCUMENTO` = `'T'`);
- `PRE_CARGA.IDEMPRESA` = filial do romaneio (`FUSIONTRAK_INT_CARGA.T43_CODIGO_FILIAL_ERP`);
  `DESCRPRECARGA` = `"<cidade> <codigo romaneio>"` (truncado em 30, patch local)
  ou `"Aut. Ped. Venda <romaneio>"`; `FLAGAUTOMATICO='T'`; `IDUSUARIO=6`;
- saldo filtrado por `LOCAL_RETIRADA.FLAGUTILIZAINTEGRACAOFUSION='T'`;
- grava `CARGAS_GERADAS_ERP` no romaneio e marca `FLAGPROCESSADO='T'`.

Esse caminho depende das tabelas `FUSIONTRAK_INT_*`, paradas desde 2026-09-11
(o `getIntErp` hoje é consumido pelo rastreio deste serviço).

## Lacunas

- Fluxo de controle exato do P-code não foi decompilado (sem ferramenta para PB
  2022); a ordem acima vem da ordem dos literais + linhas gravadas. O SQL, sim:
  vem dos DWs decifrados, conferido contra o executado.
- Qual fragmento cai em qual slot vem de onde o slot aparece no template + ordem
  dos literais no P-code; o `1=1` está confirmado pelo [CACHE], os demais slots
  só serão confirmados capturando uma pesquisa com aquele filtro preenchido.
- Decidido: `PRE_CARGA.IDUSUARIO` = usuário logado no fusion-service
  (decisão do usuário, 2026-12-02), não um usuário fixo.
- Regras de bloqueio configuráveis (entrega parcial, data retroativa,
  crediário, WMS) — mensagens e tabelas identificadas; condição exata de cada
  uma não lida.
