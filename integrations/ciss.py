"""Única fronteira deste serviço com o pyodbc.

Cópia reduzida de meta-natal/backend/integrations/ciss.py — só os métodos
que a tool Cargas Fusion usa. Nada com formato de pyodbc atravessa este
arquivo em direção a cargas_fusion/ ou auth/. O CISS DB2 é somente leitura,
e é aqui que isso é feito valer, de forma independente da cópia do
meta-natal.
"""

from __future__ import annotations

import logging
import re
from collections.abc import Sequence
from datetime import date, datetime, timedelta, timezone
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from config import CissDbConfig

logger = logging.getLogger(__name__)

# O servidor do CISS DB2 roda no horário de Brasília, não UTC — sem DST
# desde 2019, por isso um offset fixo (nunca precisa ajustar na virada).
_FUSO_CISS = timezone(timedelta(hours=-3))


def _normalizar_valor(valor: object) -> object:
    """`pyodbc` devolve `datetime`/`date` ingênuos (sem timezone). Sem
    marcar o fuso aqui, o provedor JSON do Flask serializa `datetime` cru
    como `"Wed, 21 Oct 2026 11:19:14 GMT"` (formato RFC 822, rotulado GMT
    mesmo sendo hora de Brasília) — o frontend lê isso como UTC de
    verdade e desconta 3h ao exibir no fuso local do navegador, mostrando
    uma carga confirmada às 11h como se fosse às 8h. Convertido pra ISO
    8601 com offset explícito (`-03:00`) na única fronteira com o
    `pyodbc`, pra nenhum datetime cru escapar pra `jsonify`. `date`
    (sem hora, ex. `DATA_CADASTRO_CLIENTE`) não tem esse risco — fuso não
    muda um dia — mas vira string aqui também, por consistência."""
    if isinstance(valor, datetime):
        return valor.replace(tzinfo=_FUSO_CISS).isoformat()
    if isinstance(valor, date):
        return valor.isoformat()
    return valor

# Defesa secundária. A primária é a permissão do usuário no DB2.
VERBOS_PROIBIDOS = frozenset(
    {
        "INSERT",
        "UPDATE",
        "DELETE",
        "MERGE",
        "TRUNCATE",
        "CREATE",
        "ALTER",
        "DROP",
        "GRANT",
        "REVOKE",
        "CALL",
        "EXEC",
        "EXECUTE",
        "SET",
    }
)

_INICIO_DE_LEITURA = re.compile(r"(SELECT|WITH)\b")
_PALAVRA = re.compile(r"[A-Z_][A-Z_0-9]*")

# Antes disto, a roteirização de cargas era feita pela integração nativa do
# próprio Fusion (CISSPoder ↔ Fusion sem passar por este código). Cargas de
# antes do corte pertencem ao fluxo antigo. DTALTERACAO é a única das
# quatro datas da carga populada em toda amostra testada.
CORTE_INTEGRACAO_PROPRIA = datetime(2026, 9, 10, 6, 0, 0)


def _escapar_like(termo: str) -> str:
    """Um '%' ou '_' digitado na busca não pode virar curinga do LIKE."""
    return termo.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


class CissDbError(Exception):
    """Base das falhas de leitura do CISS DB2."""


class CissDbUnavailable(CissDbError):
    """Driver ausente, banco inalcançável, timeout, ou falha na consulta."""


class ReadOnlyViolation(CissDbError):
    """O SQL não é leitura pura. Erro de programação, não de usuário."""


def _limpar(sql: str) -> str:
    """Remove literais e comentários numa passada só.

    Passada única porque as três formas se aninham: um literal pode conter
    '--' e um comentário pode conter aspas. Remover em etapas separadas
    corrompe um dos dois casos, sempre.
    """
    saida: list[str] = []
    i = 0
    n = len(sql)

    while i < n:
        if sql[i] == "'":
            i += 1
            while i < n:
                if sql[i] == "'":
                    if i + 1 < n and sql[i + 1] == "'":
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            saida.append("''")
        elif sql.startswith("--", i):
            while i < n and sql[i] != "\n":
                i += 1
            saida.append(" ")
        elif sql.startswith("/*", i):
            fim = sql.find("*/", i + 2)
            i = n if fim == -1 else fim + 2
            saida.append(" ")
        else:
            saida.append(sql[i])
            i += 1

    return "".join(saida)


def validate_readonly_query(sql: str) -> None:
    """Levanta ReadOnlyViolation se o SQL não for leitura pura."""
    limpo = _limpar(sql).strip()

    if limpo.endswith(";"):
        limpo = limpo[:-1].rstrip()

    if ";" in limpo:
        raise ReadOnlyViolation("Comandos empilhados não são aceitos.")

    maiusculo = limpo.upper()

    if not _INICIO_DE_LEITURA.match(maiusculo):
        raise ReadOnlyViolation("A conexão com o CISS aceita apenas SELECT.")

    encontrados = VERBOS_PROIBIDOS & set(_PALAVRA.findall(maiusculo))
    if encontrados:
        raise ReadOnlyViolation(
            f"Comando de escrita rejeitado: {', '.join(sorted(encontrados))}"
        )


def _load_driver():
    """Importa o pyodbc na hora do uso, não na importação do módulo.

    O wheel do pyodbc exige libodbc.so.2 em tempo de import, e uma imagem
    slim pode não ter. Import no topo derrubaria a aplicação inteira —
    inclusive o login, que não depende de DB2.
    """
    try:
        import pyodbc
    except ImportError:
        logger.error("pyodbc indisponível: nenhum driver ODBC instalado neste ambiente")
        raise CissDbUnavailable from None

    return pyodbc


class CissClient:
    """Leitura do CISS DB2. Uma conexão por consulta, descartada no fim.

    Só os métodos de domínio usados pela tool Cargas Fusion — ver
    `_fetch_all`/`_fetch_one`, os tijolos privados que todo método público
    usa.
    """

    _COLUNAS_CARGA = (
        "RP.IDEMPRESA, RP.IDPLANILHA, RP.IDUSUARIO, RP.UF, RP.IDCIDADE, "
        "CID.DESCRCIDADE, RP.IDTRANSPORTADOR, RP.CPFTRANSP, RP.NOMETRANSP, "
        "RP.PLACATRANSP, RP.IDMOTORISTA, CF_MOT.NOME AS NOME_MOTORISTA, "
        "RP.DTMOVIMENTO, RP.DTCONFIRMACAO, "
        "RP.DTHORASAIDA, RP.DTALTERACAO, RP.FLAGCONFIRMADA"
    )

    # NOMETRANSP é a transportadora, não quem dirigiu — na prática é quase
    # sempre a mesma (IDTRANSPORTADOR=1294 em toda amostra vista), então
    # mostrar NOMETRANSP na listagem não diz nada útil pra distinguir uma
    # carga da outra. O nome do motorista (CLIENTE_FORNECEDOR.NOME via
    # IDMOTORISTA, mesmo IDCLIFOR que o resto do projeto já usa) é o dado
    # que importa aqui — junção direto no CISS, sem precisar do portal do
    # Fusion só pra listar.
    _JOIN_MOTORISTA = (
        "LEFT JOIN CLIENTE_FORNECEDOR CF_MOT ON CF_MOT.IDCLIFOR = RP.IDMOTORISTA "
    )

    # LOCAL_RETIRADA.FLAGUTILIZAINTEGRACAOFUSION — achado em produção: das
    # 20523 cargas desde o corte de integração, só ~10.6% vêm de um local
    # de retirada marcado 'T' (entrega de verdade, ex. "... A ENTREGAR");
    # os outros ~89.4% são "FR CAIXA ..." — venda balcão, retirada na hora,
    # sem motorista/veículo/entrega nenhuma, nunca deveriam aparecer aqui.
    # Uma carga nunca mistura locais com flags diferentes (confirmado
    # contra a mesma amostra) — EXISTS evita duplicar linha por item.
    # PR_FUS.IDEMPRESA = RP.IDEMPRESA OR PR_FUS.IDEMPRESABAIXAEST = RP.IDEMPRESA:
    # achado em produção (carga 2_22144917, empresa confirmada pelo
    # usuário como cenário válido de entrega entre filiais) — o item pode
    # estar gravado sob um IDEMPRESA diferente do cabeçalho da carga
    # (RETIRADA_PRODUTOS), mas IDEMPRESABAIXAEST (a empresa de onde o
    # estoque foi baixado) bate com o cabeçalho na maioria desses casos
    # (71% de uma amostra de 3467 cargas cross-empresa desde o corte de
    # integração) — exigir só PR.IDEMPRESA = RP.IDEMPRESA escondia essas
    # cargas inteiras da integração.
    # NOT EXISTS (RP_OWN...) no ramo do IDEMPRESABAIXAEST: achado em produção
    # (cargas 2_22160293 e 9_22160293, mesmo IDPLANILHA por coincidência de
    # sequência — não é a mesma carga) — sem o guard, um item cujo
    # IDEMPRESA já bate direto com o cabeçalho dele também vazava pro
    # cabeçalho de OUTRA empresa que por acaso reusou o mesmo número de
    # IDPLANILHA. O fallback de entrega entre filiais só devia valer quando
    # o item está "órfão" (sem cabeçalho nenhum na própria empresa para
    # aquele IDPLANILHA) — nunca quando já existe um cabeçalho direto.
    _FILTRO_FUSION_CARGA = (
        "AND EXISTS (SELECT 1 FROM PRODUTO_RETIRADO PR_FUS "
        "JOIN LOCAL_RETIRADA LR_FUS ON LR_FUS.IDLOCALRETIRADA = PR_FUS.IDLOCALRETIRADA "
        "WHERE (PR_FUS.IDEMPRESA = RP.IDEMPRESA "
        "OR (PR_FUS.IDEMPRESABAIXAEST = RP.IDEMPRESA AND NOT EXISTS ("
        "SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
        "WHERE RP_OWN.IDEMPRESA = PR_FUS.IDEMPRESA AND RP_OWN.IDPLANILHA = PR_FUS.IDPLANILHA))) "
        "AND PR_FUS.IDPLANILHA = RP.IDPLANILHA "
        "AND LR_FUS.FLAGUTILIZAINTEGRACAOFUSION = 'T') "
    )
    # PRE_CARGA_PROD usa IDPONTORETIRADA, não IDLOCALRETIRADA — mesmo
    # espaço de id que LOCAL_RETIRADA.IDLOCALRETIRADA (confirmado contra
    # amostra: os valores coincidem), só nome de coluna diferente.
    _FILTRO_FUSION_PRE_CARGA = (
        "AND EXISTS (SELECT 1 FROM PRE_CARGA_PROD PCP_FUS "
        "JOIN LOCAL_RETIRADA LR_FUS ON LR_FUS.IDLOCALRETIRADA = PCP_FUS.IDPONTORETIRADA "
        "WHERE PCP_FUS.IDPRECARGA = PC.IDPRECARGA "
        "AND LR_FUS.FLAGUTILIZAINTEGRACAOFUSION = 'T') "
    )

    _COLUNAS_PRE_CARGA = (
        "PC.IDPRECARGA, PC.IDEMPRESA, PC.DESCRPRECARGA, PC.DTMOVIMENTO, "
        "PC.DTALTERACAO, PC.FLAGCONFERIDA, PC.IDSTATUS, PC.IDUSUARIO"
    )

    def __init__(self, db: "CissDbConfig") -> None:
        self._db = db

    def ping(self) -> None:
        """Prova que a conexão responde. Levanta CissDbUnavailable se não.

        `SELECT 1` sozinho não é válido em DB2 — todo SELECT precisa de um
        FROM, e SYSIBM.SYSDUMMY1 é a tabela de uma linha que existe para isso.
        """
        self._fetch_one("SELECT 1 FROM SYSIBM.SYSDUMMY1")

    def get_empresas(self) -> list[dict[str, object]]:
        """Empresas cadastradas no CISS, para escolha na tela."""
        linhas = self._fetch_all(
            "SELECT IDEMPRESA, NOMEFANTASIA FROM EMPRESA ORDER BY NOMEFANTASIA"
        )
        return [
            {"id_empresa": linha["IDEMPRESA"], "nome": linha["NOMEFANTASIA"]}
            for linha in linhas
        ]

    def get_cargas(
        self,
        data_inicial: datetime,
        data_final: datetime,
        limite: int = 100,
        id_empresa: int | None = None,
        apenas_fusion: bool = True,
    ) -> list[dict[str, object]]:
        """Cargas no período, nunca antes da migração para esta integração.

        `data_inicial` é elevado ao corte quando vier anterior a ele.
        `id_empresa` filtra para uma única empresa quando informado —
        omitido, traz todas. `apenas_fusion=False` inclui também cargas de
        local de retirada sem a integração marcada (ex. venda balcão) —
        ver `_FILTRO_FUSION_CARGA`.
        """
        inicio_efetivo = max(data_inicial, CORTE_INTEGRACAO_PROPRIA)
        filtro_empresa = "AND RP.IDEMPRESA = ? " if id_empresa is not None else ""
        filtro_fusion = self._FILTRO_FUSION_CARGA if apenas_fusion else ""
        params: list[object] = [inicio_efetivo, data_final]
        if id_empresa is not None:
            params.append(id_empresa)
        params.append(limite)
        return self._fetch_all(
            f"SELECT {self._COLUNAS_CARGA} "
            "FROM RETIRADA_PRODUTOS RP "
            "LEFT JOIN CIDADES_IBGE CID ON CID.IDCIDADE = RP.IDCIDADE "
            f"{self._JOIN_MOTORISTA}"
            "WHERE RP.DTALTERACAO BETWEEN ? AND ? "
            f"{filtro_empresa}"
            f"{filtro_fusion}"
            "ORDER BY RP.DTALTERACAO DESC "
            "FETCH FIRST ? ROWS ONLY",
            tuple(params),
        )

    def get_cargas_com_pedido_resolvido(
        self, cargas: Sequence[tuple[int, int]]
    ) -> set[tuple[int, int]]:
        """`(IDEMPRESA, IDPLANILHA)` das cargas com pelo menos um item com
        `IDORCAMENTO` resolvido via `ORCAMENTO_PRE_NOTA`. `IDEMPRESA` aqui
        é sempre o do **cabeçalho** (`RETIRADA_PRODUTOS`), o par que
        `cargas` recebe — o item pode estar gravado sob um `IDEMPRESA`
        diferente (entrega entre filiais — ver `_FILTRO_FUSION_CARGA`),
        por isso o `OR` com `IDEMPRESABAIXAEST` na condição, mas o valor
        devolvido é sempre o par original recebido, nunca o do item.

        `IDPLANILHA` sozinho não é chave — filtro por par via `OR` de pares
        parametrizados, não `IN` de tupla composta (não portável entre
        drivers ODBC).
        """
        if not cargas:
            return set()

        # NOT EXISTS (RP_OWN...): mesmo guard de `_FILTRO_FUSION_CARGA` —
        # o fallback de IDEMPRESABAIXAEST só vale quando o item não tem
        # cabeçalho próprio pra este IDPLANILHA (achado em produção:
        # cargas 2_22160293/9_22160293, mesmo IDPLANILHA por coincidência).
        condicoes = " OR ".join(
            [
                "((PR.IDEMPRESA = ? OR (PR.IDEMPRESABAIXAEST = ? AND NOT EXISTS ("
                "SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
                "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA)))"
                " AND PR.IDPLANILHA = ?)"
            ]
            * len(cargas)
        )
        params = [
            valor
            for id_empresa, id_planilha in cargas
            for valor in (id_empresa, id_empresa, id_planilha)
        ]
        pares = {(id_empresa, id_planilha) for id_empresa, id_planilha in cargas}
        linhas = self._fetch_all(
            "SELECT DISTINCT PR.IDEMPRESA, PR.IDEMPRESABAIXAEST, PR.IDPLANILHA "
            "FROM PRODUTO_RETIRADO PR "
            "JOIN ORCAMENTO_PRE_NOTA OPN "
            "  ON OPN.IDEMPRESAPRENOTA = PR.IDEMPRESA AND OPN.IDPLANILHAPRENOTA = PR.IDPLANILHADOCORI "
            f"WHERE {condicoes} "
            "FOR READ ONLY",
            tuple(params),
        )
        resolvidas: set[tuple[int, int]] = set()
        for linha in linhas:
            for candidato in ((linha["IDEMPRESA"], linha["IDPLANILHA"]), (linha["IDEMPRESABAIXAEST"], linha["IDPLANILHA"])):
                if candidato in pares:
                    resolvidas.add(candidato)
        return resolvidas

    def get_carga_detalhe(self, id_empresa: int, id_planilha: int) -> dict[str, object] | None:
        """A carga inteira, inclusive a observação (CLOB truncado — ver
        `_fetch_all`: `pyodbc` não lê CLOB direto, tipo ODBC -99)."""
        return self._fetch_one(
            f"SELECT {self._COLUNAS_CARGA}, "
            "CAST(RP.OBSERVACAO AS VARCHAR(300)) AS OBSERVACAO "
            "FROM RETIRADA_PRODUTOS RP "
            "LEFT JOIN CIDADES_IBGE CID ON CID.IDCIDADE = RP.IDCIDADE "
            f"{self._JOIN_MOTORISTA}"
            "WHERE RP.IDEMPRESA = ? AND RP.IDPLANILHA = ?",
            (id_empresa, id_planilha),
        )

    def get_carga_por_pedido(self, numero_pedido: int) -> tuple[int, int] | None:
        """A carga que carrega este pedido (`IDORCAMENTO` real, não
        `IDPLANILHADOCORI` — a pré-nota, ver D11 em `get_itens_carga`) —
        mesma cadeia de junção via `ORCAMENTO_PRE_NOTA`. Um pedido pode
        reaparecer em mais de uma carga histórica (redespacho) — devolve a
        mais recente por `DTALTERACAO`.

        Devolve o `IDEMPRESA` do **cabeçalho** (`RP.IDEMPRESA`), nunca o
        do item (`PR.IDEMPRESA`) — numa entrega entre filiais os dois
        divergem (ver `_FILTRO_FUSION_CARGA`), e é o cabeçalho que a tela
        de carga (`ver_carga`) precisa pra existir."""
        linha = self._fetch_one(
            "SELECT RP.IDEMPRESA, RP.IDPLANILHA "
            "FROM PRODUTO_RETIRADO PR "
            "JOIN ORCAMENTO_PRE_NOTA OPN "
            "  ON OPN.IDEMPRESAPRENOTA = PR.IDEMPRESA AND OPN.IDPLANILHAPRENOTA = PR.IDPLANILHADOCORI "
            "JOIN RETIRADA_PRODUTOS RP ON RP.IDPLANILHA = PR.IDPLANILHA "
            "  AND (RP.IDEMPRESA = PR.IDEMPRESA OR (RP.IDEMPRESA = PR.IDEMPRESABAIXAEST "
            "AND NOT EXISTS (SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
            "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA))) "
            "WHERE OPN.IDORCAMENTO = ? "
            "ORDER BY RP.DTALTERACAO DESC "
            "FETCH FIRST 1 ROWS ONLY",
            (numero_pedido,),
        )
        return (linha["IDEMPRESA"], linha["IDPLANILHA"]) if linha else None

    def get_carga_por_nota(self, numnota: int, serienota: str) -> tuple[int, int] | None:
        """A carga que carrega esta NF real — mesma cadeia de junção via
        `PRODUTO_RETIRADO_NOTAS`/`NOTAS` que `get_itens_carga` usa (D11:
        não é a mesma coisa que `IDPLANILHADOCORI`).

        Devolve o `IDEMPRESA` do cabeçalho (`RP.IDEMPRESA`) — ver a mesma
        nota em `get_carga_por_pedido`."""
        linha = self._fetch_one(
            "SELECT RP.IDEMPRESA, RP.IDPLANILHA "
            "FROM PRODUTO_RETIRADO PR "
            "JOIN PRODUTO_RETIRADO_NOTAS PRN "
            "  ON PRN.IDEMPRESA = PR.IDEMPRESA AND PRN.IDPLANILHA = PR.IDPLANILHA "
            " AND PRN.IDPRODUTO = PR.IDPRODUTO AND PRN.IDSUBPRODUTO = PR.IDSUBPRODUTO "
            " AND PRN.NUMSEQUENCIA = PR.NUMSEQUENCIA "
            "JOIN NOTAS N ON N.IDPLANILHA = PRN.IDPLANILHANOTA AND N.IDEMPRESA = PRN.IDEMPRESANOTA "
            "JOIN RETIRADA_PRODUTOS RP ON RP.IDPLANILHA = PR.IDPLANILHA "
            "  AND (RP.IDEMPRESA = PR.IDEMPRESA OR (RP.IDEMPRESA = PR.IDEMPRESABAIXAEST "
            "AND NOT EXISTS (SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
            "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA))) "
            "WHERE N.NUMNOTA = ? AND N.SERIENOTA = ? "
            "FETCH FIRST 1 ROWS ONLY",
            (numnota, serienota),
        )
        return (linha["IDEMPRESA"], linha["IDPLANILHA"]) if linha else None

    def get_itens_carga(self, id_empresa: int, id_planilha: int) -> list[dict[str, object]]:
        """Os itens da carga, com o pedido de origem, a NF real, o valor/
        peso da linha, e a descrição/dimensões do produto. Ver o arquivo
        original (meta-natal/backend/integrations/ciss.py) para o histórico
        completo das descobertas por trás desta cadeia de JOINs — resumo:
        NF real via PRODUTO_RETIRADO_NOTAS, pedido real via
        ORCAMENTO_PRE_NOTA, nenhum dos dois é IDPLANILHADOCORI direto.

        Só itens de local de retirada com a integração Fusion marcada —
        achado em produção (histórico, `IDORCAMENTO` 50369/50508):
        `PRODUTO_RETIRADO.IDLOCALRETIRADA` pode variar **por item dentro
        da mesma carga**, mesma NF (ex. um item retirado no balcão/"FR
        CAIXA", junto de itens retirados pra entrega de verdade). Nada
        além deste filtro de item olha pra isso — `_montar_payload` soma
        valor/peso de todo item que `get_itens_carga` devolver — por isso
        o corte é aqui, não lá: um item de local sem a integração nunca
        foi carregado no caminhão desta carga, não devia contar no peso
        nem no valor "enviado" que o Fusion recebe.

        `id_empresa` é o do **cabeçalho** (`RETIRADA_PRODUTOS`), não
        necessariamente o do item — achado em produção (carga
        `2_22144917`, confirmado como cenário válido de entrega entre
        filiais): o item pode estar gravado sob um `PR.IDEMPRESA`
        diferente do cabeçalho, mas `PR.IDEMPRESABAIXAEST` (a empresa de
        onde o estoque foi baixado) bate com o cabeçalho na maioria desses
        casos — por isso o `OR` na condição. Exigir só `PR.IDEMPRESA =
        id_empresa` escondia a carga inteira (zero itens) da integração.

        O `OR` por `IDEMPRESABAIXAEST` só vale com o item **sem** cabeçalho
        na própria empresa (`NOT EXISTS` em `RETIRADA_PRODUTOS` por
        `PR.IDEMPRESA`/`PR.IDPLANILHA`) — achado em produção (cargas
        `2_22160293` e `9_22160293`, mesmo `IDPLANILHA` por coincidência de
        sequência entre empresas diferentes, não a mesma carga): sem o
        guard, um item com cabeçalho direto na própria empresa (`2`) também
        vazava pro cabeçalho de outra empresa (`9`) que por acaso tinha o
        mesmo número de `IDPLANILHA` — duplicando o pedido no envio ao
        Fusion (pedido_erp batendo, mas `empresa_fat` diferente evita o
        upsert, gerando dois registros lá).

        `VALUNITBRUTO`: preço unitário de catálogo (bruto, antes do
        desconto), fonte real pro `preco` do item — ver `_preco_item` em
        `cargas_fusion/service.py`. `VALTOTLIQUIDO` continua sendo o
        `subtotal` (líquido, o que de fato foi cobrado); os dois virem de
        colunas diferentes da mesma linha de `ESTOQUE_ANALITICO` é
        esperado quando há desconto — não é inconsistência.

        `ORCAMENTO.OBSERVACAO` (via `LEFT JOIN` por `OPN.IDORCAMENTO`): a
        nota do pedido digitada no CISS na hora da venda — fonte do `obs`
        de `saveEntregaServico` (achado em produção, 2026-10-26: `"obs"`
        é a chave que o Fusion lê na tela de entrega, testada isoladamente
        contra um pedido descartável junto de `"observacao"`, que não
        apareceu em lugar nenhum). Não é o mesmo conceito do `OBSERVACAO`
        de `RETIRADA_PRODUTOS` (nível da carga, usado no `obs` do
        `saveCarga`) — um pedido pode ter nota própria mesmo numa carga
        sem observação nenhuma, e vice-versa.

        `PR.NUMSEQUENCIA` não é único por `(IDEMPRESA, IDPLANILHA)` — reseta
        por pré-nota (`IDPLANILHADOCORI`), confirmado em produção (carga
        `1_22263328`): duas linhas de `PRODUTO_RETIRADO` reais e
        independentes, pré-notas `22261929` (pedido 624825) e `22261942`
        (pedido 624841), ambas com `IDPRODUTO`/`IDSUBPRODUTO` 9397 e
        `NUMSEQUENCIA 1`, só por coincidência de numeração. O `LEFT JOIN
        PRODUTO_RETIRADO_NOTAS PRN` casava só por
        `(IDEMPRESA, IDPLANILHA, IDPRODUTO, IDSUBPRODUTO, NUMSEQUENCIA)` —
        sem `IDPLANILHADOCORI` na condição, as duas linhas de `PR` batiam
        com as NOTAS uma da outra (produto cartesiano: 2 `PR` × 2 `PRN` =
        4 linhas no resultado), cada `PR` saindo com a NF/cliente/pedido
        errado coladas nela, e duas delas com `NUMSEQUENCIA` repetido
        dentro do mesmo grupo de pedido (quebrava a key do React na
        tela). `PRN.IDPLANILHADOCORI = PR.IDPLANILHADOCORI` na condição do
        `JOIN` fecha a ambiguidade — cada `PR` só casa com a NOTA da sua
        própria pré-nota. `OPN` usa `COALESCE(PRN.IDPLANILHADOCORI,
        PR.IDPLANILHADOCORI)` por precaução (item sem NF resolvida ainda
        cai pro valor de `PR`), mas depois do fix do `JOIN` os dois já são
        iguais sempre que `PRN` casa. O `IDPLANILHADOCORI` devolvido na
        linha segue o mesmo valor — é a chave de agrupamento que tanto a
        tela (`agruparPorPedido`) quanto o backend
        (`service.py::_agrupar_itens_por_pedido`, chave em
        `item["IDPLANILHADOCORI"]`) usam pra decidir qual pedido vai pro
        Fusion."""
        return self._fetch_all(
            "SELECT "
            "PR.NUMSEQUENCIA, "
            "COALESCE(PRN.IDPLANILHADOCORI, PR.IDPLANILHADOCORI) AS IDPLANILHADOCORI, "
            "PR.NUMSEQUENCIAORIGEM, PR.IDSUBPRODUTO, "
            "CAST(PR.QTDPRODUTO AS DOUBLE) AS QTDPRODUTO, "
            "OPN.IDORCAMENTO, ORC.OBSERVACAO AS ORCAMENTO_OBSERVACAO, "
            "COALESCE(N.NUMNOTA, N2.NUMNOTA) AS NUMNOTA, "
            "COALESCE(N.SERIENOTA, N2.SERIENOTA) AS SERIENOTA, "
            "COALESCE(N.IDCLIFOR, N2.IDCLIFOR) AS IDCLIFOR, "
            "COALESCE(NES.IDOPERACAO, NES2.IDOPERACAO) AS IDOPERACAO, "
            "COALESCE(NES.IDCLIFORENTREGA, NES2.IDCLIFORENTREGA) AS IDCLIFORENTREGA, "
            "CF_CLI.NOME AS NOME_CLIENTE, "
            "CAST(COALESCE(EA.VALTOTLIQUIDO, EA2.VALTOTLIQUIDO) AS DOUBLE) AS VALTOTLIQUIDO, "
            "CAST(COALESCE(EA.VALUNITBRUTO, EA2.VALUNITBRUTO) AS DOUBLE) AS VALUNITBRUTO, "
            "CAST(COALESCE(EA.PESOBRUTO, EA2.PESOBRUTO) AS DOUBLE) AS PESOBRUTO, "
            "COALESCE(EA.IDVENDEDOR, EA2.IDVENDEDOR) AS IDVENDEDOR, "
            "P.DESCRCOMPRODUTO, "
            "CAST(PG.LARGURA AS DOUBLE) AS LARGURA, "
            "CAST(PG.ALTURA AS DOUBLE) AS ALTURA, "
            "CAST(PG.COMPRIMENTO AS DOUBLE) AS COMPRIMENTO, "
            "CAST(PG.PESOBRUTO AS DOUBLE) AS PRODUTO_PESOBRUTO "
            "FROM PRODUTO_RETIRADO PR "
            "JOIN LOCAL_RETIRADA LR_ITEM ON LR_ITEM.IDLOCALRETIRADA = PR.IDLOCALRETIRADA "
            "  AND LR_ITEM.FLAGUTILIZAINTEGRACAOFUSION = 'T' "
            "LEFT JOIN PRODUTO_RETIRADO_NOTAS PRN "
            "  ON PRN.IDEMPRESA = PR.IDEMPRESA AND PRN.IDPLANILHA = PR.IDPLANILHA "
            " AND PRN.IDPRODUTO = PR.IDPRODUTO AND PRN.IDSUBPRODUTO = PR.IDSUBPRODUTO "
            " AND PRN.NUMSEQUENCIA = PR.NUMSEQUENCIA "
            " AND PRN.IDPLANILHADOCORI = PR.IDPLANILHADOCORI "
            "LEFT JOIN ORCAMENTO_PRE_NOTA OPN "
            "  ON OPN.IDEMPRESAPRENOTA = PR.IDEMPRESA "
            " AND OPN.IDPLANILHAPRENOTA = COALESCE(PRN.IDPLANILHADOCORI, PR.IDPLANILHADOCORI) "
            "LEFT JOIN ORCAMENTO ORC ON ORC.IDORCAMENTO = OPN.IDORCAMENTO "
            "LEFT JOIN NOTAS N "
            "  ON N.IDPLANILHA = PRN.IDPLANILHANOTA AND N.IDEMPRESA = PRN.IDEMPRESANOTA "
            "LEFT JOIN NOTAS_ENTRADA_SAIDA NES "
            "  ON NES.IDPLANILHA = PRN.IDPLANILHANOTA AND NES.IDEMPRESA = PRN.IDEMPRESANOTA "
            "LEFT JOIN ESTOQUE_ANALITICO EA "
            "  ON EA.IDEMPRESA = PRN.IDEMPRESANOTA AND EA.IDPLANILHA = PRN.IDPLANILHANOTA "
            " AND EA.NUMSEQUENCIA = PRN.NUMSEQUENCIANOTA "
            # Fallback pra pedido sem orçamento (IDORCAMENTO NULL): PRN
            # nunca tem linha pra esse caso (confirmado em produção — 0 de
            # 32276 pré-notas sem orçamento desde o corte de integração
            # têm qualquer linha em PRODUTO_RETIRADO_NOTAS), então N/NES/EA
            # acima saem sempre NULL e a entrega aparecia "sem orçamento,
            # cliente não identificado, R$0,00" mesmo quando a NF real
            # existe. A própria NOTAS/NOTAS_ENTRADA_SAIDA/ESTOQUE_ANALITICO
            # têm uma linha com IDPLANILHA = PR.IDPLANILHADOCORI direto
            # (não via PRN) pra esse caso — achado em produção (carga
            # 1_22263328, pré-nota 22260586, NF 167089: "PREFEITURA
            # MUNICIPAL DE TRIUNFO", valor 2387.28, confirmado contra a
            # tela do ERP). `N2.SERIENOTA <> 'PDV'` é o guard: pedido
            # *com* orçamento também tem uma linha de NOTAS nesse mesmo
            # join direto, mas é um registro interno de PDV (NUMNOTA =
            # IDPLANILHA, não a NF de verdade — que já vem corretamente
            # por N/PRN) — sem o guard, o fallback substituiria a NF real
            # já resolvida por esse registro interno errado.
            "LEFT JOIN NOTAS N2 "
            "  ON N2.IDEMPRESA = PR.IDEMPRESA AND N2.IDPLANILHA = PR.IDPLANILHADOCORI "
            " AND N2.SERIENOTA <> 'PDV' "
            "LEFT JOIN NOTAS_ENTRADA_SAIDA NES2 "
            "  ON NES2.IDEMPRESA = PR.IDEMPRESA AND NES2.IDPLANILHA = PR.IDPLANILHADOCORI "
            "LEFT JOIN ESTOQUE_ANALITICO EA2 "
            "  ON EA2.IDEMPRESA = PR.IDEMPRESA AND EA2.IDPLANILHA = PR.IDPLANILHADOCORI "
            " AND EA2.NUMSEQUENCIA = PR.NUMSEQUENCIA "
            "LEFT JOIN PRODUTO_GRADE PG ON PG.IDSUBPRODUTO = PR.IDSUBPRODUTO "
            "LEFT JOIN PRODUTO P ON P.IDPRODUTO = PG.IDPRODUTO "
            "LEFT JOIN CLIENTE_FORNECEDOR CF_CLI "
            "  ON CF_CLI.IDCLIFOR = COALESCE(NES.IDCLIFORENTREGA, N.IDCLIFOR, NES2.IDCLIFORENTREGA, N2.IDCLIFOR) "
            "WHERE PR.IDPLANILHA = ? AND (PR.IDEMPRESA = ? OR (PR.IDEMPRESABAIXAEST = ? "
            "AND NOT EXISTS (SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
            "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA))) "
            "ORDER BY PR.NUMSEQUENCIA",
            (id_planilha, id_empresa, id_empresa),
        )

    # --- Entrega Depósito (cópia da aba do CISSPoder) --------------------

    def get_locais_retirada_entrega_deposito(self) -> list[dict[str, object]]:
        """Todos os pontos de retirada (o lookup da tela), com a marca de
        integração Fusion — a tela pré-seleciona os marcados."""
        return self._fetch_all(
            "SELECT IDLOCALRETIRADA, DESCRLOCALRETIRADA, FLAGGERASEPARACAO, FLAGPERMITEPRECARGASEMSEPARA, "
            "FLAGUTILIZAINTEGRACAOFUSION FROM LOCAL_RETIRADA ORDER BY IDLOCALRETIRADA"
        )

    def get_regioes(self) -> list[dict[str, object]]:
        return self._fetch_all("SELECT IDREGIAO, DESCRREGIAO FROM TABELA_REGIAO ORDER BY IDREGIAO")

    def get_perfis_frete(self) -> list[dict[str, object]]:
        """"Perfil do Frete" da grade de documentos (dddw `d_ddd_perfil_frete`)."""
        return self._fetch_all("SELECT IDPERFIL, DESCRICAO FROM PERFIL_FRETE ORDER BY IDPERFIL")

    def get_canais_venda(self) -> list[dict[str, object]]:
        """"Canal de Venda" da tela = `TIPO_MOVIMENTO_VENDA` (dropdown
        `d_drop_down_tipomov`), filtra `ORCAMENTO.TIPOMOVIMENTO`."""
        return self._fetch_all(
            "SELECT IDTIPOMOVVENDA, DESCRTIPOMOVVENDA FROM TIPO_MOVIMENTO_VENDA ORDER BY IDTIPOMOVVENDA"
        )

    def buscar_cidades(self, termo: str) -> list[dict[str, object]]:
        termo = (termo or "").strip().upper()
        if termo.isdigit():
            return self._fetch_all(
                "SELECT IDCIDADE, DESCRCIDADE, UF FROM CIDADES_IBGE WHERE IDCIDADE = ?", [int(termo)]
            )
        return self._fetch_all(
            "SELECT IDCIDADE, DESCRCIDADE, UF FROM CIDADES_IBGE WHERE UPPER(DESCRCIDADE) LIKE ? "
            "ORDER BY DESCRCIDADE FETCH FIRST 50 ROWS ONLY",
            [f"{termo}%"],
        )

    def get_outros_itens_entrega_deposito(self, id_planilha_prenota: int) -> list[dict[str, object]]:
        from integrations.entrega_deposito import montar_outros

        sql, params = montar_outros(id_planilha_prenota)
        return self._fetch_all(sql, params, timeout=60)

    def get_movimento_entrega(
        self, id_empresa: int, id_planilha: int, id_documento: int, serie: str, tipo_documento: str
    ) -> dict[str, list[dict[str, object]]]:
        """O relatório do botão "Movimento de Entrega" da Entrega Depósito
        (`d_historico_nota_logistica_avancada`), uma lista por seção — ver
        `integrations/movimento_entrega.py`. Pedido de venda vai com o número
        do orçamento; nota/cupom com número/série/caixa/data lidos de NOTAS."""
        from integrations import movimento_entrega as me

        if str(tipo_documento).upper() == "C":
            raise me.MovimentoIndisponivel(
                "O Movimento de Entrega não atende condicional (o relatório do CISSPoder não tem esse caminho)."
            )
        if str(tipo_documento).upper() == "O" or str(serie).strip().upper() == "PDV":
            args = me.argumentos_pedido(id_empresa, id_planilha, id_documento)
        else:
            nota = self._fetch_one(me.SQL_NOTA, (int(id_empresa), int(id_planilha)))
            if nota is None:
                raise me.MovimentoIndisponivel("Nota não encontrada no CISS.")
            args = me.argumentos_nota(id_empresa, id_planilha, nota)
        saida: dict[str, list[dict[str, object]]] = {}
        for secao in ("cabecalho", *me.SECOES):
            sql, params = me.montar(secao, args)
            saida[secao] = me.corrigir_literais(self._fetch_all(sql, params, timeout=120))
        return saida

    def pesquisar_entrega_deposito(self, filtros) -> list[dict[str, object]]:
        """A grade de documentos da Entrega Depósito — o SQL da tela
        (`d_carga_pesquisa`) com os filtros nos slots, ver
        `integrations/entrega_deposito.py`."""
        from integrations.entrega_deposito import montar_pesquisa

        sql, params = montar_pesquisa(filtros)
        return self._fetch_all(sql, params, timeout=180)

    def get_produtos_entrega_deposito(
        self, id_empresa_estoque: int, id_planilha: int, tipo_documento: str, locais_retirada: tuple[int, ...]
    ) -> list[dict[str, object]]:
        """Produtos de um documento com a quantidade disponível pra
        pré-carga (`QTDSALDODISP`) — o SQL da tela (`d_carga_produtos`)."""
        from integrations.entrega_deposito import montar_produtos

        sql, params = montar_produtos(id_empresa_estoque, id_planilha, tipo_documento, locais_retirada)
        return self._fetch_all(sql, params, timeout=120)

    def get_pre_cargas(
        self,
        data_inicial: datetime,
        data_final: datetime,
        limite: int = 100,
        id_empresa: int | None = None,
        apenas_fusion: bool = True,
    ) -> list[dict[str, object]]:
        """Pré-cargas no período. Sem corte de data equivalente ao de
        `get_cargas` — a integração nativa do Fusion nunca lidou com
        pré-carga. `apenas_fusion` segue o mesmo critério de `get_cargas`
        (ver `_FILTRO_FUSION_PRE_CARGA`)."""
        filtro_empresa = "AND PC.IDEMPRESA = ? " if id_empresa is not None else ""
        filtro_fusion = self._FILTRO_FUSION_PRE_CARGA if apenas_fusion else ""
        params: list[object] = [data_inicial, data_final]
        if id_empresa is not None:
            params.append(id_empresa)
        params.append(limite)
        return self._fetch_all(
            f"SELECT {self._COLUNAS_PRE_CARGA} "
            "FROM PRE_CARGA PC "
            "WHERE PC.DTMOVIMENTO BETWEEN ? AND ? "
            f"{filtro_empresa}"
            f"{filtro_fusion}"
            "ORDER BY PC.DTMOVIMENTO DESC "
            "FETCH FIRST ? ROWS ONLY",
            tuple(params),
        )

    def get_pre_carga_detalhe(self, id_empresa: int, id_precarga: int) -> dict[str, object] | None:
        return self._fetch_one(
            f"SELECT {self._COLUNAS_PRE_CARGA} "
            "FROM PRE_CARGA PC "
            "WHERE PC.IDEMPRESA = ? AND PC.IDPRECARGA = ?",
            (id_empresa, id_precarga),
        )

    def get_pre_cargas_sem_carga(
        self,
        *,
        desde: datetime | None = None,
        ids: Sequence[int] | None = None,
        apenas_fusion: bool = True,
        limite: int = 500,
    ) -> list[dict[str, object]]:
        """Pré-cargas que ainda existem e ainda não viraram carga (nenhum
        item com `IDPLANILHARETIRADA`) — o que a Entrega Depósito oferece pra
        enviar ao Fusion. Lido ao vivo: pré-carga pode ser apagada ou
        alterada no CISSPoder a qualquer momento. `ids` restringe às
        pré-cargas pedidas (conferência no envio); sem `ids`, `desde` corta
        por `DTMOVIMENTO`."""
        filtros = []
        params: list[object] = []
        if ids is not None:
            ids = [int(i) for i in ids]
            if not ids:
                return []
            filtros.append(f"AND PC.IDPRECARGA IN ({', '.join('?' * len(ids))}) ")
            params += ids
        elif desde is not None:
            filtros.append("AND PC.DTMOVIMENTO >= ? ")
            params.append(desde)
        params.append(int(limite))
        return self._fetch_all(
            f"SELECT {self._COLUNAS_PRE_CARGA}, U.NOMEUSUARIO, "
            "(SELECT COUNT(*) FROM PRE_CARGA_PROD P WHERE P.IDPRECARGA = PC.IDPRECARGA) AS QTDITENS, "
            "(SELECT COUNT(DISTINCT P.IDEMPRESAVENDA * 1000000000 + P.IDPLANILHAVENDA) "
            "FROM PRE_CARGA_PROD P WHERE P.IDPRECARGA = PC.IDPRECARGA) AS QTDDOCUMENTOS "
            "FROM PRE_CARGA PC "
            "LEFT JOIN USUARIO U ON U.IDUSUARIO = PC.IDUSUARIO "
            "WHERE EXISTS (SELECT 1 FROM PRE_CARGA_PROD P WHERE P.IDPRECARGA = PC.IDPRECARGA) "
            "AND NOT EXISTS (SELECT 1 FROM PRE_CARGA_PROD P WHERE P.IDPRECARGA = PC.IDPRECARGA "
            "AND P.IDPLANILHARETIRADA IS NOT NULL) "
            f"{''.join(filtros)}"
            f"{self._FILTRO_FUSION_PRE_CARGA if apenas_fusion else ''}"
            "ORDER BY PC.IDPRECARGA DESC "
            "FETCH FIRST ? ROWS ONLY",
            tuple(params),
        )

    def get_itens_pre_carga(self, id_precarga: int) -> list[dict[str, object]]:
        """Os itens da pré-carga, no mesmo formato de `get_itens_carga` —
        sem carga formada ainda, pedido/cliente/valor/peso são lidos direto
        pela chave da venda (`IDEMPRESAVENDA`/`IDPLANILHAVENDA`).
        `NUMSEQUENCIA` sintetizado com `ROW_NUMBER()` (não existe em
        `PRE_CARGA_PROD`).

        Mesmo filtro por item de `get_itens_carga` — só item de local de
        retirada com a integração Fusion marcada, via `IDPONTORETIRADA`
        (mesmo espaço de id de `LOCAL_RETIRADA.IDLOCALRETIRADA`, nome de
        coluna diferente — ver `_FILTRO_FUSION_PRE_CARGA`). `VALUNITBRUTO`:
        ver a nota em `get_itens_carga`."""
        return self._fetch_all(
            "SELECT "
            "ROW_NUMBER() OVER (ORDER BY PCP.IDPLANILHAVENDA, PCP.IDPRODUTO, "
            "PCP.IDSUBPRODUTO, PCP.NUMSEQUENCIAVENDA) AS NUMSEQUENCIA, "
            "PCP.IDPLANILHAVENDA AS IDPLANILHADOCORI, "
            "PCP.NUMSEQUENCIAVENDA AS NUMSEQUENCIAORIGEM, "
            "PCP.IDSUBPRODUTO, "
            "CAST(PCP.QTDPRODUTO AS DOUBLE) AS QTDPRODUTO, "
            "OPN.IDORCAMENTO, ORC.OBSERVACAO AS ORCAMENTO_OBSERVACAO, "
            "NES.IDCLIFORENTREGA, N.IDCLIFOR, "
            "NES.IDOPERACAO, "
            "CF_CLI.NOME AS NOME_CLIENTE, "
            "CAST(EA.VALTOTLIQUIDO AS DOUBLE) AS VALTOTLIQUIDO, "
            "CAST(EA.VALUNITBRUTO AS DOUBLE) AS VALUNITBRUTO, "
            "CAST(EA.PESOBRUTO AS DOUBLE) AS PESOBRUTO, "
            "EA.IDVENDEDOR, "
            "P.DESCRCOMPRODUTO, "
            "CAST(PG.LARGURA AS DOUBLE) AS LARGURA, "
            "CAST(PG.ALTURA AS DOUBLE) AS ALTURA, "
            "CAST(PG.COMPRIMENTO AS DOUBLE) AS COMPRIMENTO, "
            "CAST(PG.PESOBRUTO AS DOUBLE) AS PRODUTO_PESOBRUTO "
            "FROM PRE_CARGA_PROD PCP "
            "JOIN LOCAL_RETIRADA LR_ITEM ON LR_ITEM.IDLOCALRETIRADA = PCP.IDPONTORETIRADA "
            "  AND LR_ITEM.FLAGUTILIZAINTEGRACAOFUSION = 'T' "
            "LEFT JOIN ORCAMENTO_PRE_NOTA OPN "
            "  ON OPN.IDEMPRESAPRENOTA = PCP.IDEMPRESAVENDA AND OPN.IDPLANILHAPRENOTA = PCP.IDPLANILHAVENDA "
            "LEFT JOIN ORCAMENTO ORC ON ORC.IDORCAMENTO = OPN.IDORCAMENTO "
            "LEFT JOIN NOTAS N ON N.IDEMPRESA = PCP.IDEMPRESAVENDA AND N.IDPLANILHA = PCP.IDPLANILHAVENDA "
            "LEFT JOIN NOTAS_ENTRADA_SAIDA NES "
            "  ON NES.IDEMPRESA = PCP.IDEMPRESAVENDA AND NES.IDPLANILHA = PCP.IDPLANILHAVENDA "
            "LEFT JOIN ESTOQUE_ANALITICO EA "
            "  ON EA.IDEMPRESA = PCP.IDEMPRESAVENDA AND EA.IDPLANILHA = PCP.IDPLANILHAVENDA "
            " AND EA.NUMSEQUENCIA = PCP.NUMSEQUENCIAVENDA "
            "LEFT JOIN PRODUTO_GRADE PG ON PG.IDSUBPRODUTO = PCP.IDSUBPRODUTO "
            "LEFT JOIN PRODUTO P ON P.IDPRODUTO = PG.IDPRODUTO "
            "LEFT JOIN CLIENTE_FORNECEDOR CF_CLI "
            "  ON CF_CLI.IDCLIFOR = COALESCE(NES.IDCLIFORENTREGA, N.IDCLIFOR) "
            "WHERE PCP.IDPRECARGA = ? "
            "ORDER BY NUMSEQUENCIA",
            (id_precarga,),
        )

    def get_consolidacoes_pre_carga(self, ids_precarga: list[int]) -> dict[int, list[dict[str, object]]]:
        """Pra cada `IDPRECARGA`, quando (e em qual carga real) o CISS já
        consolidou os itens dela — o inverso de
        `get_origem_pre_cargas_da_carga` (que vai de carga pra pré-carga).
        `PRE_CARGA_PROD.IDPLANILHARETIRADA` começa `NULL` e é preenchido
        pelo CISS quando a pré-carga é de fato incorporada numa carga
        (`RETIRADA_PRODUTOS`) — mesmo campo que aquela função já lê, só
        que aqui é o próprio sinal de consolidação, não um link auxiliar.

        `IDPRECARGA` é globalmente único (sequência única, `CTDPRECARGA`
        — confirmado contra o gerador do próprio agente CISS), por isso
        esta consulta não precisa de `IDEMPRESA` da pré-carga pra
        desambiguar. Uma pré-carga normalmente vira uma única carga, mas
        a consulta não assume isso — agrupa por pré-carga e devolve uma
        lista (quase sempre de 1 elemento) pra nunca escondar uma
        consolidação parcial/dividida se ela existir.

        `{}` pra `ids_precarga` vazio (sem round-trip ao DB2 à toa).
        """
        if not ids_precarga:
            return {}
        marcadores = ", ".join("?" for _ in ids_precarga)
        linhas = self._fetch_all(
            "SELECT PCP.IDPRECARGA, PCP.IDEMPRESAVENDA AS IDEMPRESA, "
            "PCP.IDPLANILHARETIRADA AS IDPLANILHA, MIN(RP.DTMOVIMENTO) AS DTCONSOLIDACAO "
            "FROM PRE_CARGA_PROD PCP "
            "JOIN RETIRADA_PRODUTOS RP ON RP.IDEMPRESA = PCP.IDEMPRESAVENDA "
            "  AND RP.IDPLANILHA = PCP.IDPLANILHARETIRADA "
            f"WHERE PCP.IDPRECARGA IN ({marcadores}) AND PCP.IDPLANILHARETIRADA IS NOT NULL "
            "GROUP BY PCP.IDPRECARGA, PCP.IDEMPRESAVENDA, PCP.IDPLANILHARETIRADA",
            tuple(ids_precarga),
        )
        resultado: dict[int, list[dict[str, object]]] = {}
        for linha in linhas:
            resultado.setdefault(linha["IDPRECARGA"], []).append(
                {
                    "id_empresa": linha["IDEMPRESA"],
                    "id_planilha": linha["IDPLANILHA"],
                    "consolidada_em": linha["DTCONSOLIDACAO"],
                }
            )
        return resultado

    def get_origem_pre_cargas_da_carga(self, id_empresa: int, id_planilha: int) -> dict[int, set[int]]:
        """Para cada pedido (`IDPLANILHADOCORI`) desta carga já formada, as
        pré-cargas de onde seus itens vieram — via
        `PRE_CARGA_PROD.IDPLANILHARETIRADA`. `{IDPLANILHADOCORI:
        {IDPRECARGA, ...}}`.

        `id_empresa` é o do cabeçalho — mesmo `OR` com `IDEMPRESABAIXAEST`
        de `get_itens_carga` (ver lá), pelo mesmo motivo: numa entrega
        entre filiais o item pode estar sob um `IDEMPRESA` diferente do
        cabeçalho da carga formada. `PCP.IDEMPRESAVENDA = PR.IDEMPRESA`
        no `JOIN` continua usando o `IDEMPRESA` do item mesmo —
        `IDEMPRESAVENDA` é a empresa da venda original, o mesmo conceito
        de `PR.IDEMPRESA`, não do cabeçalho."""
        linhas = self._fetch_all(
            "SELECT DISTINCT PR.IDPLANILHADOCORI, PCP.IDPRECARGA "
            "FROM PRODUTO_RETIRADO PR "
            "JOIN PRE_CARGA_PROD PCP "
            "  ON PCP.IDEMPRESAVENDA = PR.IDEMPRESA AND PCP.IDPLANILHAVENDA = PR.IDPLANILHADOCORI "
            " AND PCP.IDPLANILHARETIRADA = PR.IDPLANILHA "
            "WHERE (PR.IDEMPRESA = ? OR (PR.IDEMPRESABAIXAEST = ? AND NOT EXISTS ("
            "SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
            "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA))) "
            "AND PR.IDPLANILHA = ?",
            (id_empresa, id_empresa, id_planilha),
        )
        origem: dict[int, set[int]] = {}
        for linha in linhas:
            origem.setdefault(linha["IDPLANILHADOCORI"], set()).add(linha["IDPRECARGA"])
        return origem

    def get_cliente_fusion(self, id_clifor: int) -> dict[str, object] | None:
        """Um cliente pelo `IDCLIFOR` exato, nas colunas que o `cliente{}`
        do `saveCarga` espera.

        `DATA_ULTIMA_COMPRA`: achado em produção (cliente `71451`, carga
        `2_22142332`) — `sendClientes` rejeita o lote inteiro sem esse
        campo (`"campos obrigatorios: data_ult_compra"`), não documentado
        antes. Sem coluna própria em `CLIENTE_FORNECEDOR`; derivado do
        `MAX(DTMOVIMENTO)` em `DBA.NOTAS` para este `IDCLIFOR` — mesma
        tabela que `get_indices_financeiros`/`get_movimentacoes_promocao`
        já usam. Cai para `DTCADASTRO` quando o cliente ainda não tem
        nenhuma nota (nunca deveria acontecer pra quem está comprando
        agora, mas sem isso o COALESCE quebraria em NULL)."""
        return self._fetch_one(
            "SELECT "
            "CF.IDCLIFOR AS CODIGO_CLIENTE, CF.NOME AS RAZAO_CLIENTE, "
            "CF.NOMEFANTASIA AS DESCR_CLIENTE, CF.CNPJCPF AS CNPJ_CLIENTE, "
            "CF.ENDERECO AS END_CLIENTE, "
            "CAST(COALESCE(CF.NUMERO, '.') AS CHAR(10)) AS NUM_END_CLIENTE, "
            "CF.BAIRRO AS BAIRRO_CLIENTE, CID.DESCRCIDADE AS CIDADE_CLIENTE, "
            "CID.UF AS UF_CLIENTE, "
            "CAST(COALESCE(CF.IDCEP, '0') AS CHAR(10)) AS CEP_CLIENTE, "
            "CF.EMAIL AS EMAIL1_CLIENTE, "
            "CAST(COALESCE(CF.FONE1, '0') AS CHAR(20)) AS TEL1_CLIENTE, "
            "CAST(COALESCE(CF.FONE2, '0') AS CHAR(20)) AS TEL2_CLIENTE, "
            "CAST(COALESCE(CF.FONECELULAR, '0') AS CHAR(20)) AS TEL3_CLIENTE, "
            "DATE(COALESCE(CF.DTCADASTRO, '2000-01-01')) AS DATA_CADASTRO_CLIENTE, "
            "DATE(COALESCE("
            "  (SELECT MAX(N.DTMOVIMENTO) FROM DBA.NOTAS N WHERE N.IDCLIFOR = CF.IDCLIFOR), "
            "  CF.DTCADASTRO, '2000-01-01'"
            ")) AS DATA_ULTIMA_COMPRA, "
            "CASE "
            "  WHEN CF.FLAGCALCULASUBSTITUICAO = 'F' THEN "
            "    CASE WHEN CF.FLAGCALCULASUBSTITUICAOFORAUF = 'F' THEN 'N' ELSE 'S' END "
            "  ELSE 'S' "
            "END AS RETEM_ICMS_CLIENTE "
            "FROM DBA.CLIENTE_FORNECEDOR CF "
            "LEFT JOIN DBA.CIDADES_IBGE CID ON CID.IDCIDADE = CF.IDCIDADE "
            "WHERE CF.IDCLIFOR = ? AND CF.FLAGINATIVO = 'F'",
            (id_clifor,),
        )

    def get_motoristas_candidatos(self, termo: str, limite: int = 50) -> list[dict[str, object]]:
        """Candidatos a motorista no CISS, para o cadastro local de
        ajudante (mesma origem de pessoa física do CISS)."""
        padrao = f"%{_escapar_like(termo)}%"
        return self._fetch_all(
            "SELECT CF.IDCLIFOR, CF.NOME, CF.CNPJCPF, "
            "COALESCE(CF.FONE1, CF.FONE2) AS TELEFONE, CF.ENDERECO, CID.UF, "
            "CID.DESCRCIDADE, CAST(COALESCE(CF.IDCEP, '0') AS CHAR(9)) AS CEP "
            "FROM DBA.CLIENTE_FORNECEDOR CF "
            "LEFT JOIN DBA.CIDADES_IBGE CID ON CID.IDCIDADE = CF.IDCIDADE "
            "WHERE CF.FLAGINATIVO = 'F' AND ("
            "UPPER(CF.NOME) LIKE UPPER(?) ESCAPE '\\' "
            "OR CAST(CF.IDCLIFOR AS VARCHAR(20)) LIKE ? ESCAPE '\\'"
            ") FETCH FIRST ? ROWS ONLY",
            (padrao, padrao, limite),
        )

    # Pré-nota → NF real pelo mesmo caminho de `get_itens_carga`
    # (`PRODUTO_RETIRADO_NOTAS` → `NOTAS`), excluindo o registro interno de
    # PDV (`SERIENOTA = 'PDV'`, `NUMNOTA` = a própria pré-nota) — ver
    # CLAUDE.md, "NF/cliente/valor de um pedido sem orçamento".
    _SQL_NF_VIA_RETIRADA = (
        "SELECT DISTINCT N.IDEMPRESA, N.IDPLANILHA, N.NUMNOTA "
        "FROM PRODUTO_RETIRADO PR "
        "JOIN PRODUTO_RETIRADO_NOTAS PRN ON PRN.IDEMPRESA = PR.IDEMPRESA AND PRN.IDPLANILHA = PR.IDPLANILHA "
        " AND PRN.IDPRODUTO = PR.IDPRODUTO AND PRN.IDSUBPRODUTO = PR.IDSUBPRODUTO "
        " AND PRN.NUMSEQUENCIA = PR.NUMSEQUENCIA "
        "JOIN NOTAS N ON N.IDPLANILHA = PRN.IDPLANILHANOTA AND N.IDEMPRESA = PRN.IDEMPRESANOTA "
    )

    def get_nfs_por_orcamento(
        self,
        id_orcamento: int,
        *,
        id_planilha_carga: int | None = None,
        id_precarga: int | None = None,
    ) -> list[dict[str, object]]:
        """NFs reais de um pedido (`IDORCAMENTO`) — `ORCAMENTO_PRE_NOTA` →
        pré-nota → retirada → NF. Um orçamento pode ter sido entregue em
        mais de uma carga (redespacho), então quem sabe a carga restringe:
        `id_planilha_carga` (pedido de carga real, `{orc}_{id_planilha}`)
        ou `id_precarga` (pedido de pré-carga, `{orc}_PC{id}`, via
        `PRE_CARGA_PROD.IDPLANILHARETIRADA` — vazio enquanto a pré-carga
        não virou carga no CISS)."""
        sql = (
            self._SQL_NF_VIA_RETIRADA
            + "JOIN ORCAMENTO_PRE_NOTA OPN ON OPN.IDEMPRESAPRENOTA = PR.IDEMPRESA "
            "AND OPN.IDPLANILHAPRENOTA = PR.IDPLANILHADOCORI "
            "WHERE OPN.IDORCAMENTO = ? AND N.SERIENOTA <> 'PDV' "
        )
        params: list[object] = [id_orcamento]
        if id_planilha_carga is not None:
            sql += "AND PR.IDPLANILHA = ? "
            params.append(id_planilha_carga)
        if id_precarga is not None:
            sql += (
                "AND PR.IDPLANILHA IN (SELECT PCP.IDPLANILHARETIRADA FROM PRE_CARGA_PROD PCP "
                "WHERE PCP.IDPRECARGA = ?) "
            )
            params.append(id_precarga)
        return self._fetch_all(sql + "ORDER BY N.IDEMPRESA, N.IDPLANILHA", params)

    def get_nfs_por_pre_nota_retirada(self, id_empresa: int, id_pre_nota: int) -> list[dict[str, object]]:
        """NFs reais de uma pré-nota pelo caminho da retirada — formato do
        integrador nativo (`{pré-nota}@{empresa}@x@y`)."""
        return self._fetch_all(
            self._SQL_NF_VIA_RETIRADA
            + "WHERE PR.IDEMPRESA = ? AND PR.IDPLANILHADOCORI = ? AND N.SERIENOTA <> 'PDV' "
            "ORDER BY N.IDEMPRESA, N.IDPLANILHA",
            (id_empresa, id_pre_nota),
        )

    def get_nfs_por_pre_nota_direta(self, id_empresa: int, id_pre_nota: int) -> list[dict[str, object]]:
        """NF de um pedido **sem orçamento** (`PN{pré-nota}_...`): nesse
        caso `PRODUTO_RETIRADO_NOTAS` nunca tem linha, e a NF mora em
        `NOTAS.IDPLANILHA = pré-nota` direto (CLAUDE.md). `IDEMPRESA` é
        obrigatório — IDPLANILHA colide entre empresas."""
        return self._fetch_all(
            "SELECT N.IDEMPRESA, N.IDPLANILHA, N.NUMNOTA FROM NOTAS N "
            "WHERE N.IDEMPRESA = ? AND N.IDPLANILHA = ? AND N.SERIENOTA <> 'PDV'",
            (id_empresa, id_pre_nota),
        )

    def get_carga_fusion_track(self, id_carga_fusion: int) -> dict[str, object] | None:
        """Linha de `DBA.CARGAS_FUSION_TRACK` como está no CISS — leitura
        de conferência do que `integrations/ciss_escrita.py` gravou (tela de
        rastreio). CLOB vira VARCHAR pra não depender do driver ler LOB."""
        return self._fetch_one(
            "SELECT IDCARGAFUSION, IDEMPRESA, DESTINO, STATUSROMANEIO, "
            "CAST(SUBSTR(OBSERVACAO, 1, 4000) AS VARCHAR(4000)) AS OBSERVACAO, "
            "DATASAIDAPREVISTA, IDMOTORISTA, PESO, CUSTO, CUSTOESTIMADO, VOLUME, VALORTOTAL, "
            "NUMEROENTREGAS, NUMEROCLIENTES, NUMEROCIDADES, CODIGOPRACAPRINCIPAL, IDVEICULO, "
            "CUSTOPEDAGIO, DATACANCELAMENTO, DATAGRAVA, DATAINICIO, DATAPREVISTATERMINO, "
            "DATATERMINO, KMREALIZADO, KMPREVISTO, KMTOTAL "
            "FROM DBA.CARGAS_FUSION_TRACK WHERE IDCARGAFUSION = ?",
            (id_carga_fusion,),
        )

    # --- Leitura em lote das tabelas de rastreio ---------------------------
    # Pra comparar antes de gravar (`ciss_escrita.linha_identica`): uma
    # consulta por tabela por ciclo, nunca uma por linha. Tabela e colunas
    # vêm das constantes fixas de `ciss_escrita` (allow-list abaixo), nunca
    # de entrada externa — só os valores do filtro são parâmetros.

    _TABELAS_TRACK = frozenset(
        {
            "DBA.CARGAS_FUSION_TRACK",
            "DBA.ENTREGAS_FUSION_TRACK",
            "DBA.EVENTOS_FUSION_TRACK",
            "DBA.ITENS_DEVOLVIDOS_FUSION_TRACK",
            "DBA.CARGAS_CISS_FUSION_TRACK",
        }
    )
    _LOTE_IN = 200

    # Cabeçalho da carga (`RETIRADA_PRODUTOS`) de um item retirado — com o
    # mesmo fallback por IDEMPRESABAIXAEST de `get_carga_por_pedido`: numa
    # entrega entre filiais o item mora sob outra empresa, e a carga é a do
    # cabeçalho (CLAUDE.md, "Entrega entre filiais").
    _SQL_CARGA_DO_ITEM = (
        "SELECT DISTINCT RP.IDEMPRESA, RP.IDPLANILHA "
        "FROM PRODUTO_RETIRADO PR "
        "JOIN RETIRADA_PRODUTOS RP ON RP.IDPLANILHA = PR.IDPLANILHA "
        "  AND (RP.IDEMPRESA = PR.IDEMPRESA OR (RP.IDEMPRESA = PR.IDEMPRESABAIXAEST "
        "AND NOT EXISTS (SELECT 1 FROM RETIRADA_PRODUTOS RP_OWN "
        "WHERE RP_OWN.IDEMPRESA = PR.IDEMPRESA AND RP_OWN.IDPLANILHA = PR.IDPLANILHA))) "
    )
    _SQL_VIA_ORCAMENTO = (
        "JOIN ORCAMENTO_PRE_NOTA OPN ON OPN.IDEMPRESAPRENOTA = PR.IDEMPRESA "
        "AND OPN.IDPLANILHAPRENOTA = PR.IDPLANILHADOCORI "
    )
    _SQL_CARGAS_DA_PRE_CARGA = (
        "PR.IDPLANILHA IN (SELECT PCP.IDPLANILHARETIRADA FROM PRE_CARGA_PROD PCP WHERE PCP.IDPRECARGA = ?) "
    )

    def get_cargas_ciss_do_pedido(
        self,
        formato: str,
        *,
        id_orcamento: int | None = None,
        id_pre_nota: int | None = None,
        id_empresa: int | None = None,
        id_planilha_carga: int | None = None,
        id_precarga: int | None = None,
    ) -> list[tuple[int, int]]:
        """Cargas do CISS `(IDEMPRESA, IDPLANILHA)` que carregam este pedido,
        pelo formato do código que mandamos ao Fusion — mesmas cadeias de
        `get_nfs_por_*`, mas sem passar pela NF (pré-carga aparece assim que
        o CISS forma a carga, antes de faturar). Lista vazia = ainda não há
        carga no CISS."""
        sql = self._SQL_CARGA_DO_ITEM
        params: list[object] = []
        if formato in ("carga", "pre_carga"):
            sql += self._SQL_VIA_ORCAMENTO + "WHERE OPN.IDORCAMENTO = ? "
            params.append(id_orcamento)
        elif formato in ("nativo", "pre_nota"):
            sql += "WHERE PR.IDEMPRESA = ? AND PR.IDPLANILHADOCORI = ? "
            params += [id_empresa, id_pre_nota]
        else:
            raise ValueError(f"Formato de pedido desconhecido: {formato}")
        # Um pedido pode ter ido em mais de uma carga (redespacho): o código
        # diz qual, quando sabe.
        if id_planilha_carga is not None:
            sql += "AND PR.IDPLANILHA = ? "
            params.append(id_planilha_carga)
        if id_precarga is not None:
            sql += "AND " + self._SQL_CARGAS_DA_PRE_CARGA
            params.append(id_precarga)
        linhas = self._fetch_all(sql + "ORDER BY RP.IDEMPRESA, RP.IDPLANILHA", params)
        return [(int(l["IDEMPRESA"]), int(l["IDPLANILHA"])) for l in linhas]

    def ler_track(
        self,
        tabela: str,
        colunas: Sequence[tuple[str, str]],
        coluna_filtro: str,
        valores: Sequence[int],
    ) -> list[dict[str, object]]:
        """Linhas de `tabela` com `coluna_filtro IN (valores)`, em lotes de
        `_LOTE_IN`. CLOB volta como `VARCHAR(4000)` (mesmo motivo de
        `get_carga_fusion_track`)."""
        from integrations.ciss_escrita import TAMANHO_LEITURA_CLOB

        if tabela not in self._TABELAS_TRACK:
            raise ValueError(f"Tabela fora do rastreio: {tabela}")
        nomes = {nome for nome, _ in colunas}
        if coluna_filtro not in nomes or not all(re.fullmatch(r"[A-Z_]+", n) for n in nomes):
            raise ValueError("Coluna inválida")
        selecao = ", ".join(
            f"CAST(SUBSTR({nome}, 1, {TAMANHO_LEITURA_CLOB}) AS VARCHAR({TAMANHO_LEITURA_CLOB})) AS {nome}"
            if tipo.startswith("CLOB")
            else nome
            for nome, tipo in colunas
        )
        unicos = sorted({int(v) for v in valores if v is not None})
        linhas: list[dict[str, object]] = []
        for i in range(0, len(unicos), self._LOTE_IN):
            lote = unicos[i : i + self._LOTE_IN]
            linhas += self._fetch_all(
                f"SELECT {selecao} FROM {tabela} WHERE {coluna_filtro} IN ({', '.join('?' * len(lote))})",
                lote,
            )
        return linhas

    def _fetch_all(
        self, sql: str, params: Sequence[object] = (), timeout: int | None = None
    ) -> list[dict[str, object]]:
        validate_readonly_query(sql)

        driver = _load_driver()
        conexao = self._connect(driver)
        cursor = None

        try:
            if timeout is not None:
                conexao.timeout = timeout
            cursor = conexao.cursor()
            cursor.execute(sql, params)
            if cursor.description is None:
                return []
            colunas = [coluna[0] for coluna in cursor.description]
            return [
                {coluna: _normalizar_valor(valor) for coluna, valor in zip(colunas, linha)}
                for linha in cursor.fetchall()
            ]
        except driver.Error:
            logger.warning(
                "Consulta ao CISS DB2 falhou (%s em %s)", self._db.database, self._db.host
            )
            raise CissDbUnavailable from None
        finally:
            if cursor is not None:
                cursor.close()
            conexao.close()

    def _fetch_one(
        self, sql: str, params: Sequence[object] = ()
    ) -> dict[str, object] | None:
        linhas = self._fetch_all(sql, params)
        return linhas[0] if linhas else None

    def _connect(self, driver):
        try:
            return driver.connect(
                self._db.connection_string(), timeout=self._db.timeout
            )
        except driver.Error:
            logger.warning(
                "Conexão ODBC com o CISS DB2 falhou (%s em %s)",
                self._db.database,
                self._db.host,
            )
            raise CissDbUnavailable from None
