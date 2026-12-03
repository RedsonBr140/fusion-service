-- d_historico_nota_retirados_logistica_avancada (gerador_relatorios.pbd do CISSPoder), decifrado sem alteração;
-- os argumentos de retrieval (:ra_*) recolocados na ordem do .dwo.
-- Composto `d_historico_nota_logistica_avancada` = botão "Movimento de Entrega".
SELECT
          TMP.NUMNOTA,
          TMP.QTDRETIRAR,
          TMP.QTDRETIRADO,
          TMP.DTMOVIMENTORETIRADO,
          TMP.DTMOVIMENTORETIRAR,
          TMP.IDSUBPRODUTO,
          TMP.NOME,
          TMP.DESCRICAOPRODUTO,
          TMP.IDLOCALRETIRADA,
          TMP.DESCRLOCALRETIRADA,
          TMP.FABRICANTE,
          TMP.IDPLANILHA,
          TMP.FLAGCONFIRMADA,
          TMP.IDTRANSPORT ||' - ' || COALESCE((SELECT NOME FROM CLIENTE_FORNECEDOR AS TR WHERE TR.IDCLIFOR = TMP.IDTRANSPORT),'Não Informado') AS NOMETRANSPORTADOR,
          TMP.IDMOTORIST  ||' - ' || COALESCE((SELECT NOME FROM CLIENTE_FORNECEDOR AS MO WHERE MO.IDCLIFOR = TMP.IDMOTORIST),'Não Informado') AS NOMEMOTORISTA
FROM

          (SELECT
                 PRODUTO_RETIRAR.NUMNOTA,
                 PRODUTO_RETIRAR.QTDPRODUTO AS QTDRETIRAR,
                 PRODUTO_RETIRADO.QTDPRODUTO AS QTDRETIRADO,
                 PRODUTO_RETIRADO.DTMOVIMENTO AS DTMOVIMENTORETIRADO,
                 PRODUTO_RETIRAR.DTMOVIMENTO AS DTMOVIMENTORETIRAR,
                 PRODUTO_RETIRAR.IDSUBPRODUTO,
                 NOTAS_ENTRADA_SAIDA.NOME,
                 PRODUTOS_VIEW.DESCRICAOPRODUTO,
                 PRODUTO_RETIRADO.IDLOCALRETIRADA,
                 LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                 PRODUTOS_VIEW.FABRICANTE,
                 PRODUTO_RETIRADO.IDPLANILHA,
                 COALESCE(TMP1.FLAGCONFIRMADA ,'F') AS FLAGCONFIRMADA,
                COALESCE(TMP1.IDTRANSPORTADOR,0) AS IDTRANSPORT,
                  COALESCE(TMP1.IDMOTORISTA,0) AS IDMOTORIST
          FROM
 (SELECT DISTINCT
                        RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                        PRODUTO_RETIRADO.IDEMPRESA,
                        RETIRADA_PRODUTOS.IDPLANILHA,
                        RETIRADA_PRODUTOS.IDTRANSPORTADOR AS IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA AS IDMOTORISTA
 FROM
                        NOTAS,
                        NOTAS_ENTRADA_SAIDA,
                        ESTOQUE_ANALITICO,
                        PRODUTO_RETIRADO,
                        RETIRADA_PRODUTOS
 WHERE
                        NOTAS.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                        NOTAS.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                        NOTAS_ENTRADA_SAIDA.IDEMPRESA = ESTOQUE_ANALITICO.IDEMPRESA AND
                        NOTAS_ENTRADA_SAIDA.IDPLANILHA = ESTOQUE_ANALITICO.IDPLANILHA AND
                        ESTOQUE_ANALITICO.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                        ESTOQUE_ANALITICO.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                        ESTOQUE_ANALITICO.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                        ESTOQUE_ANALITICO.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                        PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA AND
                        PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA AND
                        NOTAS.IDEMPRESA in (:ra_idempresa) AND
                        NOTAS.SERIENOTA = :ra_serie AND
                        NOTAS.IDCAIXA = :ra_idcaixa AND
                        (CASE WHEN NOTAS.SERIENOTA = 'ECF'  THEN
                                          NOTAS.NUMCUPOMFISCAL
                        ELSE
                                          NOTAS.NUMNOTA
                        END) = :ra_numnota AND
                                          NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento )AS TMP1,
                        PRODUTO_RETIRADO,
                        NOTAS,
                        NOTAS_ENTRADA_SAIDA,
                        PRODUTO_RETIRAR,
                        PRODUTOS_VIEW,
                        LOCAL_RETIRADA
          WHERE
                     TMP1.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                     TMP1.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHA AND
                     PRODUTO_RETIRADO.IDEMPRESA = NOTAS.IDEMPRESA AND
                     PRODUTO_RETIRADO.IDPLANILHADOCORI = NOTAS.IDPLANILHA AND
                     NOTAS.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                     NOTAS.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
                     PRODUTO_RETIRAR.IDEMPRESA = PRODUTO_RETIRADO.IDEMPRESA AND
                     PRODUTO_RETIRAR.IDPLANILHA = PRODUTO_RETIRADO.IDPLANILHADOCORI AND
                     PRODUTO_RETIRAR.IDPRODUTO = PRODUTO_RETIRADO.IDPRODUTO AND
                     PRODUTO_RETIRAR.IDSUBPRODUTO = PRODUTO_RETIRADO.IDSUBPRODUTO AND
                     PRODUTO_RETIRAR.IDPRODUTO = PRODUTOS_VIEW.IDPRODUTO AND
                     PRODUTO_RETIRAR.IDSUBPRODUTO = PRODUTOS_VIEW.IDSUBPRODUTO AND
                     PRODUTO_RETIRADO.IDLOCALRETIRADA = LOCAL_RETIRADA.IDLOCALRETIRADA AND
                     PRODUTO_RETIRADO.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                     NOTAS.IDEMPRESA IN (:ra_idempresa) AND
                     (CASE WHEN NOTAS.SERIENOTA = 'ECF' THEN
                                            NOTAS.NUMCUPOMFISCAL
                     ELSE
                                            NOTAS.NUMNOTA
                     END) = :ra_numnota AND
                     NOTAS.SERIENOTA = :ra_serie AND
                     NOTAS.IDCAIXA = :ra_idcaixa AND
                     NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
                     NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000 AND
                     (PRODUTO_RETIRAR.QTDPRODUTO > 0) AND
                     (PRODUTO_RETIRADO.qtdproduto > 0 OR PRODUTO_RETIRADO.qtdproduto IS NULL)

          UNION ALL

                SELECT
                                NUMNOTA,
                                QTDRETIRAR,
                                QTDRETIRADO,
                                DTMOVIMENTORETIRADO,
                                DTMOVIMENTORETIRAR,
                                IDSUBPRODUTO,
                                NOME,
                                DESCRRESPRODUTO,
                                IDLOCALRETIRADA,
                                DESCRLOCALRETIRADA,
                                FABRICANTE,
                                IDPLANILHA,
                                FLAGCONFIRMADA,
                                COALESCE(IDTRANSPORTADOR,0)IDTRANSPORT,
                                COALESCE(IDMOTORISTA,0)IDMOTORIST
                        FROM (
                SELECT
                        PRODUTO_RETIRAR.NUMNOTA,
                        (PRODUTO_RETIRAR.QTDPRODUTO) AS QTDRETIRAR,
                        (PRODUTO_RETIRADO.QTDPRODUTO) AS QTDRETIRADO,
                        (PRODUTO_RETIRADO.DTMOVIMENTO) AS DTMOVIMENTORETIRADO,
                        (PRODUTO_RETIRAR.DTMOVIMENTO) AS DTMOVIMENTORETIRAR,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        COALESCE(RETIRADA_PRODUTOS.FLAGCONFIRMADA, 'F') AS FLAGCONFIRMADA,
                          RETIRADA_PRODUTOS.IDTRANSPORTADOR AS IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA AS IDMOTORISTA
                FROM NOTAS
                JOIN ORCAMENTO_PROD_NOTA ORC_PROD ON (
                                ORC_PROD.IDPLANILHAVENDA = NOTAS.IDPLANILHA
                                AND ORC_PROD.IDEMPRESAVENDA = NOTAS.IDEMPRESA
                                ),
                        ORCAMENTO_PRE_NOTA,
                        PRODUTO_RETIRAR
                        LEFT OUTER JOIN PRODUTO_RETIRADO ON (
                                (PRODUTO_RETIRADO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA)
                                AND (PRODUTO_RETIRADO.IDPLANILHADOCORI = PRODUTO_RETIRAR.IDPLANILHA)
                                AND (PRODUTO_RETIRADO.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA)
                                AND (PRODUTO_RETIRADO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                                AND (PRODUTO_RETIRADO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                                AND (PRODUTO_RETIRADO.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA)
                                ),
                        ORCAMENTO,
                        LOCAL_RETIRADA,
                        PRODUTO,
                        PRODUTO_GRADE,
                        RETIRADA_PRODUTOS
                WHERE (ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO = ORC_PROD.IDEMPRESAORCAMENTO)
                        AND (ORCAMENTO_PRE_NOTA.IDORCAMENTO = ORC_PROD.IDORCAMENTO)
                        AND (PRODUTO_RETIRAR.IDPLANILHA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA)
                        AND (PRODUTO_RETIRAR.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA)
                        AND (
                                PRODUTO_RETIRAR.QTDPRODUTO > 0
                                AND (
                                        PRODUTO_RETIRADO.qtdproduto > 0
                                        OR PRODUTO_RETIRADO.qtdproduto IS NULL
                                        )
                                )
                        AND (ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO)
                        AND (ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO)
                        AND (PRODUTO_RETIRADO.IDLOCALRETIRADA = LOCAL_RETIRADA.IDLOCALRETIRADA)
                        AND (PRODUTO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                        AND (PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA)
                        AND (PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA)
                        AND (PRODUTO_RETIRADO.DTMOVIMENTO >= DBA.DTINI(:ra_dtmovimento))
                        AND (PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA )
                        AND (PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA )
                        AND NOTAS.IDEMPRESA IN (:ra_idempresa) AND
                                 CASE WHEN NOTAS.SERIENOTA = 'ECF' THEN
                                                        NOTAS.NUMCUPOMFISCAL
                                 ELSE
                                                        NOTAS.NUMNOTA
                                 END = :ra_numnota AND
                                 NOTAS.SERIENOTA = :ra_serie AND
                                 NOTAS.IDCAIXA = :ra_idcaixa

                GROUP BY PRODUTO_RETIRAR.NUMNOTA,
                        PRODUTO_RETIRADO.QTDPRODUTO,
                        PRODUTO_RETIRAR.QTDPRODUTO,
                        PRODUTO_RETIRADO.DTMOVIMENTO,
                        PRODUTO_RETIRAR.DTMOVIMENTO,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                        RETIRADA_PRODUTOS.IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA
UNION ALL
                SELECT PRODUTO_RETIRAR.NUMNOTA,
                        (PRODUTO_RETIRAR.QTDPRODUTO) AS QTDRETIRAR,
                        (PRODUTO_RETIRADO.QTDPRODUTO) AS QTDRETIRADO,
                        (PRODUTO_RETIRADO.DTMOVIMENTO) AS DTMOVIMENTORETIRADO,
                        (PRODUTO_RETIRAR.DTMOVIMENTO) AS DTMOVIMENTORETIRAR,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        COALESCE(RETIRADA_PRODUTOS.FLAGCONFIRMADA, 'F') AS FLAGCONFIRMADA,
                          RETIRADA_PRODUTOS.IDTRANSPORTADOR AS IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA AS IDMOTORISTA
                FROM ORCAMENTO_PRE_NOTA,
                        PRODUTO_RETIRAR
                LEFT OUTER JOIN PRODUTO_RETIRADO ON (
                                (PRODUTO_RETIRADO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA)
                                AND (PRODUTO_RETIRADO.IDPLANILHADOCORI = PRODUTO_RETIRAR.IDPLANILHA)
                                AND (PRODUTO_RETIRADO.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA)
                                AND (PRODUTO_RETIRADO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                                AND (PRODUTO_RETIRADO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                                AND (PRODUTO_RETIRADO.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA)
                                ),
                        ORCAMENTO,
                        LOCAL_RETIRADA,
                        PRODUTO,
                        PRODUTO_GRADE,
                        RETIRADA_PRODUTOS
                WHERE (ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO = :ra_idempresa)
                        AND (ORCAMENTO_PRE_NOTA.IDORCAMENTO = :ra_numnota)
                        AND (PRODUTO_RETIRAR.IDPLANILHA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA)
                        AND (PRODUTO_RETIRAR.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA)
                        AND (
                                PRODUTO_RETIRAR.QTDPRODUTO > 0
                                AND (
                                        PRODUTO_RETIRADO.qtdproduto > 0
                                        OR PRODUTO_RETIRADO.qtdproduto IS NULL
                                        )
                                )
                        AND (ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO)
                        AND (ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO)
                        AND (PRODUTO_RETIRADO.IDLOCALRETIRADA = LOCAL_RETIRADA.IDLOCALRETIRADA)
                        AND (PRODUTO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                        AND (PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA)
                        AND (PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA)
                        AND (PRODUTO_RETIRADO.DTMOVIMENTO >= DBA.DTINI(:ra_dtmovimento))
                        AND 'PDV' = :ra_serie
                GROUP BY PRODUTO_RETIRAR.NUMNOTA,
                        PRODUTO_RETIRADO.QTDPRODUTO,
                        PRODUTO_RETIRAR.QTDPRODUTO,
                        PRODUTO_RETIRADO.DTMOVIMENTO,
                        PRODUTO_RETIRAR.DTMOVIMENTO,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                        RETIRADA_PRODUTOS.IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA

                UNION ALL

                SELECT PRODUTO_RETIRAR.NUMNOTA,
                        (PRODUTO_RETIRAR.QTDPRODUTO) AS QTDRETIRAR,
                        (PRODUTO_RETIRADO.QTDPRODUTO) AS QTDRETIRADO,
                        (PRODUTO_RETIRADO.DTMOVIMENTO) AS DTMOVIMENTORETIRADO,
                        (PRODUTO_RETIRAR.DTMOVIMENTO) AS DTMOVIMENTORETIRAR,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        COALESCE(RETIRADA_PRODUTOS.FLAGCONFIRMADA, 'F') AS FLAGCONFIRMADA,
                          RETIRADA_PRODUTOS.IDTRANSPORTADOR AS IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA AS IDMOTORISTA
                FROM ORCAMENTO_PROD_NOTA,
                        PRODUTO_RETIRAR
                LEFT OUTER JOIN PRODUTO_RETIRADO ON (
                                (PRODUTO_RETIRADO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA)
                                AND (PRODUTO_RETIRADO.IDPLANILHADOCORI = PRODUTO_RETIRAR.IDPLANILHA)
                                AND (PRODUTO_RETIRADO.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA)
                                AND (PRODUTO_RETIRADO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                                AND (PRODUTO_RETIRADO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                                AND (PRODUTO_RETIRADO.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIA)
                                ),
                        ORCAMENTO,
                        LOCAL_RETIRADA,
                        PRODUTO,
                        PRODUTO_GRADE,
                        RETIRADA_PRODUTOS
                WHERE (ORCAMENTO_PROD_NOTA.IDEMPRESAORCAMENTO = :ra_idempresa)
                        AND (ORCAMENTO_PROD_NOTA.IDORCAMENTO = :ra_numnota)
                        AND (PRODUTO_RETIRAR.IDPLANILHA = ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA)
                        AND (PRODUTO_RETIRAR.IDEMPRESA = ORCAMENTO_PROD_NOTA.IDEMPRESAVENDA)
                        AND (ORCAMENTO_PROD_NOTA.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (ORCAMENTO_PROD_NOTA.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                        AND (ORCAMENTO_PROD_NOTA.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM)
                        AND (
                                PRODUTO_RETIRAR.QTDPRODUTO > 0
                                AND (
                                        PRODUTO_RETIRADO.qtdproduto > 0
                                        OR PRODUTO_RETIRADO.qtdproduto IS NULL
                                        )
                                )
                        AND (ORCAMENTO.IDEMPRESA = ORCAMENTO_PROD_NOTA.IDEMPRESAORCAMENTO)
                        AND (ORCAMENTO.IDORCAMENTO = ORCAMENTO_PROD_NOTA.IDORCAMENTO)
                        AND (PRODUTO_RETIRADO.IDLOCALRETIRADA = LOCAL_RETIRADA.IDLOCALRETIRADA)
                        AND (PRODUTO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO)
                        AND (PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)
                        AND (PRODUTO_RETIRADO.IDPLANILHA = RETIRADA_PRODUTOS.IDPLANILHA)
                        AND (PRODUTO_RETIRADO.IDEMPRESABAIXAEST = RETIRADA_PRODUTOS.IDEMPRESA)
                        AND (PRODUTO_RETIRADO.DTMOVIMENTO >= DBA.DTINI(:ra_dtmovimento))
                        AND 'PDV' = :ra_serie
                GROUP BY PRODUTO_RETIRAR.NUMNOTA,
                        PRODUTO_RETIRAR.QTDPRODUTO,
                        PRODUTO_RETIRADO.QTDPRODUTO,
                        PRODUTO_RETIRADO.DTMOVIMENTO,
                        PRODUTO_RETIRAR.DTMOVIMENTO,
                        PRODUTO_RETIRAR.IDSUBPRODUTO,
                        ORCAMENTO.NOME,
                        PRODUTO_GRADE.DESCRRESPRODUTO,
                        PRODUTO_RETIRADO.IDLOCALRETIRADA,
                        LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                        PRODUTO.FABRICANTE,
                        PRODUTO_RETIRADO.IDPLANILHA,
                        RETIRADA_PRODUTOS.FLAGCONFIRMADA,
                        RETIRADA_PRODUTOS.IDTRANSPORTADOR,
                        RETIRADA_PRODUTOS.IDMOTORISTA
                ) AS PEDIDOVENDA

) as TMP
