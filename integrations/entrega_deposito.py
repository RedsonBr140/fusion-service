"""SQL da aba **Entrega Depósito** do CISSPoder (pré-carga), copiado 1:1.

Os dois textos em `integrations/sql/` são os DataWindows do próprio
CISSPoder (`logistica.pbd`), decifrados e conferidos palavra por palavra
contra o que a tela executou no DB2 (package cache) — ver
`docs/entrega-deposito-precarga.md`:

- `entrega_deposito_pesquisa.sql` = `d_carga_pesquisa`: a grade de
  documentos, o SELECT que roda no OK do grupo de filtros.
- `entrega_deposito_produtos.sql` = `d_carga_produtos`: os produtos de um
  documento com a quantidade ainda disponível pra pré-carga.

O PowerScript da tela não monta SQL: só troca marcadores `N=N` por
fragmentos de filtro (os "slots") e passa os argumentos de retrieval. Aqui é
igual, com uma diferença deliberada — todo valor vai como parâmetro `?`
(o CISSPoder concatena literais).

Este módulo só monta texto; quem executa é `CissClient` (leitura) e
`CissEscritaClient.gravar_pre_cargas` (a releitura de saldo dentro da
transação de gravação).
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path

_DIR = Path(__file__).parent / "sql"
_SQL_PESQUISA = (_DIR / "entrega_deposito_pesquisa.sql").read_text(encoding="utf-8")
_SQL_PRODUTOS = (_DIR / "entrega_deposito_produtos.sql").read_text(encoding="utf-8")
_SQL_OUTROS = (_DIR / "entrega_deposito_outros.sql").read_text(encoding="utf-8")

_SLOT = re.compile(r"\b(\d)=\1\b")
_HORA = re.compile(r"^\d{2}:\d{2}(:\d{2})?$")

# `TIPODOCUMENTO` que a pesquisa devolve (ver os três ramos do template).
TIPOS_DOCUMENTO = {"N": "Nota fiscal", "E": "Cupom fiscal", "C": "Condicional", "O": "Pedido de venda"}


@dataclass(frozen=True)
class FiltrosPesquisa:
    """O grupo "Filtros de Pesquisa" da tela, campo a campo, mais os
    "Filtros Avançados". Obrigatórios: empresas de estoque, período e pontos
    de retirada ("Favor informar o ponto de retirada para a pesquisa!")."""

    empresas_estoque: tuple[int, ...]
    data_inicial: date
    data_final: date
    locais_retirada: tuple[int, ...]
    empresas_venda: tuple[int, ...] = ()  # "Empresa Origem"
    tipo_busca: str = "E"  # "Filtrar por": E = Emissão, P = Previsão de entrega
    hora_inicial: str | None = None  # "Horário" (só na previsão de entrega)
    hora_final: str | None = None
    cidades: tuple[int, ...] = ()
    regioes: tuple[int, ...] = ()
    tipo_documento: str | None = None
    canal_venda: int | None = None  # ORCAMENTO.TIPOMOVIMENTO (TIPO_MOVIMENTO_VENDA)
    documento: int | None = None
    # Filtros Avançados
    id_clifor: int | None = None
    bairro: str | None = None
    endereco: str | None = None
    subprodutos: tuple[int, ...] = field(default_factory=tuple)
    cep_inicial: int | None = None
    cep_final: int | None = None
    listas_presente: tuple[int, ...] = ()


class FiltroInvalido(ValueError):
    pass


def _lista(valores: tuple[int, ...]) -> tuple[str, list[object]]:
    return "(" + ", ".join("?" for _ in valores) + ")", [int(v) for v in valores]


def _hora(valor: str | None) -> str | None:
    if not valor or valor in ("00:00", "00:00:00"):
        return None
    if not _HORA.match(valor):
        raise FiltroInvalido("Horário inválido.")
    return valor if len(valor) == 8 else valor + ":00"


def _periodo(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """`tipo_busca` da tela. Emissão: `PR.dtmovimento <= today() and
    PR.dtmovimento between Date(i) and Date(f)` (horário ignorado). Previsão
    de entrega: `PR.dtpreventrega between 'i h1' and 'f h2'` com horário,
    senão `between dba.dtini(i) and dba.dtfim(f)`."""
    di, df = f.data_inicial.isoformat(), f.data_final.isoformat()
    if f.tipo_busca == "E":
        return (
            "PR.DTMOVIMENTO <= CURRENT DATE AND PR.DTMOVIMENTO BETWEEN CAST(? AS DATE) AND CAST(? AS DATE)",
            [di, df],
        )
    h1, h2 = _hora(f.hora_inicial), _hora(f.hora_final)
    if h1 or h2:
        return (
            "PR.DTPREVENTREGA BETWEEN CAST(? AS TIMESTAMP) AND CAST(? AS TIMESTAMP)",
            [f"{di} {h1 or '00:00:00'}", f"{df} {h2 or '23:59:59'}"],
        )
    return (
        "PR.DTPREVENTREGA BETWEEN DBA.DTINI(CAST(? AS VARCHAR(10))) AND DBA.DTFIM(CAST(? AS VARCHAR(10)))",
        [di, df],
    )


def _slot_base(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """`1=1`, presente nos três ramos (nota/cupom, condicional, pedido).
    Mesmo texto que a tela gera, com os literais virando parâmetro."""
    estoque, p_estoque = _lista(f.empresas_estoque)
    locais, p_locais = _lista(f.locais_retirada)
    partes = [f"PR.IDEMPRESABAIXAEST IN {estoque}"]
    params: list[object] = list(p_estoque)
    if f.empresas_venda:
        venda, p_venda = _lista(f.empresas_venda)
        partes.append(f"COALESCE(OPN.IDEMPRESA, PR.IDEMPRESA) IN {venda}")
        params += p_venda
    periodo, p_periodo = _periodo(f)
    partes.append(periodo)
    params += p_periodo
    partes.append(f"PR.IDLOCALRETIRADA IN {locais}")
    params += p_locais
    return " AND ".join(partes), params


def _slot_externo(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """`2=2`, no SELECT externo (sobre `TUDO`), na ordem de `of_pesquisa`."""
    partes: list[str] = []
    params: list[object] = []
    if f.id_clifor is not None:
        partes.append("IDCLIFOR = ?")
        params.append(int(f.id_clifor))
    if f.documento is not None:
        partes.append("IDDOCUMENTO = ?")
        params.append(int(f.documento))
    if f.regioes:
        lista, p = _lista(f.regioes)
        partes.append(f"IDREGIAO IN {lista}")
        params += p
    if f.bairro:
        partes.append("UPPER(BAIRRO) LIKE ?")
        params.append(f"%{f.bairro.upper()}%")
    if f.endereco:
        partes.append("UPPER(ENDERECO) LIKE ?")
        params.append(f"%{f.endereco.upper()}%")
    if f.listas_presente:
        lista, p = _lista(f.listas_presente)
        partes.append(f"IDLISTAPRESENTE IN {lista}")
        params += p
    if f.cep_inicial is not None or f.cep_final is not None:
        partes.append("TUDO.IDCEP BETWEEN ? AND ?")
        params += [int(f.cep_inicial or 0), int(f.cep_final or 99999999)]
    if f.cidades:
        lista, p = _lista(f.cidades)
        partes.append(f"TUDO.IDCIDADE IN {lista}")
        params += p
    if f.tipo_documento:
        partes.append("TIPODOCUMENTO = ?")
        params.append(f.tipo_documento)
    return " AND ".join(partes), params


def montar_pesquisa(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """(sql, params) da pesquisa de documentos. Cada slot vira o fragmento
    do filtro preenchido, ou fica `N=N` (verdadeiro) quando vazio — igual à
    tela. Params seguem a ordem textual dos `?`, inclusive quando o mesmo
    slot aparece em mais de um ramo do UNION.

    "Documento" é um número só que a tela procura em todo tipo ao mesmo
    tempo (confirmado no package cache): nota/cupom (`3=3`), condicional
    (`4=4`), pedido (`5=5`) e `iddocumento = n` no `2=2`."""
    if not f.empresas_estoque:
        raise FiltroInvalido("Informe ao menos uma empresa de estoque.")
    if not f.locais_retirada:
        raise FiltroInvalido("Favor informar o ponto de retirada para a pesquisa!")
    if f.data_inicial > f.data_final:
        raise FiltroInvalido("Data inicial maior que a final.")
    if f.tipo_busca not in ("E", "P"):
        raise FiltroInvalido("Filtrar por inválido.")

    fragmentos: dict[str, tuple[str, list[object]]] = {"1": _slot_base(f), "2": _slot_externo(f)}
    if f.documento is not None:
        n = int(f.documento)
        fragmentos["3"] = (
            "((PR.NUMCUPOMFISCAL = ? AND LEFT(PR.SERIENOTA, 1) = 'E') "
            "OR (PR.NUMNOTA = ? AND LEFT(PR.SERIENOTA, 1) <> 'E'))",
            [n, n],
        )
        fragmentos["4"] = ("CONDICIONAL.IDCONDICIONAL = ?", [n])
        fragmentos["5"] = ("ORCAMENTO.IDORCAMENTO = ?", [n])
    if f.subprodutos:
        lista, p = _lista(f.subprodutos)
        fragmentos["6"] = (f"(PR.IDSUBPRODUTO IN {lista})", p)
    if f.canal_venda is not None:
        fragmentos["7"] = ("ORCAMENTO.TIPOMOVIMENTO = ?", [int(f.canal_venda)])

    params: list[object] = []

    def trocar(m: re.Match) -> str:
        texto, p = fragmentos.get(m.group(1), ("", []))
        if not texto:
            return m.group(0)
        params.extend(p)
        return texto

    sql = _SLOT.sub(trocar, _SQL_PESQUISA)
    return sql, params


def montar_outros(id_planilha_prenota: int) -> tuple[str, list[object]]:
    """"Outros Itens" de um pedido — `d_carga_produtos_outros`: os itens do
    orçamento por trás da pré-nota que não são entrega imediata, com local,
    quantidade a entregar e a liberar. Só leitura, informativo."""
    return _SQL_OUTROS.replace(":planilha", "?"), [int(id_planilha_prenota)]


def montar_produtos(
    id_empresa_estoque: int, id_planilha: int, tipo_documento: str, locais_retirada: tuple[int, ...]
) -> tuple[str, list[object]]:
    """(sql, params) dos produtos de um documento — `d_carga_produtos` com
    os argumentos de retrieval que a tela passa (empresa de estoque da
    linha, a planilha do documento, o tipo do documento) e o slot `4=4`
    (pontos de retirada), mais o mesmo `idlocalretirada in (...)` que a
    tela acrescenta no fim."""
    if not locais_retirada:
        raise FiltroInvalido("Favor informar o ponto de retirada para a pesquisa!")
    valores = {"empresa": int(id_empresa_estoque), "planilha": int(id_planilha), "tipodoc": str(tipo_documento)}
    locais, p_locais = _lista(locais_retirada)
    params: list[object] = []

    def trocar_marcador(m: re.Match) -> str:
        params.append(valores[m.group(1)])
        return "?" if m.group(1) != "tipodoc" else "CAST(? AS CHAR(1))"

    # 4=4 e marcadores na ordem em que aparecem no texto.
    padrao = re.compile(r":(empresa|planilha|tipodoc)\b|\b4=4\b")

    def trocar(m: re.Match) -> str:
        if m.group(0) == "4=4":
            params.extend(p_locais)
            return f"IDLOCALRETIRADA IN {locais}"
        return trocar_marcador(m)

    sql = padrao.sub(trocar, _SQL_PRODUTOS).rstrip()
    sql += f"\n    AND IDLOCALRETIRADA IN {locais}"
    params += p_locais
    return sql, params
