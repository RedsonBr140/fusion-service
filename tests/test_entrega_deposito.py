"""Entrega Depósito: SQL da tela com filtros, gravação de pré-carga no CISS
(sequência capturada do CISSPoder) e o lote que vai ao Fusion como carga."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

import database
from cargas_fusion import entrega_deposito as ed
from integrations import ciss_escrita
from integrations.ciss import validate_readonly_query
from integrations.ciss_escrita import ItemPreCarga, PreCargaNova, PreCargaRecusada
from integrations.entrega_deposito import FiltroInvalido, FiltrosPesquisa, montar_pesquisa, montar_produtos


def _filtros(**kw):
    base = dict(
        empresas_estoque=(1, 2),
        data_inicial=date(2026, 11, 1),
        data_final=date(2026, 12, 2),
        locais_retirada=(1, 37),
    )
    base.update(kw)
    return FiltrosPesquisa(**base)


# --- SQL ------------------------------------------------------------------


def test_pesquisa_params_batem_com_os_marcadores_e_e_so_leitura():
    sql, params = montar_pesquisa(
        _filtros(empresas_venda=(1,), numero_nota=167639, numero_pedido=616672, subprodutos=(5,), bairro="centro")
    )
    validate_readonly_query(sql)
    assert sql.count("?") == len(params)
    # slot 1 está nos três ramos do UNION
    assert sql.count("PR.IDEMPRESABAIXAEST IN (?, ?)") == 3
    assert "%CENTRO%" in params


def test_pesquisa_sem_filtro_opcional_deixa_slots_verdadeiros():
    sql, params = montar_pesquisa(_filtros())
    assert sql.count("?") == len(params)
    assert "5=5" in sql and "3=3" in sql and "2=2" in sql


@pytest.mark.parametrize(
    "kw,msg",
    [({"locais_retirada": ()}, "ponto de retirada"), ({"empresas_estoque": ()}, "empresa")],
)
def test_pesquisa_exige_obrigatorios(kw, msg):
    with pytest.raises(FiltroInvalido, match=msg):
        montar_pesquisa(_filtros(**kw))


def test_produtos_argumentos_na_ordem_do_texto():
    sql, params = montar_produtos(1, 22326052, "N", (1, 37))
    validate_readonly_query(sql)
    assert sql.count("?") == len(params)
    assert params.count(22326052) == 5 and params.count("N") == 21
    assert sql.rstrip().endswith("AND IDLOCALRETIRADA IN (?, ?)")
    assert ":empresa" not in sql and "4=4" not in sql


# --- Gravação -------------------------------------------------------------


class _Db:
    database, host, timeout = "X", "h", 1

    def connection_string(self):
        return "DSN=x"


class _Driver:
    class Error(Exception):
        pass

    def __init__(self, *, saldo="5.000", mov=900, max_hist=8, entregue="F", bloqueada="F"):
        self.saldo, self.mov, self.max_hist = saldo, mov, max_hist
        self.entregue, self.bloqueada = entregue, bloqueada
        self.executados: list[tuple[str, list]] = []
        self.commits = self.rollbacks = 0

    def _responder(self, sql):
        if "COUNT(*) AS N FROM DBA.CONFIG_CONTADOR" in sql:
            return ["N"], [(1,)]
        if sql.startswith("SELECT IDCONTADOR"):
            return ["IDCONTADOR"], [(797900,)]
        if "CURRENT TIMESTAMP" in sql:
            return ["AGORA"], [("2026-12-02T10:00:00-03:00",)]
        if "QTDSALDODISP" in sql and "PRODUTO_RETIRAR" in sql and "FLAGENTREGUE" not in sql.split("FROM")[0]:
            cols = ["IDEMPRESA", "IDPLANILHA", "IDPRODUTO", "IDSUBPRODUTO", "NUMSEQUENCIA", "IDLOCALRETIRADA",
                    "QTDSALDODISP", "NUMSEQUENCIAORIGEM", "NUMSEQUENCIAORIGEMML"]
            return cols, [(1, 100, 10, 11, 1, 1, self.saldo, 1, 1), (1, 100, 20, 21, 2, 1, self.saldo, 2, 2)]
        if sql.startswith("SELECT PR.FLAGENTREGUE"):
            return ["FLAGENTREGUE", "FLAGENTREGABLOQUEADA", "IDEMPRESABAIXAEST"], [(self.entregue, self.bloqueada, 1)]
        if "IDMOVLOGISTICA FROM SYSIBM" in sql or "AS IDMOVLOGISTICA" in sql:
            return ["IDMOVLOGISTICA"], [(self.mov,)]
        if sql.startswith("SELECT MAX(NUMSEQUENCIA)"):
            return ["N"], [(self.max_hist,)]
        return None, []

    def connect(self, *_a, **_kw):
        driver = self

        class Cursor:
            description = None
            linhas: list = []

            def execute(self, sql, params):
                driver.executados.append((sql, list(params)))
                cols, self.linhas = driver._responder(sql)
                self.description = [(c,) for c in cols] if cols else None

            def fetchall(self):
                return self.linhas

            def close(self):
                pass

        class Conexao:
            def cursor(self):
                return Cursor()

            def commit(self):
                driver.commits += 1

            def rollback(self):
                driver.rollbacks += 1

            def close(self):
                pass

        return Conexao()


def _item(produto=10, sub=11, seq=1, qtd="2"):
    return ItemPreCarga(1, 100, produto, sub, seq, 1, 1, "N", Decimal(qtd))


def _gravar(driver, pre_cargas, monkeypatch):
    monkeypatch.setattr(ciss_escrita, "_load_driver", lambda: driver)
    return ciss_escrita.CissEscritaClient(_Db()).gravar_pre_cargas(pre_cargas, 999)


def _escritas(driver):
    return [(sql, p) for sql, p in driver.executados if not sql.startswith("SELECT")]


def test_grava_na_sequencia_da_tela(monkeypatch):
    driver = _Driver()
    ids = _gravar(
        driver,
        [PreCargaNova("DOC.CLIENTE", (_item(), _item(20, 21, 2, "1"))), PreCargaNova("OUTRO", (_item(qtd="1"),))],
        monkeypatch,
    )
    assert ids == [797900, 797901] and driver.commits == 1
    escritas = _escritas(driver)
    assert "SET DESCRCONTADOR = DESCRCONTADOR" in escritas[0][0]  # trava antes de ler
    assert escritas[1][1] == [797902, "CTDPRECARGA"]
    tabelas = [sql.split()[2] for sql, _ in escritas[2:]]
    assert tabelas == [
        "DBA.PRE_CARGA",
        "DBA.PRE_CARGA_PROD", "DBA.PRECARGA_LOGISTICA_MOVIMENTO", "DBA.HISTORICO_LOGISTICA_MOVIMENTO",
        "DBA.PRE_CARGA_PROD", "DBA.PRECARGA_LOGISTICA_MOVIMENTO", "DBA.HISTORICO_LOGISTICA_MOVIMENTO",
        "DBA.PRE_CARGA",
        "DBA.PRE_CARGA_PROD", "DBA.PRECARGA_LOGISTICA_MOVIMENTO", "DBA.HISTORICO_LOGISTICA_MOVIMENTO",
    ]
    assert escritas[2][1][3] == 999  # IDUSUARIO = quem está logado
    # NUMSEQUENCIA do histórico cresce localmente no mesmo IDMOVLOGISTICA
    historicos = [p for sql, p in escritas if "HISTORICO" in sql]
    assert [h[1] for h in historicos] == [9, 10, 11]
    assert all(h[3] in (797900, 797901) for h in historicos)  # IDDOCUMENTO = pré-carga


def test_quantidade_acima_do_disponivel_somando_o_lote_volta_tudo(monkeypatch):
    driver = _Driver(saldo="2.000")
    with pytest.raises(PreCargaRecusada, match="superior"):
        _gravar(driver, [PreCargaNova("A", (_item(qtd="1.5"),)), PreCargaNova("B", (_item(qtd="1"),))], monkeypatch)
    assert driver.commits == 0 and driver.rollbacks == 1
    assert not any("INSERT" in sql for sql, _ in driver.executados)


@pytest.mark.parametrize("kw,msg", [({"bloqueada": "T"}, "bloqueada"), ({"entregue": "T"}, "entregue"), ({"mov": None}, "logístico")])
def test_recusas_da_tela(monkeypatch, kw, msg):
    driver = _Driver(**kw)
    with pytest.raises(PreCargaRecusada, match=msg):
        _gravar(driver, [PreCargaNova("A", (_item(),))], monkeypatch)
    assert driver.commits == 0


def test_allow_list_aceita_so_as_tabelas_de_pre_carga():
    ciss_escrita.validate_escrita_permitida(ciss_escrita.SQL_INSERT_PRE_CARGA)
    with pytest.raises(Exception):
        ciss_escrita.validate_escrita_permitida("INSERT INTO DBA.RETIRADA_PRODUTOS (X) VALUES (1)")


# --- Lote -------------------------------------------------------------------


@pytest.fixture
def conn(tmp_path):
    caminho = tmp_path / "t.db"
    database.init_database(caminho)
    c = database.connect(caminho)
    yield c
    c.close()


class _EscritaFalsa:
    def __init__(self):
        self.chamadas = []

    def gravar_pre_cargas(self, pre_cargas, id_usuario):
        self.chamadas.append((pre_cargas, id_usuario))
        return [500 + i for i in range(len(pre_cargas))]


class _CissFalso:
    def get_itens_pre_carga(self, id_precarga):
        return [
            {"IDPLANILHADOCORI": id_precarga * 10, "IDORCAMENTO": id_precarga + 1, "IDCLIFOR": 7,
             "QTDPRODUTO": "1", "IDSUBPRODUTO": 3, "VALTOTLIQUIDO": "10", "DESCRCOMPRODUTO": "X"}
        ]

    def get_cliente_fusion(self, idc):
        return {"CODIGO_CLIENTE": idc, "RAZAO_CLIENTE": "CLIENTE"}


class _FusionFalso:
    def __init__(self):
        self.cargas = []

    def save_entrega_servico(self, dados):
        return {"success": ["ok"], "errors": []}

    def save_carga(self, dados):
        self.cargas.append(dados)
        return {"success": "0,123", "errors": []}

    def send_clientes(self, dados):
        return {"success": "1", "errors": []}


def _gerar(conn):
    return ed.gerar_lote(
        conn, _EscritaFalsa(), [PreCargaNova("a", (_item(),)), PreCargaNova("b", (_item(),))],
        usuario="usuario", id_usuario_ciss=999,
    )


def test_lote_vira_uma_carga_com_pedidos_pc_de_cada_pre_carga(conn):
    lote = _gerar(conn)
    assert lote["codigo_erp"] == f"PCL_1_{lote['id']}"
    assert ed.pre_cargas_em_lote(conn) == {(1, 500), (1, 501)}

    mot = {"codigo_erp": "9", "nome": "M"}
    vei = {"codigo_erp": "4", "placa": "ABC1234"}
    carga, servico, avisos, bloq, clientes = ed.montar_payload_lote(_CissFalso(), lote, mot, vei)
    assert not bloq
    assert [s["pedido_erp"] for s in servico] == ["501_PC500", "502_PC501"]
    assert [e["seq_entrega"] for e in carga["cargas"][0]["entregas_carga"]] == ["1", "2"]
    assert carga["cargas"][0]["codigo_erp"] == lote["codigo_erp"]
    assert carga["cargas"][0]["codmotorista"] == "9"


def test_sem_motorista_bloqueia_e_envio_marca_fila(conn):
    lote = _gerar(conn)
    *_, bloq, _ = ed.montar_payload_lote(_CissFalso(), lote, None, None)
    assert any("motorista" in a for a in bloq)

    mot, vei = {"codigo_erp": "9", "nome": "M"}, {"codigo_erp": "4", "placa": "ABC1234"}
    carga, servico, avisos, bloq, clientes = ed.montar_payload_lote(_CissFalso(), lote, mot, vei)
    fusion = _FusionFalso()
    saida = ed.enviar_lote(conn, fusion, lote["id"], carga, servico, avisos, bloq, motorista=mot, veiculo=vei,
                           clientes_por_idclifor={})
    assert saida["status"] == "enviado" and len(fusion.cargas) == 1
    from cargas_fusion import service
    assert {(1, 500), (1, 501)} <= service.pre_cargas_ja_enviadas(conn)
    again = ed.enviar_lote(conn, fusion, lote["id"], carga, servico, avisos, bloq, motorista=mot, veiculo=vei,
                           clientes_por_idclifor={})
    assert again["status"] == "ja_enviado" and len(fusion.cargas) == 1


def test_requisicao_rejeita_empresas_de_estoque_misturadas():
    item = {"id_empresa_venda": 1, "id_planilha": 1, "id_produto": 1, "id_subproduto": 1, "numsequencia": 1,
            "id_local_retirada": 1, "tipo_documento": "N", "quantidade": "1"}
    with pytest.raises(ed.LoteInvalido):
        ed.pre_cargas_da_requisicao({"pre_cargas": [
            {"descricao": "a", "itens": [{**item, "id_empresa_estoque": 1}]},
            {"descricao": "b", "itens": [{**item, "id_empresa_estoque": 2}]},
        ]})
