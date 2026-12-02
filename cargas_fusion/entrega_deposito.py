"""Entrega Depósito: cópia da aba do CISSPoder que gera pré-carga, mais o
envio ao Fusion das pré-cargas geradas como **uma carga só** (lote).

Fluxo (decisão do negócio, 2026-12-02 — ver CLAUDE.md, "Geração de
pré-carga no CISS"):

1. pesquisa de documentos e produtos — o SQL da própria tela
   (`integrations/entrega_deposito.py`);
2. gerar: uma pré-carga por documento selecionado, gravadas no CISS numa
   transação só (`CissEscritaClient.gravar_pre_cargas`), com
   `IDUSUARIO` = quem está logado nesta ferramenta. As pré-cargas geradas
   formam um lote local (`entrega_deposito_lote`);
3. enviar o lote: `saveEntregaServico` de cada pedido (código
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

import logging
import sqlite3
from collections.abc import Mapping, Sequence
from datetime import date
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


def filtros_da_requisicao(corpo: Mapping[str, object]) -> FiltrosPesquisa:
    texto = lambda chave: (str(corpo.get(chave) or "").strip() or None)  # noqa: E731
    tipo = texto("tipo_documento")
    if tipo is not None and tipo not in ("N", "C", "O", "D"):
        raise FiltroInvalido("Tipo de documento inválido.")
    return FiltrosPesquisa(
        empresas_estoque=_inteiros(corpo.get("empresas_estoque")),
        data_inicial=_data(corpo.get("data_inicial"), "Data inicial"),
        data_final=_data(corpo.get("data_final"), "Data final"),
        locais_retirada=_inteiros(corpo.get("locais_retirada")),
        empresas_venda=_inteiros(corpo.get("empresas_venda")),
        tipo_documento=tipo,
        id_clifor=_inteiro(corpo.get("id_clifor")),
        numero_documento=_inteiro(corpo.get("numero_documento")),
        numero_nota=_inteiro(corpo.get("numero_nota")),
        numero_pedido=_inteiro(corpo.get("numero_pedido")),
        subprodutos=_inteiros(corpo.get("subprodutos")),
        bairro=texto("bairro"),
        endereco=texto("endereco"),
        id_cidade=_inteiro(corpo.get("id_cidade")),
    )


def descricao_padrao(id_documento, nome_cliente) -> str:
    """Descrição sugerida da pré-carga: documento + cliente com pontos no
    lugar de espaço (o padrão que os usuários digitam no CISSPoder), cortada
    no tamanho da coluna (`DESCRPRECARGA`, 30). Editável na tela."""
    nome = ".".join((nome_cliente or "").split())  # como digitam na tela: 628989.DANIEL.PEDRO
    texto = f"{id_documento or ''}.{nome}".strip(".")
    return texto[:TAMANHO_DESCRICAO_PRE_CARGA]


def pre_cargas_da_requisicao(corpo: Mapping[str, object]) -> list[PreCargaNova]:
    """`{"pre_cargas": [{"descricao": ..., "itens": [{chave do item +
    "quantidade"}]}]}` — uma pré-carga por documento, como a tela gera."""
    pre_cargas = corpo.get("pre_cargas")
    if not isinstance(pre_cargas, list) or not pre_cargas:
        raise LoteInvalido("Nenhum documento selecionado para gerar pré-carga.")
    saida: list[PreCargaNova] = []
    for pc in pre_cargas:
        if not isinstance(pc, Mapping):
            raise LoteInvalido("Pré-carga inválida.")
        itens: list[ItemPreCarga] = []
        for item in pc.get("itens") or []:
            try:
                quantidade = Decimal(str(item["quantidade"]))
                itens.append(
                    ItemPreCarga(
                        id_empresa_venda=int(item["id_empresa_venda"]),
                        id_planilha=int(item["id_planilha"]),
                        id_produto=int(item["id_produto"]),
                        id_subproduto=int(item["id_subproduto"]),
                        numsequencia=int(item["numsequencia"]),
                        id_local_retirada=int(item["id_local_retirada"]),
                        id_empresa_estoque=int(item["id_empresa_estoque"]),
                        tipo_documento=str(item["tipo_documento"]),
                        quantidade=quantidade,
                    )
                )
            except (KeyError, TypeError, ValueError, InvalidOperation):
                raise LoteInvalido("Item de pré-carga inválido.") from None
        itens = [i for i in itens if i.quantidade > 0]
        if not itens:
            raise LoteInvalido("Nenhum produto selecionado para efetuar a gravação!")
        saida.append(PreCargaNova(descricao=str(pc.get("descricao") or ""), itens=tuple(itens)))
    empresas = {i.id_empresa_estoque for pc in saida for i in pc.itens}
    if len(empresas) != 1:
        raise LoteInvalido("Um lote não pode misturar empresas de estoque.")
    return saida


# --- Lote (sqlite) ---------------------------------------------------------


def _linha_lote(conn: sqlite3.Connection, linha: sqlite3.Row) -> dict:
    pre_cargas = conn.execute(
        "SELECT id_empresa, id_precarga, descricao FROM entrega_deposito_lote_precarga "
        "WHERE lote_id = ? ORDER BY id_precarga",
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
        "criado_em": service._sqlite_utc_iso(linha["criado_em"]),
        "enviado_em": service._sqlite_utc_iso(linha["enviado_em"]),
        "pre_cargas": [
            {"id_empresa": p["id_empresa"], "id_precarga": p["id_precarga"], "descricao": p["descricao"]}
            for p in pre_cargas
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


def gerar_lote(
    conn: sqlite3.Connection,
    escrita_client,
    pre_cargas: Sequence[PreCargaNova],
    *,
    usuario: str,
    id_usuario_ciss: int,
) -> dict:
    """Grava as pré-cargas no CISS (tudo ou nada) e registra o lote. O CISS
    vem primeiro: se o sqlite falhar depois, as pré-cargas já existem lá — o
    log guarda os ids pra registrar à mão."""
    ids = escrita_client.gravar_pre_cargas(list(pre_cargas), id_usuario_ciss)
    id_empresa = pre_cargas[0].itens[0].id_empresa_estoque
    logger.info("Entrega Depósito: pré-cargas %s gravadas no CISS por %s", ids, usuario)
    with conn:
        cursor = conn.execute(
            "INSERT INTO entrega_deposito_lote (id_empresa, usuario, id_usuario_ciss) VALUES (?, ?, ?)",
            (id_empresa, usuario, int(id_usuario_ciss)),
        )
        lote_id = cursor.lastrowid
        conn.execute(
            "UPDATE entrega_deposito_lote SET codigo_erp = ? WHERE id = ?",
            (codigo_lote(id_empresa, lote_id), lote_id),
        )
        conn.executemany(
            "INSERT INTO entrega_deposito_lote_precarga (lote_id, id_empresa, id_precarga, descricao) "
            "VALUES (?, ?, ?, ?)",
            [(lote_id, id_empresa, id_precarga, pc.descricao.strip().upper()) for id_precarga, pc in zip(ids, pre_cargas)],
        )
    return buscar_lote(conn, lote_id)


# --- Envio ao Fusion -------------------------------------------------------


def montar_payload_lote(
    ciss_client,
    lote: Mapping[str, object],
    motorista: Mapping[str, object] | None,
    veiculo: Mapping[str, object] | None,
    *,
    dt_saida: str | None = None,
) -> tuple[dict, list[dict], list[str], list[str], dict]:
    """Uma carga com os pedidos de todas as pré-cargas do lote. Cada
    pré-carga passa pelo mesmo `_montar_payload` de uma pré-carga avulsa
    (sufixo `PC{id}` no pedido) e os pedaços são juntados num `cargas[]`
    só, `seq_entrega` renumerado na ordem."""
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

    for pc in lote["pre_cargas"]:
        id_precarga = int(pc["id_precarga"])
        itens = ciss_client.get_itens_pre_carga(id_precarga)
        ids_clifor = {i.get("IDCLIFORENTREGA") or i.get("IDCLIFOR") for i in itens}
        ids_clifor.discard(None)
        for idc in ids_clifor:
            if idc not in clientes:
                clientes[idc] = ciss_client.get_cliente_fusion(idc)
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
        prefixo = f"Pré-carga {id_precarga}: "
        avisos += [prefixo + a for a in av if "motorista" not in a and "veículo" not in a]
        avisos_bloqueantes += [prefixo + a for a in av_bloq if "motorista" not in a and "veículo" not in a]
        entrega += payload["entrega"]
        entregas_servico += servico
        carga = payload["cargas"][0]
        entregas_carga += carga["entregas_carga"]
        destinos.add(carga["destino"])
        descricoes.append(pc["descricao"])
        if carga_base is None:
            carga_base = dict(carga)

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
    with conn:
        conn.execute(
            "UPDATE entrega_deposito_lote SET status = 'ENVIADO', motivo = NULL, enviado_em = CURRENT_TIMESTAMP, "
            "motorista_codigo_erp = ?, motorista_nome = ?, veiculo_codigo_erp = ?, veiculo_descricao = ?, "
            "atualizado_em = CURRENT_TIMESTAMP WHERE id = ?",
            (mot_cod, mot_nome, vei_cod, vei_desc, lote_id),
        )
    return {"status": "enviado", "resultado": resultado, "avisos": list(avisos), "lote": buscar_lote(conn, lote_id)}


__all__ = [
    "FiltroInvalido",
    "LoteInvalido",
    "PreCargaRecusada",
    "buscar_lote",
    "codigo_lote",
    "descricao_padrao",
    "enviar_lote",
    "filtros_da_requisicao",
    "gerar_lote",
    "listar_lotes",
    "montar_payload_lote",
    "pre_cargas_da_requisicao",
    "pre_cargas_em_lote",
]
