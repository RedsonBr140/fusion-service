"""Entrega Depósito: cópia da aba do CISSPoder que gera pré-carga, mais o
envio ao Fusion das pré-cargas geradas como **uma carga só** (lote).

Fluxo (decisão do negócio, 2026-12-02 — ver CLAUDE.md, "Geração de
pré-carga no CISS"):

1. pesquisa de documentos e produtos — o SQL da própria tela
   (`integrations/entrega_deposito.py`);
2. gravar: os "Produtos selecionados" viram **uma** pré-carga (podem vir
   de mais de um documento), gravada no CISS numa transação só
   (`CissEscritaClient.gravar_pre_cargas`), com `IDUSUARIO` = quem está
   logado nesta ferramenta. Fica registrada aqui, ainda sem lote (só pra
   `auto_envio` não mandá-la solta);
3. enviar: só as pré-cargas gravadas por esta tela, com o estado lido ao
   vivo do CISS (`listar_pre_cargas_disponiveis`) — pré-carga pode ser
   apagada ou alterada no CISSPoder.
   As escolhidas, reconferidas no CISS, viram um lote (`entrega_deposito_lote`)
   e vão ao Fusion — `saveEntregaServico` de cada pedido (código
   `{orc}_PC{id_precarga}`, o mesmo de uma pré-carga avulsa) e um
   `saveCarga` único (`PCL_{empresa}_{lote}`) com motorista e veículo
   escolhidos na tela. Cada pré-carga do lote fica `ENVIADA` em
   `cargas_fusion_precarga_fila`, então a carga que o CISS formar depois no
   Fechamento de Carga não reenvia os pedidos
   (`pedidos_cobertos_por_pre_carga`).

Pré-carga de um lote nunca entra no envio automático solto
(`pre_cargas_em_lote`, usado por `auto_envio`): mandaria o pedido solto
antes da carga que o lote vai formar.
"""

from __future__ import annotations

import json
import logging
import sqlite3
from collections.abc import Mapping, Sequence
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation

from cargas_fusion import service
from integrations.ciss_escrita import (
    TAMANHO_DESCRICAO_PRE_CARGA,
    ItemPreCarga,
    PreCargaNova,
    PreCargaRecusada,
)
from integrations.entrega_deposito import FiltroInvalido, FiltrosPesquisa
from integrations.fusion import FusionUnavailable

logger = logging.getLogger(__name__)


class LoteInvalido(ValueError):
    pass


# --- Entrada da tela -------------------------------------------------------


def _inteiros(valor) -> tuple[int, ...]:
    if valor in (None, ""):
        return ()
    if isinstance(valor, (int, str)):
        valor = [valor]
    try:
        return tuple(int(v) for v in valor if str(v).strip() != "")
    except (TypeError, ValueError):
        raise FiltroInvalido("Lista de códigos inválida.") from None


def _inteiro(valor) -> int | None:
    if valor in (None, ""):
        return None
    try:
        return int(valor)
    except (TypeError, ValueError):
        raise FiltroInvalido(f"Número inválido: {valor!r}.") from None


def _data(valor, rotulo: str) -> date:
    try:
        return date.fromisoformat(str(valor)[:10])
    except (TypeError, ValueError):
        raise FiltroInvalido(f"{rotulo} inválida.") from None


def _hora_texto(valor) -> str | None:
    texto = str(valor or "").strip()
    return texto or None


def filtros_da_requisicao(corpo: Mapping[str, object]) -> FiltrosPesquisa:
    texto = lambda chave: (str(corpo.get(chave) or "").strip() or None)  # noqa: E731
    tipo = texto("tipo_documento")
    if tipo is not None and tipo not in ("N", "E", "C", "O"):
        raise FiltroInvalido("Tipo de documento inválido.")
    return FiltrosPesquisa(
        empresas_estoque=_inteiros(corpo.get("empresas_estoque")),
        data_inicial=_data(corpo.get("data_inicial"), "Data inicial"),
        data_final=_data(corpo.get("data_final"), "Data final"),
        locais_retirada=_inteiros(corpo.get("locais_retirada")),
        empresas_venda=_inteiros(corpo.get("empresas_venda")),
        tipo_busca=(texto("tipo_busca") or "E"),
        hora_inicial=_hora_texto(corpo.get("hora_inicial")),
        hora_final=_hora_texto(corpo.get("hora_final")),
        cidades=_inteiros(corpo.get("cidades")),
        regioes=_inteiros(corpo.get("regioes")),
        tipo_documento=tipo,
        canal_venda=_inteiro(corpo.get("canal_venda")),
        documento=_inteiro(corpo.get("documento")),
        id_clifor=_inteiro(corpo.get("id_clifor")),
        bairro=texto("bairro"),
        endereco=texto("endereco"),
        subprodutos=_inteiros(corpo.get("subprodutos")),
        cep_inicial=_inteiro(corpo.get("cep_inicial")),
        cep_final=_inteiro(corpo.get("cep_final")),
        listas_presente=_inteiros(corpo.get("listas_presente")),
    )


def _item_da_requisicao(item: Mapping[str, object]) -> ItemPreCarga:
    try:
        return ItemPreCarga(
            id_empresa_venda=int(item["id_empresa_venda"]),
            id_planilha=int(item["id_planilha"]),
            id_produto=int(item["id_produto"]),
            id_subproduto=int(item["id_subproduto"]),
            numsequencia=int(item["numsequencia"]),
            id_local_retirada=int(item["id_local_retirada"]),
            id_empresa_estoque=int(item["id_empresa_estoque"]),
            tipo_documento=str(item["tipo_documento"]),
            quantidade=Decimal(str(item["quantidade"])),
        )
    except (KeyError, TypeError, ValueError, InvalidOperation):
        raise LoteInvalido("Item de pré-carga inválido.") from None


def pre_carga_da_requisicao(corpo: Mapping[str, object]) -> PreCargaNova:
    """`{"descricao": ..., "itens": [...]}` — os "Produtos selecionados" da
    tela viram **uma** pré-carga, como no `of_grava_precarga` (os itens podem
    vir de mais de um documento)."""
    itens = [_item_da_requisicao(i) for i in corpo.get("itens") or []]
    if not itens:
        raise LoteInvalido("Nenhum produto selecionado para efetuar a gravação!")
    if any(i.quantidade <= 0 for i in itens):
        raise LoteInvalido("Gravação abortada! Nenhuma quantidade informada!")
    if len({i.id_empresa_estoque for i in itens}) != 1:
        raise LoteInvalido("Uma pré-carga não pode misturar empresas de estoque.")
    return PreCargaNova(descricao=str(corpo.get("descricao") or ""), itens=tuple(itens))


# --- Lote (sqlite) ---------------------------------------------------------


def _linha_lote(conn: sqlite3.Connection, linha: sqlite3.Row) -> dict:
    pre_cargas = conn.execute(
        "SELECT id_empresa, id_precarga, descricao FROM entrega_deposito_lote_precarga "
        "WHERE lote_id = ? ORDER BY id_precarga",
        (linha["id"],),
    ).fetchall()
    cargas = conn.execute(
        "SELECT id_empresa, id_planilha, descricao FROM entrega_deposito_lote_carga "
        "WHERE lote_id = ? ORDER BY id_planilha",
        (linha["id"],),
    ).fetchall()
    return {
        "id": linha["id"],
        "id_empresa": linha["id_empresa"],
        "codigo_erp": linha["codigo_erp"],
        "usuario": linha["usuario"],
        "status": linha["status"],
        "motivo": linha["motivo"],
        "motorista_codigo_erp": linha["motorista_codigo_erp"],
        "motorista_nome": linha["motorista_nome"],
        "veiculo_codigo_erp": linha["veiculo_codigo_erp"],
        "veiculo_descricao": linha["veiculo_descricao"],
        "tentativas": linha["tentativas"],
        "romaneio_id": linha["romaneio_id"],
        "roteirizado_em": service._sqlite_utc_iso(linha["roteirizado_em"]),
        "roteirizacao_erro": linha["roteirizacao_erro"],
        "criado_em": service._sqlite_utc_iso(linha["criado_em"]),
        "enviado_em": service._sqlite_utc_iso(linha["enviado_em"]),
        "pre_cargas": [
            {"id_empresa": p["id_empresa"], "id_precarga": p["id_precarga"], "descricao": p["descricao"]}
            for p in pre_cargas
        ],
        "cargas": [
            {"id_empresa": c["id_empresa"], "id_planilha": c["id_planilha"], "descricao": c["descricao"]}
            for c in cargas
        ],
    }


def buscar_lote(conn: sqlite3.Connection, lote_id: int) -> dict | None:
    linha = conn.execute("SELECT * FROM entrega_deposito_lote WHERE id = ?", (lote_id,)).fetchone()
    return _linha_lote(conn, linha) if linha else None


def listar_lotes(conn: sqlite3.Connection, *, limite: int = 100) -> list[dict]:
    linhas = conn.execute(
        "SELECT * FROM entrega_deposito_lote ORDER BY id DESC LIMIT ?", (int(limite),)
    ).fetchall()
    return [_linha_lote(conn, linha) for linha in linhas]


def pre_cargas_em_lote(conn: sqlite3.Connection) -> set[tuple[int, int]]:
    return {
        (linha["id_empresa"], linha["id_precarga"])
        for linha in conn.execute("SELECT id_empresa, id_precarga FROM entrega_deposito_lote_precarga")
    }


def codigo_lote(id_empresa: int, lote_id: int) -> str:
    return f"PCL_{id_empresa}_{lote_id}"


def gerar_pre_carga(
    conn: sqlite3.Connection, escrita_client, pre_carga: PreCargaNova, *, usuario: str, id_usuario_ciss: int
) -> dict:
    """Grava a pré-carga no CISS e a registra aqui, ainda sem lote. O CISS
    vem primeiro: se o sqlite falhar depois, a pré-carga já existe lá — o
    log guarda o id pra registrar à mão."""
    (id_precarga,) = escrita_client.gravar_pre_cargas([pre_carga], id_usuario_ciss)
    id_empresa = pre_carga.itens[0].id_empresa_estoque
    logger.info("Entrega Depósito: pré-carga %s gravada no CISS por %s", id_precarga, usuario)
    with conn:
        conn.execute(
            "INSERT INTO entrega_deposito_lote_precarga (id_empresa, id_precarga, descricao, usuario) "
            "VALUES (?, ?, ?, ?)",
            (id_empresa, id_precarga, pre_carga.descricao.strip().upper(), usuario),
        )
    return {"id_empresa": id_empresa, "id_precarga": id_precarga, "descricao": pre_carga.descricao.strip().upper()}


DIAS_PRE_CARGAS_DISPONIVEIS = 30


def _descricao_ciss(linha: Mapping[str, object]) -> str:
    return str(linha.get("DESCRPRECARGA") or "").strip()


def listar_pre_cargas_disponiveis(
    conn: sqlite3.Connection, ciss_client, *, dias: int = DIAS_PRE_CARGAS_DISPONIVEIS
) -> list[dict]:
    """Pré-cargas que o envio ao Fusion oferece pra juntar num lote: só as
    gravadas por esta tela (sem lote, dos últimos `dias`), mas com o estado
    lido ao vivo do CISS — pré-carga pode ser apagada ou alterada no
    CISSPoder. Só aparece a que ainda existe lá, sem carga formada, de
    local com integração Fusion, e que não foi enviada por outro caminho."""
    limite = (datetime.now(timezone.utc) - timedelta(days=int(dias))).strftime("%Y-%m-%d %H:%M:%S")
    nossas = {
        (linha["id_empresa"], linha["id_precarga"])
        for linha in conn.execute(
            "SELECT id_empresa, id_precarga FROM entrega_deposito_lote_precarga "
            "WHERE lote_id IS NULL AND nao_aplicavel_em IS NULL AND criado_em >= ?",
            (limite,),
        )
    } - service.pre_cargas_ja_enviadas(conn)
    ids = sorted({p for _e, p in nossas})
    linhas: list[dict] = []
    for i in range(0, len(ids), 200):
        linhas += ciss_client.get_pre_cargas_sem_carga(ids=ids[i : i + 200])
    linhas.sort(key=lambda l: -l["IDPRECARGA"])
    return [
        {
            "id_empresa": linha["IDEMPRESA"],
            "id_precarga": linha["IDPRECARGA"],
            "descricao": _descricao_ciss(linha),
            "usuario": linha.get("NOMEUSUARIO") or (str(linha["IDUSUARIO"]) if linha.get("IDUSUARIO") else None),
            "criado_em": linha.get("DTMOVIMENTO"),
            "itens": linha.get("QTDITENS"),
            "documentos": linha.get("QTDDOCUMENTOS"),
        }
        for linha in linhas
        if (linha["IDEMPRESA"], linha["IDPRECARGA"]) in nossas
    ]


DIAS_CARGAS_DISPONIVEIS = 7
LIMITE_CARGAS_DISPONIVEIS = 300


def cargas_em_lote(conn: sqlite3.Connection) -> set[tuple[int, int]]:
    return {
        (linha["id_empresa"], linha["id_planilha"])
        for linha in conn.execute("SELECT id_empresa, id_planilha FROM entrega_deposito_lote_carga")
    }


def _descricao_carga(linha: Mapping[str, object]) -> str:
    destino = "/".join(str(p) for p in (linha.get("DESCRCIDADE"), linha.get("UF")) if p)
    return f"CARGA {linha['IDEMPRESA']}_{linha['IDPLANILHA']}" + (f" - {destino}" if destino else "")


def listar_cargas_disponiveis(
    conn: sqlite3.Connection, ciss_client, *, dias: int = DIAS_CARGAS_DISPONIVEIS, agora: datetime | None = None
) -> list[dict]:
    """"Mostrar Pré-cargas e Cargas": cargas já formadas no CISS (Fechamento
    de Carga) que podem ir no mesmo lote das pré-cargas. Mesmo recorte da
    listagem de cargas (`GET /api/cargas`): local com integração Fusion, com
    ao menos um pedido resolvido, ainda não enviada — e aqui, fora de
    qualquer lote."""
    agora = agora or datetime.now()
    cargas = ciss_client.get_cargas(
        agora - timedelta(days=int(dias)), agora, limite=LIMITE_CARGAS_DISPONIVEIS, apenas_fusion=True
    )
    com_pedido = ciss_client.get_cargas_com_pedido_resolvido([(c["IDEMPRESA"], c["IDPLANILHA"]) for c in cargas])
    fora = service.cargas_ja_enviadas(conn) | cargas_em_lote(conn)
    return [
        {
            "id_empresa": c["IDEMPRESA"],
            "id_planilha": c["IDPLANILHA"],
            "descricao": _descricao_carga(c),
            "motorista": c.get("NOME_MOTORISTA") or None,
            "placa": c.get("PLACATRANSP") or None,
            "criado_em": c.get("DTALTERACAO") or c.get("DTMOVIMENTO"),
        }
        for c in cargas
        if (c["IDEMPRESA"], c["IDPLANILHA"]) in com_pedido and (c["IDEMPRESA"], c["IDPLANILHA"]) not in fora
    ]


def listar_nao_aplicaveis(conn: sqlite3.Connection, *, limite: int = 200) -> list[dict]:
    """Pré-cargas desta tela marcadas "Não aplicável" (não vão ao Fusion),
    mais recentes primeiro — pra poder desfazer a marcação."""
    return [
        {
            "id_empresa": linha["id_empresa"],
            "id_precarga": linha["id_precarga"],
            "descricao": linha["descricao"],
            "usuario": linha["usuario"],
            "criado_em": service._sqlite_utc_iso(linha["criado_em"]),
            "nao_aplicavel_em": service._sqlite_utc_iso(linha["nao_aplicavel_em"]),
            "nao_aplicavel_por": linha["nao_aplicavel_por"],
        }
        for linha in conn.execute(
            "SELECT * FROM entrega_deposito_lote_precarga WHERE lote_id IS NULL AND nao_aplicavel_em IS NOT NULL "
            "ORDER BY nao_aplicavel_em DESC, id_precarga DESC LIMIT ?",
            (int(limite),),
        )
    ]


def marcar_nao_aplicavel(
    conn: sqlite3.Connection, chaves: Sequence[tuple[int, int]], *, usuario: str, nao_aplicavel: bool = True
) -> int:
    """Tira (ou devolve, com `nao_aplicavel=False`) pré-cargas desta tela do
    envio ao Fusion. Só mexe no sqlite — a pré-carga continua no CISS — e
    nunca numa que já está num lote. Continua fora do envio automático
    solto de qualquer jeito (`pre_cargas_em_lote`)."""
    if not chaves:
        raise LoteInvalido("Selecione ao menos uma pré-carga.")
    chaves = [(int(e), int(p)) for e, p in chaves]
    with conn:
        for id_empresa, id_precarga in chaves:
            linha = conn.execute(
                "SELECT lote_id FROM entrega_deposito_lote_precarga WHERE id_empresa = ? AND id_precarga = ?",
                (id_empresa, id_precarga),
            ).fetchone()
            if linha is None:
                raise LoteInvalido(f"Pré-carga {id_precarga} não foi gerada por esta tela.")
            if linha["lote_id"] is not None:
                raise LoteInvalido(f"Pré-carga {id_precarga} já está no lote {linha['lote_id']}.")
        if nao_aplicavel:
            conn.executemany(
                "UPDATE entrega_deposito_lote_precarga SET nao_aplicavel_em = CURRENT_TIMESTAMP, "
                "nao_aplicavel_por = ? WHERE id_empresa = ? AND id_precarga = ?",
                [(usuario, e, p) for e, p in chaves],
            )
        else:
            conn.executemany(
                "UPDATE entrega_deposito_lote_precarga SET nao_aplicavel_em = NULL, nao_aplicavel_por = NULL "
                "WHERE id_empresa = ? AND id_precarga = ?",
                chaves,
            )
    logger.info(
        "Entrega Depósito: %s %s pré-carga(s) %s",
        usuario,
        "marcou como não aplicável" if nao_aplicavel else "devolveu ao envio",
        [p for _e, p in chaves],
    )
    return len(chaves)


def _pre_cargas_ja_em_lote(conn: sqlite3.Connection) -> set[tuple[int, int]]:
    return {
        (linha["id_empresa"], linha["id_precarga"])
        for linha in conn.execute(
            "SELECT id_empresa, id_precarga FROM entrega_deposito_lote_precarga WHERE lote_id IS NOT NULL"
        )
    }


def _pre_cargas_para_lote(conn, ciss_client, chaves: Sequence[tuple[int, int]]) -> list[dict]:
    """Confere no CISS, na hora, cada pré-carga escolhida: ainda existe,
    ainda sem carga — e aqui, que não está em outro lote."""
    if not chaves:
        return []
    chaves = [(int(e), int(p)) for e, p in chaves]
    no_ciss = {
        (linha["IDEMPRESA"], linha["IDPRECARGA"]): linha
        for linha in ciss_client.get_pre_cargas_sem_carga(ids=[p for _e, p in chaves])
    }
    em_lote = _pre_cargas_ja_em_lote(conn)
    enviadas = service.pre_cargas_ja_enviadas(conn)
    nossas = pre_cargas_em_lote(conn)  # toda pré-carga gravada por esta tela
    nao_aplicaveis = {(p["id_empresa"], p["id_precarga"]) for p in listar_nao_aplicaveis(conn)}
    pre_cargas = []
    for chave in chaves:
        id_precarga = chave[1]
        if chave not in nossas:
            raise LoteInvalido(f"Pré-carga {id_precarga} não foi gerada por esta tela.")
        if chave in nao_aplicaveis:
            raise LoteInvalido(f"Pré-carga {id_precarga} está marcada como não aplicável.")
        if chave in em_lote:
            raise LoteInvalido(f"Pré-carga {id_precarga} já está em outro lote.")
        if chave in enviadas:
            raise LoteInvalido(f"Pré-carga {id_precarga} já foi enviada ao Fusion.")
        linha = no_ciss.get(chave)
        if linha is None:
            raise LoteInvalido(
                f"Pré-carga {id_precarga} não existe mais no CISS, já virou carga ou não é de "
                "local com integração Fusion. Atualize a lista."
            )
        pre_cargas.append({"id_empresa": chave[0], "id_precarga": id_precarga, "descricao": _descricao_ciss(linha)})
    return sorted(pre_cargas, key=lambda p: p["id_precarga"])


def _cargas_para_lote(conn, ciss_client, chaves: Sequence[tuple[int, int]]) -> list[dict]:
    """Confere cada carga escolhida: existe no CISS, não foi enviada ao
    Fusion (por nenhum caminho) e não está em outro lote."""
    chaves = [(int(e), int(p)) for e, p in chaves]
    enviadas = service.cargas_ja_enviadas(conn)
    em_lote = cargas_em_lote(conn)
    cargas = []
    for id_empresa, id_planilha in chaves:
        codigo = f"{id_empresa}_{id_planilha}"
        if (id_empresa, id_planilha) in enviadas:
            raise LoteInvalido(f"Carga {codigo} já foi enviada ao Fusion.")
        if (id_empresa, id_planilha) in em_lote:
            raise LoteInvalido(f"Carga {codigo} já está em outro lote.")
        detalhe = ciss_client.get_carga_detalhe(id_empresa, id_planilha)
        if detalhe is None:
            raise LoteInvalido(f"Carga {codigo} não existe no CISS. Atualize a lista.")
        cargas.append({"id_empresa": id_empresa, "id_planilha": id_planilha, "descricao": _descricao_carga(detalhe)})
    return sorted(cargas, key=lambda c: c["id_planilha"])


def lote_provisorio(
    conn: sqlite3.Connection,
    ciss_client,
    chaves: Sequence[tuple[int, int]],
    cargas: Sequence[tuple[int, int]] = (),
) -> dict:
    """O lote como ficaria, sem gravar nada — pra conferir antes de enviar.
    `cargas` só vem com "Mostrar Pré-cargas e Cargas" marcado."""
    if not chaves and not cargas:
        raise LoteInvalido("Selecione ao menos uma pré-carga.")
    pre_cargas = _pre_cargas_para_lote(conn, ciss_client, chaves)
    cargas_lote = _cargas_para_lote(conn, ciss_client, cargas)
    empresas = {p["id_empresa"] for p in pre_cargas} | {c["id_empresa"] for c in cargas_lote}
    if len(empresas) != 1:
        raise LoteInvalido("Um lote não pode misturar empresas.")
    return {"id": 0, "id_empresa": empresas.pop(), "pre_cargas": pre_cargas, "cargas": cargas_lote}


def criar_lote(
    conn: sqlite3.Connection, provisorio: Mapping[str, object], *, usuario: str, id_usuario_ciss: int
) -> dict:
    """Grava o lote de um `lote_provisorio` recém-conferido."""
    id_empresa = int(provisorio["id_empresa"])
    with conn:
        lote_id = conn.execute(
            "INSERT INTO entrega_deposito_lote (id_empresa, usuario, id_usuario_ciss) VALUES (?, ?, ?)",
            (id_empresa, usuario, int(id_usuario_ciss)),
        ).lastrowid
        conn.execute(
            "UPDATE entrega_deposito_lote SET codigo_erp = ? WHERE id = ?", (codigo_lote(id_empresa, lote_id), lote_id)
        )
        for p in provisorio["pre_cargas"]:
            conn.execute(
                "INSERT INTO entrega_deposito_lote_precarga (lote_id, id_empresa, id_precarga, descricao) "
                "VALUES (?, ?, ?, ?) ON CONFLICT (id_empresa, id_precarga) DO UPDATE SET "
                "lote_id = excluded.lote_id, descricao = excluded.descricao "
                "WHERE entrega_deposito_lote_precarga.lote_id IS NULL",
                (lote_id, p["id_empresa"], p["id_precarga"], p["descricao"]),
            )
            if conn.execute(
                "SELECT lote_id FROM entrega_deposito_lote_precarga WHERE id_empresa = ? AND id_precarga = ?",
                (p["id_empresa"], p["id_precarga"]),
            ).fetchone()["lote_id"] != lote_id:
                raise LoteInvalido(f"Pré-carga {p['id_precarga']} já está em outro lote.")
        for c in provisorio.get("cargas") or ():
            try:
                conn.execute(
                    "INSERT INTO entrega_deposito_lote_carga (lote_id, id_empresa, id_planilha, descricao) "
                    "VALUES (?, ?, ?, ?)",
                    (lote_id, c["id_empresa"], c["id_planilha"], c["descricao"]),
                )
            except sqlite3.IntegrityError:
                raise LoteInvalido(f"Carga {c['id_empresa']}_{c['id_planilha']} já está em outro lote.") from None
    return buscar_lote(conn, lote_id)


# --- Envio ao Fusion -------------------------------------------------------


def montar_payload_lote(
    ciss_client,
    lote: Mapping[str, object],
    motorista: Mapping[str, object] | None,
    veiculo: Mapping[str, object] | None,
    *,
    dt_saida: str | None = None,
    conn: sqlite3.Connection | None = None,
) -> tuple[dict, list[dict], list[str], list[str], dict]:
    """Uma carga com os pedidos de todas as pré-cargas do lote. Cada
    pré-carga passa pelo mesmo `_montar_payload` de uma pré-carga avulsa
    (sufixo `PC{id}` no pedido) e os pedaços são juntados num `cargas[]`
    só, `seq_entrega` renumerado na ordem.

    Cargas do CISS no lote ("Mostrar Pré-cargas e Cargas") passam pelo
    `montar_payload_carga` de uma carga avulsa — pedido `{orc}_{id_planilha}`,
    o mesmo código que ela teria sozinha — e entram no mesmo `cargas[]`.
    Pedido já enviado como pré-carga (`pedidos_cobertos_por_pre_carga`, exige
    `conn`) ou vindo de uma pré-carga deste mesmo lote fica de fora, como no
    envio da carga avulsa."""
    id_empresa = int(lote["id_empresa"])
    clientes: dict = {}
    entrega: list[dict] = []
    entregas_carga: list[dict] = []
    entregas_servico: list[dict] = []
    avisos: list[str] = []
    avisos_bloqueantes: list[str] = []
    destinos: set[str] = set()
    carga_base: dict | None = None
    descricoes: list[str] = []

    def juntar(payload, servico, av, av_bloq, prefixo, descricao):
        nonlocal carga_base
        avisos.extend(prefixo + a for a in av if "motorista" not in a and "veículo" not in a)
        avisos_bloqueantes.extend(prefixo + a for a in av_bloq if "motorista" not in a and "veículo" not in a)
        entrega.extend(payload["entrega"])
        entregas_servico.extend(servico)
        carga = payload["cargas"][0]
        entregas_carga.extend(carga["entregas_carga"])
        if carga.get("destino"):
            destinos.add(carga["destino"])
        descricoes.append(descricao)
        if carga_base is None:
            carga_base = dict(carga)

    def buscar_clientes(itens):
        ids_clifor = {i.get("IDCLIFORENTREGA") or i.get("IDCLIFOR") for i in itens}
        ids_clifor.discard(None)
        for idc in ids_clifor:
            if idc not in clientes:
                clientes[idc] = ciss_client.get_cliente_fusion(idc)

    for pc in lote["pre_cargas"]:
        id_precarga = int(pc["id_precarga"])
        itens = ciss_client.get_itens_pre_carga(id_precarga)
        if not itens:
            # Apagada no CISSPoder depois de entrar no lote (reenvio).
            texto = f"Pré-carga {id_precarga}: não existe mais no CISS (ou ficou sem itens)."
            avisos.append(texto)
            avisos_bloqueantes.append(texto)
            continue
        buscar_clientes(itens)
        payload, servico, av, av_bloq = service._montar_payload(
            codigo_lote(id_empresa, int(lote["id"])),
            id_empresa,
            "",
            pc["descricao"],
            itens,
            clientes,
            motorista,
            veiculo,
            f"PC{id_precarga}",
            dt_saida=dt_saida,
        )
        juntar(payload, servico, av, av_bloq, f"Pré-carga {id_precarga}: ", pc["descricao"])

    precargas_do_lote = {int(pc["id_precarga"]) for pc in lote["pre_cargas"]}
    enviadas = service.cargas_ja_enviadas(conn) if conn is not None and lote.get("status") != "ENVIADO" else set()
    for c in lote.get("cargas") or ():
        id_empresa_c, id_planilha = int(c["id_empresa"]), int(c["id_planilha"])
        prefixo = f"Carga {id_empresa_c}_{id_planilha}: "
        if (id_empresa_c, id_planilha) in enviadas:
            texto = prefixo + "já foi enviada ao Fusion por outro caminho."
            avisos.append(texto)
            avisos_bloqueantes.append(texto)
            continue
        detalhe = ciss_client.get_carga_detalhe(id_empresa_c, id_planilha)
        itens = ciss_client.get_itens_carga(id_empresa_c, id_planilha) if detalhe else []
        if not itens:
            texto = prefixo + "não existe mais no CISS (ou ficou sem itens)."
            avisos.append(texto)
            avisos_bloqueantes.append(texto)
            continue
        buscar_clientes(itens)
        origem = ciss_client.get_origem_pre_cargas_da_carga(id_empresa_c, id_planilha)
        excluidos = {pedido for pedido, pcs in origem.items() if pcs & precargas_do_lote}
        if conn is not None:
            excluidos |= service.pedidos_cobertos_por_pre_carga(conn, origem)
        payload, servico, av, av_bloq = service.montar_payload_carga(
            detalhe, itens, clientes, motorista, veiculo, pedidos_excluidos=excluidos, dt_saida=dt_saida
        )
        juntar(payload, servico, av, av_bloq, prefixo, c["descricao"])

    if entrega:
        if motorista is None:
            avisos.append("Escolha o motorista da carga.")
            avisos_bloqueantes.append("Escolha o motorista da carga.")
        if veiculo is None:
            avisos.append("Escolha o veículo da carga.")
            avisos_bloqueantes.append("Escolha o veículo da carga.")

    for seq, ec in enumerate(entregas_carga, start=1):
        ec["seq_entrega"] = str(seq)

    carga_base = carga_base or {}
    carga_base.update(
        {
            "codigo_erp": codigo_lote(id_empresa, int(lote["id"])),
            "destino": destinos.pop() if len(destinos) == 1 else "",
            "obs": " / ".join(descricoes),
            "entregas_carga": entregas_carga,
        }
    )
    payload_carga: dict = {"entrega": entrega, "cargas": [carga_base]}
    if motorista is not None:
        payload_carga["motorista"] = [service._pessoa_local_para_envio_fusion(motorista, "Motorista")]
    if veiculo is not None:
        payload_carga["veiculo"] = [service.veiculo_local_para_envio_fusion(veiculo)]
    return payload_carga, entregas_servico, avisos, avisos_bloqueantes, clientes


def _registrar_falha_lote(conn, lote_id, motivo, motorista, veiculo) -> dict:
    with conn:
        conn.execute(
            "UPDATE entrega_deposito_lote SET status = 'FALHA', motivo = ?, tentativas = tentativas + 1, "
            "motorista_codigo_erp = ?, motorista_nome = ?, veiculo_codigo_erp = ?, veiculo_descricao = ?, "
            "atualizado_em = CURRENT_TIMESTAMP WHERE id = ?",
            (motivo, *_snapshot(motorista, veiculo), lote_id),
        )
    return buscar_lote(conn, lote_id)


def _snapshot(motorista, veiculo) -> tuple:
    return (
        (motorista or {}).get("codigo_erp"),
        (motorista or {}).get("nome"),
        (veiculo or {}).get("codigo_erp"),
        (veiculo or {}).get("descricao") or (veiculo or {}).get("placa"),
    )


def enviar_lote(
    conn: sqlite3.Connection,
    fusion_client,
    lote_id: int,
    payload_carga: Mapping[str, object],
    entregas_servico: Sequence[Mapping[str, object]],
    avisos: Sequence[str],
    avisos_bloqueantes: Sequence[str],
    *,
    motorista: Mapping[str, object] | None,
    veiculo: Mapping[str, object] | None,
    clientes_por_idclifor: Mapping[int, Mapping[str, object] | None],
    fusion_portal_client=None,
    forcar: bool = False,
) -> dict:
    """Mesma ordem de `processar_envio_pre_carga`: clientes →
    `saveEntregaServico` → `saveCarga`. Sucesso marca o lote `ENVIADO` e
    cada pré-carga `ENVIADA` na fila de pré-carga (código do lote)."""
    lote = buscar_lote(conn, lote_id)
    if lote is None:
        return {"status": "nao_encontrado"}
    if lote["status"] == "ENVIADO" and not forcar:
        return {"status": "ja_enviado", "lote": lote}
    if avisos_bloqueantes:
        motivo = "; ".join(avisos_bloqueantes)
        return {"status": "pendente", "motivo": motivo, "avisos": list(avisos), "lote": _registrar_falha_lote(conn, lote_id, motivo, motorista, veiculo)}
    if fusion_client is None:
        return {"status": "pendente", "motivo": "Fusion não configurado.", "lote": lote}

    def falha(motivo, resultado=None):
        saida = {"status": "pendente", "motivo": motivo, "avisos": list(avisos), "lote": _registrar_falha_lote(conn, lote_id, motivo, motorista, veiculo)}
        if resultado is not None:
            saida["resultado"] = resultado
        return saida

    if clientes_por_idclifor:
        erro = service._sincronizar_clientes_pendentes(
            conn, fusion_client, clientes_por_idclifor, lote["id_empresa"], fusion_portal_client=fusion_portal_client
        )
        if erro:
            return falha(erro)
    try:
        if entregas_servico:
            resultado = fusion_client.save_entrega_servico(list(entregas_servico))
            ok, motivo = service._resultado_indica_sucesso(resultado)
            if not ok:
                return falha(motivo, resultado)
        resultado = fusion_client.save_carga([dict(payload_carga)])
    except FusionUnavailable:
        return falha("Fusion indisponível.")
    ok, motivo = service._resultado_indica_sucesso(resultado)
    if not ok:
        return falha(motivo, resultado)

    codigo = lote["codigo_erp"]
    mot_cod, mot_nome, vei_cod, vei_desc = _snapshot(motorista, veiculo)
    for pc in lote["pre_cargas"]:
        service._marcar_enviada_na_fila_pre_carga(
            conn, pc["id_empresa"], pc["id_precarga"], codigo, mot_cod, mot_nome, vei_cod, vei_desc
        )
    # Carga do CISS que foi no lote: ENVIADA na fila de cargas, pra não
    # reaparecer na listagem nem ser mandada de novo com o código dela.
    # `integrada_manualmente`: no Fusion ela não existe com o próprio código
    # (`{empresa}_{planilha}`) — o "Cancelar no Fusion" da carga avulsa não se
    # aplica; cancelar é cancelar o lote (`PCL_...`).
    for c in lote.get("cargas") or ():
        service._marcar_enviada_na_fila(conn, c["id_empresa"], c["id_planilha"], integrada_manualmente=True)
    romaneio_id = romaneio_do_save_carga(resultado)
    with conn:
        conn.execute(
            "UPDATE entrega_deposito_lote SET status = 'ENVIADO', motivo = NULL, enviado_em = CURRENT_TIMESTAMP, "
            "motorista_codigo_erp = ?, motorista_nome = ?, veiculo_codigo_erp = ?, veiculo_descricao = ?, "
            "romaneio_id = COALESCE(?, romaneio_id), atualizado_em = CURRENT_TIMESTAMP WHERE id = ?",
            (mot_cod, mot_nome, vei_cod, vei_desc, romaneio_id, lote_id),
        )
    roteirizacao = roteirizar_lote(conn, fusion_client, lote_id)
    return {
        "status": "enviado",
        "resultado": resultado,
        "avisos": list(avisos),
        "roteirizacao": roteirizacao,
        "lote": buscar_lote(conn, lote_id),
    }


# --- Roteirização automática ----------------------------------------------


def romaneio_do_save_carga(resultado: object) -> int | None:
    """`t10_id` do romaneio criado: o sucesso do `saveCarga` é
    `{"success": "<qtd de erros>,<t10_id>"}` (ver CLAUDE.md, catálogo de
    formatos)."""
    if not isinstance(resultado, dict):
        return None
    partes = str(resultado.get("success") or "").split(",")
    if len(partes) != 2:
        return None
    try:
        return int(partes[1])
    except ValueError:
        return None


def _roteirizacao_ok(resposta: object) -> tuple[bool, str | None]:
    """Sucesso testado em produção: o payload `T10_ROMANEIO_ROTEIRIZADO` com
    `t10_sn_planejada = "S"` (lista com um elemento). A doc promete o texto
    `"OK - Romaneio em resequenciamento"` — aceito também."""
    itens = resposta if isinstance(resposta, list) else [resposta]
    for item in itens:
        if isinstance(item, dict) and str(item.get("t10_sn_planejada") or "").upper() == "S":
            return True, None
    if isinstance(resposta, str) and resposta.strip().upper().startswith("OK"):
        return True, None
    texto = resposta if isinstance(resposta, str) else json.dumps(resposta, ensure_ascii=False, default=str)
    return False, (texto or "Resposta vazia do Fusion.")[:500]


def roteirizar_lote(conn: sqlite3.Connection, fusion_client, lote_id: int) -> dict:
    """Roteiriza no Fusion o romaneio de um lote já `ENVIADO`
    (`atualizaSeqRomaneio`) — só depois disso a carga aparece no app do
    motorista (decisão do usuário, 2026-12-04: automático depois do envio).
    Falha aqui não desfaz nem refalha o envio: a carga já está no Fusion;
    fica `roteirizacao_erro` no lote, e dá pra repetir pela tela."""
    lote = buscar_lote(conn, lote_id)
    if lote is None:
        return {"status": "nao_encontrado"}
    romaneio_id = lote.get("romaneio_id")

    def erro(motivo: str) -> dict:
        with conn:
            conn.execute(
                "UPDATE entrega_deposito_lote SET roteirizacao_erro = ?, atualizado_em = CURRENT_TIMESTAMP WHERE id = ?",
                (motivo, lote_id),
            )
        logger.warning("Entrega Depósito: lote %s não roteirizado: %s", lote_id, motivo)
        return {"status": "erro", "motivo": motivo, "romaneio_id": romaneio_id}

    if lote["status"] != "ENVIADO":
        return {"status": "nao_enviado"}
    if not romaneio_id:
        return erro("Romaneio do Fusion desconhecido (saveCarga não devolveu o id) — roteirize na tela 3.1.")
    if fusion_client is None:
        return erro("Fusion não configurado.")
    try:
        resposta = fusion_client.atualiza_seq_romaneio(romaneio_id)
    except FusionUnavailable:
        return erro("Fusion indisponível.")
    ok, motivo = _roteirizacao_ok(resposta)
    if not ok:
        return erro(motivo or "Fusion recusou a roteirização.")
    with conn:
        conn.execute(
            "UPDATE entrega_deposito_lote SET roteirizado_em = CURRENT_TIMESTAMP, roteirizacao_erro = NULL, "
            "atualizado_em = CURRENT_TIMESTAMP WHERE id = ?",
            (lote_id,),
        )
    return {"status": "roteirizado", "romaneio_id": romaneio_id}


__all__ = [
    "FiltroInvalido",
    "LoteInvalido",
    "PreCargaRecusada",
    "buscar_lote",
    "cargas_em_lote",
    "codigo_lote",
    "enviar_lote",
    "filtros_da_requisicao",
    "criar_lote",
    "gerar_pre_carga",
    "listar_lotes",
    "listar_cargas_disponiveis",
    "listar_nao_aplicaveis",
    "listar_pre_cargas_disponiveis",
    "marcar_nao_aplicavel",
    "lote_provisorio",
    "montar_payload_lote",
    "pre_carga_da_requisicao",
    "pre_cargas_em_lote",
    "romaneio_do_save_carga",
    "roteirizar_lote",
]
