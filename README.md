# fusion-service

Serviço que busca pedidos no CISSPoder (DB2, somente leitura) e manda pra
o Fusion DMS — webservice SOAP e portal web. App standalone: frontend
próprio, backend próprio, banco próprio, deploy próprio. Login direto
(allow-list local + CISS) é a única porta de entrada.

## Escopo atual: pedido solto, não carga empacotada

**A formação de carga passou a acontecer dentro do próprio Fusion**
("Formação de carga", tela do portal), não mais neste serviço. O que
este serviço faz hoje, de ponta a ponta:

1. Lê pré-carga no CISS (`PRE_CARGA_PROD` e companhia).
2. Registra o pedido no Fusion via `saveEntregaServico` — **sozinho**,
   sem `saveCarga`, com `podeformarcarga: "S"` — disponível pra seleção
   manual na tela "Formação de carga" assim que chega.
3. Isso acontece de dois jeitos, que coexistem:
   - **Manual**: alguém abre a pré-carga na tela e clica "Enviar pedido
     solto" (`POST /api/pre-cargas/<id_empresa>/<id_precarga>/enviar-solta`).
   - **Automático**: um ciclo em background (`cargas_fusion/auto_envio.py`,
     `APScheduler`) varre pré-carga recente e manda sozinho, sem clique —
     só pra pré-carga de **pedido único** (multi-pedido cai fora do
     escopo automático, só notifica Discord e fica esperando alguém
     mandar manual).

Só vale pra pré-carga de um único pedido — uma pré-carga com mais de um
pedido não tem como virar uma única entrega solta sem reintroduzir o
problema que esse modo resolve (agrupamento sem objeto que amarre os
pedidos). **Isso não é uma lacuna a preencher — é permanente.** Enquanto
o fluxo for "pedido solto, sem `saveCarga`", não existe payload que
agrupe mais de um pedido numa única entrega; suportar multi-pedido de
verdade exigiria voltar a formar carga empacotada (o caminho legado
abaixo), não uma evolução deste modo. `montar_payload_pre_carga_solta`
sempre devolve aviso bloqueante pra isso, e o ciclo automático só
registra/notifica (`cargas_fusion_precarga_multi_pedido`,
`GET /api/metricas`) — nunca tenta enviar. `GET /api/pre-cargas` já expõe `permite_envio_solto` pra tela
decidir quando mostrar o botão.

### As flags antigas (`MOSTRAR_CARGAS_CISS`, `SOMENTE_PEDIDOS_SOLTOS`) são legado — e já desligam o caminho antigo por padrão

Este serviço nasceu formando a carga ele mesmo: lia `RETIRADA_PRODUTOS`
(carga real já fechada no CISS) e mandava `saveCarga` empacotado
(`cargas[]`, com `entrega[]`, motorista, veículo sugeridos). Isso **não é
mais o fluxo corrente** — virou um caminho morto, mantido só pelas duas
flags abaixo, ambas já com o default que o desliga:

- `MOSTRAR_CARGAS_CISS` (default `false`) — liga de volta as rotas de
  carga real (`/api/cargas*`), bloqueadas (403) enquanto for `false`.
- `SOMENTE_PEDIDOS_SOLTOS` (default `true`) — bloqueia qualquer envio
  empacotado num `saveCarga` (carga real **e** pré-carga no modo bundle
  `PC_...`), mesmo que `MOSTRAR_CARGAS_CISS` seja religada. Só
  `/pre-cargas/.../enviar-solta` fica disponível enquanto for `true`.

Religar as duas é regressão deliberada pra um caso específico, não o
caminho recomendado — **não religue nenhuma das duas sem saber por quê**.
O código das rotas/payload de carga empacotada continua no repo (não foi
apagado, pra não perder histórico/capacidade de voltar), mas é código
morto em qualquer deploy que use o default. `GET /api/config` expõe as
duas pro frontend decidir o que esconder na tela, sem vazar a `Config`
inteira (que carrega credencial).

## Stack

Monolito: Flask serve a API e, em produção, o próprio frontend buildado —
um processo, uma origem, sem nginx na frente. `sqlite3` nativo (sem ORM,
sem migrations automáticas — `schema.sql` + `_migrar()` em `database.py`).
Redis só pra um lock (`redis-py`, evita o ciclo automático disparar em
dobro nos 2 workers do gunicorn — sem PVC, perder o estado num restart
não tem consequência real). Frontend em React + Vite + TypeScript +
Tailwind. Python 3.14.

## Subindo localmente

**Backend:**

```bash
python -m venv .venv
.venv/bin/pip install -r requirements.txt -r requirements-dev.txt
cp .env.example .env   # só infra (DATABASE_PATH etc.); o resto se configura na tela, ver abaixo
.venv/bin/python -c "from app import create_app; create_app().run(port=5050)"
```

**Frontend** (outro terminal, dev):

```bash
cd frontend
npm install
npm run dev   # :5173, com proxy de /api para :5050 (vite.config.ts)
```

**Produção:** `cd frontend && npm run build` gera `frontend/dist/`, que o
próprio Flask passa a servir (rota catch-all em `app.py`) — só precisa
rodar o backend depois disso, sem processo de frontend separado.

**Docker, pra testar o ciclo automático antes de produção** — em
particular o lock no Redis contra os 2 workers do gunicorn (a imagem já
roda `--workers 2`, igual produção). Ver os comentários no topo de
`docker-compose.dev.yml` pro passo a passo completo e as armadilhas já
confirmadas na prática (owner do bind mount do sqlite, Compose
carregando `.env` deste projeto sozinho). Resumo:

```bash
cp .env.development.example .env.development   # primeira vez só
mkdir -p data-dev && chmod 777 data-dev          # a imagem roda non-root
docker compose -f docker-compose.dev.yml up --build
docker compose -f docker-compose.dev.yml logs -f backend
```

Vazio, `.env.development` só prova o lock/scheduler sem tocar
CISS/Fusion de verdade. Pra um teste contra CISS DB2 real dentro do
Docker, falta mais uma peça: o clidriver proprietário da IBM, montado
como volume (`k8s/db2-driver.yaml` documenta o caminho/`odbcinst.ini`
esperado em produção) — sem ele, a conexão ODBC falha mesmo com
credenciais certas, só com "Conexão ODBC com o CISS DB2 falhou".

Testes do backend:

```bash
.venv/bin/python -m pytest -q
```

## Configuração: no banco, não no `.env`

Quase toda a configuração mora na tabela `configuracoes` do sqlite
(`configuracoes.py`) e é editada na aba **Administração** (só admin). O
ambiente (`.env`/k8s Secret) fica só com a infraestrutura do pod:

- `DATABASE_PATH` — onde está o sqlite (ovo e galinha: não dá pra estar
  no próprio banco).
- `PORT`, `LOG_LEVEL`.
- `REDIS_URL` — lock do ciclo automático e do rastreio contra os 2
  workers do gunicorn. Sem ele, envio automático e rastreio não podem
  ser ligados (a tela recusa).

O resto, com o mesmo nome das antigas variáveis de ambiente (detalhes de
cada uma na própria tela e em `configuracoes.CAMPOS`):

- **CISS, autenticação**: `CISS_API_URL`/`CISS_CA_BUNDLE`. A única lida
  ao vivo (o login lê a cada tentativa); todas as outras valem a partir
  do próximo reinício.
- **CISS DB2**: `CISS_DB_*`, leitura via ODBC, somente `SELECT` (guarda em
  `integrations/ciss.py::validate_readonly_query`). Todas ou nenhuma.
- **Fusion SOAP**: `FUSION_API_URL/LOGIN/SENHA/EMPRESA_ID`. **Portal**:
  `FUSION_PORTAL_URL/LOGIN/SENHA`. Todas ou nenhuma, por grupo.
- **Discord**: `DISCORD_WEBHOOK_URL` (erros) e
  `DISCORD_WEBHOOK_ATIVIDADE_URL` (atividade). Ver `CLAUDE.md`,
  "Discord: dois canais".
- **Recursos (sensíveis)**: `MOSTRAR_CARGAS_CISS`, `SOMENTE_PEDIDOS_SOLTOS`,
  `AUTO_ENVIO_PRE_CARGA_ATIVO`, `RASTREIO_INT_ERP_ATIVO`,
  `RASTREIO_INT_ERP_AUTOMATICO` (e `AUTO_ENVIO_PRE_CARGA_CORTE`). Mudar
  qualquer um pede confirmação explícita na tela, fica no histórico
  (`configuracoes_historico`) e gera aviso no canal de erros do Discord.
  `getIntErp` e `obtemEventosPorID` são destrutivos: nunca ligar o
  rastreio em dev apontando pro Fusion de produção sem querer consumir a
  fila de verdade.
- **Ciclos**: intervalos/janela do envio automático e do rastreio.
- `SECRET_KEY` — gerada sozinha na primeira subida e guardada no banco.

**Aplicar**: salvar grava no banco; o processo só usa depois de
reiniciar. O botão "Reiniciar agora" manda `SIGHUP` pro master do
gunicorn (workers novos releem a configuração, os antigos terminam com
calma, sem derrubar o pod). Fora do gunicorn, reinicie à mão.

**Validação**: ao salvar, a combinação inteira é validada (grupo pela
metade, flag sem o que ela exige, número inválido → 400, nada gravado).
No boot, um valor salvo inválido desliga só aquele recurso com um aviso
no log, em vez de derrubar o pod (sem pod não há tela pra corrigir).

**Segredos ficam em texto puro no sqlite** (decisão do negócio,
2026-11-27): a proteção é o acesso ao PVC. A API nunca devolve o valor de
um segredo (só se está definido), e o histórico nunca grava o valor.

**Migração de um deploy com `.env`**: na primeira subida com esta versão,
tudo que estiver no ambiente é copiado pro banco **uma vez só**
(`configuracoes.importar_ambiente`, marcador `_IMPORTADO_DO_AMBIENTE`),
inclusive `SECRET_KEY` (sessões abertas continuam valendo). Depois disso
o ambiente é ignorado pra essas chaves: pode limpar o Secret.

## Autenticação

### Setup inicial: o primeiro admin

Instalação nova (ou banco de antes dos admins) não tem admin nenhum, e
só admin concede acesso. Enquanto não houver admin ativo:

1. O boot gera um token de uso único e grava em `setup-token.txt`, ao
   lado do banco (no PVC). **O token nunca vai pro log**, só o caminho:
   `kubectl exec deploy/fusion-service-backend -- cat /app/data/setup-token.txt`.
2. A tela abre direto no setup (ou mostra "Fazer o setup inicial" sob o
   login, se a URL do CISS já está configurada): token, URL da API do
   CISS e um login do CISS.
3. Quem concluir vira admin (ou é promovido, se já estava na
   allow-list); a URL vai pra configuração; o token é apagado.

`GET /api/setup` (status) e `POST /api/setup` não pedem sessão; o token é
a proteção. Ver `auth/setup.py`.

### Login

Único caminho: `POST /api/login` com `{username, password}` — a allow-list
local (`usuarios_locais`) é consultada **antes** de qualquer chamada ao
CISS (usuário fora dela nunca gera tráfego pro CISS). Autentica contra o
CISS e devolve uma sessão de ~12h como `Authorization: Bearer <token>` —
sem cookie, token em `localStorage` no frontend, sobrevive a reload. No
carregamento, o frontend confere esse token contra `GET /api/me` antes de
assumir a sessão como válida (expirado ou usuário desativado na allow-list
cai de volta pro login, sem erro). `POST /api/logout` descarta o token
guardado.

**Allow-list (`usuarios_locais`)** — mantida manualmente, um grupo
pequeno:

```
POST  /api/usuarios             {username, ciss_code, name}   — concede ou reativa
GET   /api/usuarios                                            — lista quem tem acesso
PATCH /api/usuarios/<username>  {active?, admin?}             — ativa/desativa, dá/tira admin
```

Todas só admin (`admin_required`, papel conferido ao vivo no banco a cada
requisição, nunca confiado ao token). Nunca dá pra ficar sem nenhum
admin ativo (409). Também na aba Administração → Usuários.

## Motorista, veículo e cliente — sem cadastro local

Motorista e veículo não têm cadastro local: os dois são lidos ao vivo do
portal web do Fusion (não existe `consultarMotorista` no SOAP; veículo
tem `consultarVeiculo` no SOAP, mas o portal cobre o mesmo caso sem
precisar de outro cliente, mesma simetria com motorista). Isso só importa
pro caminho legado de carga empacotada (`entrega[]` referencia motorista
e veículo) — o envio de pedido solto não anexa nenhum dos dois.

Cliente também não tem cadastro — é sincronizado via `sendClientes` sob
demanda (ou confirmado via portal, quando configurado), marcado em
`fusion_clientes_sincronizados` pra não reenviar o cadastro em todo
envio. Só ajudante tem cadastro local (`fusion_ajudantes`) — não há
papel "ajudante" no Fusion para ler de volta, e só é relevante no
caminho legado.

## Toda tentativa de envio fica registrada

`cargas_fusion_fila` (carga empacotada, legado) /
`cargas_fusion_precarga_fila` (pré-carga, bundle ou solta — ver coluna
`modo`) — nada se perde num log; falha é visível e reenviável depois que
o cadastro for corrigido. O ciclo automático lê/grava na mesma
`cargas_fusion_precarga_fila`, então uma pré-carga já enviada manualmente
nunca é reenviada por ele (e vice-versa).

## Rotas de negócio

Todas atrás de `Authorization: Bearer <token>`. As marcadas **(legado)**
só respondem com `MOSTRAR_CARGAS_CISS=true`/`SOMENTE_PEDIDOS_SOLTOS=false`
— 403 com o default de produção.

```
GET    /api/config                                                  flags pro frontend (mostrar_cargas_ciss, somente_pedidos_soltos)

GET    /api/cargas                                                   (legado)
GET    /api/cargas/busca-documento                                   (legado)
GET    /api/empresas                                                 (legado)
GET    /api/cargas/<id_empresa>/<id_planilha>                        (legado)
POST   /api/cargas/<id_empresa>/<id_planilha>/enviar                 (legado, saveCarga empacotado)
POST   /api/cargas/<id_empresa>/<id_planilha>/marcar-integrada       (legado)
POST   /api/cargas/<id_empresa>/<id_planilha>/cancelar               (legado) cancelaCarga de carga ENVIADA

GET    /api/pre-cargas
GET    /api/pre-cargas/<id_empresa>/<id_precarga>
POST   /api/pre-cargas/<id_empresa>/<id_precarga>/enviar             (legado, modo bundle PC_...)
POST   /api/pre-cargas/<id_empresa>/<id_precarga>/enviar-solta       fluxo atual — saveEntregaServico solto
GET    /api/pre-cargas/fila
DELETE /api/pre-cargas/fila/<id>

GET    /api/pre-cargas/envio-automatico                              estado do ciclo (pausado?, última execução)
POST   /api/pre-cargas/envio-automatico/pausar
POST   /api/pre-cargas/envio-automatico/retomar
POST   /api/pre-cargas/envio-automatico/executar-agora               tick manual, mesmo lock do scheduler — 409 se AUTO_ENVIO_PRE_CARGA_ATIVO=false
GET    /api/pre-cargas/envio-automatico/execucoes                    histórico de ciclos (duração por etapa, pré-cargas mais lentas)

GET    /api/rastreio/int-erp                                         caixa de entrada do getIntErp (status, contagem, não confirmadas)
POST   /api/rastreio/int-erp/executar-agora                          tick manual do rastreio, mesmo lock — 409 se RASTREIO_INT_ERP_ATIVO=false

GET    /api/metricas                                                 enviadas/pendentes/falhas por dia, multi-pedido ignorado

GET    /api/fila                                                     (legado)
DELETE /api/fila/<id>                                                 (legado)

GET    /api/veiculos
GET    /api/motoristas

GET    /api/ajudantes
GET    /api/ajudantes/candidatos
POST   /api/ajudantes
PUT    /api/ajudantes/<id>
POST   /api/ajudantes/<id>/sincronizar
```

## Estrutura

```
app.py                  create_app() — monta clients, blueprints, agenda o ciclo automático, serve frontend/dist/ em produção
config.py                Config (dataclass) + loaders por grupo de env var, incl. flags legado e do ciclo automático
database.py / schema.sql get_db(), migração idempotente
docker-compose.dev.yml   infra de dev pra testar o lock Redis do ciclo automático (ver comentários no arquivo)
k8s/                      manifests de produção, incl. redis.yaml (lock) e db2-driver.yaml (clidriver IBM)
integrations/
  ciss.py                 leitura CISS DB2, reduzida aos métodos usados aqui
  ciss_escrita.py         única escrita no CISS DB2 — allow-list de tabela (DBA.{CARGAS,ENTREGAS,EVENTOS,ITENS_DEVOLVIDOS}_FUSION_TRACK)
  ciss_auth.py            login CISS (authenticate()) — isola o libciss, alpha e instável
  fusion.py                webservice SOAP do Fusion (saveCarga, saveEntregaServico, sendMotoristas, ...)
  fusion_portal.py         portal web do Fusion (busca/sugestão de motorista, checagem de cliente)
  discord.py               embeds + fila (rate limit) pros dois canais: erros e atividade
  auditoria.py             proxy dos clients de escrita → toda ação no canal de atividade
auth/
  tokens.py               esquema de token de sessão (HMAC, sem estado)
  service.py               login, allow-list
  decorators.py             login_required via Bearer
  routes.py                 /login, /me, /logout, /usuarios
cargas_fusion/
  service.py                lógica de negócio: cadastro local, montagem de payload, fila de envio
  auto_envio.py              ciclo automático de envio de pedido solto (lock Redis, janela, corte)
  rastreio.py                ciclo getIntErp → DBA.CARGAS_FUSION_TRACK → setIntErp
  rastreio_entregas.py       entregas do ciclo → DBA.ENTREGAS_FUSION_TRACK (NF resolvida no CISS por formato de pedido)
  rastreio_eventos.py        eventos do app (obtemEventosPorID) → DBA.EVENTOS_FUSION_TRACK + ITENS_DEVOLVIDOS
  routes.py                  rotas HTTP, usa os clients acima
frontend/
  src/api.ts                 toda chamada HTTP, token em localStorage
  src/types.ts                tipos da API
  src/components/ui/          primitivas (button, input, label, card, dialog)
  src/tools/cargas_fusion/    telas e hooks — EnvioAutomaticoStatus.tsx (status/pausa do ciclo),
                               HistoricoPreCargaSection.tsx (fila de pré-carga enviada)
```

## Regras que não se negociam

- **CISS DB2 é somente leitura, com uma exceção estreita.** Leitura via
  `CissClient`, só `SELECT`, guardado em `validate_readonly_query`. A
  única escrita é `integrations/ciss_escrita.py`, restrita por allow-list
  de tabela (hoje `DBA.CARGAS_FUSION_TRACK` e `DBA.ENTREGAS_FUSION_TRACK`) em
  `validate_escrita_permitida`. `saveCarga` e companhia são escrita em
  outro sistema (SOAP do Fusion), não no CISS DB2.
- **A allow-list local é consultada antes do CISS.** Usuário fora dela
  nunca gera tráfego pro CISS.
- **Nenhum log registra senha, token ou header `Authorization`** — nem do
  CISS, nem do Fusion.
- **Sem ORM, sem SQLAlchemy, sem migrations.** `sqlite3` nativo,
  queries parametrizadas.
- **Nada com formato de SOAP/XML atravessa `integrations/fusion.py` em
  direção ao resto do projeto.** A fronteira devolve dict/lista já
  decodificados do JSON de retorno, nunca o envelope.
- **O ciclo automático nunca roda sem `AUTO_ENVIO_PRE_CARGA_ATIVO=true`
  explícito, e nunca sem `REDIS_URL`** quando ativo — nenhum ambiente
  começa a mandar nada pro Fusion sozinho sem alguém ligar deliberadamente.

Ver `CLAUDE.md` para o mapeamento campo a campo entre CISS e Fusion, os
formatos de resposta do Fusion e as decisões de desenho que não são
óbvias lendo só o código.
