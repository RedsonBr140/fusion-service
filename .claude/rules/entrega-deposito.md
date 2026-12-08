---
paths:
  - "cargas_fusion/entrega_deposito.py"
  - "integrations/entrega_deposito.py"
  - "integrations/movimento_entrega.py"
  - "integrations/ciss_escrita.py"
  - "integrations/sql/**"
  - "docs/entrega-deposito*"
  - "docs/fusion-roteirizar.md"
  - "cargas_fusion/service.py"
  - "frontend/src/tools/cargas_fusion/EntregaDepositoSection.tsx"
  - "frontend/src/tools/cargas_fusion/MovimentoEntregaDialog.tsx"
---

# Entrega Depósito (geração de pré-carga no CISS)

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

## Geração de pré-carga no CISS: aba Entrega Depósito

Decisão do negócio (2026-12-02, pedido explícito do usuário, ciente de que
é escrita nas tabelas do ERP): cópia 1:1 da aba **Entrega Depósito** do
CISSPoder, só a parte de pré-carga — filtros, pesquisa de documentos,
produtos com saldo, e a gravação. A carga de verdade continua sendo
fechada no CISS ("Fechamento de Carga"). Spec completa, fontes e SQL
capturado em `docs/entrega-deposito-precarga.md` e
`docs/entrega-deposito-sql/`.

- **SQL da tela, não reescrito.** `integrations/sql/entrega_deposito_*.sql`
  são os DataWindows `d_carga_pesquisa`/`d_carga_produtos` de
  `logistica.pbd`, decifrados (AES-256-CBC do `pbdwe.dll`, ver a spec) e
  conferidos contra o package cache do DB2. `integrations/entrega_deposito.py`
  só troca os slots `N=N` por filtro parametrizado — mexer no texto dos
  `.sql` é divergir da tela.
- **Gravação** (`CissEscritaClient.gravar_pre_cargas`): a sequência exata
  da tela — trava `CONFIG_CONTADOR` (`CTDPRECARGA`; id = valor lido, grava
  +N), `PRE_CARGA`, e por item `PRE_CARGA_PROD` →
  `PRECARGA_LOGISTICA_MOVIMENTO` → `HISTORICO_LOGISTICA_MOVIMENTO`
  (`'PRC'`, `NUMSEQUENCIA` = MAX+1 por `IDMOVLOGISTICA`, crescendo no lote).
  Allow-list ganhou `DBA.CONFIG_CONTADOR`, `DBA.PRE_CARGA`,
  `DBA.PRE_CARGA_PROD`, `DBA.PRECARGA_LOGISTICA_MOVIMENTO`,
  `DBA.HISTORICO_LOGISTICA_MOVIMENTO`. **Todas as pré-cargas de uma geração
  numa transação só**, com releitura do saldo (o próprio `d_carga_produtos`)
  e das recusas da tela (já entregue, `FLAGENTREGABLOQUEADA` — que vem da
  `PRODUTO_RETIRAR_SALDOS_VIEW`, não de `PRODUTO_RETIRAR` —, sem movimento
  logístico) dentro dela. Leituras na transação passam por
  `validate_readonly_query` (`_transacao`).
- `IDUSUARIO` = quem está logado nesta ferramenta (`ciss_code`, que é o
  `USUARIO.IDUSUARIO`). `PRE_CARGA.IDEMPRESA` = empresa de estoque dos itens
  (`IDEMPRESABAIXAEST`); uma geração não mistura empresas de estoque.
  `DESCRLABEL` do contador não é regravado (base não Unicode, `É`).
  Data/hora = `CURRENT TIMESTAMP` do servidor (a tela usa o relógio do PC).
- `IDMOVLOGISTICA`: pedido via `ORCAMENTO_PRE_NOTA` →
  `PRENOTA_LOGISTICA_MOVIMENTO` (sequência = `NUMSEQUENCIAORIGEM`); nota via
  `NOTA_LOGISTICA_MOVIMENTO`. Conferido contra pré-carga real feita na tela
  (797883, 4 de 4 itens).
- **Não implementado** da tela: regras configuráveis de bloqueio
  (crediário, WMS, entrega parcial etc.) e o modo com separação (nenhum
  ponto de retirada usa — todos `FLAGGERASEPARACAO='F'`).
- **Tela = cópia do layout do CISSPoder** (pedido do usuário: ninguém
  reaprende nada): mesmas abas (as outras desabilitadas), grupo de filtros,
  grade de documentos, "Liberados"/"Outros Itens" (`d_carga_produtos_outros`),
  setas → ⇒ ← ⇐, "Produtos selecionados", botões do rodapé desabilitados.
  **Cada "Gravar" (barra ou Ctrl+S) = uma pré-carga** com todos os
  "Produtos selecionados" (podem vir de vários documentos), como o
  `of_grava_precarga`. "Documento" procura o número em nota/cupom,
  condicional e pedido ao mesmo tempo (slots 3/4/5 + `iddocumento`, do
  package cache). "Canal de Venda" = `ORCAMENTO.TIPOMOVIMENTO`
  (`TIPO_MOVIMENTO_VENDA`, dropdown `d_drop_down_tipomov`).
- **Fusion**: o "Enviar ao Fusion" lista **só pré-cargas gravadas por esta
  tela** (`entrega_deposito_lote_precarga` sem lote, últimos 30 dias —
  decisão do usuário: as feitas no CISSPoder não entram), mas o estado vem
  **ao vivo do CISS** (`CissClient.get_pre_cargas_sem_carga` por id: ainda
  existe, sem item com `IDPLANILHARETIRADA`, local com integração Fusion) —
  pré-carga pode ser apagada ou alterada no CISSPoder. Saem também as
  `ENVIADA` na fila e as marcadas **"Não aplicável"** (gravada aqui mas não
  vai ao Fusion: `nao_aplicavel_em`/`_por`, só sqlite, nada muda no CISS,
  dá pra devolver ao envio; continua fora do envio automático solto). No envio cada escolhida é
  reconferida no CISS (`_pre_cargas_para_lote`), e a descrição gravada no
  lote é a do CISS. Pré-carga apagada depois de entrar num lote vira aviso
  bloqueante no reenvio. As escolhidas formam um **lote** (`entrega_deposito_lote`) que vai como
  **uma carga só** (`saveCarga`, `PCL_{empresa}_{lote}`), pedidos com o
  código de pré-carga de sempre (`{orc}_PC{id}`), motorista/veículo
  escolhidos no envio. O lote só é criado depois de passar sem aviso
  bloqueante. Cada
  pré-carga do lote fica `ENVIADA` em `cargas_fusion_precarga_fila`, então
  a carga formada depois no CISS não reenvia os pedidos. Pré-carga de lote
  **nunca** entra no envio automático solto (`auto_envio` pula
  `pre_cargas_em_lote`, que inclui as ainda sem lote). As rotas do lote não passam por
  `requer_envio_em_carga`: ir como carga é o objetivo deste fluxo.
- **"Mostrar Pré-cargas e Cargas"** (checkbox nos filtros, e repetido no
  diálogo de envio; decisão do usuário, 2026-12-04): o envio lista também
  cargas já formadas no CISS (últimos 7 dias, mesmo recorte de
  `GET /api/cargas`, fora de qualquer lote — `listar_cargas_disponiveis`),
  e elas entram no **mesmo** `saveCarga` `PCL_...` das pré-cargas
  (`entrega_deposito_lote_carga`). Pedidos da carga usam o código da carga
  avulsa (`{orc}_{id_planilha}`, via `montar_payload_carga`); pedido que já
  foi como pré-carga — enviada, ou deste mesmo lote — fica de fora. Uma
  empresa por lote, valendo pras duas. No sucesso a carga fica `ENVIADA`
  em `cargas_fusion_fila` com `integrada_manualmente=1`: no Fusion ela não
  existe com o próprio código, então o "Cancelar no Fusion" da carga
  avulsa não se aplica (cancelar seria o `PCL_...`). Lote com falha não
  trava o envio avulso da mesma carga na outra tela — reenviar o lote
  depois bloqueia ("já foi enviada por outro caminho").
- **Roteirização automática depois do envio do lote** (decisão do usuário,
  2026-12-04): só carga roteirizada aparece no app do motorista. Logo depois
  do `saveCarga` do lote dar certo, `roteirizar_lote` chama
  `atualizaSeqRomaneio(id_romaneio)` com o `t10_id` que vem no sucesso do
  `saveCarga` (`"0,<t10_id>"`, `romaneio_do_save_carga`). O servidor do
  Fusion roteiriza sozinho, como "Roteirizar" → "Gravar" da tela 3.1: marca
  `t10_sn_planejada = S` e calcula km, tempo e previsões; a carga aparece no
  app do motorista (confirmado no celular do motorista de teste). A ordem das
  entregas é a que o Fusion escolhe. Testado em produção com o romaneio de
  teste 843151, ver `docs/fusion-roteirizar.md`. A doc promete `"OK -
  Romaneio em resequenciamento"`, mas a resposta real é o payload de uma
  pendência `T10_ROMANEIO_ROTEIRIZADO` (formato do `getIntErp`). Ela
  provavelmente entra também na fila do `getIntErp`, e o rastreio grava o
  romaneio em `CARGAS_FUSION_TRACK`, o que é esperado. Falha na
  roteirização **não** refalha o envio: o lote fica `ENVIADO` com
  `roteirizacao_erro`, e a tela tem "Roteirizar" (`POST
  /api/entrega-deposito/lotes/<id>/roteirizar`).
- **Todo `saveCarga` roteiriza, venha de onde vier** (decisão do usuário,
  2026-12-08): carga avulsa (`service.processar_envio`) e pré-carga
  (`service.processar_envio_pre_carga`) também chamam
  `service.roteirizar_apos_save_carga` logo depois de marcar enviada; o
  núcleo (`romaneio_do_save_carga`, `roteirizacao_ok`,
  `roteirizar_romaneio`) vive em `service.py` e `roteirizar_lote` só
  acrescenta a persistência do lote. Nessas duas telas a falha volta só na
  resposta (`roteirizacao`) e no log, sem coluna nem botão de repetir: a
  tela manda roteirizar na 3.1. Pré-carga "solta" não chama `saveCarga`,
  então não tem romaneio pra roteirizar. Qualquer `saveCarga` novo precisa
  chamar `roteirizar_apos_save_carga` também.

### Botão "Movimento de Entrega" (só leitura)

Cópia do botão do CISSPoder (`cb_movimentoentrega` →
`n_regras_logistica.of_imprimirrelatoriologistica`): abre o relatório
composto `d_historico_nota_logistica_avancada` ("Movimento de Entrega
Avançado", `gerador_relatorios.pbd`) para a **linha atual** da grade de
documentos (a última clicada). Seis DataWindows decifrados sem alteração em
`integrations/sql/movimento_entrega_*.sql`, argumentos `:ra_*` recolocados na
ordem do `.dwo` e trocados por `CAST(? AS ...)` (`integrations/movimento_entrega.py`).
**Conferido**: situação e pendentes, com os argumentos de uma execução real
capturada no package cache, batem caractere por caractere com o que o
CISSPoder rodou; as seis seções, parametrizadas, devolvem o mesmo que a
versão literal (pedido e nota). Argumentos: pedido = `IDORCAMENTO`, `'PDV'`,
caixa 0, data `1900-01-01` (literais do PowerScript; capturas sempre assim);
nota/cupom = número/série/caixa/data de `NOTAS` pela planilha. Condicional
recusa (o relatório não tem caminho pra isso; nenhuma pré-carga de
condicional em 180 dias). `'Não Informado'`/`'Pré-Carga'` são literais do
SQL e voltam com U+FFFD (base não Unicode) — `corrigir_literais`.
Personalização via gerador de relatórios (`ll_idrelatoriomovimentoentrega`)
não é seguida: as capturas mostram o padrão.
