# fusion-service

Serviço que busca cargas no CISSPoder (DB2, somente leitura) e integra ao
Fusion DMS (webservice SOAP + portal web). Ver `README.md` para setup,
rotas e estrutura. Este arquivo é sobre o domínio: como o Fusion exige os
dados, e as regras de negócio que não são óbvias lendo só a assinatura das
funções.

## Regras que não se negociam

- **CISS DB2 é somente leitura, com uma única exceção estreita** (decisão
  do negócio, 2026-11-26): as tabelas de rastreio `DBA.*_FUSION_TRACK`,
  populadas a partir do `getIntErp` (ver "Rastreio Fusion → CISS" abaixo).
  Leitura continua via `integrations/ciss.py::CissClient`, só `SELECT`,
  guardado em `validate_readonly_query` — esse client nunca ganha caminho
  de escrita. Escrita só em `integrations/ciss_escrita.py`, SQL fixo por
  método e allow-list de tabela em `validate_escrita_permitida` (hoje só
  `DBA.CARGAS_FUSION_TRACK`, `DBA.ENTREGAS_FUSION_TRACK`,
  `DBA.EVENTOS_FUSION_TRACK`, `DBA.ITENS_DEVOLVIDOS_FUSION_TRACK` e
  `DBA.CARGAS_CISS_FUSION_TRACK`) — e, desde 2026-12-02, as cinco
  tabelas da geração de pré-carga (ver "Geração de pré-carga no CISS").
  Só MERGE/INSERT/UPDATE — com **uma**
  exceção de DELETE, só em `DBA.CARGAS_CISS_FUSION_TRACK`, sempre com
  `WHERE` (`TABELAS_DELETE_PERMITIDO`, decisão do negócio 2026-11-27, ver
  "Vínculo romaneio ↔ carga do CISS"). A conexão é como `DBA` (decisão do
  negócio), então a permissão do DB2 não protege nada — a allow-list é a
  única defesa, e ampliá-la é decisão de negócio, não de código. O
  `saveCarga` do Fusion é escrita em outro sistema (SOAP), não no CISS.
- **A allow-list local (`usuarios_locais`) é consultada antes de qualquer
  chamada ao CISS.** Usuário fora dela nunca gera tráfego pro CISS.
- **Nenhum log registra senha, token ou header `Authorization`** — nem do
  CISS, nem do Fusion. `integrations/fusion.py::_chamar` loga as demais
  partes da chamada e o corpo cru da resposta, mas filtra `login`/`senha`
  via `_partes_sem_credenciais`.
- **Sem ORM, sem SQLAlchemy, sem migrations automáticas.** `sqlite3`
  nativo, queries parametrizadas, coluna nova entra em `_migrar()` em
  `database.py`.
- **`integrations/fusion.py` é a única fronteira com o SOAP do Fusion.**
  Nada com formato de cliente SOAP, XML de envelope, atravessa esse
  arquivo em direção a `cargas_fusion/` ou ao frontend — a tool chama
  `fusion_client.save_carga(payload)` e recebe dict/lista já decodificados
  do JSON de retorno, nunca o envelope. Mesmo princípio de
  `integrations/ciss_auth.py` para o CISS: webservice de terceiro, formato
  de erro instável, a camada de negócio não devia saber que o transporte é
  SOAP.

## Armadilhas de produção — sempre valem

- **`getIntErp` e `obtemEventosPorID` são destrutivos**: consomem a fila
  do Fusion na hora, não existe espiar. Nunca chamar pra "testar".
- **`cancelaCarga` nunca com `cancelar_pedidos = "S"`** — cancela os
  pedidos em si. Usar só `LimpaCargaDaEntrega = "S"`.
- **Nunca rodar envio ao Fusion fora do pod**: o sqlite local não sabe o
  que o serviço deployado já mandou, e duplica pedido de pré-carga.
- **Apagar romaneio pelo portal** (`cancela_romaneio_erp.php` →
  `remove_romaneio.php`) contorna um bloqueio da tela do Fusion — não
  vira botão nem código do serviço sem decisão do negócio.
- Testar nome de campo contra produção é o último recurso: ler antes a KB
  da nstech (abaixo).

## Onde está o resto do domínio

Seções por assunto em `.claude/rules/` — carregam sozinhas quando se
mexe nos arquivos correspondentes; ler direto quando o assunto aparecer
sem tocar nesses arquivos:

- `fusion-payload.md` — `dt_saida`, duas chamadas, stub de `entrega[]`,
  praça/rota, motorista/veículo/cliente, pedido sem orçamento, peso,
  destino, ajudante, avisos bloqueantes, preço, `obs`, NF sem orçamento.
- `ciss-consultas.md` — corte de data, filtros por local de retirada,
  entrega entre filiais, `OR IDEMPRESABAIXAEST`, busca por documento.
- `pre-carga-solta.md` — envio "solto", `podeformarcarga`, multi-pedido.
- `rastreio.md` — `getIntErp` → `*_FUSION_TRACK`, entregas, eventos,
  vínculo com carga do CISS, não regravar o que está igual.
- `entrega-deposito.md` — geração de pré-carga no CISS, lote, roteirização,
  Movimento de Entrega.
- `infra.md` — heartbeat, Discord, configuração em banco, setup inicial.
- `cancelar-carga.md` — cancelar/apagar carga, data de criação,
  armadilhas do backfill, `atualizaCarga`.

## O webservice do Fusion

SOAP 1.1, estilo RPC/encoded (não document/literal), WSDL em
`int.fusiondms.com.br/clientws/clientws.wsdl`. A maioria das chamadas de
escrita tem a mesma forma — três parâmetros: `login`, `senha`,
`array_dados` (uma string JSON serializada dentro de um parâmetro SOAP
string, não um tipo estruturado). `integrations/fusion.py::_chamar` monta
o envelope genérico; `FusionClient._chamar_array` é o wrapper para esse
padrão. Limite documentado: até 100 elementos por `array_dados` — paginar
em lotes de 100 é responsabilidade de quem chama (a tool hoje nunca bate
nesse limite por carga individual).

Excessões ao padrão `login`/`senha`/`array_dados`:
- `consultarVeiculo` recebe `placaOuId` direto, sem `array_dados` — é
  consulta de um único veículo, não lote.
- `atualizaCarga`/`cancelaCarga` usam `password` (não `senha`) e `jsonData`
  (não `array_dados`), e `jsonData` precisa ser um array mesmo com um
  elemento só. `password` está em `_CAMPOS_CREDENCIAL` (filtro de log) —
  antes não estava, e o log INFO de `_chamar` vazaria a senha. `cancelaCarga`
  está implementado (ver "Cancelar e apagar carga já enviada");
  `atualizaCarga` não (ver "Métodos não implementados").

**Documentação oficial do webservice existe** (achada só em 2026-12-02,
depois de muito chute de nome de campo — procurar aqui **antes** de testar
contra produção): KB da nstech no Movidesk,
`https://nstechembarcador.movidesk.com/kb/pt-br/article/<id>/...`.
Sumário com todos os métodos: artigo `565391`; `saveCarga`: `565363`;
`cancelaCarga`: `565371`. Busca: `/kb/pt-br/Search?q=<método>`. O Sumário
ainda linka a doc antiga no Zoho Desk (`desk.zoho.com/portal/fusionbr/...`).

Não existe `consultarMotorista` nem `consultarCliente` no WSDL — só
`consultarVeiculo`/`consultarTodosVeiculos`. Por isso motorista e cliente
não têm "ler antes de enviar": `send_motoristas`/`send_clientes` são
upsert cego por `codigo_erp`/`codigo_cliente`, nunca duplicam mas também
nunca preservam uma edição manual feita direto no Fusion.

### O catálogo de formatos de resposta — não é estável

`_resultado_indica_sucesso` (em `cargas_fusion/service.py`) precisa
reconhecer todos estes, confirmados contra produção:

| Formato | Significado |
|---|---|
| `{"success": "8814621", "errors": []}` | sucesso, `success` como string única (id interno) |
| `{"success": "0,809283", "errors": []}` | sucesso de `saveCarga` — `success` é `"<qtd de erros>,<id interno>"` |
| `{"success": ["TESTE_..."], "errors": []}` | sucesso de `saveEntregaServico` — `success` como **array** |
| `{"success": false, "errors": [...]}` | falha de `atualizaCarga` — `success` como **booleano** |
| `{"msg": "codmotorista () ou cpf () nao encontrado..."}` | rejeição direta, sem `success`/`errors` |
| `{"erro_detalhes": [...], "success": []}` | rejeição de `saveEntregaServico` (validação de praça), `success` vazio mas não é sucesso |
| `"O Array de Dados do saveCarga tem que ser um array"` | erro genérico de formato — nem chega a ser JSON |

`integrations/fusion.py::_decodificar_resparam` nunca levanta exceção
para resposta não-JSON — devolve o texto cru, e quem chama decide o que
significa. `consultar_veiculo` trata qualquer retorno que não seja `dict`
como "não encontrado" (`None`), não como erro.

### A quirk do "0" — strings numéricas nunca podem ser `"0"`

O Fusion (PHP) trata a string `"0"` como vazia (`empty("0")` é `true` em
PHP, mas `empty("0.000")` é `false`) — um campo numérico "preenchido" com
`"0"` ainda conta como "não informado" na validação deles. Por isso:

- `_numero_informado` formata peso/cubagem/preço sempre com `.3f`
  (`"0.000"`, nunca `"0"`), usado em todo campo numérico obrigatório que o
  CISS pode não ter (produto sem peso/dimensão cadastrado).
- Placeholders de praça/rota (`cliente_cod_praca_erp`, `rota_cod_erp`, ...)
  usam `"1"`, nunca `"0"` — confirmado em produção que `"0"` continua
  dando o erro de praça/rota "não cadastrada/não informada" mesmo
  preenchido.

### Aspas duplas em texto livre quebram `array_dados` inteiro — não é por campo

Confirmado em produção, bisecionado item a item contra uma carga real
(`1_22142248`, `saveEntregaServico`): uma descrição de produto com aspa
dupla literal (`IDSUBPRODUTO 139919`, `'1" TIPO CUNHA'`) faz o `array_dados`
inteiro ser rejeitado com `"Error ao no array_dados informado, por favor
verifique as informacoes e o formato passados"` — mesmo a aspa estando
corretamente escapada no JSON (`\"`) antes de entrar no XML. O parser do
lado do Fusion não aponta qual campo, nem qual item do lote — a mensagem é
genérica para qualquer aspa dupla em qualquer string, em qualquer lugar do
payload (não só `descricao` — nome de cliente, endereço, qualquer texto
livre vindo do CISS pode trazer uma).

Removendo a aspa desse item isoladamente, a mesma chamada passa. Por isso
a correção vive em `integrations/fusion.py::_sem_aspas_duplas` — percorre
`array_dados` recursivamente (dict/list/str) trocando `"` por `'` em toda
string, chamada de dentro de `FusionClient._chamar_array` antes do
`json.dumps`. Corrigir só no call site da `descricao` do produto resolveria
este caso, mas não o próximo campo de texto livre que trouxer uma aspa —
por isso a sanitização é na fronteira de transporte, não no monta-payload.

O SOAP (`consultar_veiculo`/`send_veiculos` em `integrations/fusion.py`)
segue existindo como parte do contrato do `FusionClient` — mapeado no
WSDL, pode servir outro caso de uso — mas `cargas_fusion/service.py` não
chama nenhum dos dois hoje; o fluxo de veículo passou a ser só portal.

## Fuso horário nas respostas da API — duas quirks opostas

Datas que chegam ao frontend vêm de duas fontes com problemas opostos,
ambos corrigidos na fronteira de leitura, nunca no frontend:

- **CISS (`integrations/ciss.py`)**: `pyodbc` devolve `datetime`/`date`
  ingênuos (sem timezone), mas o servidor roda no horário de Brasília
  (`-03:00`, sem DST desde 2019), não UTC. Sem tratar isso,
  `jsonify`/Flask serializa `datetime` cru como `"Wed, 21 Oct 2026
  11:19:14 GMT"` (RFC 822, rotulado GMT mesmo sendo hora local) — o
  frontend lê isso como UTC de verdade e desconta 3h ao exibir no fuso
  do navegador, mostrando uma carga confirmada às 11h como se fosse às
  8h. `_normalizar_valor` em `_fetch_all` converte pra ISO 8601 com
  `-03:00` explícito antes de qualquer `datetime` cru escapar pra
  `jsonify`.
- **sqlite3 (`cargas_fusion/service.py`)**: o inverso. `CURRENT_TIMESTAMP`
  é sempre UTC, mas a coluna é `TEXT` — vem como string ingênua
  (`"2026-10-21 15:16:59"`, sem `T` nem `Z`). Sem marcação, o frontend
  lê como hora local e não desconta nada, mostrando `enviado_em` 3h
  **depois** do horário de Brasília real (o problema oposto ao do CISS).
  `_sqlite_utc_iso` normaliza pra `"...T...Z"` em `_linha_fila`/
  `_linha_fila_pre_carga` antes de devolver.

Qualquer campo novo de data/hora que entrar na API — de uma dessas duas
fontes ou de outra — precisa do mesmo tratamento: nunca deixar uma string
de timestamp ambígua (sem offset nem `Z`) chegar ao frontend, porque
`new Date(...)` do JavaScript interpreta ausência de fuso como "hora
local do navegador", e cada fonte deste projeto mente sobre isso de um
jeito diferente.

## `CREATE TABLE IF NOT EXISTS` não migra coluna renomeada

Achado em produção: a migração do veículo pro portal do Fusion (sem
cadastro local) trocou `cargas_fusion_precarga_fila.veiculo_id` por
`veiculo_codigo_erp`/`veiculo_descricao` em `schema.sql`, mas um banco já
existente (criado antes dessa mudança) nunca ganhava as colunas novas —
`CREATE TABLE IF NOT EXISTS` é no-op numa tabela que já existe, só
`_migrar()` altera schema de banco existente. Todo `INSERT`/`UPDATE` de
`processar_envio_pre_carga` já falava `veiculo_codigo_erp`, então
quebrava com `"no such column"` nesse banco. `_migrar()` agora adiciona
as duas colunas quando faltam (`veiculo_id` fica, sem uso — sqlite3 não
tem `DROP COLUMN` barato, e não há dado nela que valha migrar). Qualquer
coluna renomeada (não só nova) em `schema.sql` precisa do mesmo cuidado.

## Pendências de dado conhecidas

- Praça/rota reais (ver `.claude/rules/fusion-payload.md`) — placeholder funciona, sem fonte no CISS.
- Campos de filial do stub de `saveCarga` só testados com filial de teste;
  não testado se um cliente real (CPF/CNPJ, endereço) exige mais campos no
  `cliente{}` do que o mínimo documentado acima.
