"""As rotas HTTP da tool Cargas Fusion, agora como serviço independente.

Porte de meta-natal/backend/tools/cargas_fusion/routes.py: mesma lógica de
negócio, auth trocada de `login_required`/`tool_required("cargas_fusion")`
(sessão Flask same-origin) para o `login_required` deste serviço (Bearer
token, `auth/decorators.py`) — a autorização "tem a tool cargas_fusion" já
foi checada pelo meta-natal antes de emitir o token de troca, ou pela
allow-list local no login direto.
"""

from __future__ import annotations

from functools import wraps

from datetime import datetime
from decimal import Decimal

from flask import Blueprint, current_app, g, jsonify, request

from auth.decorators import login_required
from cargas_fusion import auto_envio, rastreio, service
from database import get_db
from integrations import discord
from integrations.auditoria import quem
from integrations.ciss import CissDbError
from integrations.fusion_portal import FusionPortalError

bp = Blueprint("cargas_fusion", __name__, url_prefix="/api")

MSG_CISS_NAO_CONFIGURADO = (
    "Consulta ao CISS DB2 indisponível: variáveis de ambiente não configuradas."
)
MSG_CISS_INDISPONIVEL = "Consulta ao CISS DB2 indisponível. Tente novamente."
MSG_PERIODO_INVALIDO = "Informe data_inicial e data_final em ISO (AAAA-MM-DDTHH:MM:SS)."
MSG_CARGA_NAO_ENCONTRADA = "Carga não encontrada."
MSG_DT_SAIDA_INVALIDA = "Data de saída inválida."
MSG_CARGAS_CISS_DESLIGADAS = (
    "Carga real (CISS) desligada — MOSTRAR_CARGAS_CISS=false. Use pré-carga."
)
MSG_SOMENTE_PEDIDOS_SOLTOS = (
    "Envio empacotado em carga desligado — SOMENTE_PEDIDOS_SOLTOS=true. "
    "Use /pre-cargas/<id_empresa>/<id_precarga>/enviar-solta."
)


def requer_cargas_ciss(view):
    """Bloqueia as rotas de carga real (CISS) quando `MOSTRAR_CARGAS_CISS`
    está desligada (padrão) — a formação de carga passou a acontecer
    dentro do próprio Fusion, a partir de pedidos enviados soltos (ver
    `montar_payload_pre_carga_solta`). Nunca afeta pré-carga: aplicado só
    nas rotas de `/cargas*` e na fila de carga real (`/fila`)."""

    @wraps(view)
    def wrapper(*args, **kwargs):
        if not current_app.config["APP_CONFIG"].mostrar_cargas_ciss:
            return jsonify({"error": MSG_CARGAS_CISS_DESLIGADAS}), 403
        return view(*args, **kwargs)

    return wrapper


def requer_envio_em_carga(view):
    """Bloqueia o envio empacotado num `saveCarga` (carga real e
    pré-carga no modo padrão, `PC_...`) quando `SOMENTE_PEDIDOS_SOLTOS`
    está ligada (padrão) — só `saveEntregaServico` solto
    (`/enviar-solta`) fica disponível, pra forçar a formação de carga a
    acontecer dentro do Fusion. Independente de `requer_cargas_ciss`:
    cobre o caso de `mostrar_cargas_ciss` ser religada sem pensar nesta
    flag."""

    @wraps(view)
    def wrapper(*args, **kwargs):
        if current_app.config["APP_CONFIG"].somente_pedidos_soltos:
            return jsonify({"error": MSG_SOMENTE_PEDIDOS_SOLTOS}), 403
        return view(*args, **kwargs)

    return wrapper


def _ciss_client():
    return current_app.config["CISS_DB_CLIENT"]


def _fusion_client():
    return current_app.config["FUSION_CLIENT"]


def _fusion_portal_client():
    return current_app.config["FUSION_PORTAL_CLIENT"]


def _corpo() -> dict:
    return request.get_json(silent=True) or {}


def _periodo_da_query() -> tuple[datetime, datetime] | None:
    try:
        inicio = datetime.fromisoformat(request.args["data_inicial"])
        fim = datetime.fromisoformat(request.args["data_final"])
    except (KeyError, ValueError):
        return None
    return inicio, fim


def _inteiro_ou_none(valor) -> int | None:
    try:
        return int(valor) if valor is not None and valor != "" else None
    except (TypeError, ValueError):
        return None


def _valores_da_selecao(valor) -> list:
    if isinstance(valor, str):
        return [v.strip() for v in valor.split(",") if v.strip()]
    return list(valor)


def _selecao_de_itens(valor) -> set[tuple[int, int]] | None:
    """Seleção de itens da carga/pré-carga: `"<IDPLANILHADOCORI>:<NUMSEQUENCIA>"`.

    `NUMSEQUENCIA` sozinho não identifica o item: reseta por pré-nota, e
    dois pedidos de uma linha só têm os dois `NUMSEQUENCIA = 1` (carga
    `1_22345096`). Token fora do formato é descartado: seleção que não casa
    com nada vira aviso bloqueante, nunca envio a mais."""
    if valor is None:
        return None
    chaves = set()
    for v in _valores_da_selecao(valor):
        pedido, sep, sequencia = str(v).partition(":")
        chave = (_inteiro_ou_none(pedido), _inteiro_ou_none(sequencia))
        if sep and None not in chave:
            chaves.add(chave)
    return chaves


def _sequencias_do_pedido(valor) -> set[int] | None:
    """Seleção de itens dentro de **um** pedido (reenvio solto): aí
    `NUMSEQUENCIA` basta, o pedido já vem na rota."""
    if valor is None:
        return None
    numeros = {_inteiro_ou_none(v) for v in _valores_da_selecao(valor)}
    numeros.discard(None)
    return numeros


def _dt_saida_da_requisicao(valor) -> str | None:
    """`None`/vazio deixa `_dt_saida_padrao` decidir; levanta
    `service.DtSaidaInvalida` pra quem chamar devolver 400."""
    if not valor:
        return None
    return service.normalizar_dt_saida(valor)


def _sugestoes(detalhe: dict) -> tuple[dict | None, dict | None]:
    motorista = service.motorista_sugerido(_fusion_portal_client(), detalhe.get("IDMOTORISTA"))
    veiculo = service.veiculo_sugerido(_fusion_portal_client(), detalhe.get("PLACATRANSP"))
    return motorista, veiculo


def _montar_preview(
    client,
    id_empresa: int,
    id_planilha: int,
    *,
    motorista_codigo_erp: str | None = None,
    veiculo_codigo_erp: str | None = None,
    itens_selecionados: set[tuple[int, int]] | None = None,
    dt_saida: str | None = None,
):
    detalhe = client.get_carga_detalhe(id_empresa, id_planilha)
    if detalhe is None:
        return None

    itens_todos = client.get_itens_carga(id_empresa, id_planilha)
    itens = service.filtrar_itens_selecionados(itens_todos, itens_selecionados)

    ids_clifor = {item.get("IDCLIFORENTREGA") or item.get("IDCLIFOR") for item in itens}
    ids_clifor.discard(None)
    clientes = {idc: client.get_cliente_fusion(idc) for idc in ids_clifor}

    conn = get_db()
    sugestao_motorista, sugestao_veiculo = _sugestoes(detalhe)

    motorista = (
        service.motorista_por_codigo_erp(_fusion_portal_client(), motorista_codigo_erp)
        if motorista_codigo_erp is not None
        else sugestao_motorista
    )
    veiculo = (
        service.veiculo_por_codigo_erp(_fusion_portal_client(), veiculo_codigo_erp)
        if veiculo_codigo_erp is not None
        else sugestao_veiculo
    )

    origem_por_pedido = client.get_origem_pre_cargas_da_carga(id_empresa, id_planilha)
    pedidos_excluidos = service.pedidos_cobertos_por_pre_carga(conn, origem_por_pedido)

    payload_carga, payload_entregas_servico, avisos, avisos_bloqueantes = service.montar_payload_carga(
        detalhe, itens, clientes, motorista, veiculo, pedidos_excluidos=pedidos_excluidos, dt_saida=dt_saida
    )
    return (
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        itens_todos,
        sugestao_motorista,
        sugestao_veiculo,
        clientes,
    )


def _montar_preview_pre_carga(
    client,
    id_empresa: int,
    id_precarga: int,
    *,
    motorista_codigo_erp: str | None = None,
    veiculo_codigo_erp: str | None = None,
    itens_selecionados: set[tuple[int, int]] | None = None,
    dt_saida: str | None = None,
):
    detalhe = client.get_pre_carga_detalhe(id_empresa, id_precarga)
    if detalhe is None:
        return None

    itens_todos = client.get_itens_pre_carga(id_precarga)
    itens = service.filtrar_itens_selecionados(itens_todos, itens_selecionados)

    ids_clifor = {item.get("IDCLIFORENTREGA") or item.get("IDCLIFOR") for item in itens}
    ids_clifor.discard(None)
    clientes = {idc: client.get_cliente_fusion(idc) for idc in ids_clifor}

    motorista = (
        service.motorista_por_codigo_erp(_fusion_portal_client(), motorista_codigo_erp)
        if motorista_codigo_erp is not None
        else None
    )
    veiculo = (
        service.veiculo_por_codigo_erp(_fusion_portal_client(), veiculo_codigo_erp)
        if veiculo_codigo_erp is not None
        else None
    )

    payload_carga, payload_entregas_servico, avisos, avisos_bloqueantes = service.montar_payload_pre_carga(
        detalhe, itens, clientes, motorista, veiculo, dt_saida=dt_saida
    )
    return (
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        itens_todos,
        clientes,
        motorista,
        veiculo,
    )


# --- Cargas --------------------------------------------------------------


@bp.get("/cargas")
@login_required
@requer_cargas_ciss
def buscar_cargas():
    periodo = _periodo_da_query()
    if periodo is None:
        return jsonify({"error": MSG_PERIODO_INVALIDO}), 400
    inicio, fim = periodo

    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    ocultar_enviadas = request.args.get("ocultar_enviadas", "1") != "0"
    apenas_fusion = request.args.get("apenas_fusion", "1") != "0"

    try:
        limite = int(request.args.get("limite") or 100)
        id_empresa = _inteiro_ou_none(request.args.get("id_empresa"))
        cargas = client.get_cargas(
            inicio, fim, limite=limite, id_empresa=id_empresa, apenas_fusion=apenas_fusion
        )
        cargas_com_pedido = client.get_cargas_com_pedido_resolvido(
            [(carga["IDEMPRESA"], carga["IDPLANILHA"]) for carga in cargas]
        )
        cargas = [
            carga for carga in cargas if (carga["IDEMPRESA"], carga["IDPLANILHA"]) in cargas_com_pedido
        ]
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    ja_enviadas = service.cargas_ja_enviadas(get_db())
    pendentes = [carga for carga in cargas if (carga["IDEMPRESA"], carga["IDPLANILHA"]) not in ja_enviadas]

    # Uma carga cujos pedidos já foram todos enviados ao Fusion como
    # pré-carga não tem nada de novo pra decidir — marca ENVIADA aqui
    # mesmo, sem esperar alguém abrir a carga e clicar "enviar" (ver
    # CLAUDE.md, "Aviso bloqueante vs. informativo"). `marcar_carga_
    # coberta_automaticamente` só marca quando não há nada bloqueante e
    # nenhuma entrega genuína sobrou — nunca dispara envio real ao Fusion
    # a partir da listagem.
    recem_marcadas: set[tuple[int, int]] = set()
    try:
        for carga in pendentes:
            id_empresa_carga = carga["IDEMPRESA"]
            id_planilha_carga = carga["IDPLANILHA"]
            itens = client.get_itens_carga(id_empresa_carga, id_planilha_carga)
            origem_por_pedido = client.get_origem_pre_cargas_da_carga(id_empresa_carga, id_planilha_carga)
            resultado = service.marcar_carga_coberta_automaticamente(
                get_db(), id_empresa_carga, id_planilha_carga, carga, itens, origem_por_pedido
            )
            if resultado is not None:
                recem_marcadas.add((id_empresa_carga, id_planilha_carga))
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if ocultar_enviadas:
        cargas = [
            carga
            for carga in cargas
            if (carga["IDEMPRESA"], carga["IDPLANILHA"]) not in ja_enviadas
            and (carga["IDEMPRESA"], carga["IDPLANILHA"]) not in recem_marcadas
        ]

    return jsonify({"cargas": cargas}), 200


@bp.get("/cargas/busca-documento")
@login_required
@requer_cargas_ciss
def buscar_carga_por_documento():
    termo = (request.args.get("termo") or "").strip()
    if not termo:
        return jsonify({"error": "Informe o código da carga, o pedido ou a NF."}), 400

    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        resultado = service.localizar_carga_por_documento(client, termo)
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": "Nenhuma carga encontrada para esse código, pedido ou NF."}), 404

    id_empresa, id_planilha = resultado
    return jsonify({"id_empresa": id_empresa, "id_planilha": id_planilha}), 200


@bp.get("/empresas")
@login_required
def listar_empresas():
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        empresas = client.get_empresas()
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    return jsonify({"empresas": empresas}), 200


@bp.get("/cargas/<int:id_empresa>/<int:id_planilha>")
@login_required
@requer_cargas_ciss
def ver_carga(id_empresa: int, id_planilha: int):
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        dt_saida = _dt_saida_da_requisicao(request.args.get("dt_saida"))
    except service.DtSaidaInvalida:
        return jsonify({"error": MSG_DT_SAIDA_INVALIDA}), 400

    try:
        resultado = _montar_preview(
            client,
            id_empresa,
            id_planilha,
            motorista_codigo_erp=request.args.get("motorista_codigo_erp") or None,
            veiculo_codigo_erp=request.args.get("veiculo_codigo_erp") or None,
            itens_selecionados=_selecao_de_itens(request.args.get("itens")),
            dt_saida=dt_saida,
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    (
        payload_carga,
        payload_entregas_servico,
        avisos,
        _avisos_bloqueantes,
        itens_todos,
        sugestao_motorista,
        sugestao_veiculo,
        _clientes,
    ) = resultado
    item_fila = service.buscar_item_fila(get_db(), id_empresa, id_planilha)
    return (
        jsonify(
            {
                "payload": payload_carga,
                "payload_entregas_servico": payload_entregas_servico,
                "avisos": avisos,
                "itens": itens_todos,
                "sugestao_motorista": sugestao_motorista,
                "sugestao_veiculo": sugestao_veiculo,
                "item_fila": item_fila,
            }
        ),
        200,
    )


@bp.post("/cargas/<int:id_empresa>/<int:id_planilha>/enviar")
@login_required
@requer_cargas_ciss
@requer_envio_em_carga
def enviar_carga(id_empresa: int, id_planilha: int):
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    corpo = _corpo()
    try:
        dt_saida = _dt_saida_da_requisicao(corpo.get("dt_saida"))
    except service.DtSaidaInvalida:
        return jsonify({"error": MSG_DT_SAIDA_INVALIDA}), 400

    try:
        resultado = _montar_preview(
            client,
            id_empresa,
            id_planilha,
            motorista_codigo_erp=corpo.get("motorista_codigo_erp") or None,
            veiculo_codigo_erp=corpo.get("veiculo_codigo_erp") or None,
            itens_selecionados=_selecao_de_itens(corpo.get("itens")),
            dt_saida=dt_saida,
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    (
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        _itens_todos,
        _sugestao_motorista,
        _sugestao_veiculo,
        clientes,
    ) = resultado
    saida = service.processar_envio(
        get_db(),
        _fusion_client(),
        id_empresa,
        id_planilha,
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        clientes_por_idclifor=clientes,
        fusion_portal_client=_fusion_portal_client(),
        forcar=bool(corpo.get("forcar")),
    )
    return jsonify(saida), 200


@bp.post("/cargas/<int:id_empresa>/<int:id_planilha>/marcar-integrada")
@login_required
@requer_cargas_ciss
def marcar_carga_integrada(id_empresa: int, id_planilha: int):
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        detalhe = client.get_carga_detalhe(id_empresa, id_planilha)
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if detalhe is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    item = service.marcar_integrada_manualmente(get_db(), id_empresa, id_planilha)
    return jsonify({"fila": item}), 200


@bp.post("/cargas/<int:id_empresa>/<int:id_planilha>/cancelar")
@login_required
@requer_cargas_ciss
def cancelar_carga(id_empresa: int, id_planilha: int):
    """Cancela no Fusion (`cancelaCarga`) uma carga já enviada — só carga,
    nunca pré-carga. Não consulta o CISS: a carga cancelada é a que está
    na fila local como `ENVIADA`."""
    saida = service.cancelar_carga_enviada(get_db(), _fusion_client(), id_empresa, id_planilha)
    if saida["status"] == "cancelada":
        return jsonify(saida), 200
    codigo = 502 if saida["status"] == "erro" else 409
    return jsonify({"error": saida["motivo"], **saida}), codigo


@bp.get("/cargas/<int:id_empresa>/<int:id_planilha>/reenvios")
@login_required
@requer_cargas_ciss
def ver_reenvios_carga(id_empresa: int, id_planilha: int):
    """Histórico de reenvios avulsos (cross-docking — ver
    `service.processar_reenvio_pedido_carga`) já feitos pra esta carga,
    qualquer pedido dela."""
    reenvios = service.listar_reenvios_pedido(get_db(), id_empresa, id_planilha)
    return jsonify({"reenvios": reenvios}), 200


@bp.post("/cargas/<int:id_empresa>/<int:id_planilha>/pedidos/<int:id_pedido_origem>/reenviar-solta")
@login_required
@requer_cargas_ciss
def reenviar_pedido_carga_solta(id_empresa: int, id_planilha: int, id_pedido_origem: int):
    """Reenvio manual avulso de um pedido já dentro de uma carga enviada —
    cross-docking (pedido que chegou neste CD em vez de ir direto pro
    cliente, sem suporte a isso no CISS/Fusion). Só `saveEntregaServico`,
    `podeformarcarga: "S"` (ver `service.montar_payload_carga_reenvio_solto`):
    nunca forma carga nova no CISS, nunca chama `saveCarga` de novo pra
    não arriscar o upsert (não confirmado) sobre a carga original. Cada
    chamada é um reenvio novo, com `pedido_erp` próprio — nunca
    sobrescreve um reenvio anterior nem o envio original da carga. Sem
    `requer_envio_em_carga`: este modo nunca empacota em `saveCarga`,
    então não é afetado por `SOMENTE_PEDIDOS_SOLTOS` (mesma lógica de
    `/pre-cargas/.../enviar-solta`).

    `id_pedido_origem` é `IDPLANILHADOCORI` (a pré-nota, a mesma chave que
    agrupa pedidos na tela), não `IDORCAMENTO` — identifica o pedido
    mesmo quando não há orçamento vinculado no CISS."""
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    corpo = _corpo()
    usuario = (g.user or {}).get("name") or (g.user or {}).get("ciss_code")

    try:
        resultado = service.preparar_reenvio_pedido_carga(
            client,
            get_db(),
            id_empresa,
            id_planilha,
            id_pedido_origem,
            usuario,
            itens_selecionados=_sequencias_do_pedido(corpo.get("itens")),
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    reenvio_id, payload_entregas_servico, avisos, avisos_bloqueantes, clientes = resultado

    saida = service.processar_reenvio_pedido_carga(
        get_db(),
        _fusion_client(),
        id_empresa,
        reenvio_id,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        clientes_por_idclifor=clientes,
        fusion_portal_client=_fusion_portal_client(),
    )
    return jsonify(saida), 200


# --- Pré-cargas ----------------------------------------------------------


@bp.get("/pre-cargas")
@login_required
def buscar_pre_cargas():
    periodo = _periodo_da_query()
    if periodo is None:
        return jsonify({"error": MSG_PERIODO_INVALIDO}), 400
    inicio, fim = periodo

    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    ocultar_enviadas = request.args.get("ocultar_enviadas", "1") != "0"
    apenas_fusion = request.args.get("apenas_fusion", "1") != "0"

    try:
        limite = int(request.args.get("limite") or 100)
        id_empresa = _inteiro_ou_none(request.args.get("id_empresa"))
        pre_cargas = client.get_pre_cargas(
            inicio, fim, limite=limite, id_empresa=id_empresa, apenas_fusion=apenas_fusion
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if ocultar_enviadas:
        ja_enviadas = service.pre_cargas_ja_enviadas(get_db())
        pre_cargas = [
            pc for pc in pre_cargas if (pc["IDEMPRESA"], pc["IDPRECARGA"]) not in ja_enviadas
        ]

    return jsonify({"pre_cargas": pre_cargas}), 200


@bp.get("/pre-cargas/<int:id_empresa>/<int:id_precarga>")
@login_required
def ver_pre_carga(id_empresa: int, id_precarga: int):
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        dt_saida = _dt_saida_da_requisicao(request.args.get("dt_saida"))
    except service.DtSaidaInvalida:
        return jsonify({"error": MSG_DT_SAIDA_INVALIDA}), 400

    try:
        resultado = _montar_preview_pre_carga(
            client,
            id_empresa,
            id_precarga,
            motorista_codigo_erp=request.args.get("motorista_codigo_erp") or None,
            veiculo_codigo_erp=request.args.get("veiculo_codigo_erp") or None,
            itens_selecionados=_selecao_de_itens(request.args.get("itens")),
            dt_saida=dt_saida,
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    (
        payload_carga,
        payload_entregas_servico,
        avisos,
        _avisos_bloqueantes,
        itens_todos,
        _clientes,
        motorista,
        veiculo,
    ) = resultado
    item_fila = service.buscar_item_fila_pre_carga(get_db(), id_empresa, id_precarga)
    return (
        jsonify(
            {
                "payload": payload_carga,
                "payload_entregas_servico": payload_entregas_servico,
                "avisos": avisos,
                "itens": itens_todos,
                "motorista": motorista,
                "veiculo": veiculo,
                "item_fila": item_fila,
                # Só permite o botão de "enviar solta" no frontend quando a
                # pré-carga resolve pra um único pedido — ver
                # service.montar_payload_pre_carga_solta.
                "permite_envio_solto": service.contar_pedidos(itens_todos) == 1,
            }
        ),
        200,
    )


@bp.post("/pre-cargas/<int:id_empresa>/<int:id_precarga>/enviar")
@login_required
@requer_envio_em_carga
def enviar_pre_carga(id_empresa: int, id_precarga: int):
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    corpo = _corpo()
    motorista_codigo_erp = corpo.get("motorista_codigo_erp") or None
    veiculo_codigo_erp = corpo.get("veiculo_codigo_erp") or None
    try:
        dt_saida = _dt_saida_da_requisicao(corpo.get("dt_saida"))
    except service.DtSaidaInvalida:
        return jsonify({"error": MSG_DT_SAIDA_INVALIDA}), 400

    try:
        resultado = _montar_preview_pre_carga(
            client,
            id_empresa,
            id_precarga,
            motorista_codigo_erp=motorista_codigo_erp,
            veiculo_codigo_erp=veiculo_codigo_erp,
            itens_selecionados=_selecao_de_itens(corpo.get("itens")),
            dt_saida=dt_saida,
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    (
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        _itens_todos,
        clientes,
        motorista,
        veiculo,
    ) = resultado
    saida = service.processar_envio_pre_carga(
        get_db(),
        _fusion_client(),
        id_empresa,
        id_precarga,
        service.codigo_pre_carga(id_empresa, id_precarga),
        motorista_codigo_erp,
        (motorista or {}).get("nome"),
        veiculo_codigo_erp,
        (veiculo or {}).get("descricao") or (veiculo or {}).get("placa"),
        payload_carga,
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        clientes_por_idclifor=clientes,
        fusion_portal_client=_fusion_portal_client(),
        forcar=bool(corpo.get("forcar")),
    )
    return jsonify(saida), 200


@bp.post("/pre-cargas/<int:id_empresa>/<int:id_precarga>/enviar-solta")
@login_required
def enviar_pre_carga_solta(id_empresa: int, id_precarga: int):
    """Modo alternativo: manda só `saveEntregaServico`, sem `saveCarga` —
    pedido fica disponível pra agrupamento manual em "Formação de carga"
    no próprio Fusion, em vez de já chegar empacotado num `cargas[]`. Só
    vale pra pré-carga de pedido único; mais de um pedido devolve 400
    sem chamar o Fusion (`service.montar_payload_pre_carga_solta` que
    decide isso, via aviso bloqueante)."""
    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    corpo = _corpo()

    try:
        resultado = service.preparar_envio_pre_carga_solta(
            client,
            id_empresa,
            id_precarga,
            itens_selecionados=_selecao_de_itens(corpo.get("itens")),
        )
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    if resultado is None:
        return jsonify({"error": MSG_CARGA_NAO_ENCONTRADA}), 404

    payload_entregas_servico, avisos, avisos_bloqueantes, _itens_todos, clientes = resultado

    saida = service.processar_envio_pre_carga_solta(
        get_db(),
        _fusion_client(),
        id_empresa,
        id_precarga,
        service.codigo_pre_carga(id_empresa, id_precarga),
        payload_entregas_servico,
        avisos,
        avisos_bloqueantes,
        clientes_por_idclifor=clientes,
        fusion_portal_client=_fusion_portal_client(),
        forcar=bool(corpo.get("forcar")),
    )
    return jsonify(saida), 200


@bp.get("/pre-cargas/fila")
@login_required
def ver_fila_pre_cargas():
    apenas_pendentes = request.args.get("todas") != "1"
    fila = service.listar_fila_pre_cargas(get_db(), apenas_pendentes=apenas_pendentes)
    fila = service.enriquecer_fila_pre_carga_com_consolidacao(_ciss_client(), fila)
    return jsonify({"fila": fila}), 200


@bp.delete("/pre-cargas/fila/<int:id_>")
@login_required
def remover_da_fila_pre_carga(id_: int):
    if not service.remover_da_fila_pre_carga(get_db(), id_):
        return jsonify({"error": "Item da fila não encontrado."}), 404
    return "", 204


# --- Envio automático de pré-carga solta --------------------------------


@bp.get("/pre-cargas/envio-automatico")
@login_required
def ver_estado_envio_automatico():
    conn = get_db()
    estado = auto_envio.obter_estado(conn)
    estado["multi_pedido_ignorado"] = auto_envio.resumo_multi_pedido(conn)
    return jsonify(estado), 200


@bp.post("/pre-cargas/envio-automatico/pausar")
@login_required
def pausar_envio_automatico():
    auto_envio.pausar(get_db())
    discord.atividade("⏸️ Envio automático de pré-carga pausado", cor=discord.COR_AVISO, campos=[("Por", quem(), True)])
    return jsonify(auto_envio.obter_estado(get_db())), 200


@bp.post("/pre-cargas/envio-automatico/retomar")
@login_required
def retomar_envio_automatico():
    auto_envio.retomar(get_db())
    discord.atividade("▶️ Envio automático de pré-carga retomado", cor=discord.COR_INFO, campos=[("Por", quem(), True)])
    return jsonify(auto_envio.obter_estado(get_db())), 200


@bp.post("/pre-cargas/envio-automatico/executar-agora")
@login_required
def executar_ciclo_agora():
    """Roda um tick do ciclo automático na hora, fora do intervalo do
    `BackgroundScheduler` (`AUTO_ENVIO_PRE_CARGA_INTERVALO_SEGUNDOS`) —
    pra testar/observar sem esperar, ou reagir a um achado do
    Diagnóstico sem precisar de redeploy. Usa o mesmo `redis_client`
    (`current_app.config["AUTO_ENVIO_REDIS_CLIENT"]`) e os mesmos
    clients do `_tick` agendado em `app.py` — o lock é compartilhado de
    verdade, então clicar durante um tick automático em andamento
    devolve `{"status": "pulado", ...}`, nunca dispara em dobro."""
    redis_client = current_app.config.get("AUTO_ENVIO_REDIS_CLIENT")
    if redis_client is None:
        return (
            jsonify({"error": "Ciclo automático desligado neste ambiente (AUTO_ENVIO_PRE_CARGA_ATIVO=false)."}),
            409,
        )

    config = current_app.config["APP_CONFIG"]
    resultado = auto_envio.executar_ciclo(
        get_db(),
        redis_client,
        _ciss_client(),
        _fusion_client(),
        _fusion_portal_client(),
        janela_horas=config.auto_envio_pre_carga_janela_horas,
        corte=config.auto_envio_pre_carga_corte,
        discord_webhook_url=config.discord_webhook_url,
        lock_timeout_segundos=config.auto_envio_pre_carga_intervalo_segundos * 3,
    )
    return jsonify(resultado), 200


# --- Rastreio Fusion → CISS (getIntErp → DBA.CARGAS_FUSION_TRACK) --------


@bp.get("/rastreio/int-erp")
@login_required
def ver_rastreio_int_erp():
    try:
        limite = max(1, min(int(request.args.get("limite", 100)), 500))
    except ValueError:
        limite = 100
    resultado = rastreio.listar(get_db(), status=request.args.get("status") or None, limite=limite)
    resultado["ativo"] = current_app.config.get("RASTREIO_REDIS_CLIENT") is not None
    config = current_app.config["APP_CONFIG"]
    resultado["automatico"] = bool(config.rastreio_int_erp_ativo and config.rastreio_int_erp_automatico)
    resultado["intervalo_segundos"] = config.rastreio_int_erp_intervalo_segundos
    return jsonify(resultado), 200


@bp.get("/rastreio/int-erp/<int:id_>")
@login_required
def ver_item_rastreio_int_erp(id_: int):
    """Pendência + linha mapeada + a linha como está de verdade em
    `DBA.CARGAS_FUSION_TRACK` (leitura, `CissClient`) — `linha_ciss`
    `None` quando ainda não foi gravada; `erro_ciss` quando o DB2 não
    respondeu (não derruba a tela por isso)."""
    item = rastreio.detalhe(get_db(), id_)
    if item is None:
        return jsonify({"error": "Pendência não encontrada."}), 404
    item["linha_ciss"] = None
    item["erro_ciss"] = None
    ciss = _ciss_client()
    if ciss is None:
        item["erro_ciss"] = MSG_CISS_NAO_CONFIGURADO
    elif item["t10_id"] is not None:
        try:
            linha = ciss.get_carga_fusion_track(item["t10_id"])
        except CissDbError:
            item["erro_ciss"] = MSG_CISS_INDISPONIVEL
        else:
            item["linha_ciss"] = (
                {chave: (str(valor) if isinstance(valor, Decimal) else valor) for chave, valor in linha.items()}
                if linha
                else None
            )
    return jsonify(item), 200


@bp.post("/rastreio/int-erp/executar-agora")
@login_required
def executar_rastreio_int_erp_agora():
    """Um tick do rastreio na hora — mesmo lock do agendado, então nunca
    consome a fila em paralelo com um tick automático."""
    redis_client = current_app.config.get("RASTREIO_REDIS_CLIENT")
    if redis_client is None:
        return (
            jsonify({"error": "Rastreio desligado neste ambiente (RASTREIO_INT_ERP_ATIVO=false)."}),
            409,
        )
    config = current_app.config["APP_CONFIG"]
    resultado = rastreio.executar_ciclo(
        get_db(),
        redis_client,
        _fusion_client(),
        current_app.config.get("CISS_ESCRITA_CLIENT"),
        discord_webhook_url=config.discord_webhook_url,
        lock_timeout_segundos=config.rastreio_int_erp_intervalo_segundos * 3,
        ciss_client=_ciss_client(),
    )
    return jsonify(resultado), 200


# --- Métricas ------------------------------------------------------------


@bp.get("/metricas")
@login_required
def ver_metricas():
    conn = get_db()
    try:
        dias = int(request.args.get("dias", 14))
    except ValueError:
        dias = 14
    dias = max(1, min(dias, 90))

    metricas = service.metricas_envio(conn, dias=dias)
    metricas["multi_pedido"] = auto_envio.resumo_multi_pedido(conn)
    metricas["multi_pedido"]["por_dia"] = auto_envio.resumo_multi_pedido_por_dia(conn, dias=dias)
    return jsonify(metricas), 200


@bp.get("/pre-cargas/envio-automatico/execucoes")
@login_required
def ver_execucoes_envio_automatico():
    try:
        limite = int(request.args.get("limite", 50))
    except ValueError:
        limite = 50
    limite = max(1, min(limite, 200))
    return jsonify({"execucoes": auto_envio.listar_execucoes(get_db(), limite=limite)}), 200


# --- Fila de envio -----------------------------------------------------


@bp.get("/fila")
@login_required
@requer_cargas_ciss
def ver_fila():
    apenas_pendentes = request.args.get("todas") != "1"
    return jsonify({"fila": service.listar_fila(get_db(), apenas_pendentes=apenas_pendentes)}), 200


@bp.delete("/fila/<int:id_>")
@login_required
@requer_cargas_ciss
def remover_da_fila(id_: int):
    if not service.remover_da_fila(get_db(), id_):
        return jsonify({"error": "Item da fila não encontrado."}), 404
    return "", 204


# --- Veículo: lido ao vivo do Fusion ---------------------------------------


@bp.get("/veiculos")
@login_required
def buscar_veiculos():
    termo = request.args.get("termo") or ""
    try:
        veiculos = service.buscar_veiculos_fusion(_fusion_portal_client(), termo)
    except FusionPortalError:
        return jsonify({"error": "Portal do Fusion indisponível. Tente novamente."}), 503
    return jsonify({"veiculos": veiculos}), 200


# --- Motorista: lido ao vivo do Fusion -------------------------------------


@bp.get("/motoristas")
@login_required
def buscar_motoristas():
    termo = request.args.get("termo") or ""
    try:
        motoristas = service.buscar_motoristas_fusion(_fusion_portal_client(), termo)
    except FusionPortalError:
        return jsonify({"error": "Portal do Fusion indisponível. Tente novamente."}), 503
    return jsonify({"motoristas": motoristas}), 200


# --- Cadastro: ajudante -----------------------------------------------------


@bp.get("/ajudantes")
@login_required
def listar_ajudantes():
    apenas_ativos = request.args.get("todos") != "1"
    return jsonify({"ajudantes": service.listar_ajudantes(get_db(), apenas_ativos=apenas_ativos)}), 200


@bp.get("/ajudantes/candidatos")
@login_required
def candidatos_ajudante():
    termo = (request.args.get("termo") or "").strip()
    if not termo:
        return jsonify({"candidatos": []}), 200

    client = _ciss_client()
    if client is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503

    try:
        candidatos = client.get_motoristas_candidatos(termo)
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503

    return jsonify({"candidatos": candidatos}), 200


@bp.post("/ajudantes")
@login_required
def criar_ajudante():
    try:
        linha = service.salvar_ajudante(get_db(), _corpo())
    except ValueError as erro:
        return jsonify({"error": str(erro)}), 400
    return jsonify({"ajudante": linha}), 201


@bp.put("/ajudantes/<int:id_>")
@login_required
def atualizar_ajudante(id_: int):
    linha = service.atualizar_ajudante(get_db(), id_, _corpo())
    if linha is None:
        return jsonify({"error": "Ajudante não encontrado."}), 404
    return jsonify({"ajudante": linha}), 200


@bp.post("/ajudantes/<int:id_>/sincronizar")
@login_required
def sincronizar_ajudante(id_: int):
    try:
        linha = service.sincronizar_ajudante(get_db(), _fusion_client(), id_)
    except service.SincronizacaoFusionError as erro:
        status = 404 if "não encontrado" in str(erro) else 503
        return jsonify({"error": str(erro)}), status
    return jsonify({"ajudante": linha}), 200


# --- Entrega Depósito (geração de pré-carga no CISS) ----------------------
#
# Cópia da aba do CISSPoder: pesquisa, produtos e "Gravar" (uma pré-carga
# por gravação, com os "Produtos selecionados"), e o envio das pré-cargas
# geradas como uma carga só no Fusion. Ver cargas_fusion/entrega_deposito.py
# e CLAUDE.md ("Geração de pré-carga no CISS"). Não passa por
# `requer_envio_em_carga`: o lote existe justamente pra ir como carga
# (decisão do negócio, 2026-12-02).

from cargas_fusion import entrega_deposito as ed  # noqa: E402
from integrations.ciss_escrita import PreCargaRecusada  # noqa: E402
from integrations.entrega_deposito import FiltroInvalido  # noqa: E402


def _ciss_ou_503():
    client = _ciss_client()
    if client is None:
        return None, (jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503)
    return client, None


@bp.get("/entrega-deposito/cadastros")
@login_required
def entrega_deposito_cadastros():
    """Tudo que os lookups (🔍) e dropdowns do grupo de filtros listam."""
    client, erro = _ciss_ou_503()
    if erro:
        return erro
    try:
        return jsonify(
            {
                "locais": client.get_locais_retirada_entrega_deposito(),
                "regioes": client.get_regioes(),
                "canais_venda": client.get_canais_venda(),
                "perfis_frete": client.get_perfis_frete(),
            }
        ), 200
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503


@bp.get("/entrega-deposito/cidades")
@login_required
def entrega_deposito_cidades():
    client, erro = _ciss_ou_503()
    if erro:
        return erro
    try:
        return jsonify({"cidades": client.buscar_cidades(request.args.get("termo") or "")}), 200
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503


@bp.post("/entrega-deposito/pesquisa")
@login_required
def entrega_deposito_pesquisa():
    client, erro = _ciss_ou_503()
    if erro:
        return erro
    try:
        filtros = ed.filtros_da_requisicao(_corpo())
        documentos = client.pesquisar_entrega_deposito(filtros)
    except FiltroInvalido as exc:
        return jsonify({"error": str(exc)}), 400
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503
    return jsonify({"documentos": documentos}), 200


@bp.post("/entrega-deposito/produtos")
@login_required
def entrega_deposito_produtos():
    """Produtos ("Liberados") e "Outros Itens" de um documento."""
    client, erro = _ciss_ou_503()
    if erro:
        return erro
    corpo = _corpo()
    try:
        id_planilha = int(corpo["id_planilha"])
        tipo = str(corpo["tipo_documento"])
        produtos = client.get_produtos_entrega_deposito(
            int(corpo["id_empresa_estoque"]),
            id_planilha,
            tipo,
            tuple(int(v) for v in corpo.get("locais_retirada") or ()),
        )
        # d_carga_produtos_outros é por pré-nota de orçamento: só pedido.
        outros = client.get_outros_itens_entrega_deposito(id_planilha) if tipo == "O" else []
    except (KeyError, TypeError, ValueError, FiltroInvalido) as exc:
        return jsonify({"error": str(exc) or "Parâmetros inválidos."}), 400
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503
    return jsonify({"produtos": produtos, "outros": outros}), 200


@bp.post("/entrega-deposito/movimento-entrega")
@login_required
def entrega_deposito_movimento_entrega():
    """Botão "Movimento de Entrega": o relatório "Movimento de Entrega
    Avançado" do CISSPoder para o documento da linha atual. Só leitura."""
    from integrations.movimento_entrega import MovimentoIndisponivel

    client, erro = _ciss_ou_503()
    if erro:
        return erro
    corpo = _corpo()
    try:
        relatorio = client.get_movimento_entrega(
            int(corpo["id_empresa"]),
            int(corpo["id_planilha"]),
            int(corpo["id_documento"]),
            str(corpo.get("serie") or ""),
            str(corpo.get("tipo_documento") or ""),
        )
    except MovimentoIndisponivel as exc:
        return jsonify({"error": str(exc)}), 400
    except (KeyError, TypeError, ValueError):
        return jsonify({"error": "Parâmetros inválidos."}), 400
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503
    return jsonify(relatorio), 200


def _usuario_ciss() -> int | None:
    try:
        return int(g.user.get("ciss_code"))
    except (TypeError, ValueError):
        return None


@bp.post("/entrega-deposito/gravar")
@login_required
def entrega_deposito_gravar():
    escrita = current_app.config.get("CISS_ESCRITA_CLIENT")
    if escrita is None:
        return jsonify({"error": MSG_CISS_NAO_CONFIGURADO}), 503
    id_usuario_ciss = _usuario_ciss()
    if id_usuario_ciss is None:
        return jsonify({"error": "Usuário logado sem código do CISS válido."}), 400
    try:
        pre_carga = ed.pre_carga_da_requisicao(_corpo())
        gravada = ed.gerar_pre_carga(
            get_db(), escrita, pre_carga, usuario=g.user.get("username") or "", id_usuario_ciss=id_usuario_ciss
        )
    except (ed.LoteInvalido, PreCargaRecusada) as exc:
        return jsonify({"error": str(exc)}), 400
    except CissDbError:
        return jsonify({"error": "Gravação no CISS falhou — nada foi gravado. Tente novamente."}), 503
    return jsonify({"pre_carga": gravada}), 201


@bp.get("/entrega-deposito/pre-cargas")
@login_required
def entrega_deposito_pre_cargas():
    """Pré-cargas lidas ao vivo do CISS (podem ter sido apagadas ou
    alteradas no CISSPoder) + os lotes já criados aqui. `?cargas=1`
    ("Mostrar Pré-cargas e Cargas") traz também as cargas já formadas no
    CISS, pra irem no mesmo lote."""
    db = get_db()
    client, erro = _ciss_ou_503()
    if erro:
        return erro
    try:
        pre_cargas = ed.listar_pre_cargas_disponiveis(db, client)
        cargas = ed.listar_cargas_disponiveis(db, client) if request.args.get("cargas") == "1" else []
    except CissDbError:
        return jsonify({"error": MSG_CISS_INDISPONIVEL}), 503
    return jsonify(
        {
            "pre_cargas": pre_cargas,
            "cargas": cargas,
            "nao_aplicaveis": ed.listar_nao_aplicaveis(db),
            "lotes": ed.listar_lotes(db),
        }
    ), 200


@bp.post("/entrega-deposito/pre-cargas/nao-aplicavel")
@login_required
def entrega_deposito_nao_aplicavel():
    """Marca (`nao_aplicavel: true`, padrão) ou desmarca pré-cargas desta
    tela como "Não aplicável" — somem do envio ao Fusion. Nada muda no CISS."""
    corpo = _corpo()
    try:
        n = ed.marcar_nao_aplicavel(
            get_db(),
            _chaves_da_requisicao(corpo),
            usuario=g.user.get("username") or "",
            nao_aplicavel=corpo.get("nao_aplicavel", True) is not False,
        )
    except ed.LoteInvalido as exc:
        return jsonify({"error": str(exc)}), 400
    return jsonify({"alteradas": n}), 200


def _lote_provisorio(corpo: dict):
    client, erro = _ciss_ou_503()
    if erro:
        return None, erro
    try:
        return ed.lote_provisorio(get_db(), client, _chaves_da_requisicao(corpo), _cargas_da_requisicao(corpo)), None
    except ed.LoteInvalido as exc:
        return None, (jsonify({"error": str(exc)}), 400)
    except CissDbError:
        return None, (jsonify({"error": MSG_CISS_INDISPONIVEL}), 503)


def _chaves_da_requisicao(corpo: dict) -> list[tuple[int, int]]:
    try:
        return [(int(p["id_empresa"]), int(p["id_precarga"])) for p in corpo.get("pre_cargas") or []]
    except (KeyError, TypeError, ValueError):
        raise ed.LoteInvalido("Pré-cargas inválidas.") from None


def _cargas_da_requisicao(corpo: dict) -> list[tuple[int, int]]:
    try:
        return [(int(c["id_empresa"]), int(c["id_planilha"])) for c in corpo.get("cargas") or []]
    except (KeyError, TypeError, ValueError):
        raise ed.LoteInvalido("Cargas inválidas.") from None


def _montar_envio(lote: dict, corpo: dict):
    client, erro = _ciss_ou_503()
    if erro:
        return None, erro
    try:
        dt_saida = _dt_saida_da_requisicao(corpo.get("dt_saida"))
    except service.DtSaidaInvalida:
        return None, (jsonify({"error": MSG_DT_SAIDA_INVALIDA}), 400)
    mot_cod = corpo.get("motorista_codigo_erp") or None
    vei_cod = corpo.get("veiculo_codigo_erp") or None
    try:
        motorista = service.motorista_por_codigo_erp(_fusion_portal_client(), mot_cod) if mot_cod else None
        veiculo = service.veiculo_por_codigo_erp(_fusion_portal_client(), vei_cod) if vei_cod else None
        montado = ed.montar_payload_lote(client, lote, motorista, veiculo, dt_saida=dt_saida, conn=get_db())
    except CissDbError:
        return None, (jsonify({"error": MSG_CISS_INDISPONIVEL}), 503)
    except FusionPortalError:
        return None, (jsonify({"error": "Portal do Fusion indisponível."}), 503)
    return (motorista, veiculo, *montado), None


@bp.post("/entrega-deposito/envio/preview")
@login_required
def entrega_deposito_envio_preview():
    corpo = _corpo()
    lote, erro = _lote_provisorio(corpo)
    if erro:
        return erro
    montado, erro = _montar_envio(lote, corpo)
    if erro:
        return erro
    _mot, _vei, payload_carga, servico, avisos, bloqueantes, _clientes = montado
    return jsonify(
        {"pedidos": len(servico), "avisos": avisos, "avisos_bloqueantes": bloqueantes, "payload_carga": payload_carga}
    ), 200


def _enviar(lote: dict, corpo: dict, *, forcar: bool):
    montado, erro = _montar_envio(lote, corpo)
    if erro:
        return erro
    motorista, veiculo, payload_carga, servico, avisos, bloqueantes, clientes = montado
    saida = ed.enviar_lote(
        get_db(),
        _fusion_client(),
        lote["id"],
        payload_carga,
        servico,
        avisos,
        bloqueantes,
        motorista=motorista,
        veiculo=veiculo,
        clientes_por_idclifor=clientes,
        fusion_portal_client=_fusion_portal_client(),
        forcar=forcar,
    )
    return jsonify(saida), 200


@bp.post("/entrega-deposito/envio")
@login_required
def entrega_deposito_envio():
    """Junta as pré-cargas escolhidas num lote e manda ao Fusion como uma
    carga. Avisos bloqueantes (sem motorista/veículo) são conferidos antes
    de criar o lote — nada fica preso num lote que nunca foi enviado."""
    corpo = _corpo()
    db = get_db()
    id_usuario_ciss = _usuario_ciss()
    if id_usuario_ciss is None:
        return jsonify({"error": "Usuário logado sem código do CISS válido."}), 400
    provisorio, erro = _lote_provisorio(corpo)
    if erro:
        return erro
    montado, erro = _montar_envio(provisorio, corpo)
    if erro:
        return erro
    if montado[5]:
        return jsonify({"status": "pendente", "motivo": "; ".join(montado[5]), "avisos": montado[4]}), 200
    try:
        lote = ed.criar_lote(db, provisorio, usuario=g.user.get("username") or "", id_usuario_ciss=id_usuario_ciss)
    except ed.LoteInvalido as exc:
        return jsonify({"error": str(exc)}), 400
    return _enviar(lote, corpo, forcar=False)


@bp.post("/entrega-deposito/lotes/<int:lote_id>/enviar")
@login_required
def entrega_deposito_reenviar(lote_id: int):
    lote = ed.buscar_lote(get_db(), lote_id)
    if lote is None:
        return jsonify({"error": "Lote não encontrado."}), 404
    corpo = _corpo()
    return _enviar(lote, corpo, forcar=bool(corpo.get("forcar")))


@bp.post("/entrega-deposito/lotes/<int:lote_id>/roteirizar")
@login_required
def entrega_deposito_roteirizar(lote_id: int):
    """Repete a roteirização (`atualizaSeqRomaneio`) de um lote já enviado
    — a automática, logo depois do envio, pode ter falhado."""
    saida = ed.roteirizar_lote(get_db(), _fusion_client(), lote_id)
    if saida["status"] == "nao_encontrado":
        return jsonify({"error": "Lote não encontrado."}), 404
    if saida["status"] == "nao_enviado":
        return jsonify({"error": "Lote ainda não foi enviado ao Fusion."}), 400
    return jsonify({**saida, "lote": ed.buscar_lote(get_db(), lote_id)}), 200
