"""Acesso ao SQLite do fusion-service. sqlite3 nativo, sem ORM."""

from __future__ import annotations

import sqlite3
from pathlib import Path

from flask import Flask, current_app, g

SCHEMA_PATH = Path(__file__).parent / "schema.sql"


def connect(path: str | Path) -> sqlite3.Connection:
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def _colunas(conn: sqlite3.Connection, tabela: str) -> set[str]:
    return {row["name"] for row in conn.execute(f"PRAGMA table_info({tabela})")}


def _tabela_existe(conn: sqlite3.Connection, tabela: str) -> bool:
    achado = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", (tabela,)
    ).fetchone()
    return achado is not None


def _migrar(conn: sqlite3.Connection) -> None:
    """Idempotente: roda em todo boot, só altera o que ainda não existe —
    é onde `ALTER TABLE ... ADD COLUMN` entra quando uma coluna nova chega
    depois do release inicial deste serviço.

    `veiculo_id` → `veiculo_codigo_erp`/`veiculo_descricao`: a migração do
    veículo pro portal do Fusion (sem cadastro local) trocou essas colunas
    em `schema.sql`, mas `CREATE TABLE IF NOT EXISTS` é no-op numa tabela
    que já existe — um banco criado antes dessa mudança continuava com a
    coluna velha pra sempre, e todo INSERT/UPDATE que já fala
    `veiculo_codigo_erp` quebraria com "no such column". `veiculo_id`
    fica, sem uso — sqlite3 não tem `DROP COLUMN` barato, e não há dado
    nela que valha migrar (era só uma FK pra uma tabela que não existe
    mais).

    `modo`: coluna nova pro envio "solto" de pré-carga de pedido único
    (só `saveEntregaServico`, sem `saveCarga`) — banco existente nunca
    tinha essa coluna, mesmo caso do `veiculo_codigo_erp` acima.

    `usuarios_locais.admin`: papel de admin (setup inicial, configuração em
    banco). Banco existente começa sem admin nenhum — o setup inicial
    (`auth/setup.py`) fica disponível até alguém reivindicar."""
    if _tabela_existe(conn, "usuarios_locais") and "admin" not in _colunas(conn, "usuarios_locais"):
        conn.execute("ALTER TABLE usuarios_locais ADD COLUMN admin INTEGER NOT NULL DEFAULT 0")
    if _tabela_existe(conn, "cargas_fusion_entrega_track"):
        colunas = _colunas(conn, "cargas_fusion_entrega_track")
        # Vínculo romaneio ↔ carga do CISS (cargas_fusion/rastreio_cargas_ciss.py).
        if "cargas_ciss" not in colunas:
            conn.execute("ALTER TABLE cargas_fusion_entrega_track ADD COLUMN cargas_ciss TEXT")
        if "cargas_ciss_em" not in colunas:
            conn.execute("ALTER TABLE cargas_fusion_entrega_track ADD COLUMN cargas_ciss_em TEXT")
    if _tabela_existe(conn, "cargas_fusion_fila"):
        _migrar_fila_cancelada(conn)
    _migrar_entrega_deposito(conn)
    if _tabela_existe(conn, "cargas_fusion_precarga_fila"):
        colunas = _colunas(conn, "cargas_fusion_precarga_fila")
        if "veiculo_codigo_erp" not in colunas:
            conn.execute("ALTER TABLE cargas_fusion_precarga_fila ADD COLUMN veiculo_codigo_erp TEXT")
        if "veiculo_descricao" not in colunas:
            conn.execute("ALTER TABLE cargas_fusion_precarga_fila ADD COLUMN veiculo_descricao TEXT")
        if "modo" not in colunas:
            conn.execute(
                "ALTER TABLE cargas_fusion_precarga_fila "
                "ADD COLUMN modo TEXT NOT NULL DEFAULT 'BUNDLE' CHECK (modo IN ('BUNDLE', 'SOLTA'))"
            )


_CHECK_FILA_ANTIGO = "CHECK (status IN ('PENDENTE', 'ENVIADA'))"
_CHECK_FILA_NOVO = "CHECK (status IN ('PENDENTE', 'ENVIADA', 'CANCELADA'))"


def _migrar_entrega_deposito(conn: sqlite3.Connection) -> None:
    """A primeira versão da Entrega Depósito formava o lote na geração
    (`lote_id NOT NULL`); agora cada "Gravar" registra uma pré-carga ainda
    sem lote. sqlite não altera NOT NULL: recria a tabela copiando o que
    houver."""
    if not _tabela_existe(conn, "entrega_deposito_lote_precarga"):
        return
    info = {row["name"]: row for row in conn.execute("PRAGMA table_info(entrega_deposito_lote_precarga)")}
    if info["lote_id"]["notnull"] or "usuario" not in info:
        _recriar_lote_precarga(conn)
    if _tabela_existe(conn, "entrega_deposito_lote"):
        colunas_lote = _colunas(conn, "entrega_deposito_lote")
        # Roteirização automática depois do envio (atualizaSeqRomaneio).
        for coluna, tipo in (("romaneio_id", "INTEGER"), ("roteirizado_em", "TEXT"), ("roteirizacao_erro", "TEXT")):
            if coluna not in colunas_lote:
                conn.execute(f"ALTER TABLE entrega_deposito_lote ADD COLUMN {coluna} {tipo}")
    colunas = _colunas(conn, "entrega_deposito_lote_precarga")
    # "Não aplicável": pré-carga desta tela que não vai ao Fusion.
    if "nao_aplicavel_em" not in colunas:
        conn.execute("ALTER TABLE entrega_deposito_lote_precarga ADD COLUMN nao_aplicavel_em TEXT")
    if "nao_aplicavel_por" not in colunas:
        conn.execute("ALTER TABLE entrega_deposito_lote_precarga ADD COLUMN nao_aplicavel_por TEXT")


def _recriar_lote_precarga(conn: sqlite3.Connection) -> None:
    conn.execute("ALTER TABLE entrega_deposito_lote_precarga RENAME TO entrega_deposito_lote_precarga_old")
    conn.execute("DROP INDEX IF EXISTS idx_entrega_deposito_lote_precarga_lote")
    conn.execute(
        "CREATE TABLE entrega_deposito_lote_precarga ("
        "lote_id INTEGER REFERENCES entrega_deposito_lote (id), id_empresa INTEGER NOT NULL, "
        "id_precarga INTEGER NOT NULL, descricao TEXT NOT NULL, usuario TEXT, "
        "criado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY (id_empresa, id_precarga))"
    )
    conn.execute(
        "INSERT INTO entrega_deposito_lote_precarga (lote_id, id_empresa, id_precarga, descricao) "
        "SELECT lote_id, id_empresa, id_precarga, descricao FROM entrega_deposito_lote_precarga_old"
    )
    conn.execute("DROP TABLE entrega_deposito_lote_precarga_old")


def _migrar_fila_cancelada(conn: sqlite3.Connection) -> None:
    """Status `CANCELADA` + coluna `cancelada_em` (botão "Cancelar no
    Fusion"). sqlite não altera `CHECK` com `ALTER TABLE`: a tabela é
    recriada a partir do próprio SQL guardado em `sqlite_master` (mesma
    ordem de colunas, inclusive as que entraram por `ALTER` antes), só
    com o `CHECK` trocado, e os dados copiados."""
    sql = conn.execute(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'cargas_fusion_fila'"
    ).fetchone()["sql"]
    if _CHECK_FILA_ANTIGO in sql:
        sql_nova = sql.replace(_CHECK_FILA_ANTIGO, _CHECK_FILA_NOVO).replace(
            "cargas_fusion_fila", "cargas_fusion_fila_nova", 1
        )
        conn.execute(sql_nova)
        conn.execute("INSERT INTO cargas_fusion_fila_nova SELECT * FROM cargas_fusion_fila")
        conn.execute("DROP TABLE cargas_fusion_fila")
        conn.execute("ALTER TABLE cargas_fusion_fila_nova RENAME TO cargas_fusion_fila")
    if "cancelada_em" not in _colunas(conn, "cargas_fusion_fila"):
        conn.execute("ALTER TABLE cargas_fusion_fila ADD COLUMN cancelada_em TEXT")


def init_database(path: str | Path) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    conn = connect(path)
    try:
        with conn:
            conn.execute("BEGIN IMMEDIATE")
            _migrar(conn)
            conn.executescript(SCHEMA_PATH.read_text(encoding="utf-8"))
    finally:
        conn.close()


def get_db() -> sqlite3.Connection:
    if "db" not in g:
        g.db = connect(current_app.config["APP_CONFIG"].database_path)
    return g.db


def close_db(exception: BaseException | None = None) -> None:
    db = g.pop("db", None)
    if db is not None:
        db.close()


def init_app(app: Flask) -> None:
    app.teardown_appcontext(close_db)
    init_database(app.config["APP_CONFIG"].database_path)
