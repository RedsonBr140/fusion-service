-- d_historico_nota_pendentes_logistica_avancada (gerador_relatorios.pbd do CISSPoder), decifrado sem alteração;
-- os argumentos de retrieval (:ra_*) recolocados na ordem do .dwo.
-- Composto `d_historico_nota_logistica_avancada` = botão "Movimento de Entrega".
SELECT DISTINCT
        IDEMPRESA,
        IDPLANILHA,
        IDPRODUTO,
        IDSUBPRODUTO,
        NUMSEQUENCIA,
        NUMNOTA,
        QTDPRODUTO,
        RETIRADO_QTDPRODUTO,
        DTMOVIMENTO,
        NOME,
        DESCRICAOPRODUTO,
        IDLOCALRETIRADA,
        DESCRLOCALRETIRADA,
        IDVENDEDOR,
        NOMEVENDEDOR,
        SERIENOTA,
        QTDDEVOLVIDO,
        FABRICANTE,
        IDLOTE
FROM
        (
        SELECT
                PRODUTO_RETIRAR.IDEMPRESA,
                PRODUTO_RETIRAR.IDPLANILHA,
                PRODUTO_RETIRAR.IDPRODUTO,
                PRODUTO_RETIRAR.IDSUBPRODUTO,
                PRODUTO_RETIRAR.NUMSEQUENCIA,
        PRODUTO_RETIRAR.NUMNOTA,
        PRODUTO_RETIRAR.QTDPRODUTO,
        COALESCE((SELECT SUM(PRODUTO_RETIRADO_TEST.QTDPRODUTO) FROM PRODUTO_RETIRADO AS PRODUTO_RETIRADO_TEST
                  WHERE PRODUTO_RETIRADO_TEST.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                        PRODUTO_RETIRADO_TEST.IDPLANILHADOCORI = PRODUTO_RETIRAR.IDPLANILHA AND
                        PRODUTO_RETIRADO_TEST.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                        PRODUTO_RETIRADO_TEST.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                        PRODUTO_RETIRADO_TEST.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA
                  ),0) AS RETIRADO_QTDPRODUTO,
        PRODUTO_RETIRAR.DTMOVIMENTO,
        NOTAS_ENTRADA_SAIDA.NOME,
        PRODUTOS_VIEW.DESCRICAOPRODUTO,
        PRODUTO_RETIRAR.IDLOCALRETIRADA,
        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
        COALESCE(ESTOQUE_ANALITICO.IDVENDEDOR,0) AS IDVENDEDOR,
        CASE WHEN ESTOQUE_ANALITICO.IDVENDEDOR IS NOT NULL THEN (SELECT CLIENTE_FORNECEDOR.NOME FROM CLIENTE_FORNECEDOR WHERE CLIENTE_FORNECEDOR.IDCLIFOR = ESTOQUE_ANALITICO.IDVENDEDOR)
             ELSE 'SEM VENDEDOR'
        END AS NOMEVENDEDOR,
        PRODUTO_RETIRAR.SERIENOTA,
        COALESCE((SELECT SUM(NOTAS_DEVOLUCAO.QTDPRODUTO) FROM NOTAS_DEVOLUCAO, NOTAS AS NOTAS_DEV WHERE NOTAS_DEVOLUCAO.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                                                                                                                                                                                                NOTAS_DEVOLUCAO.IDPLANILHADEVOLUCAO = PRODUTO_RETIRAR.IDPLANILHA AND
                                                                                                                                                                                                                NOTAS_DEVOLUCAO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                                                                                                                                                                                                                NOTAS_DEVOLUCAO.NUMSEQUENCIAORIGEM = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                                                                                                                                                                                                NOTAS_DEVOLUCAO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                                                                                                                                                                                                NOTAS_DEV.IDPLANILHA = NOTAS_DEVOLUCAO.IDPLANILHA AND
                                                                                                                                                                                                                NOTAS_DEV.IDEMPRESA = NOTAS_DEVOLUCAO.IDEMPRESA AND
                                                                                                                                                                                                                NOTAS_DEV.FLAGNOTACANCEL = 'F'),0) AS QTDDEVOLVIDO,
        PRODUTOS_VIEW.FABRICANTE,
        ESTOQUE_ANALITICO.IDLOTE
        FROM
                (PRODUTO_RETIRAR
                LEFT OUTER JOIN PRODUTO_RETIRADO ON PRODUTO_RETIRAR.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                                                                                        PRODUTO_RETIRAR.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                                                                                        PRODUTO_RETIRAR.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                                                                                        PRODUTO_RETIRAR.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                                                                                        PRODUTO_RETIRAR.NUMSEQUENCIA = PRODUTO_RETIRADO.NUMSEQUENCIA)
                JOIN ESTOQUE_ANALITICO ON (PRODUTO_RETIRAR.IDSUBPRODUTO = ESTOQUE_ANALITICO.IDSUBPRODUTO AND
                                                                        PRODUTO_RETIRAR.IDPRODUTO = ESTOQUE_ANALITICO.IDPRODUTO AND
                                                                        PRODUTO_RETIRAR.IDEMPRESA = ESTOQUE_ANALITICO.IDEMPRESA AND
                                                                        PRODUTO_RETIRAR.NUMSEQUENCIA = ESTOQUE_ANALITICO.NUMSEQUENCIA AND
                                                                        PRODUTO_RETIRAR.IDPLANILHA = ESTOQUE_ANALITICO.IDPLANILHA)
                JOIN PRODUTOS_VIEW ON (PRODUTO_RETIRAR.IDPRODUTO = PRODUTOS_VIEW.IDPRODUTO AND
                                                                PRODUTOS_VIEW.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                JOIN NOTAS_ENTRADA_SAIDA ON (PRODUTO_RETIRAR.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                                                                        PRODUTO_RETIRAR.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA )
                JOIN LOCAL_RETIRADA ON (LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA)
                JOIN NOTAS ON (NOTAS.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                                                NOTAS.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                                                NOTAS.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                                NOTAS.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA)
        WHERE
                NOTAS.IDEMPRESA IN(:ra_idempresa) AND
                NOTAS.SERIENOTA = :ra_serie AND
                CASE
                WHEN NOTAS.MODELO = '2D' THEN NOTAS.NUMCUPOMFISCAL
                ELSE NOTAS.NUMNOTA
                END = :ra_numnota AND
                NOTAS.IDCAIXA = :ra_idcaixa AND
                NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= (:ra_dtmovimento) AND
                NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000 AND
                (PRODUTO_RETIRAR.QTDPRODUTO > 0) AND
                (PRODUTO_RETIRADO.QTDPRODUTO > 0 OR PRODUTO_RETIRADO.QTDPRODUTO IS NULL)
        UNION
        SELECT
                ORCAMENTO.IDEMPRESA,
                (ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA) AS IDPLANILHA,
                ORCAMENTO_PROD.IDPRODUTO,
                ORCAMENTO_PROD.IDSUBPRODUTO,
                ORCAMENTO_PROD.NUMSEQUENCIA,
                (ORCAMENTO.IDORCAMENTO) AS NUMNOTA,
                PRODUTO_RETIRAR.QTDPRODUTO,
                COALESCE((SELECT SUM(PRODUTO_RETIRADO_TEST.QTDPRODUTO) FROM PRODUTO_RETIRADO AS PRODUTO_RETIRADO_TEST WHERE PRODUTO_RETIRADO_TEST.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                                                                                                                                                                                                                        PRODUTO_RETIRADO_TEST.IDPLANILHADOCORI = PRODUTO_RETIRAR.IDPLANILHA AND
                                                                                                                                                                                                                                        PRODUTO_RETIRADO_TEST.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                                                                                                                                                                                                                                        PRODUTO_RETIRADO_TEST.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                                                                                                                                                                                                                        PRODUTO_RETIRADO_TEST.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA),0) AS RETIRADO_QTDPRODUTO,
                CAST(ORCAMENTO.DTMOVIMENTO AS DATE) AS DTMOVIMENTO,
                ORCAMENTO.NOME,
                PRODUTOS_VIEW.DESCRICAOPRODUTO,
                ORCAMENTO_PROD.IDLOCALRETIRADA,
                (SELECT DESCRLOCALRETIRADA FROM LOCAL_RETIRADA WHERE IDLOCALRETIRADA = ORCAMENTO_PROD.IDLOCALRETIRADA) AS DESCRLOCALRETIRADA,
                ORCAMENTO_PROD.IDVENDEDOR,
                (SELECT NOME FROM CLIENTE_FORNECEDOR WHERE IDCLIFOR = ORCAMENTO_PROD.IDVENDEDOR) AS NOMEVENDEDOR,
                ('PRE') AS SERIENOTA,
                (0) AS QTDDEVOLVIDO,
                PRODUTOS_VIEW.FABRICANTE,
                ORCAMENTO_PROD.IDLOTE
        FROM
                ORCAMENTO
                JOIN ORCAMENTO_PROD ON (ORCAMENTO_PROD.IDEMPRESA = ORCAMENTO.IDEMPRESA AND
                                                                ORCAMENTO_PROD.IDORCAMENTO = ORCAMENTO.IDORCAMENTO)
                JOIN PRODUTO_RETIRAR ON (PRODUTO_RETIRAR.IDPRODUTO = ORCAMENTO_PROD.IDPRODUTO AND
                                                                PRODUTO_RETIRAR.IDSUBPRODUTO = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                                                PRODUTO_RETIRAR.IDEMPRESA = ORCAMENTO_PROD.IDEMPRESA AND
                                                                PRODUTO_RETIRAR.NUMSEQUENCIA = ORCAMENTO_PROD.NUMSEQUENCIA)
                JOIN ORCAMENTO_PRE_NOTA ON (PRODUTO_RETIRAR.IDPLANILHA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA AND
                                                                        ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = ORCAMENTO.IDEMPRESA AND
                                                                        ORCAMENTO_PRE_NOTA.IDORCAMENTO = ORCAMENTO.IDORCAMENTO)
                JOIN PRE_CARGA_PROD ON (PRE_CARGA_PROD.IDPRODUTO = ORCAMENTO_PROD.IDPRODUTO AND
                                                                PRE_CARGA_PROD.IDSUBPRODUTO = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                                                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = ORCAMENTO_PROD.NUMSEQUENCIA AND
                                                                PRE_CARGA_PROD.IDEMPRESAVENDA = ORCAMENTO_PROD.IDEMPRESA AND
                                                                PRE_CARGA_PROD.IDPLANILHAVENDA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA)
                LEFT OUTER JOIN PRODUTO_RETIRADO ON (PRODUTO_RETIRAR.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                                                                                        PRODUTO_RETIRAR.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                                                                                        PRODUTO_RETIRAR.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                                                                                        PRODUTO_RETIRAR.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                                                                                        PRODUTO_RETIRAR.NUMSEQUENCIA = PRODUTO_RETIRADO.NUMSEQUENCIA)
                JOIN PRODUTOS_VIEW ON (PRODUTOS_VIEW.IDPRODUTO = ORCAMENTO_PROD.IDPRODUTO AND
                                                                PRODUTOS_VIEW.IDSUBPRODUTO = ORCAMENTO_PROD.IDSUBPRODUTO)
        WHERE
                PRODUTO_RETIRAR.NUMNOTA = :ra_numnota AND
                ORCAMENTO.IDEMPRESA IN(:ra_idempresa) AND
                ORCAMENTO.IDORCAMENTO = :ra_numnota AND
                DATE(ORCAMENTO.DTMOVIMENTO) >= (:ra_dtmovimento) AND
                (PRODUTO_RETIRAR.QTDPRODUTO > 0) AND
                (PRODUTO_RETIRADO.QTDPRODUTO > 0 OR PRODUTO_RETIRADO.QTDPRODUTO IS NULL) AND
                'PDV' = :ra_serie
) AS TABELA
