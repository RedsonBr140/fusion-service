---
paths:
  - "cargas_fusion/service.py"
  - "cargas_fusion/auto_envio.py"
  - "cargas_fusion/routes.py"
---

# Envio "solto" de pré-carga

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

## Envio "solto" de pré-carga: formação de carga dentro do próprio Fusion

Motivado por um pedido de negócio, não um achado de produção: o gestor
quer formar a carga manualmente dentro do Fusion ("Formação de carga",
tela do portal) em vez de esperar o CISS formar a carga de verdade — e
depois replicar essa mesma formação no CISS. Isso é regressão na
automação (o agrupamento vira decisão manual duplicada, em dois
sistemas, sem chave de correlação entre eles — ver discussão que motivou
isto), mas o service precisa suportar o passo intermediário: deixar um
pedido disponível pra seleção naquela tela.

O modo padrão de pré-carga (`montar_payload_pre_carga`/
`processar_envio_pre_carga`) já empacota a pré-carga inteira num
`cargas[]` próprio (`codigo_erp = "PC_{id_empresa}_{id_precarga}"`, ver
`codigo_pre_carga`) — ou seja, o pedido já chega ao Fusion **dentro** de
uma carga, não disponível pra formação manual. O modo novo
(`montar_payload_pre_carga_solta`/`processar_envio_pre_carga_solta`)
manda só `saveEntregaServico`, nunca `saveCarga` — sem `cargas[]`, sem
`entrega[]` stub, sem motorista/veículo (não há carga nenhuma sendo
formada por esta tool nesse modo).

**Confirmado em produção**: `podeformarcarga` é o campo que controla se
a entrega aparece como agrupável em "Formação de carga" — `"S"` nesse
modo novo, contra `"N"` no modo padrão (onde a tool já formou a carga e
não quer que o motor de roteirização do Fusion reaproveite a entrega).

Só vale pra pré-carga de **um único pedido** — uma pré-carga com mais de
um pedido não tem como virar uma única entrega solta sem reintroduzir o
mesmo problema que o modo padrão resolve (agrupamento sem um objeto que
amarre os pedidos); `montar_payload_pre_carga_solta` devolve aviso
bloqueante nesse caso, sem chamar o Fusion. `contar_pedidos` expõe a
mesma contagem (`_agrupar_itens_por_pedido`) pro endpoint decidir
`permite_envio_solto` no preview, e o frontend só mostra o botão
("Enviar pedido solto") quando isso é `true`.

**Multi-pedido não é uma lacuna — é permanente enquanto o escopo for
pedido solto.** Não existe versão futura de `montar_payload_pre_carga_solta`
que resolva isso: uma entrega solta é um `saveEntregaServico` sem
`saveCarga`, e não há onde amarrar mais de um pedido numa chamada dessas
sem reintroduzir o objeto de agrupamento (carga empacotada) que este modo
existe pra evitar. Suportar multi-pedido de verdade significaria voltar
ao caminho legado (`montar_payload_pre_carga`/`saveCarga` empacotado,
`MOSTRAR_CARGAS_CISS`/`SOMENTE_PEDIDOS_SOLTOS`, ver README.md), não uma
evolução deste. Por isso o ciclo automático (`auto_envio.py`) não tenta
nada além de registrar/notificar — `_registrar_multi_pedido` grava em
`cargas_fusion_precarga_multi_pedido` (uma linha por pré-carga, upsert por
`(id_empresa, id_precarga)`, não por tick) e `resumo_multi_pedido` conta
isso pro Discord/tela de métricas (`GET /api/metricas`). É um contador de
quanto o negócio bate nesse limite, não um backlog de bug a fechar.

Os dois modos coexistem na mesma linha de fila
(`cargas_fusion_precarga_fila`, chave `(id_empresa, id_precarga)`) — uma
coluna nova, `modo` (`'BUNDLE'`/`'SOLTA'`), distingue qual foi usado.
Não há transição automática entre os dois: se uma pré-carga já foi
enviada num modo, reenviar no outro modo é `forcar=True` explícito, e
sobrescreve a linha (inclusive o `modo` gravado) — a tool não tenta
"desfazer" o que já foi mandado ao Fusion no modo anterior (`cancelaCarga`
cancela carga, não pedido solto — e não existe exclusão de pedido no
Fusion, ver "Cancelar e apagar carga já enviada").
