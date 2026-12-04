# Roteirizar no Fusion sem abrir a tela 3.1 — estudo (2026-12-04)

Motivo: só a carga **roteirizada** aparece no app do motorista. Hoje alguém
abre o Fusion, tela 3.1 (Gestão das Cargas), seleciona o romaneio e clica
"Roteirizar" → "Gravar". Estudado lendo o JS do portal logado (sem clicar
em nada, nenhuma carga alterada).

## O que o botão faz

1. `roteirizar()` (`js/track/gestaoromaneio/gestaoromaneio.js`) → `showOtimizacao()`
   (inline no `main.php?menu=gescargas`). Antes: `get_pode_roteirizar.php`
   (`id=<t10_id>`) recusa com `NAO_INT` (não integrada com o ERP), `ENT_FAT`
   (entregas faturadas no ERP) ou `INT_PEND` (integrações pendentes com o ERP).
2. Abre a janela `otimizacaoromaneioentregas.html`. `showEntregas` →
   `otimizar()` chama `php/track/gestaoromaneio/entrega/get_entregas_otimizadas.php`
   e calcula a rota **no navegador** com `google.maps.DirectionsService`
   (`BpTspSolver`, `desenhaRotaMapa`): polilinha, km, tempo, previsões.
3. "Gravar" → `validateRouting()` → `gravarRoteirizacao()` → `POST
   php/track/gestaoromaneio/update_directions_romaneio.php` com:

| campo | origem no JS |
|---|---|
| `romaneio_id` | `row.t10_id` |
| `lista_entregas_removidas_carga` | entregas tiradas na tela |
| `t10_situacao` | `row.t10_situacao` |
| `t10_directions_plan` | `JSON.stringify(planCoordinates)` — polilinha do Google |
| `array_ordens_entregas` | `JSON.stringify(ordemEntregaArray)` — ids das entregas na ordem |
| `array_datas` | `t12_data_prevista_entrega` por entrega, na ordem |
| `array_prior` | `t44_sn_entrega_prioritaria` por entrega |
| `arr_km_percurso` | `JSON.stringify(kmPercurso)` — km por trecho |
| `t10_kmTotal`, `t10_tempoTotal`, `t10_tempoMovimento` | do Directions |
| `t10_diarias_simples`, `t10_diarias_completas`, `t10_qtd_almoco`, `t10_qtd_cafe_manha`, `t10_qtd_jantar`, `t10_qtd_hospedagens`, `t10_sn_pode_recalcular_frete` | custos da viagem |

A grade marca a carga como roteirizada pela coluna `t10_sn_planejada`.
`roteirizaCargasFormadasAutomaticamente` (formação automática) também só
abre a mesma janela — não existe caminho "sem tela" no portal.

## SOAP — `atualizaSeqRomaneio` ROTEIRIZA (testado em produção, 2026-12-04)

`atualizaSeqRomaneio(login, senha, id_romaneio)` — a KB (artigo 558200) só
documenta o retorno `"OK - Romaneio em resequenciamento"`, mas na prática:

- Carga de teste `TESTE_CLAUDE_ROT_001` (romaneio **843151**, motorista de
  teste `TESTE CPD` 70427, veículo de teste 99999901 `TST9C01`, cliente de
  teste 99999901, pedido `TESTE_CLAUDE_ROT001`), criada por `saveCarga`:
  antes `t10_sn_planejada = N`, sem km.
- Depois da chamada (síncrona, sem tela aberta): `t10_sn_planejada = S`,
  `t10_kmTotal` 164326.3 na grade (metros; 164 na resposta), tempo 9403 s,
  `t10_data_prevista_termino` e `t12_data_prevista_entrega_atualizada`
  preenchidos, `t10_status_integracao` `INTERNALIZADO` → `TRANSMITIDO`.
- A resposta **não** é o texto da doc: é o payload completo de uma pendência
  `T10_ROMANEIO_ROTEIRIZADO` (mesmo formato do `getIntErp`, com
  `CODIGO_INT` 1668078 e `ENTREGAS[]`). Provável que a mesma pendência entre
  na fila do `getIntErp` → o próximo ciclo do rastreio grava esse romaneio
  em `DBA.CARGAS_FUSION_TRACK`.
- Rota calculada pelo servidor do Fusion (o mesmo motor da tela), na ordem
  que o próprio Fusion escolhe — não necessariamente a `seq_entrega` que
  mandamos.
- **Apareceu no app do motorista** (`TESTE CPD`, conferido pelo usuário).
  Depois a carga de teste foi cancelada (`cancelaCarga`, romaneio
  `Cancelado`; o pedido `TESTE_CLAUDE_ROT001` voltou solto). Ficam no Fusion,
  sem como apagar: cliente 99999901, veículo 99999901 (`TST9C01`) e o pedido.

`sendVeiculos` exige `seq_id`, `campo_alt`, `anoModelo`, `anoFabricacao`;
`sendClientes` exige `seq_id` numérico; `saveCarga` exige `codveiculo`
existente.

## Caminhos possíveis

1. **`atualizaSeqRomaneio` logo depois do `saveCarga`** (o `t10_id` vem no
   `success` do `saveCarga`, `"0,<t10_id>"`). Funciona — ver acima.
   **Ligado** no envio do lote da Entrega Depósito
   (`cargas_fusion/entrega_deposito.py::roteirizar_lote`).
2. **Replicar `update_directions_romaneio.php`** pelo `FusionPortalClient`:
   precisa reproduzir o que o navegador calcula (ordem, polilinha, km,
   tempo, previsões, custos) — Google Directions do nosso lado, ou mandar
   só ordem/datas e ver o que o servidor aceita. Frágil (endpoint interno,
   formato sem doc); capturar antes um "Gravar" real em romaneio de teste
   pra ter o corpo exato.
3. Automatizar o clique com navegador headless — último recurso.
