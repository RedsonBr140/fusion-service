"""Botão "Movimento de Entrega" — o SQL dos DataWindows com os argumentos
de retrieval trocados por parâmetro (ver integrations/movimento_entrega.py)."""

from __future__ import annotations

import re
from datetime import date, datetime

import pytest

from integrations import movimento_entrega as me
from integrations.ciss import validate_readonly_query

# Quantos `:ra_*` cada DataWindow tem — o mesmo número de marcadores \x01 do
# texto decifrado e de referências no .dwo (conferido na extração).
ARGUMENTOS = {"cabecalho": 4, "situacao": 64, "pendentes": 10, "retirados": 23, "devolvidos": 9, "devolucao_nota": 10}


@pytest.mark.parametrize("secao", ["cabecalho", *me.SECOES])
def test_cada_secao_vira_leitura_parametrizada(secao):
    args = me.argumentos_pedido(11, 22323783, 629048)
    sql, params = me.montar(secao, args)
    validate_readonly_query(sql)
    assert not re.search(r":ra_\w", sql, re.I)
    assert len(params) == ARGUMENTOS[secao] == sql.count("?")
    assert sql.count("CAST(? AS ") == len(params)


def test_pedido_vai_com_orcamento_pdv_caixa_zero_e_data_1900():
    sql, params = me.montar("situacao", me.argumentos_pedido(11, 22323783, 629048))
    assert set(params) == {11, 629048, "PDV", 0, date(1900, 1, 1)}


def test_cabecalho_usa_a_planilha():
    _sql, params = me.montar("cabecalho", me.argumentos_pedido(11, 22323783, 629048))
    assert params == [11, 22323783, 11, 22323783]


def test_nota_le_numero_serie_caixa_e_data_da_nota():
    a = me.argumentos_nota(4, 22247862, {"NUMNOTA": 246429, "SERIENOTA": "102", "NUMCUPOMFISCAL": None,
                                         "IDCAIXA": 102, "DTMOVIMENTO": "2026-11-15T08:51:29.363000-03:00"})
    assert (a.numnota, a.serie, a.id_caixa, a.dt_movimento) == (246429, "102", 102, date(2026, 11, 15))


def test_cupom_usa_numero_do_cupom():
    a = me.argumentos_nota(1, 5, {"NUMNOTA": 9, "SERIENOTA": "ECF", "NUMCUPOMFISCAL": 777, "IDCAIXA": 3,
                                  "DTMOVIMENTO": datetime(2026, 12, 1, 10, 0)})
    assert (a.numnota, a.dt_movimento) == (777, date(2026, 12, 1))


def test_secao_que_comeca_com_parentese_e_embrulhada():
    sql, _ = me.montar("devolvidos", me.argumentos_pedido(1, 2, 3))
    assert sql.startswith("SELECT * FROM (") and sql.rstrip().endswith(") AS MOVIMENTO")


def test_literais_com_acento_voltam_certos():
    linhas = [{"NOMEMOTORISTA": "0 - N\ufffdo Informado", "SITUACAO": "Pr\ufffd-Carga", "X": 1}]
    assert me.corrigir_literais(linhas) == [{"NOMEMOTORISTA": "0 - Não Informado", "SITUACAO": "Pré-Carga", "X": 1}]
