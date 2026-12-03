-- d_rel_logistica_situacao (gerador_relatorios.pbd do CISSPoder), decifrado sem alteração;
-- os argumentos de retrieval (:ra_*) recolocados na ordem do .dwo.
-- Composto `d_historico_nota_logistica_avancada` = botão "Movimento de Entrega".
WITH NOTA  AS (
    SELECT
        IDEMPRESA,
        IDPLANILHA,
        NUMNOTA,
        SERIENOTA,
        IDCLIFOR,
        IDCAIXA,
        FLAGNOTACANCEL
    FROM
        DBA.NOTAS

    WHERE
        NOTAS.IDEMPRESA IN (:ra_idempresa) AND
        DATE(NOTAS.DTMOVIMENTO)  = :ra_dtmovimento AND
        NOTAS.IDCAIXA = :ra_idcaixa AND
        NOTAS.NUMNOTA = :ra_numnota  AND
        NOTAS.SERIENOTA = :ra_serie

    UNION

    SELECT
        IDEMPRESA,
        IDPLANILHA,
        NUMCUPOMFISCAL AS NUMNOTA,
        SERIENOTA,
        IDCLIFOR,
        IDCAIXA,
        FLAGNOTACANCEL
    FROM
        DBA.NOTAS

    WHERE
        NOTAS.IDEMPRESA IN (:ra_idempresa) AND
        DATE(NOTAS.DTMOVIMENTO)  = :ra_dtmovimento AND
        NOTAS.IDCAIXA = :ra_idcaixa AND
        NOTAS.NUMCUPOMFISCAL = :ra_numnota  AND
        NOTAS.SERIENOTA = :ra_serie AND
        (NOTAS.MODELO <> '65' OR  NOTAS.SERIENOTA = 'ECF')
),
PEDIDO_NOTA AS (
    SELECT
        IDEMPRESA,
        IDPLANILHA,
        NUMNOTA,
        SERIENOTA,
        IDCLIFOR,
        IDCAIXA,
        FLAGNOTACANCEL
    FROM
        DBA.NOTAS JOIN ORCAMENTO_PRE_NOTA ON
        (NOTAS.IDPLANILHA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA AND
         NOTAS.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO)
    WHERE
        NOTAS.IDEMPRESA IN (:ra_idempresa) AND
        NOTAS.IDCAIXA = :ra_idcaixa AND
        ORCAMENTO_PRE_NOTA.IDORCAMENTO = :ra_numnota AND
        NOTAS.SERIENOTA = :ra_serie
)

SELECT
        SUM(SALDO2.QUANTIDADE) AS QUANTIDADE,
        CASE WHEN SALDO2.SITUACAO = 'A Separar' THEN
           SALDO2.QTDDEVOLUCAO
        WHEN SALDO2.SITUACAO = 'Separado' THEN
           SALDO2.QTDDEVOLUCAO
        WHEN SALDO2.SITUACAO = 'A Entregar' THEN
           SALDO2.QTDDEVOLUCAO
        ELSE
           0
        END AS QTDDEVOLUCAO,
        SALDO2.NUMNOTA,
        SALDO2.SERIENOTA,
        SALDO2.IDSUBPRODUTO,
        PRODUTO.DESCRCOMPRODUTO||' '||PRODUTO_GRADE.SUBDESCRICAO AS DESCRICAOPRODUTO,
        SALDO2.SITUACAO,
        SALDO2.DESCRLOCALRETIRADA,
        SALDO2.IDCLIFOR,
        SALDO2.CLIENTE,
        SALDO2.ENDERECO,
        SALDO2.NUMERO,
        SALDO2.BAIRRO,
        SALDO2.FONE1,
        SALDO2.OBSNOTA,
        SALDO2.DTEMISSAO,
        SALDO2.IDEMPRESA,
        SALDO2.IDPLANILHA,
        PRODUTO.EMBALAGEMSAIDA
FROM
(
	SELECT
        SUM(CASE SALDO.SITUACAO
                WHEN 'A Separar' THEN
                        SALDO.QUANTIDADE
                ELSE
                        0
        END) AS QTDSEPARAR2,
        AVG(SALDO.QTDSEPARAR) AS QTDSEPARAR,
        COALESCE(ND.QTDPRODUTO,0) AS QTDDEVOLUCAO,
        SUM(SALDO.QUANTIDADE) AS QUANTIDADE,
        SALDO.NUMNOTA,
        SALDO.SERIENOTA,
        SALDO.IDPRODUTO,
        SALDO.IDSUBPRODUTO,
        SALDO.SITUACAO,
        SALDO.DESCRLOCALRETIRADA,
        SALDO.IDCLIFOR,
        SALDO.CLIENTE,
        SALDO.ENDERECO,
        SALDO.NUMERO,
        SALDO.BAIRRO,
        SALDO.FONE1,
        SALDO.OBSNOTA,
        SALDO.DTEMISSAO,
        SALDO.IDEMPRESA,
        SALDO.IDPLANILHA
	FROM
        (
        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            SUM(TMP.QTDPRODUTO) AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO,
                'A Separar' AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDEMPRESA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME AS CLIENTE,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                COALESCE(NOTAS_ENTRADA_SAIDA.FONE1,'A') AS FONE1,
                COALESCE(CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),'A') AS OBSNOTA,
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA,
                PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA,
                PRODUTO_SEPARACAO_SALDO.IDPRODUTO,
                NOTA.IDPLANILHA,
                SUM(PRODUTO_SEPARACAO_SALDO.SALDORETIRAR)  AS QTDPRODUTOSEPARADO,
                SUM(PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR) AS QTDPRODUTO
            FROM
               NOTA,
               NOTAS_ENTRADA_SAIDA,
               PRODUTO_SEPARACAO_SALDO,
               LOCAL_RETIRADA
            WHERE
                NOTA.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                NOTA.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                PRODUTO_SEPARACAO_SALDO.IDEMPRESA IN (:ra_idempresa) AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F' AND
               NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
            GROUP BY
                PRODUTO_SEPARACAO_SALDO.IDEMPRESA,
                PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO,
                PRODUTO_SEPARACAO_SALDO.IDPRODUTO,
                PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA,
                PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA,
                NOTA.IDEMPRESA,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA
            HAVING
                SUM(PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR) > 0
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDEMPRESA,
            TMP.IDPLANILHAVENDA,
            TMP.NUMSEQUENCIA,
            TMP.IDPRODUTO,
            TMP.IDPLANILHA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

        UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            SUM(TMP.QTDPRODUTOSEPAR) AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                NOTA.IDEMPRESA,
                SUM(COALESCE(PRODUTO_SEPARACAO_SALDO.SALDORETIRAR,0)) - SUM(COALESCE(PRE_CARGA_PROD.QTDPRODUTO, 0)) AS QTDPRODUTO,
                SUM(COALESCE(PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR,0)) AS QTDPRODUTOSEPAR,
                PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA,
                PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA,
                PRODUTO_SEPARACAO_SALDO.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO,
                'Separado' AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME AS CLIENTE,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA
            FROM
                NOTA,
                NOTAS_ENTRADA_SAIDA,
                PRODUTO_SEPARACAO_SALDO LEFT OUTER JOIN PRE_CARGA_PROD ON
                PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                PRE_CARGA_PROD.IDPRODUTO = PRODUTO_SEPARACAO_SALDO.IDPRODUTO AND
                PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AND
                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA AND
                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL,
                LOCAL_RETIRADA
            WHERE
                NOTA.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                NOTA.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                NOTA.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                NOTA.IDPLANILHA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                NOTA.IDEMPRESA IN (:ra_idempresa) AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F' AND
               NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
            GROUP BY
                PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA,
                PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA,
                PRODUTO_SEPARACAO_SALDO.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                PRODUTO_SEPARACAO_SALDO.IDSEPARAR,
                PRODUTO_SEPARACAO_SALDO.IDEMPRESA,
                PRODUTO_SEPARACAO_SALDO.IDPRODUTO,
                PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO,
                PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                NOTA.IDEMPRESA
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

        UNION ALL
		  
		SELECT
            TMP.IDEMPRESA,
            SUM(COALESCE(TMP.QTDPRODUTO,0)) - SUM(COALESCE(TMP.QTDPRECARGA,0)) - SUM(COALESCE(TMP.QTDENTREGUE,0)) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                COALESCE(PRODUTO_RETIRAR.QTDPRODUTO,0) AS QTDPRODUTO,
                (
                SELECT
                        SUM(COALESCE(PRE_CARGA_PROD.QTDPRODUTO,0)) AS QTDPRODUTO
                FROM
                        PRE_CARGA_PROD
                WHERE
                PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_RETIRAR.IDEMPRESA AND
                PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_RETIRAR.IDPLANILHA AND
                PRE_CARGA_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL
            ) AS QTDPRECARGA,
            (
                SELECT
                        SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0))
                FROM
                        PRODUTO_RETIRADO
                WHERE
                PRODUTO_RETIRAR.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                PRODUTO_RETIRAR.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                PRODUTO_RETIRAR.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                PRODUTO_RETIRAR.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                PRODUTO_RETIRAR.NUMSEQUENCIA = PRODUTO_RETIRADO.NUMSEQUENCIA
            ) AS QTDENTREGUE,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                PRODUTO_RETIRAR.IDPRODUTO,
                PRODUTO_RETIRAR.IDSUBPRODUTO,
                'A Entregar' AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME AS CLIENTE,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                PRODUTO_RETIRAR.NUMSEQUENCIA,
                NOTA.IDEMPRESA
            FROM
                NOTA,
                NOTAS_ENTRADA_SAIDA,
                PRODUTO_RETIRAR,
                LOCAL_RETIRADA
            WHERE
                NOTA.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                NOTA.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                NOTA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                NOTA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                LOCAL_RETIRADA.FLAGGERASEPARACAO = 'F' AND
                NOTA.IDEMPRESA IN (:ra_idempresa) AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F' AND
                NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
            GROUP BY
                PRODUTO_RETIRAR.QTDPRODUTO,
                PRODUTO_RETIRAR.IDEMPRESA,
                PRODUTO_RETIRAR.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                PRODUTO_RETIRAR.IDPRODUTO,
                PRODUTO_RETIRAR.IDSUBPRODUTO,
                PRODUTO_RETIRAR.IDLOCALRETIRADA,
                NOTA.IDEMPRESA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                PRODUTO_RETIRAR.NUMSEQUENCIA,
                PRODUTO_RETIRAR.IDPLANILHA,
                NOTA.IDPLANILHA
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.QTDPRODUTO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(COALESCE(TMP.QTDPRODUTO,0)) - SUM(COALESCE(TMP.QTDPRECARGA,0)) - SUM(COALESCE(TMP.QTDENTREGUE,0)) > 0
				
		UNION

        SELECT
            TMP.IDEMPRESA,
            SUM(COALESCE(TMP.QTDPRODUTO,0)) - SUM(COALESCE(TMP.QTDPRECARGA,0)) - SUM(COALESCE(TMP.QTDENTREGUE,0)) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                COALESCE(PR.QTDPRODUTO,0) AS QTDPRODUTO,
                (
                SELECT
                        SUM(COALESCE(PRE_CARGA_PROD.QTDPRODUTO,0)) AS QTDPRODUTO
                FROM
                        PRE_CARGA_PROD
                WHERE
                PRE_CARGA_PROD.IDEMPRESAVENDA = PR.IDEMPRESA AND
                PRE_CARGA_PROD.IDPLANILHAVENDA = PR.IDPLANILHA AND
                PRE_CARGA_PROD.IDPRODUTO = PR.IDPRODUTO AND
                PRE_CARGA_PROD.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PR.NUMSEQUENCIA AND
                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL
            ) AS QTDPRECARGA,
            (
                SELECT
                        SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0))
                FROM
                        PRODUTO_RETIRADO
                WHERE
                PR.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                PR.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                PR.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                PR.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                PR.NUMSEQUENCIA = PRODUTO_RETIRADO.NUMSEQUENCIA
            ) AS QTDENTREGUE,
                PN.NUMNOTA,
                PN.SERIENOTA,
                PR.IDPRODUTO,
                PR.IDSUBPRODUTO,
                'A Entregar' AS SITUACAO,
                LR.DESCRLOCALRETIRADA,
                PN.IDCLIFOR,
                NES.NOME AS CLIENTE,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NES.DTEMISSAO,
                PN.IDPLANILHA,
                PR.NUMSEQUENCIA,
                PN.IDEMPRESA
            FROM
                ORCAMENTO_PRE_NOTA AS OPN JOIN PRODUTO_RETIRAR AS PR ON
                        (OPN.IDPLANILHAPRENOTA = PR.IDPLANILHA)
                JOIN LOCAL_RETIRADA AS LR ON
                        (LR.IDLOCALRETIRADA = PR.IDLOCALRETIRADA)
                JOIN PEDIDO_NOTA AS PN ON
                        (PN.IDPLANILHA = PR.IDPLANILHA)
                JOIN NOTAS_ENTRADA_SAIDA AS NES ON
                        (PN.IDEMPRESA = NES.IDEMPRESA AND
                        PN.IDPLANILHA = NES.IDPLANILHA)
            WHERE
                LR.FLAGGERASEPARACAO = 'F' AND
                PN.IDEMPRESA IN (:ra_idempresa) AND
                PN.IDCAIXA = :ra_idcaixa AND
                OPN.IDORCAMENTO = :ra_numnota AND
                PN.SERIENOTA = :ra_serie AND
                PN.FLAGNOTACANCEL = 'F'
            GROUP BY
                PR.QTDPRODUTO,
                PR.IDEMPRESA,
                PR.IDPRODUTO,
                PN.NUMNOTA,
                PN.SERIENOTA,
                LR.DESCRLOCALRETIRADA,
                PR.IDPRODUTO,
                PR.IDSUBPRODUTO,
                PR.IDLOCALRETIRADA,
                PN.IDEMPRESA,
                PN.IDCLIFOR,
                NES.NOME,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)),
                NES.DTEMISSAO,
                PR.NUMSEQUENCIA,
                PR.IDPLANILHA,
                PN.IDPLANILHA
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.QTDPRODUTO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(COALESCE(TMP.QTDPRODUTO,0)) - SUM(COALESCE(TMP.QTDPRECARGA,0)) - SUM(COALESCE(TMP.QTDENTREGUE,0)) > 0

        UNION ALL
		  
		  SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                NOTA.IDEMPRESA,
                PRODUTO_RETIRAR.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                PRODUTO_RETIRAR.IDSUBPRODUTO,
                SUM(PRE_CARGA_PROD.QTDPRODUTO) AS QTDPRODUTO,
                'Pré-Carga' AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME AS CLIENTE,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                PRODUTO_RETIRAR.NUMSEQUENCIA
            FROM
                NOTA,
                NOTAS_ENTRADA_SAIDA,
                PRODUTO_RETIRAR,
                PRE_CARGA_PROD,
                LOCAL_RETIRADA
            WHERE
                NOTA.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                NOTA.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                NOTA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                NOTA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA AND
                PRODUTO_RETIRAR.IDEMPRESA = PRE_CARGA_PROD.IDEMPRESAVENDA AND
                PRODUTO_RETIRAR.IDPLANILHA = PRE_CARGA_PROD.IDPLANILHAVENDA AND
                PRODUTO_RETIRAR.IDPRODUTO = PRE_CARGA_PROD.IDPRODUTO AND
                PRODUTO_RETIRAR.IDSUBPRODUTO = PRE_CARGA_PROD.IDSUBPRODUTO AND
                PRODUTO_RETIRAR.NUMSEQUENCIA = PRE_CARGA_PROD.NUMSEQUENCIAVENDA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA AND
                PRODUTO_RETIRAR.IDLOCALRETIRADA = PRE_CARGA_PROD.IDPONTORETIRADA AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL AND
                NOTA.IDEMPRESA IN (:ra_idempresa)  AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F' AND
                NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
            GROUP BY
                NOTA.IDEMPRESA,
                PRODUTO_RETIRAR.IDSUBPRODUTO,
                PRODUTO_RETIRAR.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                PRODUTO_RETIRAR.NUMSEQUENCIA
            HAVING
                SUM(PRE_CARGA_PROD.QTDPRODUTO) > 0
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0
				
		UNION

		SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                PN.IDEMPRESA,
                PR.IDPRODUTO,
                PN.NUMNOTA,
                PN.SERIENOTA,
                PR.IDSUBPRODUTO,
                SUM(PCR.QTDPRODUTO) AS QTDPRODUTO,
                'Pré-Carga' AS SITUACAO,
                LC.DESCRLOCALRETIRADA,
                PN.IDCLIFOR,
                NES.NOME AS CLIENTE,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NES.DTEMISSAO,
                PN.IDPLANILHA,
                PR.NUMSEQUENCIA
            FROM
                ORCAMENTO_PRE_NOTA AS OPN JOIN PRODUTO_RETIRAR AS PR ON
                        (OPN.IDPLANILHAPRENOTA = PR.IDPLANILHA)
                JOIN PRE_CARGA_PROD AS PCR ON
                        (PR.IDEMPRESA = PCR.IDEMPRESAVENDA AND
                        PR.IDPLANILHA = PCR.IDPLANILHAVENDA AND
                        PR.IDPRODUTO = PCR.IDPRODUTO AND
                        PR.IDSUBPRODUTO = PCR.IDSUBPRODUTO AND
                        PR.NUMSEQUENCIA = PCR.NUMSEQUENCIAVENDA AND
                        PR.IDLOCALRETIRADA = PCR.IDPONTORETIRADA)
                JOIN LOCAL_RETIRADA AS LC ON
                        (LC.IDLOCALRETIRADA = PR.IDLOCALRETIRADA)
                JOIN PEDIDO_NOTA AS PN ON
                        (PN.IDPLANILHA = PR.IDPLANILHA AND
                        PN.IDPLANILHA = PR.IDPLANILHA)
                JOIN NOTAS_ENTRADA_SAIDA AS NES ON
                        (PN.IDEMPRESA = NES.IDEMPRESA AND
                        PN.IDPLANILHA = NES.IDPLANILHA)
            WHERE
                PCR.IDPLANILHARETIRADA IS NULL AND
                PN.IDEMPRESA IN (:ra_idempresa)  AND
                PN.IDCAIXA = :ra_idcaixa AND
                OPN.IDORCAMENTO = :ra_numnota AND
                PN.SERIENOTA = :ra_serie AND
                PN.FLAGNOTACANCEL = 'F'
            GROUP BY
                PN.IDEMPRESA,
                PR.IDSUBPRODUTO,
                PR.IDPRODUTO,
                PN.NUMNOTA,
                PN.SERIENOTA,
                LC.DESCRLOCALRETIRADA,
                PN.IDCLIFOR,
                NES.NOME,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)),
                NES.DTEMISSAO,
                PN.IDPLANILHA,
                PR.NUMSEQUENCIA
            HAVING
                SUM(PCR.QTDPRODUTO) > 0
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

		UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(COALESCE(TMP.QTDPRODUTO,0)) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                SUM(COALESCE(DLM.QTDPRODUTO,0)) AS QTDPRODUTO,
                PN.NUMNOTA,
                PN.SERIENOTA,
                PR.IDPRODUTO,
                PR.IDSUBPRODUTO,
                'Entrega Cancelada' AS SITUACAO,
                LR.DESCRLOCALRETIRADA,
                PN.IDCLIFOR,
                NES.NOME AS CLIENTE,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NES.DTEMISSAO,
                PN.IDPLANILHA,
                PR.NUMSEQUENCIA,
                PN.IDEMPRESA
            FROM
                ORCAMENTO_PRE_NOTA AS OPN JOIN PRODUTO_RETIRAR AS PR ON
                        (OPN.IDPLANILHAPRENOTA = PR.IDPLANILHA)
                JOIN DEVOLUCAO_LOGISTICA_MOVIMENTO AS DLM ON
                        (DLM.IDPRODUTO = PR.IDPRODUTO AND
                         DLM.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                         DLM.NUMSEQUENCIADOC = PR.NUMSEQUENCIA AND
                         DLM.IDLOCALRETIRADA = PR.IDLOCALRETIRADA AND
                         DLM.IDPLANILHADOCORI = PR.IDPLANILHA AND
                         DLM.FLAGGERARREENTREGA = 'F'
                        )
                JOIN LOCAL_RETIRADA AS LR ON
                        (LR.IDLOCALRETIRADA = PR.IDLOCALRETIRADA)
                JOIN PEDIDO_NOTA AS PN ON
                        (PN.IDPLANILHA = PR.IDPLANILHA)
                JOIN NOTAS_ENTRADA_SAIDA AS NES ON
                        (PN.IDEMPRESA = NES.IDEMPRESA AND
                        PN.IDPLANILHA = NES.IDPLANILHA)
            WHERE
                LR.FLAGGERASEPARACAO = 'F' AND
                PN.IDEMPRESA IN (:ra_idempresa) AND
                PN.IDCAIXA = :ra_idcaixa AND
                OPN.IDORCAMENTO = :ra_numnota AND
                PN.SERIENOTA = :ra_serie AND
                PN.FLAGNOTACANCEL = 'F'
            GROUP BY
                DLM.QTDPRODUTO,
                PR.IDEMPRESA,
                PR.IDPRODUTO,
                PN.NUMNOTA,
                PN.SERIENOTA,
                LR.DESCRLOCALRETIRADA,
                PR.IDPRODUTO,
                PR.IDSUBPRODUTO,
                PR.IDLOCALRETIRADA,
                PN.IDEMPRESA,
                PN.IDCLIFOR,
                NES.NOME,
                NES.ENDERECO,
                NES.NUMERO,
                NES.BAIRRO,
                NES.FONE1,
                CAST(NES.OBSNOTA AS VARCHAR(200)),
                NES.DTEMISSAO,
                PR.NUMSEQUENCIA,
                PR.IDPLANILHA,
                PN.IDPLANILHA
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.QTDPRODUTO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(COALESCE(TMP.QTDPRODUTO,0)) > 0

		UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDPRODUTO,
                (ORCAMENTO.IDORCAMENTO) AS NUMNOTA,
                ('PRE') AS SERIENOTA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                PRODUTO_RETIRADO.QTDPRODUTO,
                CASE RETIRADA_PRODUTOS.FLAGCONFIRMADA WHEN 'T' THEN
                    'Entrega Confirmada'
                ELSE
                    'Carga'
                END AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                (ORCAMENTO.NOME) AS CLIENTE,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                CAST(ORCAMENTO.OBSERVACAO AS VARCHAR(200)) AS OBSNOTA,
                CAST(ORCAMENTO.DTMOVIMENTO AS DATE) AS DTEMISSAO,
                (ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA) AS IDPLANILHA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            FROM
                NOTA JOIN ORCAMENTO_PROD_NOTA ORC_PROD ON (ORC_PROD.IDPLANILHAVENDA = NOTA.IDPLANILHA AND ORC_PROD.IDEMPRESAVENDA =  NOTA.IDEMPRESA ),
                ORCAMENTO,
                ORCAMENTO_PRE_NOTA,
                PRODUTO_RETIRADO,
                RETIRADA_PRODUTOS,
                LOCAL_RETIRADA
            WHERE
                ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRADO.IDEMPRESA AND
                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA AND
                PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRADO.IDLOCALRETIRADA AND
                DATE(ORCAMENTO.DTMOVIMENTO) >= :ra_dtmovimento AND
                ORCAMENTO.IDEMPRESA = ORC_PROD.IDEMPRESAORCAMENTO AND
                ORCAMENTO.IDORCAMENTO = ORC_PROD.IDORCAMENTO AND
                NOTA.IDEMPRESA IN (:ra_idempresa) AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F'
            GROUP BY
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                PRODUTO_RETIRADO.IDPRODUTO,
                ORCAMENTO.IDORCAMENTO,
                'PRE',
                RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                ORCAMENTO.NOME,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                ORCAMENTO.OBSERVACAO,
                ORCAMENTO.DTMOVIMENTO,
                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA,
                PRODUTO_RETIRADO.NUMSEQUENCIA,
                PRODUTO_RETIRADO.QTDPRODUTO 
            HAVING
                SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0)) > 0
            ) AS TMP
		GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

		UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDPRODUTO,
                (ORCAMENTO.IDORCAMENTO) AS NUMNOTA,
                ('PRE') AS SERIENOTA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                PRODUTO_RETIRADO.QTDPRODUTO, 
                CASE RETIRADA_PRODUTOS.FLAGCONFIRMADA WHEN 'T' THEN
                    'Entrega Confirmada'
                ELSE
                    'Carga'
                END AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                (ORCAMENTO.NOME) AS CLIENTE,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                CAST(ORCAMENTO.OBSERVACAO AS VARCHAR(200)) AS OBSNOTA,
                CAST(ORCAMENTO.DTMOVIMENTO AS DATE) AS DTEMISSAO,
                (ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA) AS IDPLANILHA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            FROM
                ORCAMENTO,
                ORCAMENTO_PROD_NOTA,
                PRODUTO_RETIRADO,
                RETIRADA_PRODUTOS,
                LOCAL_RETIRADA
            WHERE
                ORCAMENTO.IDEMPRESA = ORCAMENTO_PROD_NOTA.IDEMPRESAORCAMENTO AND
                ORCAMENTO.IDORCAMENTO = ORCAMENTO_PROD_NOTA.IDORCAMENTO AND
                ORCAMENTO_PROD_NOTA.IDEMPRESAVENDA = PRODUTO_RETIRADO.IDEMPRESA AND
                ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                ORCAMENTO_PROD_NOTA.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                ORCAMENTO_PROD_NOTA.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                ORCAMENTO_PROD_NOTA.NUMSEQUENCIAVENDA = PRODUTO_RETIRADO.NUMSEQUENCIA AND
                PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA AND
                PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRADO.IDLOCALRETIRADA AND
                DATE(ORCAMENTO.DTMOVIMENTO) >= :ra_dtmovimento AND
                ORCAMENTO.IDEMPRESA IN (:ra_idempresa) AND
                ORCAMENTO.IDORCAMENTO = :ra_numnota AND
               'PDV' = :ra_serie
            GROUP BY
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                PRODUTO_RETIRADO.IDPRODUTO,
                ORCAMENTO.IDORCAMENTO,
                'PRE',
                RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                ORCAMENTO.NOME,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                ORCAMENTO.OBSERVACAO,
                ORCAMENTO.DTMOVIMENTO,
                ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA,
                PRODUTO_RETIRADO.NUMSEQUENCIA,
			  PRODUTO_RETIRADO.QTDPRODUTO	
            HAVING
                SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0)) > 0
            ) AS TMP	
		GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

        UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDPRODUTO,
                (ORCAMENTO.IDORCAMENTO) AS NUMNOTA,
                ('PRE') AS SERIENOTA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                SUM(PRODUTO_RETIRADO.QTDPRODUTO) AS QTDPRODUTO,
                CASE RETIRADA_PRODUTOS.FLAGCONFIRMADA WHEN 'T' THEN
                    'Entrega Confirmada'
                ELSE
                    'Carga'
                END AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                (ORCAMENTO.NOME) AS CLIENTE,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                CAST(ORCAMENTO.OBSERVACAO AS VARCHAR(200)) AS OBSNOTA,
                CAST(ORCAMENTO.DTMOVIMENTO AS DATE) AS DTEMISSAO,
                (ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA) AS IDPLANILHA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            FROM
                ORCAMENTO,
                ORCAMENTO_PRE_NOTA,
                PRODUTO_RETIRADO,
                RETIRADA_PRODUTOS,
                LOCAL_RETIRADA
            WHERE
                ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRADO.IDEMPRESA AND
                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA AND
                PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRADO.IDLOCALRETIRADA AND
                DATE(ORCAMENTO.DTMOVIMENTO) >= :ra_dtmovimento AND
                ORCAMENTO.IDEMPRESA IN (:ra_idempresa) AND
                ORCAMENTO.IDORCAMENTO = :ra_numnota AND
               'PDV' = :ra_serie
            GROUP BY
                ORCAMENTO.IDEMPRESA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                PRODUTO_RETIRADO.IDPRODUTO,
                ORCAMENTO.IDORCAMENTO,
                'PRE',
                RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                ORCAMENTO.IDCLIFOR,
                ORCAMENTO.NOME,
                ORCAMENTO.ENDERECO,
                ORCAMENTO.NUMERO,
                ORCAMENTO.BAIRRO,
                ORCAMENTO.FONE1,
                ORCAMENTO.OBSERVACAO,
                ORCAMENTO.DTMOVIMENTO,
                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            HAVING
                SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0)) > 0
            ) AS TMP
  GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0

        UNION ALL

        SELECT
            TMP.IDEMPRESA,
            SUM(TMP.QTDPRODUTO) AS QUANTIDADE,
            0 AS QTDSEPARAR,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        FROM
            (
            SELECT
                NOTA.IDEMPRESA,
                PRODUTO_RETIRADO.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                SUM(PRODUTO_RETIRADO.QTDPRODUTO) AS QTDPRODUTO,
                CASE RETIRADA_PRODUTOS.FLAGCONFIRMADA WHEN 'T' THEN
                    'Entrega Confirmada'
                ELSE
                    'Carga'
                END AS SITUACAO,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME AS CLIENTE,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)) AS OBSNOTA,
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            FROM
                NOTA,
                NOTAS_ENTRADA_SAIDA,
                PRODUTO_RETIRADO,
                RETIRADA_PRODUTOS,
                LOCAL_RETIRADA
            WHERE
                NOTA.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                NOTA.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                NOTA.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                NOTA.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA AND
                PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA AND
                LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRADO.IDLOCALRETIRADA AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                NOTA.IDEMPRESA IN (:ra_idempresa) AND
                NOTA.IDCAIXA = :ra_idcaixa AND
                NOTA.NUMNOTA = :ra_numnota AND
                NOTA.SERIENOTA = :ra_serie AND
                NOTA.FLAGNOTACANCEL = 'F' AND
                NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
            GROUP BY
                PRODUTO_RETIRADO.IDSUBPRODUTO,
                NOTA.IDEMPRESA,
                PRODUTO_RETIRADO.IDPRODUTO,
                NOTA.NUMNOTA,
                NOTA.SERIENOTA,
                RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                NOTA.IDCLIFOR,
                NOTAS_ENTRADA_SAIDA.NOME,
                NOTAS_ENTRADA_SAIDA.ENDERECO,
                NOTAS_ENTRADA_SAIDA.NUMERO,
                NOTAS_ENTRADA_SAIDA.BAIRRO,
                NOTAS_ENTRADA_SAIDA.FONE1,
                CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(200)),
                NOTAS_ENTRADA_SAIDA.DTEMISSAO,
                NOTA.IDPLANILHA,
                PRODUTO_RETIRADO.NUMSEQUENCIA
            HAVING
                SUM(COALESCE(PRODUTO_RETIRADO.QTDPRODUTO,0)) > 0
            ) AS TMP
        GROUP BY
            TMP.IDEMPRESA,
            TMP.NUMNOTA,
            TMP.SERIENOTA,
            TMP.IDPRODUTO,
            TMP.IDSUBPRODUTO,
            TMP.SITUACAO,
            TMP.DESCRLOCALRETIRADA,
            TMP.IDCLIFOR,
            TMP.CLIENTE,
            TMP.ENDERECO,
            TMP.NUMERO,
            TMP.BAIRRO,
            TMP.FONE1,
            TMP.OBSNOTA,
            TMP.DTEMISSAO,
            TMP.IDPLANILHA,
            TMP.NUMSEQUENCIA
        HAVING
            SUM(TMP.QTDPRODUTO) > 0
        ) AS SALDO
        LEFT OUTER JOIN
        ( SELECT
                NOTAS_DEVOLUCAO.IDEMPRESA,
                NOTAS_DEVOLUCAO.IDPLANILHADEVOLUCAO,
                NOTAS_DEVOLUCAO.NUMSEQUENCIAORIGEM,
                NOTAS_DEVOLUCAO.IDPRODUTO,
                NOTAS_DEVOLUCAO.IDSUBPRODUTO,
                SUM(QTDPRODUTO) AS QTDPRODUTO
            FROM
                NOTAS_DEVOLUCAO
                 JOIN  NOTA ON
                    NOTA.IDPLANILHA = NOTAS_DEVOLUCAO.IDPLANILHADEVOLUCAO
            GROUP BY
                NOTAS_DEVOLUCAO.IDEMPRESA,
                NOTAS_DEVOLUCAO.IDPLANILHADEVOLUCAO,
                NOTAS_DEVOLUCAO.NUMSEQUENCIAORIGEM,
                NOTAS_DEVOLUCAO.IDPRODUTO,
                NOTAS_DEVOLUCAO.IDSUBPRODUTO
        ) AS ND ON
        SALDO.IDEMPRESA = ND.IDEMPRESA AND
        SALDO.IDPLANILHA = ND.IDPLANILHADEVOLUCAO AND
        SALDO.NUMSEQUENCIA = ND.NUMSEQUENCIAORIGEM AND
        SALDO.IDPRODUTO = ND.IDPRODUTO AND
        SALDO.IDSUBPRODUTO = ND.IDSUBPRODUTO
GROUP BY
        SALDO.NUMNOTA,
        SALDO.SERIENOTA,
        SALDO.IDPRODUTO,
        SALDO.IDSUBPRODUTO,
        SALDO.SITUACAO,
        SALDO.DESCRLOCALRETIRADA,
        SALDO.IDCLIFOR,
        SALDO.CLIENTE,
        SALDO.ENDERECO,
        SALDO.NUMERO,
        SALDO.BAIRRO,
        SALDO.FONE1,
        SALDO.OBSNOTA,
        SALDO.DTEMISSAO,
        SALDO.IDPLANILHA,
        SALDO.QUANTIDADE,
        SALDO.IDEMPRESA,
        ND.QTDPRODUTO
) AS SALDO2,
    PRODUTO,
    PRODUTO_GRADE
WHERE
    PRODUTO.IDPRODUTO = PRODUTO_GRADE.IDPRODUTO AND
    PRODUTO_GRADE.IDPRODUTO = SALDO2.IDPRODUTO AND
    PRODUTO_GRADE.IDSUBPRODUTO = SALDO2.IDSUBPRODUTO AND
    SALDO2.QUANTIDADE > 0
GROUP BY
        SALDO2.NUMNOTA,
        SALDO2.SERIENOTA,
        SALDO2.IDSUBPRODUTO,
        PRODUTO.DESCRCOMPRODUTO||' '||PRODUTO_GRADE.SUBDESCRICAO,
        SALDO2.SITUACAO,
        SALDO2.DESCRLOCALRETIRADA,
        SALDO2.IDCLIFOR,
        SALDO2.CLIENTE,
        SALDO2.ENDERECO,
        SALDO2.NUMERO,
        SALDO2.BAIRRO,
        SALDO2.FONE1,
        SALDO2.OBSNOTA,
        SALDO2.DTEMISSAO,
        SALDO2.IDEMPRESA,
        SALDO2.IDPLANILHA,
        SALDO2.QTDDEVOLUCAO,
        SALDO2.QTDSEPARAR,
        SALDO2.QUANTIDADE,
        PRODUTO.EMBALAGEMSAIDA
