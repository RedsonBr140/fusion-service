"""Única fronteira de **escrita** deste serviço com o CISS DB2.

Até 2026-11 o CISS era somente leitura sem exceção. Passou a existir uma
exceção deliberada e estreita: as tabelas de rastreio que o próprio CISS
mantém para a Fusion (`DBA.*_FUSION_TRACK`), populadas a partir do
`getIntErp` e do `obtemEventosPorID` (ver `cargas_fusion/rastreio.py` e
`cargas_fusion/rastreio_eventos.py`). Todo o resto do CISS
continua somente leitura — `integrations/ciss.py::CissClient` não ganhou
nenhum caminho de escrita, e nunca deve ganhar.

A conexão usa o mesmo usuário do `CissClient` (hoje `DBA`, decisão do
negócio), então a permissão do DB2 **não** protege nada aqui — a
allow-list de tabelas abaixo é a única defesa. Este módulo também não
aceita SQL de fora: cada método público tem o seu SQL fixo, e
`validate_escrita_permitida` ainda confere esse SQL antes de executar,
pra que um erro de edição futuro (tabela errada, `DELETE` num `MERGE`)
falhe alto em vez de escrever.
"""

from __future__ import annotations

import logging
import re
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal, InvalidOperation
from typing import TYPE_CHECKING

from integrations.ciss import (
    CissDbError,
    CissDbUnavailable,
    _limpar,
    _load_driver,
    _normalizar_valor,
    validate_readonly_query,
)
from integrations.entrega_deposito import montar_produtos

if TYPE_CHECKING:
    from config import CissDbConfig

logger = logging.getLogger(__name__)

# Ampliar isto é decisão de negócio, não de código — ver CLAUDE.md
# ("Regras que não se negociam").
TABELAS_ESCRITA_PERMITIDAS = frozenset(
    {
        "DBA.CARGAS_FUSION_TRACK",
        "DBA.ENTREGAS_FUSION_TRACK",
        "DBA.EVENTOS_FUSION_TRACK",
        "DBA.ITENS_DEVOLVIDOS_FUSION_TRACK",
        "DBA.CARGAS_CISS_FUSION_TRACK",
        # Geração de pré-carga, cópia da aba Entrega Depósito do CISSPoder
        # (decisão do negócio, 2026-12-02 — ver CLAUDE.md, "Geração de
        # pré-carga no CISS"). Só o SQL fixo de `gravar_pre_cargas` escreve
        # nelas, na mesma sequência e colunas que a tela do CISSPoder.
        "DBA.CONFIG_CONTADOR",
        "DBA.PRE_CARGA",
        "DBA.PRE_CARGA_PROD",
        "DBA.PRECARGA_LOGISTICA_MOVIMENTO",
        "DBA.HISTORICO_LOGISTICA_MOVIMENTO",
    }
)

# DELETE só aqui (decisão do negócio, 2026-11-27): o vínculo romaneio ↔
# carga do CISS espelha o conteúdo atual do romaneio, e uma carga que sai
# dele precisa sair da tabela. Sempre `DELETE FROM ... WHERE ...` (nunca
# sem WHERE) — o único SQL que usa isto é `SQL_DELETE_CARGA_CISS_FUSION`,
# pela chave primária inteira.
TABELAS_DELETE_PERMITIDO = frozenset({"DBA.CARGAS_CISS_FUSION_TRACK"})

_VERBOS_PROIBIDOS_ESCRITA = frozenset(
    {
        "DELETE",
        "TRUNCATE",
        "CREATE",
        "ALTER",
        "DROP",
        "GRANT",
        "REVOKE",
        "CALL",
        "EXEC",
        "EXECUTE",
    }
)

_ALVO_ESCRITA = re.compile(
    r"(?:MERGE\s+INTO|INSERT\s+INTO|UPDATE)\s+([A-Z_][A-Z_0-9]*\s*\.\s*[A-Z_][A-Z_0-9]*)\b"
)
_ALVO_DELETE = re.compile(r"DELETE\s+FROM\s+([A-Z_][A-Z_0-9]*\s*\.\s*[A-Z_][A-Z_0-9]*)\b")
_PALAVRA = re.compile(r"[A-Z_][A-Z_0-9]*")


class EscritaNaoPermitida(CissDbError):
    """SQL de escrita fora da allow-list. Erro de programação, nunca de usuário."""


def validate_escrita_permitida(sql: str) -> None:
    limpo = _limpar(sql).strip()
    if limpo.endswith(";"):
        limpo = limpo[:-1].rstrip()
    if ";" in limpo:
        raise EscritaNaoPermitida("Comandos empilhados não são aceitos.")

    maiusculo = limpo.upper()
    proibidos = _VERBOS_PROIBIDOS_ESCRITA
    remocao = _ALVO_DELETE.match(maiusculo)
    if remocao is not None:
        tabela = re.sub(r"\s+", "", remocao.group(1))
        if tabela not in TABELAS_DELETE_PERMITIDO:
            raise EscritaNaoPermitida(f"DELETE não permitido em {tabela}")
        if not re.search(r"\bWHERE\b", maiusculo):
            raise EscritaNaoPermitida("DELETE sem WHERE não é aceito.")
        # O DELETE do começo é o próprio comando; qualquer outro verbo proibido não.
        proibidos = proibidos - {"DELETE"}
        resto = maiusculo[remocao.end():]
        if "DELETE" in set(_PALAVRA.findall(resto)):
            raise EscritaNaoPermitida("Comando rejeitado: DELETE")
        maiusculo = resto
    else:
        alvo = _ALVO_ESCRITA.match(maiusculo)
        if alvo is None:
            raise EscritaNaoPermitida("Só MERGE INTO / INSERT INTO / UPDATE (e DELETE onde permitido) são aceitos.")
        tabela = re.sub(r"\s+", "", alvo.group(1))
        if tabela not in TABELAS_ESCRITA_PERMITIDAS:
            raise EscritaNaoPermitida(f"Tabela fora da allow-list de escrita: {tabela}")

    encontrados = proibidos & set(_PALAVRA.findall(maiusculo))
    if encontrados:
        raise EscritaNaoPermitida(f"Comando rejeitado: {', '.join(sorted(encontrados))}")


# (coluna, tipo do CAST) — DB2 não aceita marcador `?` sem tipo dentro de
# `MERGE ... USING (VALUES ...)` (SQL0418N), por isso todo parâmetro vai
# com CAST explícito. Tipos/tamanhos lidos de SYSCAT.COLUMNS em produção.
COLUNAS_CARGAS_FUSION_TRACK: tuple[tuple[str, str], ...] = (
    ("IDCARGAFUSION", "INTEGER"),
    ("IDEMPRESA", "INTEGER"),
    ("DESTINO", "VARCHAR(45)"),
    ("STATUSROMANEIO", "INTEGER"),
    ("OBSERVACAO", "CLOB(1M)"),
    ("DATASAIDAPREVISTA", "TIMESTAMP"),
    ("IDMOTORISTA", "INTEGER"),
    ("PESO", "DECIMAL(10,3)"),
    ("CUSTO", "DECIMAL(10,3)"),
    ("CUSTOESTIMADO", "DECIMAL(10,3)"),
    ("VOLUME", "DECIMAL(10,3)"),
    ("VALORTOTAL", "DECIMAL(10,3)"),
    ("NUMEROENTREGAS", "INTEGER"),
    ("NUMEROCLIENTES", "INTEGER"),
    ("NUMEROCIDADES", "INTEGER"),
    ("CODIGOPRACAPRINCIPAL", "VARCHAR(45)"),
    ("IDVEICULO", "INTEGER"),
    ("CUSTOPEDAGIO", "DECIMAL(10,3)"),
    ("DATACANCELAMENTO", "TIMESTAMP"),
    ("DATAGRAVA", "TIMESTAMP"),
    ("DATAINICIO", "TIMESTAMP"),
    ("DATAPREVISTATERMINO", "TIMESTAMP"),
    ("DATATERMINO", "TIMESTAMP"),
    ("KMREALIZADO", "DECIMAL(18,7)"),
    ("KMPREVISTO", "DECIMAL(18,7)"),
    ("KMTOTAL", "DECIMAL(18,7)"),
)


def _sql_merge_cargas_fusion_track() -> str:
    nomes = [nome for nome, _ in COLUNAS_CARGAS_FUSION_TRACK]
    valores = ", ".join(f"CAST(? AS {tipo})" for _, tipo in COLUNAS_CARGAS_FUSION_TRACK)
    atualiza = ", ".join(f"T.{nome} = S.{nome}" for nome in nomes if nome != "IDCARGAFUSION")
    return (
        "MERGE INTO DBA.CARGAS_FUSION_TRACK T "
        f"USING (VALUES ({valores})) AS S ({', '.join(nomes)}) "
        "ON T.IDCARGAFUSION = S.IDCARGAFUSION "
        f"WHEN MATCHED THEN UPDATE SET {atualiza} "
        f"WHEN NOT MATCHED THEN INSERT ({', '.join(nomes)}) "
        f"VALUES ({', '.join('S.' + nome for nome in nomes)})"
    )


SQL_MERGE_CARGAS_FUSION_TRACK = _sql_merge_cargas_fusion_track()

# Chave do MERGE = índice único IUX_IDCARGAFUSION_IDPLANILHA (IDPLANILHA da
# NF + IDCARGAFUSION) — uma linha por NF por romaneio. `OBERSERVACAOENTREGA`
# é assim mesmo no DB2 (typo do schema, não corrigir aqui).
COLUNAS_ENTREGAS_FUSION_TRACK: tuple[tuple[str, str], ...] = (
    ("IDEMPRESA", "INTEGER"),
    ("IDPLANILHA", "INTEGER"),
    ("IDCARGAFUSION", "INTEGER"),
    ("NUMNOTA", "INTEGER"),
    ("STATUSENTREGA", "INTEGER"),
    ("DATAPREVISTAENTREGA", "TIMESTAMP"),
    ("DATAPREVISTAENTREGAATUALIZADA", "TIMESTAMP"),
    ("DATAREALENTREGA", "TIMESTAMP"),
    ("OBERSERVACAOENTREGA", "CLOB(1M)"),
    ("IDDEVOLUCAO", "INTEGER"),
    ("DESCRDEVOLUCAO", "VARCHAR(45)"),
    ("IDENTREGAFUSION", "INTEGER"),
)
_CHAVE_ENTREGAS = ("IDPLANILHA", "IDCARGAFUSION")


def _sql_merge_entregas_fusion_track() -> str:
    nomes = [nome for nome, _ in COLUNAS_ENTREGAS_FUSION_TRACK]
    valores = ", ".join(f"CAST(? AS {tipo})" for _, tipo in COLUNAS_ENTREGAS_FUSION_TRACK)
    atualiza = ", ".join(f"T.{nome} = S.{nome}" for nome in nomes if nome not in _CHAVE_ENTREGAS)
    return (
        "MERGE INTO DBA.ENTREGAS_FUSION_TRACK T "
        f"USING (VALUES ({valores})) AS S ({', '.join(nomes)}) "
        "ON T.IDPLANILHA = S.IDPLANILHA AND T.IDCARGAFUSION = S.IDCARGAFUSION "
        f"WHEN MATCHED THEN UPDATE SET {atualiza} "
        f"WHEN NOT MATCHED THEN INSERT ({', '.join(nomes)}) "
        f"VALUES ({', '.join('S.' + nome for nome in nomes)})"
    )


SQL_MERGE_ENTREGAS_FUSION_TRACK = _sql_merge_entregas_fusion_track()

# PK = IDEVENTOFUSION (`t15_id`); FK_EVENTOSFUSION_CARGAFUSION exige o
# romaneio em CARGAS_FUSION_TRACK antes.
COLUNAS_EVENTOS_FUSION_TRACK: tuple[tuple[str, str], ...] = (
    ("IDEVENTOFUSION", "INTEGER"),
    ("IDCARGAFUSION", "INTEGER"),
    ("IDENTREGAFUSION", "INTEGER"),
    ("DESCRICAO", "VARCHAR(45)"),
    ("KMATUAL", "DECIMAL(18,7)"),
    ("LATITUDE", "DECIMAL(18,7)"),
    ("LONGITUDE", "DECIMAL(18,7)"),
    ("DATAHORA", "TIMESTAMP"),
    ("OBSMOTORISTA", "VARCHAR(2000)"),
    ("DATAHORAREGISTRO", "TIMESTAMP"),
    ("IDMOTIVODEVOLUCAO", "INTEGER"),
    ("DESCRDEVOLUCAO", "VARCHAR(45)"),
    ("STATUS", "INTEGER"),  # t15_tipo, ver rastreio_eventos.TIPOS_EVENTO
    ("LINKFOTO", "VARCHAR(500)"),
)

# PK = (IDEVENTOFUSION, IDENTREGAFUSION, IDSUBPRODUTO); FK pro evento.
COLUNAS_ITENS_DEVOLVIDOS_FUSION_TRACK: tuple[tuple[str, str], ...] = (
    ("IDEVENTOFUSION", "INTEGER"),
    ("IDENTREGAFUSION", "INTEGER"),
    ("IDSUBPRODUTO", "INTEGER"),
    ("QTDORIGINAL", "DECIMAL(18,7)"),
    ("QTDDEVOLVIDO", "DECIMAL(18,7)"),
    ("IDMOTIVO", "INTEGER"),
    ("MOTIVODEVOLUCAO", "VARCHAR(200)"),
)


def _sql_merge(tabela: str, colunas: tuple[tuple[str, str], ...], chave: tuple[str, ...]) -> str:
    nomes = [nome for nome, _ in colunas]
    valores = ", ".join(f"CAST(? AS {tipo})" for _, tipo in colunas)
    atualiza = ", ".join(f"T.{nome} = S.{nome}" for nome in nomes if nome not in chave)
    on = " AND ".join(f"T.{nome} = S.{nome}" for nome in chave)
    return (
        f"MERGE INTO {tabela} T "
        f"USING (VALUES ({valores})) AS S ({', '.join(nomes)}) "
        f"ON {on} "
        f"WHEN MATCHED THEN UPDATE SET {atualiza} "
        f"WHEN NOT MATCHED THEN INSERT ({', '.join(nomes)}) "
        f"VALUES ({', '.join('S.' + nome for nome in nomes)})"
    )


SQL_MERGE_EVENTOS_FUSION_TRACK = _sql_merge(
    "DBA.EVENTOS_FUSION_TRACK", COLUNAS_EVENTOS_FUSION_TRACK, ("IDEVENTOFUSION",)
)
SQL_MERGE_ITENS_DEVOLVIDOS_FUSION_TRACK = _sql_merge(
    "DBA.ITENS_DEVOLVIDOS_FUSION_TRACK",
    COLUNAS_ITENS_DEVOLVIDOS_FUSION_TRACK,
    ("IDEVENTOFUSION", "IDENTREGAFUSION", "IDSUBPRODUTO"),
)


# Vínculo romaneio do Fusion ↔ carga do CISS (`RETIRADA_PRODUTOS`), muitos
# pra muitos: PK = as três colunas; FK pro romaneio em CARGAS_FUSION_TRACK.
# DDL em docs/ddl/CARGAS_CISS_FUSION_TRACK.sql. Ver
# cargas_fusion/rastreio_cargas_ciss.py.
COLUNAS_CARGAS_CISS_FUSION_TRACK: tuple[tuple[str, str], ...] = (
    ("IDEMPRESA", "INTEGER"),
    ("IDCARGACISS", "INTEGER"),
    ("IDCARGAFUSION", "INTEGER"),
)
CHAVE_CARGAS_CISS = ("IDEMPRESA", "IDCARGACISS", "IDCARGAFUSION")

# Toda coluna é chave: não há o que atualizar, só inserir se faltar.
SQL_INSERIR_CARGA_CISS_FUSION = (
    "MERGE INTO DBA.CARGAS_CISS_FUSION_TRACK T "
    "USING (VALUES (CAST(? AS INTEGER), CAST(? AS INTEGER), CAST(? AS INTEGER))) "
    "AS S (IDEMPRESA, IDCARGACISS, IDCARGAFUSION) "
    "ON T.IDEMPRESA = S.IDEMPRESA AND T.IDCARGACISS = S.IDCARGACISS AND T.IDCARGAFUSION = S.IDCARGAFUSION "
    "WHEN NOT MATCHED THEN INSERT (IDEMPRESA, IDCARGACISS, IDCARGAFUSION) "
    "VALUES (S.IDEMPRESA, S.IDCARGACISS, S.IDCARGAFUSION)"
)
SQL_DELETE_CARGA_CISS_FUSION = (
    "DELETE FROM DBA.CARGAS_CISS_FUSION_TRACK "
    "WHERE IDEMPRESA = ? AND IDCARGACISS = ? AND IDCARGAFUSION = ?"
)


# Chave de cada tabela, na ordem das colunas — usada pra casar a linha
# nova com a que já está no DB2 (`linha_identica`).
CHAVE_CARGAS = ("IDCARGAFUSION",)
CHAVE_ENTREGAS = _CHAVE_ENTREGAS
CHAVE_EVENTOS = ("IDEVENTOFUSION",)
CHAVE_ITENS_DEVOLVIDOS = ("IDEVENTOFUSION", "IDENTREGAFUSION", "IDSUBPRODUTO")

# CLOB é lido de volta truncado (`CAST(SUBSTR(..., 1, N) AS VARCHAR(N))`,
# ver `integrations/ciss.py`): texto nosso com N caracteres ou mais nunca é
# dado como igual — na dúvida, grava.
TAMANHO_LEITURA_CLOB = 4000


def chave_de(linha: Mapping[str, object], chave: tuple[str, ...]) -> tuple:
    return tuple(_comparavel(linha.get(nome), "INTEGER") for nome in chave)


def _comparavel(valor: object, tipo: str) -> object:
    """Os dois lados no mesmo formato: o que `mapear_*` produz (int,
    Decimal, datetime ingênuo, str) e o que volta do DB2 pelo `CissClient`
    (Decimal, str ISO com `-03:00` no lugar de datetime, str)."""
    if valor is None:
        return None
    if tipo.startswith("INTEGER"):
        try:
            return int(valor)
        except (TypeError, ValueError):
            return valor
    if tipo.startswith("DECIMAL"):
        escala = int(tipo.rstrip(")").split(",")[1])
        try:
            return Decimal(str(valor)).quantize(Decimal(1).scaleb(-escala))
        except (InvalidOperation, ValueError):
            return valor
    if tipo.startswith("TIMESTAMP"):
        if isinstance(valor, str):
            try:
                valor = datetime.fromisoformat(valor)
            except ValueError:
                return valor
        if isinstance(valor, datetime):
            return valor.replace(tzinfo=None, microsecond=0)
        return valor
    texto = str(valor).rstrip()
    return texto or None


def linha_identica(
    nova: Mapping[str, object], existente: Mapping[str, object] | None, colunas: tuple[tuple[str, str], ...]
) -> bool:
    """`True` só quando gravar `nova` não mudaria nada no DB2. Qualquer
    dúvida (linha ausente, coluna faltando, CLOB longo) é `False`: o custo
    de errar pra esse lado é só um MERGE a mais, como antes."""
    if existente is None:
        return False
    for nome, tipo in colunas:
        if nome not in existente:
            return False
        novo = nova.get(nome)
        if tipo.startswith("CLOB") and isinstance(novo, str) and len(novo) >= TAMANHO_LEITURA_CLOB:
            return False
        if _comparavel(novo, tipo) != _comparavel(existente[nome], tipo):
            return False
    return True


# --- Pré-carga (Entrega Depósito) -----------------------------------------
#
# Mesma sequência que a tela grava, capturada do package cache do DB2
# (docs/entrega-deposito-sql/gravacao_capturada.sql): trava a linha do
# contador, lê, devolve +N, e por item PRE_CARGA_PROD →
# PRECARGA_LOGISTICA_MOVIMENTO → HISTORICO_LOGISTICA_MOVIMENTO ('PRC').
# Colunas exatamente as que o CISSPoder manda; o resto do schema fica no
# default (IDRAMIFICACAO=1 e IDUSUARIO nulo no histórico, flags 'F' no
# PRE_CARGA) — igual à tela, que não tem essas colunas nos DataWindows.
CONTADOR_PRE_CARGA = "CTDPRECARGA"
SQL_CONTADOR_EXISTE = "SELECT COUNT(*) AS N FROM DBA.CONFIG_CONTADOR WHERE DESCRCONTADOR = ?"
SQL_CONTADOR_TRAVAR = "UPDATE DBA.CONFIG_CONTADOR SET DESCRCONTADOR = DESCRCONTADOR WHERE DESCRCONTADOR = ?"
SQL_CONTADOR_LER = "SELECT IDCONTADOR FROM DBA.CONFIG_CONTADOR WHERE DESCRCONTADOR = ?"
# DESCRLABEL não é reescrito (a tela regrava 'CONTADOR DE PRÉ-CARGA'): a base
# não é Unicode e o valor já está lá — reescrever só arriscaria o acento.
SQL_CONTADOR_AVANCAR = "UPDATE DBA.CONFIG_CONTADOR SET IDCONTADOR = ? WHERE DESCRCONTADOR = ?"
SQL_AGORA = "SELECT CURRENT TIMESTAMP AS AGORA FROM SYSIBM.SYSDUMMY1"
# FLAGENTREGABLOQUEADA não é coluna de PRODUTO_RETIRAR: a tela lê da
# PRODUTO_RETIRAR_SALDOS_VIEW (ramo de nota da pesquisa).
SQL_ITEM_RETIRAR = (
    "SELECT PR.FLAGENTREGUE, PR.IDEMPRESABAIXAEST, "
    "(SELECT MAX(V.FLAGENTREGABLOQUEADA) FROM DBA.PRODUTO_RETIRAR_SALDOS_VIEW V "
    " WHERE V.IDEMPRESA = PR.IDEMPRESA AND V.IDPLANILHA = PR.IDPLANILHA AND V.IDPRODUTO = PR.IDPRODUTO "
    " AND V.IDSUBPRODUTO = PR.IDSUBPRODUTO AND V.NUMSEQUENCIA = PR.NUMSEQUENCIA "
    " AND V.IDLOCALRETIRADA = PR.IDLOCALRETIRADA) AS FLAGENTREGABLOQUEADA "
    "FROM DBA.PRODUTO_RETIRAR PR "
    "WHERE PR.IDEMPRESA = ? AND PR.IDPLANILHA = ? AND PR.IDPRODUTO = ? AND PR.IDSUBPRODUTO = ? "
    "AND PR.NUMSEQUENCIA = ? AND PR.IDLOCALRETIRADA = ?"
)
# Pedido de venda: PRENOTA_LOGISTICA_MOVIMENTO pelo orçamento da pré-nota
# (mesma junção do CISS Agent, `PreCargaMovimentoSql.select_pedido_pre_carga`).
# Nota: NOTA_LOGISTICA_MOVIMENTO pela planilha da nota e a sequência do item
# (61 de 62 itens de nota das pré-cargas manuais de 2026-11 batem por
# NUMSEQUENCIA; NUMSEQUENCIAORIGEM fica de reserva).
SQL_MOV_LOGISTICA = (
    "SELECT COALESCE("
    "(SELECT PLM.IDMOVLOGISTICA FROM DBA.ORCAMENTO_PRE_NOTA OPN "
    " JOIN DBA.PRENOTA_LOGISTICA_MOVIMENTO PLM ON PLM.IDEMPRESA = OPN.IDEMPRESAPRENOTA "
    "  AND PLM.IDORCAMENTO = OPN.IDORCAMENTO "
    " WHERE OPN.IDEMPRESAPRENOTA = ? AND OPN.IDPLANILHAPRENOTA = ? AND PLM.IDPRODUTO = ? "
    " AND PLM.IDSUBPRODUTO = ? AND PLM.NUMSEQUENCIA = ? FETCH FIRST 1 ROW ONLY), "
    "(SELECT NLM.IDMOVLOGISTICA FROM DBA.NOTA_LOGISTICA_MOVIMENTO NLM "
    " WHERE NLM.IDEMPRESA = ? AND NLM.IDPLANILHA = ? AND NLM.NUMSEQUENCIA = ? FETCH FIRST 1 ROW ONLY), "
    "(SELECT NLM.IDMOVLOGISTICA FROM DBA.NOTA_LOGISTICA_MOVIMENTO NLM "
    " WHERE NLM.IDEMPRESA = ? AND NLM.IDPLANILHA = ? AND NLM.NUMSEQUENCIA = ? FETCH FIRST 1 ROW ONLY)"
    ") AS IDMOVLOGISTICA FROM SYSIBM.SYSDUMMY1"
)
SQL_MAX_HISTORICO = (
    "SELECT MAX(NUMSEQUENCIA) AS N FROM DBA.HISTORICO_LOGISTICA_MOVIMENTO WHERE IDMOVLOGISTICA = ?"
)
SQL_INSERT_PRE_CARGA = (
    "INSERT INTO DBA.PRE_CARGA (IDPRECARGA, DESCRPRECARGA, IDEMPRESA, IDUSUARIO, DTMOVIMENTO, "
    "FLAGCONFERIDA, DTALTERACAO) VALUES (?, ?, ?, ?, ?, 'F', ?)"
)
SQL_INSERT_PRE_CARGA_PROD = (
    "INSERT INTO DBA.PRE_CARGA_PROD (IDPRECARGA, IDPRODUTO, IDSUBPRODUTO, QTDPRODUTO, IDPLANILHAVENDA, "
    "NUMSEQUENCIAVENDA, IDPONTORETIRADA, IDEMPRESAVENDA, IDEMPRESABAIXAEST, ORDEMLANCAMENTO) "
    "VALUES (?, ?, ?, CAST(? AS DECIMAL(15,3)), ?, ?, ?, ?, ?, 1)"
)
SQL_INSERT_PRECARGA_LOGISTICA = (
    "INSERT INTO DBA.PRECARGA_LOGISTICA_MOVIMENTO (IDPRECARGA, IDEMPRESAVENDA, IDPLANILHAVENDA, "
    "NUMSEQUENCIAVENDA, IDPRODUTO, IDSUBPRODUTO, IDMOVLOGISTICA) VALUES (?, ?, ?, ?, ?, ?, ?)"
)
SQL_INSERT_HISTORICO_PRC = (
    "INSERT INTO DBA.HISTORICO_LOGISTICA_MOVIMENTO (IDMOVLOGISTICA, NUMSEQUENCIA, IDEMPRESA, IDDOCUMENTO, "
    "ORIGEMMOVIMENTO, IDPRODUTO, IDSUBPRODUTO, NUMSEQUENCIAPROD, QUANTIDADE, DTMOVIMENTO, NUMSEQUENCIAORIGEM) "
    "VALUES (?, ?, ?, ?, 'PRC', ?, ?, ?, CAST(? AS DECIMAL(12,3)), ?, ?)"
)
TAMANHO_DESCRICAO_PRE_CARGA = 30


class PreCargaRecusada(CissDbError):
    """A gravação não passou numa validação da tela original (saldo,
    entrega bloqueada, item já entregue, movimento logístico ausente).
    Nada foi gravado — a transação inteira volta."""


@dataclass(frozen=True)
class ItemPreCarga:
    """Um produto de um documento, como a grade de produtos da tela mostra
    (`PRODUTO_RETIRAR`): a chave do item mais a quantidade escolhida."""

    id_empresa_venda: int
    id_planilha: int
    id_produto: int
    id_subproduto: int
    numsequencia: int
    id_local_retirada: int
    id_empresa_estoque: int
    tipo_documento: str
    quantidade: Decimal


@dataclass(frozen=True)
class PreCargaNova:
    descricao: str
    itens: tuple[ItemPreCarga, ...]


def _chave_item(id_empresa, id_planilha, id_produto, id_subproduto, numsequencia, id_local) -> tuple:
    return (int(id_empresa), int(id_planilha), int(id_produto), int(id_subproduto), int(numsequencia), int(id_local))


def _params(linha: dict[str, object], colunas: tuple[tuple[str, str], ...]) -> list[object]:
    faltando = [nome for nome, _ in colunas if nome not in linha]
    if faltando:
        raise ValueError(f"Linha sem as colunas: {', '.join(faltando)}")
    return [linha[nome] for nome, _ in colunas]


class CissEscritaClient:
    """Uma conexão por escrita, com commit explícito (pyodbc abre em
    transação, `autocommit=False`) e rollback em qualquer falha."""

    def __init__(self, db: "CissDbConfig") -> None:
        self._db = db

    def upsert_carga_fusion_track(self, linha: dict[str, object]) -> None:
        """Upsert por `IDCARGAFUSION` (PK, = `t10_id` do Fusion). Toda
        coluna é sobrescrita no MATCHED — a pendência mais nova do Fusion
        é a fonte da verdade sobre o romaneio."""
        faltando = [nome for nome, _ in COLUNAS_CARGAS_FUSION_TRACK if nome not in linha]
        if faltando:
            raise ValueError(f"Linha sem as colunas: {', '.join(faltando)}")
        params = [linha[nome] for nome, _ in COLUNAS_CARGAS_FUSION_TRACK]
        self._executar(SQL_MERGE_CARGAS_FUSION_TRACK, params)

    def upsert_entrega_fusion_track(self, linha: dict[str, object]) -> None:
        """Upsert por `(IDPLANILHA, IDCARGAFUSION)` — uma linha por NF por
        romaneio; reenviar atualiza status/datas/observação."""
        faltando = [nome for nome, _ in COLUNAS_ENTREGAS_FUSION_TRACK if nome not in linha]
        if faltando:
            raise ValueError(f"Linha sem as colunas: {', '.join(faltando)}")
        params = [linha[nome] for nome, _ in COLUNAS_ENTREGAS_FUSION_TRACK]
        self._executar(SQL_MERGE_ENTREGAS_FUSION_TRACK, params)

    def gravar_evento_fusion_track(self, evento: dict[str, object], itens: Sequence[dict[str, object]] = ()) -> None:
        """Evento (upsert por `IDEVENTOFUSION`) + itens devolvidos dele
        (upsert pela PK), **numa transação só** — nunca evento gravado com
        metade dos itens."""
        comandos = [(SQL_MERGE_EVENTOS_FUSION_TRACK, _params(evento, COLUNAS_EVENTOS_FUSION_TRACK))]
        comandos += [
            (SQL_MERGE_ITENS_DEVOLVIDOS_FUSION_TRACK, _params(item, COLUNAS_ITENS_DEVOLVIDOS_FUSION_TRACK))
            for item in itens
        ]
        self._executar_lote(comandos)

    def sincronizar_cargas_ciss(
        self,
        id_carga_fusion: int,
        inserir: Sequence[tuple[int, int]],
        remover: Sequence[tuple[int, int]] = (),
    ) -> None:
        """Vínculos `(IDEMPRESA, IDCARGACISS)` de um romaneio: insere os que
        faltam e remove os que saíram, **numa transação só** — nunca um
        romaneio com metade da troca aplicada."""
        comandos = [
            (SQL_INSERIR_CARGA_CISS_FUSION, [int(empresa), int(carga), int(id_carga_fusion)])
            for empresa, carga in inserir
        ]
        comandos += [
            (SQL_DELETE_CARGA_CISS_FUSION, [int(empresa), int(carga), int(id_carga_fusion)])
            for empresa, carga in remover
        ]
        if comandos:
            self._executar_lote(comandos)

    def gravar_pre_cargas(self, pre_cargas: Sequence[PreCargaNova], id_usuario: int) -> list[int]:
        """Grava pré-cargas como a aba Entrega Depósito do CISSPoder, **todas
        numa transação só**: ou todas entram, ou nada (rollback). Devolve os
        `IDPRECARGA` na ordem recebida.

        Dentro da mesma transação, antes de escrever: trava o contador, relê
        o saldo de cada documento com o próprio SQL da tela
        (`d_carga_produtos`, saldo − pré-carga em aberto), e recusa
        (`PreCargaRecusada`) item já entregue, com entrega bloqueada
        (financeiro pendente), sem movimento logístico, ou quantidade acima
        do disponível — somando o mesmo item entre pré-cargas do lote."""
        if not pre_cargas:
            return []
        for pc in pre_cargas:
            if not pc.itens:
                raise PreCargaRecusada("Nenhum produto selecionado para efetuar a gravação!")
            descricao = (pc.descricao or "").strip()
            if not descricao:
                raise PreCargaRecusada("Informe a descrição da pré-carga.")
            if len(descricao) > TAMANHO_DESCRICAO_PRE_CARGA:
                raise PreCargaRecusada(f"Descrição da pré-carga passa de {TAMANHO_DESCRICAO_PRE_CARGA} caracteres.")
            if len({item.id_empresa_estoque for item in pc.itens}) != 1:
                raise PreCargaRecusada("Uma pré-carga não pode misturar empresas de estoque.")
            for item in pc.itens:
                if item.quantidade <= 0:
                    raise PreCargaRecusada("Gravação abortada! Nenhuma quantidade informada!")

        def executar(ler, escrever) -> list[int]:
            if int(ler(SQL_CONTADOR_EXISTE, [CONTADOR_PRE_CARGA])[0]["N"]) != 1:
                raise PreCargaRecusada("Contador CTDPRECARGA não encontrado em CONFIG_CONTADOR.")
            escrever(SQL_CONTADOR_TRAVAR, [CONTADOR_PRE_CARGA])
            proximo = int(ler(SQL_CONTADOR_LER, [CONTADOR_PRE_CARGA])[0]["IDCONTADOR"])
            escrever(SQL_CONTADOR_AVANCAR, [proximo + len(pre_cargas), CONTADOR_PRE_CARGA])
            agora = ler(SQL_AGORA, [])[0]["AGORA"]
            if isinstance(agora, str):
                agora = datetime.fromisoformat(agora).replace(tzinfo=None)

            # Saldo atual, com o SQL da tela, uma vez por documento.
            disponivel: dict[tuple, dict[str, object]] = {}
            documentos = {
                (item.id_empresa_estoque, item.id_planilha, item.tipo_documento, item.id_local_retirada)
                for pc in pre_cargas
                for item in pc.itens
            }
            for empresa, planilha, tipo, local in sorted(documentos):
                sql, params = montar_produtos(empresa, planilha, tipo, (local,))
                for linha in ler(sql, params):
                    chave = _chave_item(
                        linha["IDEMPRESA"], linha["IDPLANILHA"], linha["IDPRODUTO"],
                        linha["IDSUBPRODUTO"], linha["NUMSEQUENCIA"], linha["IDLOCALRETIRADA"],
                    )
                    disponivel[chave] = linha

            pedido: dict[tuple, Decimal] = {}
            for pc in pre_cargas:
                for item in pc.itens:
                    chave = _chave_item(
                        item.id_empresa_venda, item.id_planilha, item.id_produto,
                        item.id_subproduto, item.numsequencia, item.id_local_retirada,
                    )
                    pedido[chave] = pedido.get(chave, Decimal(0)) + Decimal(item.quantidade)
            for chave, quantidade in pedido.items():
                linha = disponivel.get(chave)
                rotulo = f"produto {chave[3]} (pré-nota {chave[1]}, sequência {chave[4]})"
                if linha is None:
                    raise PreCargaRecusada(f"Sem saldo a entregar para o {rotulo}.")
                saldo = Decimal(str(linha.get("QTDSALDODISP") or 0))
                if quantidade > saldo:
                    raise PreCargaRecusada(
                        f"Quantidade digitada é superior a quantidade disponível! ({rotulo}: {quantidade} > {saldo})"
                    )
                retirar = ler(SQL_ITEM_RETIRAR, list(chave))
                if not retirar:
                    raise PreCargaRecusada(f"Item não encontrado em PRODUTO_RETIRAR: {rotulo}.")
                if (retirar[0].get("FLAGENTREGUE") or "F").strip() == "T":
                    raise PreCargaRecusada(f"Item já entregue: {rotulo}.")
                if (retirar[0].get("FLAGENTREGABLOQUEADA") or "F").strip() == "T":
                    raise PreCargaRecusada(
                        f"Entrega bloqueada (valores financeiros pendentes): {rotulo}."
                    )

            ids: list[int] = []
            proxima_sequencia: dict[int, int] = {}
            for deslocamento, pc in enumerate(pre_cargas):
                id_precarga = proximo + deslocamento
                ids.append(id_precarga)
                id_empresa = int(pc.itens[0].id_empresa_estoque)
                escrever(
                    SQL_INSERT_PRE_CARGA,
                    [id_precarga, pc.descricao.strip().upper(), id_empresa, int(id_usuario), agora, agora],
                )
                for item in pc.itens:
                    chave = _chave_item(
                        item.id_empresa_venda, item.id_planilha, item.id_produto,
                        item.id_subproduto, item.numsequencia, item.id_local_retirada,
                    )
                    linha = disponivel[chave]
                    origem = linha.get("NUMSEQUENCIAORIGEM")
                    origem_ml = linha.get("NUMSEQUENCIAORIGEMML") or origem
                    mov = ler(
                        SQL_MOV_LOGISTICA,
                        [
                            item.id_empresa_venda, item.id_planilha, item.id_produto, item.id_subproduto, origem,
                            item.id_empresa_venda, item.id_planilha, item.numsequencia,
                            item.id_empresa_venda, item.id_planilha, origem,
                        ],
                    )[0]["IDMOVLOGISTICA"]
                    if mov is None:
                        raise PreCargaRecusada(
                            f"Movimento logístico não encontrado (produto {item.id_subproduto}, "
                            f"pré-nota {item.id_planilha}) — o CISS não gravaria o histórico."
                        )
                    mov = int(mov)
                    if mov not in proxima_sequencia:
                        maximo = ler(SQL_MAX_HISTORICO, [mov])[0]["N"]
                        proxima_sequencia[mov] = int(maximo or 0) + 1
                    sequencia = proxima_sequencia[mov]
                    proxima_sequencia[mov] += 1

                    quantidade = str(Decimal(item.quantidade).quantize(Decimal("0.001")))
                    escrever(
                        SQL_INSERT_PRE_CARGA_PROD,
                        [
                            id_precarga, item.id_produto, item.id_subproduto, quantidade, item.id_planilha,
                            item.numsequencia, item.id_local_retirada, item.id_empresa_venda, id_empresa,
                        ],
                    )
                    escrever(
                        SQL_INSERT_PRECARGA_LOGISTICA,
                        [
                            id_precarga, item.id_empresa_venda, item.id_planilha, item.numsequencia,
                            item.id_produto, item.id_subproduto, mov,
                        ],
                    )
                    escrever(
                        SQL_INSERT_HISTORICO_PRC,
                        [
                            mov, sequencia, item.id_empresa_venda, id_precarga, item.id_produto,
                            item.id_subproduto, item.numsequencia, quantidade, agora,
                            int(origem_ml) if origem_ml is not None else None,
                        ],
                    )
            return ids

        return self._transacao(executar)

    def _transacao(self, funcao):
        """Uma conexão, uma transação: `funcao(ler, escrever)` roda inteira
        e só então commit; qualquer exceção (inclusive `PreCargaRecusada`)
        faz rollback de tudo. `ler` só aceita leitura pura
        (`validate_readonly_query`), `escrever` só a allow-list."""
        driver = _load_driver()
        try:
            conexao = driver.connect(self._db.connection_string(), timeout=self._db.timeout)
        except driver.Error:
            logger.warning("Conexão ODBC (escrita) com o CISS DB2 falhou (%s em %s)", self._db.database, self._db.host)
            raise CissDbUnavailable from None

        cursor = conexao.cursor()

        def ler(sql: str, params: Sequence[object]) -> list[dict[str, object]]:
            validate_readonly_query(sql)
            cursor.execute(sql, list(params))
            if cursor.description is None:
                return []
            colunas = [coluna[0] for coluna in cursor.description]
            return [
                {coluna: _normalizar_valor(valor) for coluna, valor in zip(colunas, linha)}
                for linha in cursor.fetchall()
            ]

        def escrever(sql: str, params: Sequence[object]) -> None:
            validate_escrita_permitida(sql)
            cursor.execute(sql, list(params))

        try:
            resultado = funcao(ler, escrever)
            conexao.commit()
            return resultado
        except driver.Error as exc:
            self._rollback(conexao, driver)
            logger.warning("Escrita no CISS DB2 falhou (%s em %s): %s", self._db.database, self._db.host, exc)
            raise CissDbUnavailable(str(exc)) from None
        except BaseException:
            self._rollback(conexao, driver)
            raise
        finally:
            cursor.close()
            conexao.close()

    @staticmethod
    def _rollback(conexao, driver) -> None:
        try:
            conexao.rollback()
        except driver.Error:
            pass

    def _executar(self, sql: str, params: Sequence[object] = ()) -> None:
        self._executar_lote([(sql, params)])

    def _executar_lote(self, comandos: Sequence[tuple[str, Sequence[object]]]) -> None:
        """Todos os comandos numa conexão/transação: commit só no fim,
        rollback de tudo em qualquer falha. Cada SQL passa pela allow-list
        antes de abrir conexão."""
        for sql, _ in comandos:
            validate_escrita_permitida(sql)

        driver = _load_driver()
        try:
            conexao = driver.connect(self._db.connection_string(), timeout=self._db.timeout)
        except driver.Error:
            logger.warning(
                "Conexão ODBC (escrita) com o CISS DB2 falhou (%s em %s)",
                self._db.database,
                self._db.host,
            )
            raise CissDbUnavailable from None

        cursor = None
        try:
            cursor = conexao.cursor()
            for sql, params in comandos:
                cursor.execute(sql, params)
            conexao.commit()
        except driver.Error as exc:
            try:
                conexao.rollback()
            except driver.Error:
                pass
            # A mensagem do driver DB2 (SQLSTATE/SQLCODE) não carrega
            # credencial — é o que permite diagnosticar um CAST/overflow.
            logger.warning(
                "Escrita no CISS DB2 falhou (%s em %s): %s",
                self._db.database,
                self._db.host,
                exc,
            )
            raise CissDbUnavailable(str(exc)) from None
        finally:
            if cursor is not None:
                cursor.close()
            conexao.close()
