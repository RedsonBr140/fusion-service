"""Botão "Movimento de Entrega" da aba Entrega Depósito do CISSPoder.

O botão (`cb_movimentoentrega` em `uo_preparacao_carga`) chama
`n_regras_logistica.of_imprimirrelatoriologistica` com a linha atual da
grade de documentos, que abre o relatório composto
`d_historico_nota_logistica_avancada` ("Movimento de Entrega Avançado",
`gerador_relatorios.pbd`). O composto junta seis DataWindows, na ordem em
que aparecem na folha:

| seção | DataWindow | arquivo |
|---|---|---|
| cabeçalho | `d_rel_logistica_cabecalho` | `movimento_entrega_cabecalho.sql` |
| Logística de entrega | `d_rel_logistica_situacao` | `movimento_entrega_situacao.sql` |
| Produtos do documento | `d_historico_nota_pendentes_logistica_avancada` | `movimento_entrega_pendentes.sql` |
| Movimento de Produtos Retirados | `d_historico_nota_retirados_logistica_avancada` | `movimento_entrega_retirados.sql` |
| Produtos Devolvidos | `d_historico_devolucao_logistica_avancada` | `movimento_entrega_devolvidos.sql` |
| Movimento de Produtos Devolvidos | `d_historico_nota_devolucao_logistica_avancada` | `movimento_entrega_devolucao_nota.sql` |

O SQL é o dos DataWindows, decifrado e sem alteração — só os argumentos de
retrieval (`:ra_*`) viram parâmetro. Conferido contra o que o CISSPoder
executou (package cache do DB2, 2026-12-02): a situação e os pendentes,
renderizados com os argumentos capturados, batem caractere por caractere.

Argumentos (`ArgumentosMovimento`), como o PowerScript monta:
- pedido de venda (série `PDV`): número = `IDORCAMENTO`, série `'PDV'`,
  caixa 0 e data `1900-01-01` (literais do `of_imprimirrelatoriologistica`;
  as 13 execuções capturadas vieram todas assim, mesmo com caixa ≠ 0 no
  pedido);
- nota/cupom: número, série, caixa e data lidos de `NOTAS` pela planilha —
  a mesma consulta do `n_rel_logistica_situacao`.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date
from pathlib import Path

_DIR = Path(__file__).parent / "sql"

SECOES = ("situacao", "pendentes", "retirados", "devolvidos", "devolucao_nota")
_SQL = {nome: (_DIR / f"movimento_entrega_{nome}.sql").read_text(encoding="utf-8") for nome in ("cabecalho", *SECOES)}

DATA_SEM_FILTRO = date(1900, 1, 1)

# Tipo de cada argumento — DB2 não aceita `?` sem tipo em boa parte desses
# lugares (`'PDV' = ?`, `IN (?)` dentro de CTE), então todo marcador vai com CAST.
_CAST = {
    "ra_idempresa": "INTEGER",
    "ra_idplanilha": "INTEGER",
    "ra_idcaixa": "INTEGER",
    "ra_numnota": "BIGINT",
    "ra_serie": "VARCHAR(10)",
    "ra_dtmovimento": "DATE",
}

SQL_NOTA = (
    "SELECT NUMNOTA, SERIENOTA, NUMCUPOMFISCAL, IDCAIXA, DTMOVIMENTO "
    "FROM NOTAS WHERE IDEMPRESA = ? AND IDPLANILHA = ?"
)


# Literais com acento dentro do próprio SQL dos DataWindows: a base não é
# Unicode, então voltam com caractere de substituição (U+FFFD). São só
# estes dois nos seis arquivos — devolvidos como o CISSPoder mostra.
_LITERAIS = {"N�o Informado": "Não Informado", "Pr�-Carga": "Pré-Carga"}


def corrigir_literais(linhas: list[dict]) -> list[dict]:
    for linha in linhas:
        for chave, valor in linha.items():
            if isinstance(valor, str) and "�" in valor:
                for errado, certo in _LITERAIS.items():
                    valor = valor.replace(errado, certo)
                linha[chave] = valor
    return linhas


class MovimentoIndisponivel(ValueError):
    pass


@dataclass(frozen=True)
class ArgumentosMovimento:
    id_empresa: int
    id_planilha: int
    numnota: int
    serie: str
    id_caixa: int
    dt_movimento: date

    def valores(self) -> dict[str, object]:
        return {
            "ra_idempresa": self.id_empresa,
            "ra_idplanilha": self.id_planilha,
            "ra_idcaixa": self.id_caixa,
            "ra_numnota": self.numnota,
            "ra_serie": self.serie,
            "ra_dtmovimento": self.dt_movimento,
        }


def argumentos_pedido(id_empresa: int, id_planilha: int, id_orcamento: int) -> ArgumentosMovimento:
    return ArgumentosMovimento(int(id_empresa), int(id_planilha), int(id_orcamento), "PDV", 0, DATA_SEM_FILTRO)


def argumentos_nota(id_empresa: int, id_planilha: int, nota: dict) -> ArgumentosMovimento:
    """`nota` = linha de `SQL_NOTA`. Cupom (série `E...`) é procurado pelo
    número do cupom — o `WITH NOTA` do relatório casa os dois."""
    serie = str(nota.get("SERIENOTA") or "").strip()
    numero = nota.get("NUMCUPOMFISCAL") if serie.upper().startswith("E") and nota.get("NUMCUPOMFISCAL") else nota.get("NUMNOTA")
    dt = nota.get("DTMOVIMENTO")
    if isinstance(dt, str):
        dt = date.fromisoformat(dt[:10])
    elif hasattr(dt, "date"):
        dt = dt.date()
    if numero is None or dt is None:
        raise MovimentoIndisponivel("Nota sem número ou data no CISS.")
    return ArgumentosMovimento(int(id_empresa), int(id_planilha), int(numero), serie, int(nota.get("IDCAIXA") or 0), dt)


def montar(secao: str, args: ArgumentosMovimento) -> tuple[str, list[object]]:
    """(sql, params) de uma seção, com cada `:ra_*` trocado por um `?`
    tipado, na ordem do texto."""
    valores = args.valores()
    params: list[object] = []

    def trocar(m: re.Match) -> str:
        nome = m.group(1).lower()
        params.append(valores[nome])
        return f"CAST(? AS {_CAST[nome]})"

    sql = re.sub(r":(ra_\w+)", trocar, _SQL[secao], flags=re.I)
    corpo = "\n".join(l for l in sql.splitlines() if not l.lstrip().startswith("--")).strip()
    if corpo.startswith("("):
        # `d_historico_devolucao_logistica_avancada` é `(select ...) union
        # (select ...)`: o guarda de leitura (`validate_readonly_query`) só
        # aceita texto que começa por SELECT/WITH — embrulha, mesmo resultado.
        sql = f"SELECT * FROM (\n{corpo}\n) AS MOVIMENTO"
    return sql, params
