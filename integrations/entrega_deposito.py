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

_SLOT = re.compile(r"\b(\d)=\1\b")
_MARCADOR = re.compile(r":(empresa|planilha|tipodoc)\b")

# Tipos de documento da grade (`TIPODOCUMENTO`), como o CISSPoder grava.
TIPOS_DOCUMENTO = {"N": "Nota fiscal", "C": "Cupom", "O": "Pedido de venda", "D": "Condicional"}


@dataclass(frozen=True)
class FiltrosPesquisa:
    """O grupo de filtros da tela. Obrigatórios: empresas de estoque,
    período e pontos de retirada ("Favor informar o ponto de retirada para a
    pesquisa!" na tela original); o resto só entra quando preenchido."""

    empresas_estoque: tuple[int, ...]
    data_inicial: date
    data_final: date
    locais_retirada: tuple[int, ...]
    empresas_venda: tuple[int, ...] = ()
    tipo_documento: str | None = None
    id_clifor: int | None = None
    numero_documento: int | None = None
    numero_nota: int | None = None
    numero_pedido: int | None = None
    subprodutos: tuple[int, ...] = field(default_factory=tuple)
    bairro: str | None = None
    endereco: str | None = None
    id_cidade: int | None = None


class FiltroInvalido(ValueError):
    pass


def _lista(valores: tuple[int, ...]) -> tuple[str, list[object]]:
    return "(" + ", ".join("?" for _ in valores) + ")", [int(v) for v in valores]


def _slot_base(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """`1=1`, presente nos três ramos (nota/cupom, condicional, pedido).
    Mesmo texto que a tela gera, com `today()` → `CURRENT DATE` e os
    literais virando parâmetro."""
    estoque, p_estoque = _lista(f.empresas_estoque)
    locais, p_locais = _lista(f.locais_retirada)
    partes = [f"PR.IDEMPRESABAIXAEST IN {estoque}"]
    params: list[object] = list(p_estoque)
    if f.empresas_venda:
        venda, p_venda = _lista(f.empresas_venda)
        partes.append(f"COALESCE(OPN.IDEMPRESA, PR.IDEMPRESA) IN {venda}")
        params += p_venda
    partes.append("PR.DTMOVIMENTO <= CURRENT DATE")
    partes.append("PR.DTMOVIMENTO BETWEEN CAST(? AS DATE) AND CAST(? AS DATE)")
    params += [f.data_inicial.isoformat(), f.data_final.isoformat()]
    partes.append(f"PR.IDLOCALRETIRADA IN {locais}")
    params += p_locais
    return " AND ".join(partes), params


def _slot_externo(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """`2=2`, no SELECT externo (sobre `TUDO`)."""
    partes: list[str] = []
    params: list[object] = []
    if f.tipo_documento:
        partes.append("TIPODOCUMENTO = ?")
        params.append(f.tipo_documento)
    if f.id_clifor is not None:
        partes.append("IDCLIFOR = ?")
        params.append(int(f.id_clifor))
    if f.numero_documento is not None:
        partes.append("IDDOCUMENTO = ?")
        params.append(int(f.numero_documento))
    if f.bairro:
        partes.append("UPPER(BAIRRO) LIKE ?")
        params.append(f"%{f.bairro.upper()}%")
    if f.endereco:
        partes.append("UPPER(ENDERECO) LIKE ?")
        params.append(f"%{f.endereco.upper()}%")
    if f.id_cidade is not None:
        partes.append("TUDO.IDCIDADE IN (?)")
        params.append(int(f.id_cidade))
    return " AND ".join(partes), params


def montar_pesquisa(f: FiltrosPesquisa) -> tuple[str, list[object]]:
    """(sql, params) da pesquisa de documentos. Cada slot vira o fragmento
    do filtro preenchido, ou fica `N=N` (verdadeiro) quando vazio — igual à
    tela. Params seguem a ordem textual dos `?`, inclusive quando o mesmo
    slot aparece em mais de um ramo do UNION."""
    if not f.empresas_estoque:
        raise FiltroInvalido("Informe ao menos uma empresa de estoque.")
    if not f.locais_retirada:
        raise FiltroInvalido("Favor informar o ponto de retirada para a pesquisa!")
    if f.data_inicial > f.data_final:
        raise FiltroInvalido("Data inicial maior que a final.")

    fragmentos: dict[str, tuple[str, list[object]]] = {"1": _slot_base(f), "2": _slot_externo(f)}
    if f.numero_nota is not None:
        n = int(f.numero_nota)
        fragmentos["3"] = (
            "((PR.NUMCUPOMFISCAL = ? AND LEFT(PR.SERIENOTA, 1) = 'E') "
            "OR (PR.NUMNOTA = ? AND LEFT(PR.SERIENOTA, 1) <> 'E'))",
            [n, n],
        )
    if f.numero_pedido is not None:
        fragmentos["5"] = ("ORCAMENTO.IDORCAMENTO = ?", [int(f.numero_pedido)])
    if f.subprodutos:
        lista, p = _lista(f.subprodutos)
        fragmentos["6"] = (f"(PR.IDSUBPRODUTO IN {lista})", p)

    params: list[object] = []

    def trocar(m: re.Match) -> str:
        texto, p = fragmentos.get(m.group(1), ("", []))
        if not texto:
            return m.group(0)
        params.extend(p)
        return texto

    sql = _SLOT.sub(trocar, _SQL_PESQUISA)
    return sql, params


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
