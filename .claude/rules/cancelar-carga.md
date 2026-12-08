---
paths:
  - "cargas_fusion/service.py"
  - "cargas_fusion/routes.py"
  - "integrations/fusion.py"
  - "integrations/fusion_portal.py"
---

# Cancelar e apagar carga já enviada; métodos não implementados

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

## Cancelar e apagar carga já enviada

Aprendido em 2026-12-02, num backfill de 141 cargas (Triunfo/Eletromoveis/
Dular, 11-24 a 12-02) que foi enviado, cancelado e apagado no mesmo dia.
Custou horas de tentativa e erro contra produção — ler isto antes.

### Cancelar: `cancelaCarga` (implementado, botão na tela)

- `jsonData = [{"codigo_erp": "<id_empresa>_<id_planilha>", "dt_cancel":
  "AAAA-MM-DD HH:MM:SS"}]`, `LimpaCargaDaEntrega = "S"`. Sucesso:
  `{"success": true, "errors": []}`. Sem `dt_cancel` o erro é "A carga de
  indice 0 nao possui a data/hora de cancelamento" — o nome do campo não
  é nenhum dos óbvios (`dt_cancelamento`, `data_cancelamento`, ... todos
  recusados); só a doc (artigo `565371`) dizia `dt_cancel`.
- `LimpaCargaDaEntrega="S"` tira as entregas do romaneio: voltam soltas
  (`detalheEntrega.fusion_romaneio_id` vazio). **Nunca** `cancelar_pedidos
  = "S"` — cancela os pedidos em si, inclusive pedido de pré-carga solta
  que existia antes da carga.
- O romaneio **não some**: fica `Cancelado`. Cancelar não apaga.
- `FusionClient.cancela_carga` → `cancelar_carga_enviada`
  (`cargas_fusion/service.py`) → `POST /api/cargas/<e>/<p>/cancelar` →
  botão "Cancelar no Fusion" na prévia de uma carga `ENVIADA`. Só **carga**
  (nunca pré-carga, nunca pedido solto: não têm carga no Fusion) e nunca
  `integrada_manualmente` (código diferente, ou nenhum, no Fusion). A fila
  ganha o status `CANCELADA` + `cancelada_em` (migração recria a tabela,
  sqlite não altera `CHECK`); a carga volta à listagem. **Reenviar uma
  carga cancelada não foi testado**: mesmo `codigo_erp`, não se sabe se o
  Fusion reativa o romaneio cancelado ou cria outro.

### Apagar: só pelo portal, e só depois de "cancelar no ERP"

- Não existe exclusão de carga nem de pedido no webservice (o Sumário diz
  "não há exclusão de pedidos"). Pedido enviado por `saveEntregaServico`
  fica no Fusion pra sempre — no máximo solto e com `podeformarcarga="N"`.
- Portal: `POST /php/track/gestaoromaneio/remove_romaneio.php` com
  `id=<t10_id>` (mesma sessão do `FusionPortalClient`, headers
  `X-Requested-With`/`Referer` de `grid.search`). Romaneio criado por
  `saveCarga` vem com **Status Integração `INTERNALIZADO`**, e o servidor
  responde `{"bloqueado": true}` pra romaneio internalizado — mesmo já
  cancelado via `cancelaCarga`.
- O botão "Cancelar" da tela "Integração com o ERP" diz "Proibido realizar
  cancelamento de carga diretamente no Fusion..." — é `return false`
  fixo no JS (`cancelaCargaERP` em `gestaoromaneio.js`), não regra do
  servidor. O endpoint por trás, `cancela_romaneio_erp.php` (`id=<t10_id>`),
  responde `{"success": true}` se chamado direto, e **depois disso**
  `remove_romaneio.php` apaga de verdade (`detalheCarga` passa a não achar).
  Ordem que funcionou nas 141: `cancelaCarga` (SOAP) →
  `cancela_romaneio_erp.php` → `remove_romaneio.php`. Uma deu `{"msg":"Some
  errors occured."}` no `cancela_romaneio_erp` e passou na segunda.
- Contornar o bloqueio da tela foi decisão explícita do usuário. **Não
  está no serviço** (só foi feito por script avulso) e não deve virar
  botão sem decisão do negócio. Efeito colateral provável:
  `cancela_romaneio_erp` é o Fusion pedindo cancelamento ao ERP — deve
  enfileirar `T10_ROMANEIO_CANCELA_CARGA` no `getIntErp` (vira `IGNORADO`
  + `discord.aviso` no rastreio).
- O JS do portal é estático e legível sem login:
  `https://fusiondms.com.br/js/track/gestaoromaneio/gestaoromaneio.js`
  (baixar com `curl`; a extensão do Chrome bloqueia saída com cookie).
  Foi lendo ele que o fluxo acima apareceu — fazer isso antes de chutar.

### Data de criação do romaneio não é configurável

- `dt_saida` aceita data no passado e "pega" (`t10_data_saida` e
  `t10_data_inicio` ficam com ela — confirmado via `detalheCarga`).
- A data de **criação** (`t10_data_grava`, o que a tela mostra como data
  da carga) é carimbada pelo Fusion no `saveCarga`. Nenhum campo de
  `cargas[]` controla isso (doc do `saveCarga`, artigo `565363`: o único
  campo de data é `dt_saida`). Backfill "retroativo" sempre nasce com a
  data de hoje — foi o motivo de apagar as 141.

### Outras armadilhas do mesmo episódio

- **Rodar envio fora do pod duplica pedido de pré-carga.**
  `pedidos_cobertos_por_pre_carga` consulta o sqlite **local**; um script
  rodando em outra máquina não sabe quais pré-cargas o serviço deployado
  já mandou, e mandaria o pedido de novo com outro código
  (`{orc}_{id_planilha}` em vez de `{orc}_PC{id_precarga}`). Fonte da
  verdade fora do pod: `detalheEntrega` de cada código possível.
- **Referenciar no `saveCarga` um pedido de pré-carga já existente** (em
  vez de registrar de novo) funciona, mas `codigo_erp_filial`/
  `codigo_erp_filial_*`/`filial_padrao` precisam ser a filial **da
  pré-carga** (`PRE_CARGA.IDEMPRESA`, que pode ser 9 numa carga da
  empresa 1), não a da carga. Errado, o Fusion responde
  `{"msg": "Erro ao buscar entregas do romeneio pedido_erp: ..."}`.
- **`saveCarga` com erro pode criar o romaneio mesmo assim**: o caso acima
  criou o romaneio com as entregas válidas e só reclamou das outras.
  Resposta de erro não significa "nada foi gravado" — conferir com
  `detalheEntrega`/`detalheCarga`. Reenviar o mesmo `codigo_erp`
  completou o romaneio existente (não criou outro).
- **`detalheCarga`**: `carga=<t10_id>`, `sn_romaneio="S"`,
  `data_inicio`/`data_fim` vazios. Devolve `t10_data_saida`,
  `t10_data_inicio`, `t10_data_termino`, destino, motorista — não a
  situação nem a data de criação. `listaCargas(data_ini, data_fin,
  status)` existe mas não foi usado.
- Ficaram no Fusion, soltos e sem romaneio, 176 pedidos criados pelo
  backfill (códigos `{orc}_{id_planilha}` / `PN{pré-nota}_{id_planilha}`
  das cargas de 11-24 a 12-02, empresas 1/3/6) — sem como apagar.

## Métodos do WSDL não implementados

`atualizaCarga` (atualizar `dt_saida`/motorista/veículo de uma carga já
enviada) — testes antigos em produção devolveram listas de campo
inconsistentes com o `saveCarga` (`cod_motorista`/`cod_veiculo`, não
`codmotorista`/`codveiculo`). Antes de mexer, ler o artigo dele na KB da
nstech (ver "O webservice do Fusion") em vez de chutar campo.
