-- Schema do fusion-service. sqlite3 nativo, sem ORM, sem migrations
-- automáticas — colunas novas entram em `_migrar()` em database.py.

-- Allow-list de quem pode usar este serviço, mantida manualmente pela TI.
-- Não é sincronizada de `user_tools` do meta-natal: sincronizar recriaria
-- a dependência que a separação deste serviço existe para remover.
CREATE TABLE IF NOT EXISTS usuarios_locais (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    username    TEXT NOT NULL UNIQUE,
    ciss_code   TEXT UNIQUE,
    name        TEXT NOT NULL,
    active      INTEGER NOT NULL DEFAULT 1,
    -- Admin gerencia a allow-list e a configuração (tela "Administração").
    -- O primeiro admin sai do setup inicial (auth/setup.py).
    admin       INTEGER NOT NULL DEFAULT 0,
    created_at  TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Configuração da integração (configuracoes.py), no lugar do .env. Chaves
-- com o nome das antigas variáveis de ambiente; `_...` são internas.
-- Segredo em texto puro (decisão do negócio, 2026-11-27).
CREATE TABLE IF NOT EXISTS configuracoes (
    chave           TEXT PRIMARY KEY,
    valor           TEXT NOT NULL,
    atualizado_em   TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_por  TEXT
);

-- Quem mudou o quê. Segredo nunca tem o valor gravado aqui (NULL).
CREATE TABLE IF NOT EXISTS configuracoes_historico (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    chave           TEXT NOT NULL,
    valor_anterior  TEXT,
    valor_novo      TEXT,
    alterado_por    TEXT NOT NULL,
    alterado_em     TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Token de uso único do setup inicial (auth/setup.py). Existe só enquanto
-- não há nenhum admin ativo; uma linha só.
CREATE TABLE IF NOT EXISTS setup_inicial (
    id          INTEGER PRIMARY KEY CHECK (id = 1),
    token       TEXT NOT NULL,
    criado_em   TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Motorista e veículo não têm tabela própria: lidos ao vivo do portal web
-- do Fusion (integrations/fusion_portal.py), sem cadastro local — só o
-- codigo_erp escolhido fica gravado nas filas abaixo, como snapshot.

CREATE TABLE IF NOT EXISTS fusion_ajudantes (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    idclifor_ciss  INTEGER UNIQUE,
    codigo_erp     TEXT NOT NULL UNIQUE,
    nome           TEXT NOT NULL,
    ativo          INTEGER NOT NULL DEFAULT 1,
    created_at     TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at     TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS cargas_fusion_fila (
    id                    INTEGER PRIMARY KEY AUTOINCREMENT,
    id_empresa            INTEGER NOT NULL,
    id_planilha           INTEGER NOT NULL,
    status                TEXT NOT NULL DEFAULT 'PENDENTE' CHECK (status IN ('PENDENTE', 'ENVIADA', 'CANCELADA')),
    motivo                TEXT,
    avisos                TEXT NOT NULL DEFAULT '[]',
    tentativas            INTEGER NOT NULL DEFAULT 0,
    enviado_em            TEXT,
    integrada_manualmente INTEGER NOT NULL DEFAULT 0,
    -- cancelaCarga pela tela (cancelar_carga_enviada); zera num reenvio.
    cancelada_em          TEXT,
    created_at            TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at            TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (id_empresa, id_planilha)
);

-- Reenvio manual avulso de um pedido dentro de uma carga já enviada (ex.
-- cross-docking: pedido que veio de outra filial pra este CD em vez de ir
-- direto pro cliente final, sem suporte a isso no CISS/Fusion — alguém
-- precisa reenviar manualmente os itens que de fato seguem viagem). Nunca
-- forma uma carga nova no CISS (mexeria no histórico de verdade) nem chama
-- saveCarga de novo (upsert do Fusion pra um codigo_erp já existente não é
-- confirmado) — só saveEntregaServico, com podeformarcarga:"S", igual ao
-- modo solto de pré-carga (ver montar_payload_pre_carga_solta/SOLTA).
--
-- Cada reenvio é uma LINHA NOVA, nunca um upsert — ao contrário de
-- cargas_fusion_fila/cargas_fusion_precarga_fila (uma linha por carga/
-- pré-carga, reenviar sobrescreve). O ponto inteiro deste recurso é poder
-- reenviar o mesmo pedido mais de uma vez (ex. primeiro metade dos itens,
-- depois o resto), cada vez como uma entrega genuinamente separada no
-- Fusion — por isso o próprio `id` autoincrement desta tabela entra no
-- sufixo do pedido_erp gerado (`{id_planilha}R{id}`), garantindo um
-- pedido_erp novo e nunca repetido a cada reenvio (ver
-- `registrar_reenvio_pedido`/`montar_payload_carga_reenvio_solto` em
-- cargas_fusion/service.py).
CREATE TABLE IF NOT EXISTS cargas_fusion_reenvios (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    id_empresa       INTEGER NOT NULL,
    id_planilha      INTEGER NOT NULL,
    -- IDPLANILHADOCORI do pedido reenviado (a mesma chave de agrupamento
    -- de _agrupar_itens_por_pedido) — não IDORCAMENTO, que pode ser NULL.
    id_pedido_origem INTEGER NOT NULL,
    -- pedido_erp de fato usado na chamada ao Fusion — só preenchido depois
    -- de montar o payload (precisa do próprio `id` desta linha).
    pedido_erp       TEXT,
    -- JSON: lista de NUMSEQUENCIA (escopados a este pedido) que foram
    -- escolhidos pra este reenvio.
    itens            TEXT NOT NULL DEFAULT '[]',
    usuario          TEXT,
    status           TEXT NOT NULL DEFAULT 'PENDENTE' CHECK (status IN ('PENDENTE', 'ENVIADA')),
    motivo           TEXT,
    avisos           TEXT NOT NULL DEFAULT '[]',
    enviado_em       TEXT,
    created_at       TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS fusion_clientes_sincronizados (
    idclifor_ciss INTEGER PRIMARY KEY,
    created_at    TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS cargas_fusion_precarga_fila (
    id                    INTEGER PRIMARY KEY AUTOINCREMENT,
    id_empresa            INTEGER NOT NULL,
    id_precarga           INTEGER NOT NULL,
    codigo_erp            TEXT NOT NULL,
    motorista_codigo_erp  TEXT,
    motorista_nome        TEXT,
    veiculo_codigo_erp    TEXT,
    veiculo_descricao     TEXT,
    modo                  TEXT NOT NULL DEFAULT 'BUNDLE' CHECK (modo IN ('BUNDLE', 'SOLTA')),
    status                TEXT NOT NULL DEFAULT 'PENDENTE' CHECK (status IN ('PENDENTE', 'ENVIADA')),
    motivo                TEXT,
    avisos                TEXT NOT NULL DEFAULT '[]',
    tentativas            INTEGER NOT NULL DEFAULT 0,
    enviado_em            TEXT,
    created_at            TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at            TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (id_empresa, id_precarga)
);

-- Linha única (id=1): estado do ciclo automático de envio de pré-carga
-- solta (cargas_fusion/auto_envio.py). O lock contra os 2 workers do
-- gunicorn vive no Redis, não aqui — esta tabela é só config/estatística
-- compartilhada (pausa, última execução), sem disputa de concorrência
-- real.
CREATE TABLE IF NOT EXISTS cargas_fusion_auto_envio_estado (
    id                          INTEGER PRIMARY KEY CHECK (id = 1),
    pausado                     INTEGER NOT NULL DEFAULT 0,
    ultima_execucao_em          TEXT,
    ultima_execucao_duracao_ms  INTEGER,
    ultima_execucao_candidatas  INTEGER,
    ultima_execucao_enviadas    INTEGER,
    ultima_execucao_falhas      INTEGER,
    updated_at                  TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT OR IGNORE INTO cargas_fusion_auto_envio_estado (id) VALUES (1);

-- Pré-carga com mais de um pedido, vista pelo ciclo automático — nunca
-- enviada (só pedido único entra no envio automático), mas registrada
-- pra medir o impacto real e achar qual empresa comete isso mais. Uma
-- linha por pré-carga, não por tick do scheduler.
CREATE TABLE IF NOT EXISTS cargas_fusion_precarga_multi_pedido (
    id_empresa      INTEGER NOT NULL,
    id_precarga      INTEGER NOT NULL,
    qtd_pedidos      INTEGER NOT NULL,
    primeira_vez_em  TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ultima_vez_em    TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id_empresa, id_precarga)
);

-- Histórico de execuções do ciclo automático, pra diagnóstico de
-- desempenho ("qual etapa demorou mais, por quê") — uma linha por
-- ciclo, podada pra manter só as últimas 200 (ver
-- `auto_envio._podar_execucoes`). `breakdown` é JSON
-- `{"<cliente>.<metodo>": {"duracao_ms": N, "chamadas": N}}`, somado por
-- método de cliente (CISS/Fusion/portal) ao longo do ciclo inteiro.
-- `itens_lentos` é JSON, lista das pré-cargas mais lentas do ciclo (até
-- 10), cada uma com o método que dominou o tempo dela.
CREATE TABLE IF NOT EXISTS cargas_fusion_auto_envio_execucoes (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    executado_em   TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    duracao_ms     INTEGER NOT NULL,
    candidatas     INTEGER NOT NULL,
    enviadas       INTEGER NOT NULL,
    falhas         INTEGER NOT NULL,
    breakdown      TEXT NOT NULL DEFAULT '{}',
    itens_lentos   TEXT NOT NULL DEFAULT '[]'
);

-- Caixa de entrada do rastreio Fusion → CISS (cargas_fusion/rastreio.py).
-- `getIntErp` é destrutivo (a pendência sai da fila do Fusion ao ser
-- devolvida), então tudo que ele devolve é gravado cru aqui ANTES do
-- upsert em DBA.CARGAS_FUSION_TRACK — é o único registro do que foi
-- consumido. `status`: RECEBIDO → INTERNALIZADO (gravado no CISS) |
-- SUPERADO (pendência mais nova do mesmo romaneio já gravada) | IGNORADO
-- (tipo que o ERP não processa) | ERRO (retentado todo ciclo).
-- `confirmado_em`: setIntErp aceito — independente de `status`.
CREATE TABLE IF NOT EXISTS cargas_fusion_int_erp (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    codigo_int        INTEGER UNIQUE,
    tipo_int          TEXT,
    t10_id            INTEGER,
    payload           TEXT NOT NULL,
    status            TEXT NOT NULL DEFAULT 'RECEBIDO'
                      CHECK (status IN ('RECEBIDO', 'INTERNALIZADO', 'SUPERADO', 'IGNORADO', 'ERRO')),
    erro              TEXT,
    tentativas        INTEGER NOT NULL DEFAULT 0,
    confirmado_em     TEXT,
    confirmacao_erro  TEXT,
    recebido_em       TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at        TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_cargas_fusion_int_erp_t10 ON cargas_fusion_int_erp (t10_id, codigo_int);

-- Entregas do rastreio (cargas_fusion/rastreio_entregas.py): uma linha por
-- (romaneio, pedido) do ENTREGAS[] do getIntErp. `nfs` é o cache JSON das
-- NFs resolvidas no CISS (NF não muda depois de emitida). `situacao`:
-- PENDENTE (nunca processada) | GRAVADA (em DBA.ENTREGAS_FUSION_TRACK,
-- reatualizada enquanto o romaneio não termina) | SEM_NF (ainda sem NF no
-- CISS, retenta) | OUTRO_ROMANEIO (detalheEntrega aponta outro romaneio,
-- não grava) | IGNORADA (formato de pedido desconhecido) | ERRO (retenta).
CREATE TABLE IF NOT EXISTS cargas_fusion_entrega_track (
    t10_id          INTEGER NOT NULL,
    pedido_erp      TEXT NOT NULL,
    formato         TEXT,
    nfs             TEXT,
    status_entrega  INTEGER,
    situacao        TEXT NOT NULL DEFAULT 'PENDENTE'
                    CHECK (situacao IN ('PENDENTE', 'GRAVADA', 'SEM_NF', 'OUTRO_ROMANEIO', 'IGNORADA', 'ERRO')),
    erro            TEXT,
    tentativas      INTEGER NOT NULL DEFAULT 0,
    gravada_em      TEXT,
    atualizado_em   TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    -- Cargas do CISS que carregam este pedido, JSON [[IDEMPRESA, IDPLANILHA], ...]
    -- (rastreio_cargas_ciss). NULL = ainda não consultado; [] = consultado e
    -- ainda sem carga (pré-carga não formada), reconsultado depois.
    cargas_ciss     TEXT,
    cargas_ciss_em  TEXT,
    PRIMARY KEY (t10_id, pedido_erp)
);

-- Eventos do app do motorista (obtemEventosPorID → DBA.EVENTOS_FUSION_TRACK).
-- obtemEventosPorID é destrutivo: esta tabela é o único registro do que foi
-- consumido, inclusive o que fica fora do escopo (romaneio fora de
-- CARGAS_FUSION_TRACK). Ver cargas_fusion/rastreio_eventos.py.
CREATE TABLE IF NOT EXISTS cargas_fusion_evento (
    t15_id            INTEGER PRIMARY KEY,
    t10_id            INTEGER,
    tipo              INTEGER,
    payload           TEXT NOT NULL,
    itens_devolvidos  TEXT,
    itens_gravados    INTEGER,
    status            TEXT NOT NULL DEFAULT 'RECEBIDO'
                      CHECK (status IN ('RECEBIDO', 'GRAVADO', 'AGUARDANDO_ROMANEIO', 'FORA_DO_ESCOPO', 'ERRO')),
    erro              TEXT,
    tentativas        INTEGER NOT NULL DEFAULT 0,
    recebido_em       TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    gravado_em        TEXT,
    atualizado_em     TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_cargas_fusion_evento_status ON cargas_fusion_evento (status);
CREATE INDEX IF NOT EXISTS idx_cargas_fusion_evento_t10 ON cargas_fusion_evento (t10_id);

-- Entrega Depósito (cópia da aba do CISSPoder): cada "Gravar" grava uma
-- pré-carga no CISS (DBA.PRE_CARGA) e a registra aqui, ainda sem lote. O
-- envio ao Fusion junta as pré-cargas escolhidas num lote, que vai como uma
-- carga só (saveCarga, codigo_erp `PCL_{e}_{id}`). Pré-carga registrada aqui
-- nunca entra no envio automático solto (auto_envio pula quem está aqui).
-- Ver cargas_fusion/entrega_deposito.py.
CREATE TABLE IF NOT EXISTS entrega_deposito_lote (
    id                    INTEGER PRIMARY KEY AUTOINCREMENT,
    id_empresa            INTEGER NOT NULL,
    codigo_erp            TEXT,
    usuario               TEXT NOT NULL,
    id_usuario_ciss       INTEGER NOT NULL,
    status                TEXT NOT NULL DEFAULT 'GERADO'
                          CHECK (status IN ('GERADO', 'ENVIADO', 'FALHA')),
    motivo                TEXT,
    motorista_codigo_erp  TEXT,
    motorista_nome        TEXT,
    veiculo_codigo_erp    TEXT,
    veiculo_descricao     TEXT,
    tentativas            INTEGER NOT NULL DEFAULT 0,
    -- Roteirização automática depois do envio (atualizaSeqRomaneio).
    romaneio_id           INTEGER,
    roteirizado_em        TEXT,
    roteirizacao_erro     TEXT,
    criado_em             TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    enviado_em            TEXT,
    atualizado_em         TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS entrega_deposito_lote_precarga (
    lote_id      INTEGER REFERENCES entrega_deposito_lote (id),
    id_empresa   INTEGER NOT NULL,
    id_precarga  INTEGER NOT NULL,
    descricao    TEXT NOT NULL,
    usuario      TEXT,
    criado_em    TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    -- "Não aplicável": gravada aqui, mas não vai ao Fusion (some do envio).
    nao_aplicavel_em  TEXT,
    nao_aplicavel_por TEXT,
    PRIMARY KEY (id_empresa, id_precarga)
);
CREATE INDEX IF NOT EXISTS idx_entrega_deposito_lote_precarga_lote ON entrega_deposito_lote_precarga (lote_id);

-- "Mostrar Pré-cargas e Cargas": carga já formada no CISS (RETIRADA_PRODUTOS)
-- que vai no mesmo lote das pré-cargas — uma carga só no Fusion. Uma carga
-- entra em um lote só (PK).
CREATE TABLE IF NOT EXISTS entrega_deposito_lote_carga (
    lote_id      INTEGER NOT NULL REFERENCES entrega_deposito_lote (id),
    id_empresa   INTEGER NOT NULL,
    id_planilha  INTEGER NOT NULL,
    descricao    TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (id_empresa, id_planilha)
);
CREATE INDEX IF NOT EXISTS idx_entrega_deposito_lote_carga_lote ON entrega_deposito_lote_carga (lote_id);
