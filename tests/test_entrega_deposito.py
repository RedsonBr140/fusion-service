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
from integrations.entrega_deposito import (
    FiltroInvalido,
    FiltrosPesquisa,
    montar_outros,
    montar_pesquisa,
    montar_produtos,
)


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
        _filtros(empresas_venda=(1,), documento=628859, subprodutos=(5,), bairro="centro", regioes=(3,),
                 cidades=(10,), canal_venda=1, tipo_documento="O")
    )
    validate_readonly_query(sql)
    assert sql.count("?") == len(params)
    # slot 1 está nos três ramos do UNION
    assert sql.count("PR.IDEMPRESABAIXAEST IN (?, ?)") == 3
    assert "%CENTRO%" in params


def test_documento_procura_em_todo_tipo_como_a_tela():
    """Package cache: o mesmo número vai pra nota/cupom (3), condicional (4),
    pedido (5) e `iddocumento` no SELECT externo."""
    sql, params = montar_pesquisa(_filtros(documento=628859))
    assert "PR.NUMCUPOMFISCAL = ?" in sql and "CONDICIONAL.IDCONDICIONAL = ?" in sql
    assert "ORCAMENTO.IDORCAMENTO = ?" in sql and "IDDOCUMENTO = ?" in sql
    assert params.count(628859) == 5
    assert "3=3" not in sql and "4=4" not in sql and "5=5" not in sql


def test_pesquisa_sem_filtro_opcional_deixa_slots_verdadeiros():
    sql, params = montar_pesquisa(_filtros())
    assert sql.count("?") == len(params)
    assert "5=5" in sql and "3=3" in sql and "2=2" in sql and "7=7" in sql


def test_previsao_de_entrega_usa_dtini_dtfim_ou_horario():
    sql, _ = montar_pesquisa(_filtros(tipo_busca="P"))
    assert "DBA.DTINI" in sql and "PR.DTMOVIMENTO BETWEEN" not in sql
    sql, params = montar_pesquisa(_filtros(tipo_busca="P", hora_inicial="08:00", hora_final="18:00:00"))
    assert "PR.DTPREVENTREGA BETWEEN CAST(? AS TIMESTAMP)" in sql
    assert "2026-11-01 08:00:00" in params and "2026-12-02 18:00:00" in params
    # Emissão ignora horário, como a tela (campo desabilitado)
    sql, _ = montar_pesquisa(_filtros(hora_inicial="08:00"))
    assert "DTPREVENTREGA BETWEEN" not in sql


def test_outros_itens_por_pre_nota():
    sql, params = montar_outros(22330641)
    validate_readonly_query(sql)
    assert sql.count("?") == 1 and params == [22330641]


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


class _CissFalso:
    """`abertas`: pré-cargas que o CISS diz existir sem carga formada."""

    def __init__(self, abertas=((1, 500, "A"), (1, 501, "B"))):
        self.abertas = list(abertas)
        self.apagadas: set[int] = set()

    def get_pre_cargas_sem_carga(self, *, desde=None, ids=None, apenas_fusion=True, limite=500):
        linhas = [
            {"IDEMPRESA": e, "IDPRECARGA": p, "DESCRPRECARGA": d, "IDUSUARIO": 9, "NOMEUSUARIO": "FULANO",
             "DTMOVIMENTO": "2026-12-03T10:00:00-03:00", "QTDITENS": 1, "QTDDOCUMENTOS": 1}
            for e, p, d in self.abertas
        ]
        if ids is not None:
            linhas = [l for l in linhas if l["IDPRECARGA"] in ids]
        return sorted(linhas, key=lambda l: -l["IDPRECARGA"])

    def get_itens_pre_carga(self, id_precarga):
        if id_precarga in self.apagadas:
            return []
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
    escrita = _EscritaFalsa()
    for desc in ("a", "b"):
        ed.gerar_pre_carga(conn, escrita, PreCargaNova(desc, (_item(),)), usuario="usuario", id_usuario_ciss=999)
    return escrita


class _EscritaFalsa:
    """Um id por gravação, como o contador do CISS."""

    def __init__(self):
        self.proximo = 500

    def gravar_pre_cargas(self, pre_cargas, id_usuario):
        assert len(pre_cargas) == 1
        self.proximo += 1
        return [self.proximo - 1]


MOT, VEI = {"codigo_erp": "9", "nome": "M"}, {"codigo_erp": "4", "placa": "ABC1234"}


def test_gravar_registra_pre_carga_sem_lote_e_tira_do_envio_automatico(conn):
    _gerar(conn)
    assert ed.pre_cargas_em_lote(conn) == {(1, 500), (1, 501)}


def test_lista_so_as_desta_tela_com_estado_do_ciss(conn):
    """Gravada aqui mas apagada no CISSPoder some; alterada lá vem com a
    descrição de lá; feita no CISSPoder não aparece."""
    _gerar(conn)  # 500 e 501 registradas aqui
    ciss = _CissFalso([(1, 501, "ALTERADA NO CISS"), (1, 777, "FEITA NO CISSPODER")])
    lista = ed.listar_pre_cargas_disponiveis(conn, ciss)
    assert [(p["id_precarga"], p["descricao"]) for p in lista] == [(501, "ALTERADA NO CISS")]
    with pytest.raises(ed.LoteInvalido, match="não existe mais no CISS"):
        ed.lote_provisorio(conn, ciss, [(1, 500)])
    with pytest.raises(ed.LoteInvalido, match="não foi gerada por esta tela"):
        ed.lote_provisorio(conn, ciss, [(1, 777)])


def test_lote_vira_uma_carga_com_pedidos_pc_de_cada_pre_carga(conn):
    _gerar(conn)
    ciss = _CissFalso()
    lote = ed.criar_lote(conn, ed.lote_provisorio(conn, ciss, [(1, 501), (1, 500)]), usuario="usuario", id_usuario_ciss=999)
    assert lote["codigo_erp"] == f"PCL_1_{lote['id']}"
    assert [p["descricao"] for p in lote["pre_cargas"]] == ["A", "B"]
    assert ed.listar_pre_cargas_disponiveis(conn, ciss) == []
    carga, servico, avisos, bloq, clientes = ed.montar_payload_lote(ciss, lote, MOT, VEI)
    assert not bloq
    assert [s["pedido_erp"] for s in servico] == ["501_PC500", "502_PC501"]
    assert [e["seq_entrega"] for e in carga["cargas"][0]["entregas_carga"]] == ["1", "2"]
    assert carga["cargas"][0]["codigo_erp"] == lote["codigo_erp"]
    assert carga["cargas"][0]["codmotorista"] == "9"
    with pytest.raises(ed.LoteInvalido, match="já está em outro lote"):
        ed.lote_provisorio(conn, ciss, [(1, 500)])
    # Apagada no CISS depois de entrar no lote: o reenvio bloqueia.
    ciss.apagadas.add(500)
    *_, bloq, _ = ed.montar_payload_lote(ciss, lote, MOT, VEI)
    assert any("500" in a and "não existe mais" in a for a in bloq)


def test_criar_lote_nao_rouba_pre_carga_de_outro_lote(conn):
    _gerar(conn)
    ciss = _CissFalso()
    provisorio = ed.lote_provisorio(conn, ciss, [(1, 500)])
    ed.criar_lote(conn, provisorio, usuario="usuario", id_usuario_ciss=999)
    with pytest.raises(ed.LoteInvalido, match="já está em outro lote"):
        ed.criar_lote(conn, provisorio, usuario="usuario", id_usuario_ciss=999)
    assert conn.execute("SELECT COUNT(*) FROM entrega_deposito_lote").fetchone()[0] == 1


def test_empresas_misturadas_e_lista_vazia(conn):
    _gerar(conn)
    conn.execute("UPDATE entrega_deposito_lote_precarga SET id_empresa = 2 WHERE id_precarga = 501")
    conn.commit()
    ciss = _CissFalso([(1, 500, "A"), (2, 501, "B")])
    with pytest.raises(ed.LoteInvalido, match="misturar"):
        ed.lote_provisorio(conn, ciss, [(1, 500), (2, 501)])
    with pytest.raises(ed.LoteInvalido, match="ao menos"):
        ed.lote_provisorio(conn, ciss, [])


def test_sem_motorista_bloqueia_e_envio_marca_fila(conn):
    _gerar(conn)
    ciss = _CissFalso()
    provisorio = ed.lote_provisorio(conn, ciss, [(1, 500), (1, 501)])
    *_, bloq, _ = ed.montar_payload_lote(ciss, provisorio, None, None)
    assert any("motorista" in a for a in bloq)

    lote = ed.criar_lote(conn, provisorio, usuario="usuario", id_usuario_ciss=999)
    carga, servico, avisos, bloq, clientes = ed.montar_payload_lote(ciss, lote, MOT, VEI)
    fusion = _FusionFalso()
    saida = ed.enviar_lote(conn, fusion, lote["id"], carga, servico, avisos, bloq, motorista=MOT, veiculo=VEI,
                           clientes_por_idclifor={})
    assert saida["status"] == "enviado" and len(fusion.cargas) == 1
    from cargas_fusion import service
    assert {(1, 500), (1, 501)} <= service.pre_cargas_ja_enviadas(conn)
    again = ed.enviar_lote(conn, fusion, lote["id"], carga, servico, avisos, bloq, motorista=MOT, veiculo=VEI,
                           clientes_por_idclifor={})
    assert again["status"] == "ja_enviado" and len(fusion.cargas) == 1


def test_requisicao_rejeita_empresas_de_estoque_misturadas():
    item = {"id_empresa_venda": 1, "id_planilha": 1, "id_produto": 1, "id_subproduto": 1, "numsequencia": 1,
            "id_local_retirada": 1, "tipo_documento": "N", "quantidade": "1"}
    with pytest.raises(ed.LoteInvalido):
        ed.pre_carga_da_requisicao({"descricao": "a", "itens": [
            {**item, "id_empresa_estoque": 1}, {**item, "id_empresa_estoque": 2},
        ]})


def test_migracao_tira_not_null_do_lote(tmp_path):
    import sqlite3
    caminho = tmp_path / "velho.db"
    c = sqlite3.connect(caminho)
    c.execute("CREATE TABLE entrega_deposito_lote (id INTEGER PRIMARY KEY)")
    c.execute("CREATE TABLE entrega_deposito_lote_precarga (lote_id INTEGER NOT NULL, id_empresa INTEGER NOT NULL, "
              "id_precarga INTEGER NOT NULL, descricao TEXT NOT NULL, PRIMARY KEY (id_empresa, id_precarga))")
    c.execute("INSERT INTO entrega_deposito_lote VALUES (1)")
    c.execute("INSERT INTO entrega_deposito_lote_precarga VALUES (1, 1, 7, 'X')")
    c.commit(); c.close()
    database.init_database(caminho)
    c = database.connect(caminho)
    linha = c.execute("SELECT lote_id, id_precarga, usuario FROM entrega_deposito_lote_precarga").fetchone()
    assert tuple(linha) == (1, 7, None)
    assert "nao_aplicavel_em" in database._colunas(c, "entrega_deposito_lote_precarga")
    c.execute("INSERT INTO entrega_deposito_lote_precarga (id_empresa, id_precarga, descricao) VALUES (1, 8, 'Y')")
    c.close()


def test_nao_aplicavel_some_do_envio_e_pode_voltar(conn):
    _gerar(conn)
    ciss = _CissFalso()
    assert ed.marcar_nao_aplicavel(conn, [(1, 500)], usuario="fulano") == 1
    assert [p["id_precarga"] for p in ed.listar_pre_cargas_disponiveis(conn, ciss)] == [501]
    [na] = ed.listar_nao_aplicaveis(conn)
    assert (na["id_precarga"], na["nao_aplicavel_por"]) == (500, "fulano") and na["nao_aplicavel_em"]
    with pytest.raises(ed.LoteInvalido, match="não aplicável"):
        ed.lote_provisorio(conn, ciss, [(1, 500)])
    # continua fora do envio automático solto
    assert (1, 500) in ed.pre_cargas_em_lote(conn)

    ed.marcar_nao_aplicavel(conn, [(1, 500)], usuario="fulano", nao_aplicavel=False)
    assert ed.listar_nao_aplicaveis(conn) == []
    assert [p["id_precarga"] for p in ed.listar_pre_cargas_disponiveis(conn, ciss)] == [501, 500]


def test_nao_aplicavel_recusa_de_fora_e_em_lote(conn):
    _gerar(conn)
    ciss = _CissFalso()
    with pytest.raises(ed.LoteInvalido, match="não foi gerada"):
        ed.marcar_nao_aplicavel(conn, [(1, 777)], usuario="x")
    ed.criar_lote(conn, ed.lote_provisorio(conn, ciss, [(1, 500)]), usuario="x", id_usuario_ciss=1)
    with pytest.raises(ed.LoteInvalido, match="já está no lote"):
        ed.marcar_nao_aplicavel(conn, [(1, 501), (1, 500)], usuario="x")
    assert ed.listar_nao_aplicaveis(conn) == []  # nada marcado: tudo ou nada
