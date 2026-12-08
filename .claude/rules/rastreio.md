---
paths:
  - "cargas_fusion/rastreio*.py"
  - "integrations/ciss_escrita.py"
  - "integrations/ciss.py"
  - "docs/ddl/**"
  - "frontend/src/tools/cargas_fusion/RastreioSection.tsx"
---

# Rastreio Fusion → CISS

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

## Rastreio Fusion → CISS: `getIntErp` → `DBA.CARGAS_FUSION_TRACK` → `setIntErp`

`cargas_fusion/rastreio.py`, ligado por `RASTREIO_INT_ERP_ATIVO`
(desligado por padrão, exige `REDIS_URL` pro lock) — **e mesmo ligado
só roda pelo botão "Executar ciclo agora"**. Rodar sozinho em agenda é
outra flag, `RASTREIO_INT_ERP_AUTOMATICO`, também desligada por padrão e
que exige a primeira (decisão do negócio, 2026-11-26: não escrever no
CISS automaticamente por enquanto). Confirmado com o
negócio que **nada mais consome `getIntErp`** — o integrador nativo
(`FUSIONT.FUSIONTRAK_INT_*`) parou em 2026-09-11, junto do corte de
integração; o backup `FUSIONTRAK_INT_CARGA_BKP_20261013` tem 301
`T10_ROMANEIO_MONTAGEM_CARGA` todas `STATUS_INT='N'`.

**`getIntErp` é destrutivo**: toda pendência devolvida sai da fila do
Fusion na hora (doc), não existe espiar sem consumir — testar contra
produção consome dado real. Por isso a ordem fixa do ciclo:

1. grava cru em `cargas_fusion_int_erp` (sqlite) antes de qualquer outra
   coisa — é o único registro do que foi consumido (o log INFO de
   `_chamar` com o corpo cru é a segunda rede);
2. upsert (`MERGE` por `IDCARGAFUSION`) em `DBA.CARGAS_FUSION_TRACK`;
   falha no DB2 → `ERRO`, retentado todo ciclo;
3. só depois `setIntErp(int_id=CODIGO_INT)` — pra este negócio é só a
   confirmação de "recebido e internalizado". Falha aqui não regrava o
   CISS, só retenta a confirmação (`confirmado_em` nulo).

**`carga = t10_id` no `setIntErp` é CONTORNO, não o resultado final
desejado** (decisão do negócio, 2026-11-26). Confirmado no primeiro ciclo
real: sem `carga`, o Fusion trata o `setIntErp` como **erro** — responde
`{"<int_id>": "Erro: Retorno carga: <retorno_carga>"}` e grava nosso texto
como motivo de falha (as 290 primeiras confirmações voltaram assim). Este
serviço não cria carga no CISS, então não há número de carga do ERP pra
mandar; até haver, vai o próprio romaneio do Fusion
(`rastreio._carga_para_setinterp`). Efeito colateral provável: o Fusion
passa a mostrar o próprio romaneio como "carga formada no ERP"
(`t10_carga_formada_erp`). Trocar quando existir uma carga real do CISS
pra vincular.

Primeiro ciclo real (2026-11-26, local): fila drenada inteira, 292
pendências (CODIGO_INT 1574326–1657774, 175 romaneios, `t10_data_grava`
de 2026-09-10 a 2026-11-26 — o backlog desde que o integrador nativo
parou). 290 gravadas no CISS; 1 `MONTAGEM_CARGA` com tudo nulo (sem
`t10_id`) ficou `ERRO`, corretamente. Apareceu um tipo fora da doc,
**`T10_ROMANEIO_CANCELA_CARGA`** (só `t10_id`, `CARGA_ERP`,
`USUARIO_ERP`) — hoje `IGNORADO`; tratamento ainda não decidido.

Só `T10_ROMANEIO_MONTAGEM_CARGA`/`T10_ROMANEIO_ROTEIRIZADO` são
internalizados (os dois que a doc diz que o ERP precisa processar); o
resto vira `IGNORADO`, guardado cru, sem `setIntErp`. Processa em ordem
crescente de `CODIGO_INT`; uma pendência antiga retentada depois que uma
mais nova do mesmo romaneio já foi gravada vira `SUPERADO` (confirmada,
nunca regravada — sobrescreveria dado novo com velho).

Mapeamento (`mapear_carga_track`): `IDCARGAFUSION = t10_id`,
`IDEMPRESA = t43_codigo_filial_erp`, `IDMOTORISTA = t05_codigo_erp`,
`IDVEICULO = t06_codigo_erp` (códigos do CISS que esta integração mesma
manda como `codigo_erp` — confirmado com o negócio). Os três primeiros
são NOT NULL na tabela: ausente/não numérico → `ERRO` com aviso no
Discord, nunca placeholder. `NUMEROENTREGAS = len(ENTREGAS)` (não
`numitens`, que é contagem de mercadoria). Datas `0000-00-00...` viram
`NULL`. `DESTINO` trunca em 45 (mesmo tamanho do `t10_destino`).

**`STATUSROMANEIO`** = `rastreio.STATUS_ROMANEIO` sobre o texto de
`t10_situacao`: `Ativo` 1, `Em Curso` 2, `Finalizado` 3, `Unido` 4,
`Cancelado` 5, `Bloqueado` 6 (decisão do negócio, 2026-11-26). **A tabela
é nossa**: nem a doc do Fusion (só texto, `listaCargas`) nem o catálogo
do CISS (comentário da coluna copiado do de entregas, sem tabela de
domínio, sem histórico — o integrador nativo guardava o texto) definem
o inteiro. Ordem da doc do `listaCargas`; `Bloqueado` aparece em
produção mas não na doc. Situação fora da tabela → `NULL` + aviso. As
176 linhas gravadas antes disso foram preenchidas por backfill (só
`UPDATE` da coluna, onde nula).

Limitação de fonte: `getIntErp` só dispara na montagem/resequenciamento
do romaneio — `KMREALIZADO`/`DATAINICIO`/`DATATERMINO` e status ao longo
da viagem quase sempre chegam vazios por ele. Manter isso atualizado
seria `detalheCarga` (leitura) ou os eventos (abaixo). `NOTAS_ORCAMENTO_FUSION_TRACK`
fora do escopo.

### `ENTREGAS_FUSION_TRACK` — entregas do romaneio, NF sempre do CISS

`cargas_fusion/rastreio_entregas.py`, etapa final do mesmo ciclo (depois
de gravar/confirmar romaneios — `FK_ENTREGASFUSION_CARGAFUSION` exige a
linha em `CARGAS_FUSION_TRACK` antes). Uma linha por NF por romaneio
(chave do MERGE = índice único `(IDPLANILHA, IDCARGAFUSION)`).

- **Lista de entregas**: o `ENTREGAS[]` do payload do `getIntErp` já
  guardado. `detalheCarga` **não é usado** — testado em produção, devolve
  as mesmas entregas com menos campos (sem datas nem status).
- **`STATUSENTREGA`**: `status` inteiro do `detalheEntrega(pedido_erp)`,
  direto, sem mapeamento (decisão do negócio). `detalheEntrega` também dá
  observação e previsão atualizada (`dd/mm/aaaa hh:mm`) e
  `fusion_romaneio_id` — entrega que hoje está em outro romaneio vira
  `OUTRO_ROMANEIO`, não grava. Pedido inexistente responde texto puro.
- **`IDENTREGAFUSION` é a sequência da entrega no romaneio**
  (`t12_ordemEntrega`, do payload mais recente do romaneio — muda quando o
  Fusion resequencia), não o `id` do `detalheEntrega` (decisão do negócio,
  2026-11-26). Não é único: pedidos na mesma parada repetem a ordem
  (romaneios 816733 e 831957), e pedido com várias NFs repete por linha.
- **`IDDEVOLUCAO`, `DESCRDEVOLUCAO`: sempre nulos** por enquanto
  (eventos de entrega ficam pra depois), mesmo o `detalheEntrega` trazendo
  `motivo_devolucao_*`.
- **NF (`IDEMPRESA`/`IDPLANILHA`/`NUMNOTA`) nunca vem do `t32_nf`** do
  Fusion: é `"0"` em toda pré-carga (o pedido foi antes de faturar) e, no
  formato nativo, repete o orçamento. Resolvida no CISS pelo formato do
  código do pedido (`identificar_pedido`), todos confirmados contra
  produção com NF conhecida:

| `t32_pedido_original` | origem | caminho da NF no CISS |
|---|---|---|
| `21956497@1@0@1` | integrador nativo (pré-corte) | pré-nota@empresa → `PRODUTO_RETIRADO` → `PRODUTO_RETIRADO_NOTAS` → `NOTAS` |
| `{IDORCAMENTO}_{id_planilha}` e `..._{id_planilha}R{n}` | carga real / reenvio cross-docking | `ORCAMENTO_PRE_NOTA` → pré-nota → retirada **daquela carga** → PRN → `NOTAS` |
| `{IDORCAMENTO}_PC{id_precarga}` | pré-carga | idem, retirada da carga formada pela pré-carga (`PRE_CARGA_PROD.IDPLANILHARETIRADA`) — vazio até consolidar no CISS (`SEM_NF`, retenta) |
| `PN{pré-nota}_{sufixo}` | pedido sem orçamento | `NOTAS.IDPLANILHA = pré-nota` direto, `IDEMPRESA` = filial da entrega |

  Todo caminho exclui `SERIENOTA = 'PDV'` — o join direto pré-nota →
  `NOTAS` também casa o registro interno de PDV (`NUMNOTA` = a própria
  pré-nota), mesma armadilha de `get_itens_carga`. NF resolvida fica em
  cache local (NF não muda depois de emitida).
- **Reatualização**: toda entrega de romaneio **não terminado** é
  regravada a cada ciclo (status/previsão mudam na viagem; `getIntErp`
  não reenvia). **"Terminado" é PROVISÓRIO, não confirmado com o
  negócio**: data de término/cancelamento no payload, OU toda entrega com
  status em `STATUS_ENTREGA_FINAL` (`{7}` — único status de concluída
  visto até agora), OU mais de `DIAS_MAXIMOS_DE_ATUALIZACAO` (30) desde a
  saída prevista. Sem as duas últimas, romaneio novo seria reatualizado
  pra sempre (nada avisa o fim da viagem).
- Teto de 100 entregas por ciclo (`LIMITE_ENTREGAS_POR_CICLO`, cabe no
  TTL do lock em produção); prioridade: nunca processadas → reatualização
  → retentativa de `SEM_NF`/`ERRO` (por último, pra pré-carga não
  faturada nunca matar de fome quem está em viagem).

### `EVENTOS_FUSION_TRACK` / `ITENS_DEVOLVIDOS_FUSION_TRACK` — eventos do app do motorista

`cargas_fusion/rastreio_eventos.py`, última etapa do mesmo ciclo manual
(depois de romaneios e entregas). Fonte: `obtemEventosPorID`.

- **`obtemEventosPorID` é destrutivo — testado em produção
  (2026-11-26)**: a mesma chamada (`idInicial=0`) repetida devolve os 50
  *seguintes*. O cursor é do Fusion: `idInicial` só funciona como piso
  (acima do cursor → `[]`), nunca rebobina, e
  `eventosLidosOuNao(flag_lido='N', ids)` responde `OK` mas **não** traz
  os eventos de volta. Mesma regra do `getIntErp`: grava cru em
  `cargas_fusion_evento` antes de tudo; não existe confirmação. Os 150
  eventos consumidos nos testes (`t15_id` 52915544–53475486, abril/maio)
  foram importados crus. A fila começava em 2026-04-16 — o integrador
  nativo parou de ler eventos antes de parar o resto.
- **Escopo (decisão do negócio)**: só evento de romaneio que já está em
  `CARGAS_FUSION_TRACK` (o DB2 exige: `FK_EVENTOSFUSION_CARGAFUSION`).
  O resto fica só cru, `FORA_DO_ESCOPO`. Romaneio desconhecido com evento
  recente espera `HORAS_ESPERA_ROMANEIO` (48h, `AGUARDANDO_ROMANEIO`) —
  o `getIntErp` dele pode chegar depois. Todo tipo de evento do romaneio
  entra (chegada, entrega, adiamento, canhoto, foto, início/fim...).
- Mapeamento: `IDEVENTOFUSION = t15_id`, `IDCARGAFUSION = t15_romaneio_id`,
  descrição/km/lat/long/`dataHora`/`obsMotorista` diretos,
  `DATAHORAREGISTRO = t15_data_registro`, `LINKFOTO = t15_link_foto`
  (vazio → nulo), `STATUS = t15_tipo` (inteiro) só quando o tipo está em
  `TIPOS_EVENTO` (tabela do negócio, 2026-11-27) — fora dela (991, `M`)
  vai nulo; `DESCRICAO` segue o texto do Fusion, não o da tabela,
  `IDMOTIVODEVOLUCAO`/`DESCRDEVOLUCAO` = `t15_motivo_devol_reent_id`
  (`"0"` = sem motivo → nulo) / `descricao_motivo_devol_reent`.
  **`IDENTREGAFUSION` = sequência da entrega** (mesma regra de
  `ENTREGAS_FUSION_TRACK`): `t32_seq_pedido_erp` → `t12_ordemEntrega` no
  payload mais recente do romaneio; nulo em evento sem entrega. O
  `t15_entrega_id` do evento é id interno do Fusion — não usado.
- **Itens devolvidos**: `obtemEventosItensDevolvidos(idEvento)` — só no
  WSDL, fora da doc; leitura pura (repetir devolve o mesmo). Chamado uma
  vez por evento com motivo, resposta crua guardada. Numa devolução
  parcial ele lista o pedido inteiro: item com `qtd_devolvido` nulo/zero
  não foi devolvido e não entra. `IDSUBPRODUTO` = último segmento de
  `codigo_erp_produto` (nós mandamos `IDSUBPRODUTO` no
  `saveEntregaServico`; o integrador nativo mandava
  `IDPRODUTO@IDSUBPRODUTO`), agregado por subproduto (a PK não aceita
  repetição). Sem sequência da entrega os itens não entram (PK exige) —
  aviso no Discord. Evento + itens numa transação só
  (`CissEscritaClient.gravar_evento_fusion_track`).
- Até 40 chamadas (2000 eventos) consumidas e 200 gravações no DB2 por
  ciclo; ordem de `t15_id`; `ERRO` retenta todo ciclo, alerta só na
  primeira falha.

### Não regravar o que já está igual no DB2

Antes de cada etapa gravar, o ciclo lê de volta o que já está no DB2 e só
faz `MERGE` da linha que mudou. O caso que motivou: a reatualização de
entregas regravava até 100 linhas idênticas a cada ciclo (2 min), cada uma
gerando um embed no canal de atividade do Discord.

- **Uma leitura por tabela por ciclo, nunca por linha**:
  `CissClient.ler_track(tabela, colunas, coluna_filtro, valores)`,
  `IN (...)` em lotes de 200, tabela numa allow-list própria das quatro
  `*_FUSION_TRACK`. A leitura vai pelo client **de leitura**: o
  `CissEscritaClient` continua aceitando só MERGE/INSERT/UPDATE (a
  allow-list de escrita é a única defesa, não afrouxar pra caber um SELECT).
- **Comparação por tipo de coluna** (`ciss_escrita.linha_identica`, a partir
  de `COLUNAS_*`): inteiro, `DECIMAL` na escala da coluna, `TIMESTAMP` sem
  fuso (o `CissClient` devolve ISO com `-03:00`), texto sem espaço à
  direita e vazio = nulo. Validado contra staging (2026-11-27): os 177
  romaneios gravados batem 100% com o que o código remontaria do payload,
  acento incluído (`SÃO JOSE` volta igual).
- **Na dúvida, grava**: linha ausente, coluna faltando, CLOB com 4000+
  caracteres (é lido truncado), ou a leitura falhou (`ler_existentes` →
  `None`) — tudo cai no comportamento de antes. A otimização nunca impede
  uma gravação.
- **Resultado `SEM_MUDANCA`** só no resumo do ciclo; o estado local não
  muda de significado (pendência `INTERNALIZADO` e confirmada via
  `setIntErp` igual, entrega `GRAVADA`, evento `GRAVADO`). Na entrega,
  `gravada_em` passa a ser a última escrita de verdade e `atualizado_em` a
  última conferência. O resumo no Discord não posta ciclo que só conferiu.
- Dentro do mesmo ciclo, o que acabou de ser gravado entra no mapa de
  existentes: duas pendências iguais do mesmo romaneio (MONTAGEM e depois
  ROTEIRIZADO) gravam uma vez só.

### Vínculo romaneio ↔ carga do CISS: `CARGAS_CISS_FUSION_TRACK`

`cargas_fusion/rastreio_cargas_ciss.py`, etapa do mesmo ciclo depois das
entregas. `(IDEMPRESA, IDCARGACISS, IDCARGAFUSION)`, PK nas três, FK pro
romaneio — o `1_21312456` vira `IDEMPRESA=1`, `IDCARGACISS=21312456`.
Muitos pra muitos (52 de 90 romaneios com valor em staging levam mais de
uma carga). DDL em `docs/ddl/CARGAS_CISS_FUSION_TRACK.sql` — a tabela é
criada à mão (o serviço não roda DDL); enquanto não existe, a leitura
falha e a etapa só pula (`{"status": "indisponivel"}`), sem alerta.

- **Fonte = Fusion + CISS, unidos** (decisão do negócio). Fusion:
  `t10_cargas_erp` (lista por vírgula) e `ENTREGAS[].t32_carga_erp`, só o
  formato `N_N` — descarta `PC_…` (carga empacotada de pré-carga) e o
  próprio `t10_id`, que volta nesses campos por causa do contorno do
  `setIntErp`. CISS: o código de cada entrega leva à carga do item
  (`CissClient.get_cargas_ciss_do_pedido`, mesmas cadeias das NFs, sem
  passar pela NF; mesmo fallback por `IDEMPRESABAIXAEST` com `NOT EXISTS`
  de `get_carga_por_pedido` — devolve o cabeçalho). É o único caminho do
  fluxo corrente: pedido solto deixa os campos do Fusion vazios (1781 de
  2096 entregas em staging).
- **Medido em staging (2026-11-27)**: 1049 de 1071 entregas acham carga no
  CISS (~4 ms por consulta); as 22 sem carga são quase todas pré-carga
  ainda não formada (reconsultadas a cada ciclo, até 200 consultas/ciclo).
  Onde o Fusion também informa, 98 de 107 batem. **As 9 que divergem são
  `IDPLANILHA` colidindo entre empresas** (`9_22153768` no Fusion vs.
  `2_22153768` no CISS): dois cabeçalhos, um conjunto só de itens
  (`IDEMPRESA=2`, `IDEMPRESABAIXAEST=9`), gravados 18 ms depois do cabeçalho
  9. Qual dos dois "é dono" é ambíguo de verdade — com a união, o romaneio
  fica vinculado aos dois. Mesmo padrão de `9_22160293` (seção "O `OR
  IDEMPRESABAIXAEST` duplicava pedido"), cuja conclusão (dono = cabeçalho
  com match direto) **não é conclusiva** pra esse padrão: revisitar se a
  dúvida importar.
- **Espelho exato** (decisão do negócio): insere o que falta, remove o que
  saiu do romaneio, numa transação por romaneio
  (`CissEscritaClient.sincronizar_cargas_ciss`). **Remoção só com o
  romaneio conhecido por inteiro**: entrega ainda não consultada
  (`cargas_ciss` NULL) ou consulta com erro bloqueia a remoção naquele
  romaneio — falha de leitura nunca apaga vínculo válido.
- Só romaneio dentro da janela de reatualização (30 dias); depois o vínculo
  congela. Falha de gravação fica no resumo/log, sem alerta (retenta todo
  ciclo).

DB2: marcador `?` sem tipo não é aceito em `MERGE ... USING (VALUES ...)`
(SQL0418N) — todo parâmetro vai com `CAST` explícito
(`COLUNAS_CARGAS_FUSION_TRACK`). O `MERGE` foi validado contra produção
numa transação com rollback (linha fake `IDCARGAFUSION=-1`, removida).
A base não é Unicode: acento (`ç`) vira caractere de substituição,
mesmo comportamento já visível nos `REMARKS` do catálogo.
