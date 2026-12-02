SELECT
    CAST('F' AS CHAR(1)) AS FLAGSELECIONAR,
     CAST('Imagens\PNG\Edit.png' AS CHAR(30)) AS BOTAOOBS,
    FLAGPRODUTOPAGO,
    IDEMPRESA,
    DESCRICAO,
    IDCODBARPROD,
    IDSUBPRODUTO,
    IDPRODUTO,
    PESOBRUTO,
    PESOLIQUIDO,
    DESCRLOCALRETIRADA,
    IDLOCALRETIRADA,
    IDLOCALESTOQUE,
    CASE WHEN QTDSALDOENTREGAR > 0 THEN
            ABS(QTDSALDOENTREGAR) - QTDPRECARGA
    ELSE
            CAST( 0 AS DECIMAL(15,6) )
    END AS QTDSALDODISP,
    CASE WHEN QTDSALDOENTREGAR > 0 THEN
            ABS(QTDSALDOENTREGAR) - QTDPRECARGA
    ELSE
            CAST( 0 AS DECIMAL(15,6) )
    END AS QTDPRODUTO,
    IDPLANILHA,
    NUMSEQUENCIA,
    DTPREVENTREGA,
    DTMOVIMENTO,
    NUMNOTA,
    SERIENOTA,
    FOTO,
    SALDO,
    IDEMPRESABAIXAEST,
    OBSPRODUTO,
    IDLOTE,
    IDCLIFOR,
    REFERENCIA,
    FABRICANTE,
    FLAGLACRE,
    TIPOBAIXAMESTRE,
    TAMANHO/ 1000000 as Tamanho,
    :tipodoc AS TIPODOCUMENTO,
    IDSEPARAR,
    NUMSEQUENCIAORIGEM,
    IDLISTAPRESENTE,
    CAST('F' AS CHAR(1)) AS FLAGFILTRADO,
    QTDSALDOENTREGAR,
    QTDPRECARGA,
    QTDMANIFESTO,
    IDMANIFESTO,
    FLAGMANIFESTO,
    VALGRAMASAIDA,
    EMBALAGEMSAIDA,
    FLAGCALCULAVLRVENDAM3,
    ALTURA,
    LARGURA,
    COMPRIMENTO,
    IDROTEIRO,
    IDLOCALRETIRADAENTREGA,
    PROXIMOPONTORETIRADA,
    (SELECT
        LR.DESCRLOCALRETIRADA
    FROM
        DBA.LOCAL_RETIRADA LR
    WHERE
        LR.IDLOCALRETIRADA = PROXIMOPONTORETIRADA
    ) AS DESCRPROXIMOPONTORETIRADA,
    COALESCE(NUMCUPOMFISCAL,0) AS NUMCUPOMFISCAL ,
    NOME,
    ORDEMSEPARACAO,
    FLAGGERASEPARACAO,
    FLAGUTILIZAWMSFULLSOFT,
    WMS_PEDIDO_ID,
    IDVENDEDOR,
    NOMEVENDEDOR,
    CAST('' AS CHAR(1)) AS GERARREENTREGA,
    TIPOENTREGA,
    ENTREGAPROGRAMADA,
    NUMSEQUENCIAORIGEMML,
    CAST('T' AS CHAR(1)) AS SEPARACAO,
    CAST('T' AS CHAR(1)) AS FLAGPERMITEPRECARGASEMSEPARA,
     CAST(0 AS DECIMAL(12,3)) AS QTDANALISECREDIARIO,
     VALORUNITARIO,
    CAST('Imagens\PNG\Calculadora.png' AS CHAR(30)) AS BTNCALC,
    UTILIZASERVICOAGREGADO,
    CAST('Imagens\PNG\Edit.png' AS CHAR(30)) AS SERVICO,
    FLAGBLOQUEIAWMS,
    TIPOITEMCATEGORIA,
    coalesce(FLAGNOTAANTECIPADA,'F') as FLAGNOTAANTECIPADA,
    COALESCE(NOTAANTECIPADA,0) AS NOTAANTECIPADA,
     CAST(0 AS INTEGER) AS ORDEMLANCAMENTO,
    CASE WHEN COALESCE((SELECT COUNT(1) FROM DBA.ROTEIRO_ENTREGA_LOCAL WHERE IDROTEIRO = IDROTEIRO AND FLAGENTREGACLIENTE = 'T'), 0) > 0 THEN
         'T'
    ELSE
         'F'
    END AS FLAGENTREGACLIENTE,
    FLAGROTEIROIMPRESSO,
        cast(0 as integer) as idproximopontoretirada,
        cast(0 as integer) as idempresaproxpontoretirada,
        cast(0 as integer) as idempresaultimopontoretirada,
        DESCRMATERIAL,
   	CAST('' AS CHAR(1)) AS TIPOPEDIDOVENDA,
	CAST(0 AS INTEGER) AS IDORCAMENTOCONTROLE,
	CAST(0 AS INTEGER) AS ORDEMCARREGAMENTO,
	VALMULTIVENDAS,
	CAST (0 AS INTEGER) AS VALUNITBRUTO
FROM (
    SELECT
        TMP1.FLAGPRODUTOPAGO,
        TMP1.IDEMPRESA,
        TMP1.DESCRICAO,
        TMP1.IDCODBARPROD,
        TMP1.IDSUBPRODUTO,
        TMP1.IDPRODUTO,
        TMP1.PESOBRUTO,
        TMP1.PESOLIQUIDO,
        TMP1.DESCRLOCALRETIRADA,
        TMP1.IDLOCALRETIRADA,
        TMP1.IDLOCALESTOQUE,
        TMP1.IDPLANILHA,
        TMP1.NUMSEQUENCIA,
        TMP1.DTPREVENTREGA,
        TMP1.DTMOVIMENTO,
        TMP1.NUMNOTA,
        TMP1.SERIENOTA,
        TMP1.FOTO,
        TMP1.SALDO,
        TMP1.IDEMPRESABAIXAEST,
        TMP1.OBSPRODUTO,
        TMP1.IDLOTE,
        TMP1.IDCLIFOR,
        TMP1.REFERENCIA,
        TMP1.FABRICANTE,
        TMP1.FLAGLACRE,
        TMP1.TIPOBAIXAMESTRE,
        TMP1.TAMANHO,
        TMP1.IDSEPARAR,
        TMP1.NUMSEQUENCIAORIGEM,
        TMP1.IDLISTAPRESENTE,
        TMP1.QTDSALDOENTREGAR,
        TMP1.QTDPRECARGA,
        TMP1.QTDMANIFESTO,
        TMP1.IDMANIFESTO,
        TMP1.FLAGMANIFESTO,
        TMP1.VALGRAMASAIDA,
        TMP1.EMBALAGEMSAIDA,
        TMP1.FLAGCALCULAVLRVENDAM3,
        TMP1.ALTURA,
        TMP1.LARGURA,
        TMP1.COMPRIMENTO,
        (SELECT
                DBA.UF_PROXIMOLOCALRETIRADA(TMP1.IDROTEIRO, TMP1.IDLOCALRETIRADA)
            FROM
                DUMMY
        ) AS PROXIMOPONTORETIRADA,
        TMP1.NUMCUPOMFISCAL,
        TMP1.IDROTEIRO,
        TMP1.NOME,
        TMP1.ORDEMSEPARACAO,
        TMP1.FLAGGERASEPARACAO,
        TMP1.FLAGUTILIZAWMSFULLSOFT,
          TMP1.IDLOCALRETIRADAENTREGA,
        TMP1.WMS_PEDIDO_ID,
        TMP1.IDVENDEDOR,
        TMP1.NOMEVENDEDOR,
        TMP1.TIPOENTREGA,
        TMP1.ENTREGAPROGRAMADA,
        TMP1.NUMSEQUENCIAORIGEMML,
          TMP1.FLAGPERMITEPRECARGASEMSEPARA,
          TMP1.VALORUNITARIO,
          TMP1.UTILIZASERVICOAGREGADO,
          CASE WHEN (TMP1.QTDSALDO > 0 OR TMP1.QTDPRODUTOWMS > 0) AND TMP1.FLAGUTILIZAWMSFULLSOFT = 'T' THEN
                'T'
          ELSE
                'F'
          END AS FLAGBLOQUEIAWMS,
            TIPOITEMCATEGORIA,
          TMP1.FLAGNOTAANTECIPADA,
          TMP1.NOTAANTECIPADA,
                DESCRMATERIAL,
          TMP1.FLAGROTEIROIMPRESSO,
		 TMP1.VALMULTIVENDAS
    FROM (
            SELECT
                    PRODUTO_RETIRAR.FLAGPRODUTOPAGO,
                    PRODUTO_RETIRAR.IDEMPRESA,
                    PRODUTO.DESCRCOMPRODUTO||' '||COALESCE(PRODUTO_GRADE.SUBDESCRICAO,'') AS DESCRICAO,
                    PRODUTO_GRADE.IDCODBARPROD,
                    PRODUTO_GRADE.IDSUBPRODUTO,
                    PRODUTO_GRADE.IDPRODUTO,
                    PRODUTO_GRADE.PESOBRUTO,
                    PRODUTO_GRADE.PESOLIQUIDO,
                    LOCAL_RETIRADA.DESCRLOCALRETIRADA,
                    LOCAL_RETIRADA.IDLOCALRETIRADA,
                    LOCAL_RETIRADA.IDLOCALESTOQUE,
                    LOCAL_RETIRADA.FLAGPERMITEPRECARGASEMSEPARA,
                    PRODUTO_SEPARACAO_SALDO.SALDORETIRAR AS QTDSALDO,
                          PRODUTO_SEPARACAO_SALDO.QTDPRODUTOWMS,
                    PRODUTO_RETIRAR.IDPLANILHA,
                    PRODUTO_RETIRAR.NUMSEQUENCIA,
                    PRODUTO_RETIRAR.DTPREVENTREGA,
                    PRODUTO_RETIRAR.DTMOVIMENTO,
                    PRODUTO_RETIRAR.NUMNOTA,
                    (SELECT NUMCUPOMFISCAL
                        FROM NOTAS
                        WHERE   NOTAS.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                NOTAS.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA
                    )AS NUMCUPOMFISCAL,

                    (SELECT
                        ORCAMENTO_ROTEIRO_PROD.IDROTEIRO
                    FROM
                        ORCAMENTO_PROD,ORCAMENTO_ROTEIRO_PROD,ORCAMENTO_PRE_NOTA
                    WHERE
                        ORCAMENTO_ROTEIRO_PROD.IDEMPRESA        = PRODUTO_RETIRAR.IDEMPRESA          AND
                        ORCAMENTO_ROTEIRO_PROD.IDPRODUTO        = PRODUTO_RETIRAR.IDPRODUTO          AND
                        ORCAMENTO_ROTEIRO_PROD.IDSUBPRODUTO     = PRODUTO_RETIRAR.IDSUBPRODUTO       AND
                        ORCAMENTO_ROTEIRO_PROD.NUMSEQUENCIA     = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO      = ORCAMENTO_PROD.IDORCAMENTO         AND
                        ORCAMENTO_PROD.IDEMPRESA                = PRODUTO_RETIRAR.IDEMPRESA          AND
                        ORCAMENTO_PROD.IDPRODUTO                = PRODUTO_RETIRAR.IDPRODUTO          AND
                        ORCAMENTO_PROD.IDSUBPRODUTO             = PRODUTO_RETIRAR.IDSUBPRODUTO       AND
                        ORCAMENTO_PROD.NUMSEQUENCIA             = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        ORCAMENTO_PROD.IDORCAMENTO              = ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO AND
                        ORCAMENTO_PRE_NOTA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO         AND
                        ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA    = PRODUTO_RETIRAR.IDPLANILHA
                    ) AS IDROTEIRO,
                     PRODUTO_RETIRAR.SERIENOTA,
				  CAST('Imagens\PNG\desc_prod.png' as varchar(25)) AS FOTO,
             		  CAST('Imagens\PNG\Produto.png' as varchar(23)) AS SALDO,
                    PRODUTO_RETIRAR.IDEMPRESABAIXAEST,
                    CAST(SPACE(600) AS VARCHAR(600)) AS OBSPRODUTO,
                    PRODUTO_SEPARACAO_SALDO.IDLOTE,
                      CASE :tipodoc
                      WHEN 'O' THEN
                            (SELECT IDCLIFOR
                            FROM ORCAMENTO, ORCAMENTO_PRE_NOTA
                            WHERE
                                     ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                     ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                     ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                                 ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO)
                      ELSE
                            (SELECT IDCLIFOR
                            FROM NOTAS
                            WHERE  NOTAS.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                     NOTAS.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA )
                      END AS IDCLIFOR,
                  CASE :tipodoc
                  WHEN 'O' THEN
                        (SELECT ORCAMENTO.NOME
                        FROM ORCAMENTO, ORCAMENTO_PRE_NOTA
                        WHERE
                                 ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                 ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                 ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                            ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO)
                  WHEN 'C' THEN
                         (SELECT CLIENTE_FORNECEDOR.NOME
                             FROM CLIENTE_FORNECEDOR, NOTAS
                             WHERE NOTAS.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                     NOTAS.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA AND
                             CLIENTE_FORNECEDOR.IDCLIFOR = NOTAS.IDCLIFOR)

                  ELSE
                        (SELECT NOTAS_ENTRADA_SAIDA.NOME
                        FROM NOTAS_ENTRADA_SAIDA
                        WHERE  NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                 NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA )
                  END AS NOME,
                    PRODUTO_GRADE.REFERENCIA,
                    PRODUTO.FABRICANTE,
                    PRODUTO_GRADE.FLAGLACRE,
                    PRODUTO.TIPOBAIXAMESTRE,
                    CAST(ALTURA * LARGURA * COMPRIMENTO AS DECIMAL(15,6))  AS TAMANHO,
                    COALESCE((SELECT SUM(PRE_CARGA_PROD.QTDPRODUTO) FROM PRE_CARGA_PROD, PRE_CARGA WHERE
                    PRE_CARGA.IDPRECARGA > 0 AND
                    PRE_CARGA.IDPRECARGA = PRE_CARGA_PROD.IDPRECARGA AND
                    PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_RETIRAR.IDEMPRESA AND
                    PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_RETIRAR.IDPLANILHA AND
                    PRE_CARGA_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                    PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                    PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                    PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0) AS QTDPRECARGA,
                    PRODUTO_RETIRAR.IDSEPARAR,
                    PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM,
                    PRODUTO_RETIRAR.IDLISTAPRESENTE,
                                                  (SELECT
                                                                 ORCAMENTO_PROD.IDLOCALRETIRADAENTREGA
                                                        FROM
                                                                 ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                                                        WHERE
                                                                 ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                                                                 ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND
                                                                 ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                                                                 ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND
                                                                 ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                                                                 ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                                                                 ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                                                 ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                                                  ) AS IDLOCALRETIRADAENTREGA,
                                            CASE WHEN PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR = 0 THEN
                                                COALESCE(PRODUTO_SEPARACAO_SALDO.SALDORETIRAR,0)
                                            ELSE
                                                CASE WHEN SERIENOTA = 'PDV' THEN
                                                    COALESCE(PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR,0) + COALESCE(PRODUTO_SEPARACAO_SALDO.SALDORETIRAR,0)
                                                ELSE
                                                    COALESCE(  PRODUTO_SEPARACAO_SALDO.SALDORETIRAR,0)
                                                END
                                            END AS QTDSALDOENTREGAR,
                            COALESCE((SELECT
                           QTDPRODUTO
                     FROM
                            PRODUTO_RETIRAR_MANIFESTO
                     WHERE
                            PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                            PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                            PRODUTO_RETIRAR_MANIFESTO.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                            PRODUTO_RETIRAR_MANIFESTO.IDPRODUTO = PRODUTO_SEPARACAO_SALDO.IDPRODUTO AND
                            PRODUTO_RETIRAR_MANIFESTO.IDSUBPRODUTO = PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AND
                            PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA = PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA),0) AS QTDMANIFESTO,
                             COALESCE((SELECT
                                        PRODUTO_RETIRAR_MANIFESTO.IDMANIFESTO
                                   FROM
                                        PRODUTO_RETIRAR_MANIFESTO
                                    WHERE
                                        PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA =       PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                                        PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA =      PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                                        PRODUTO_RETIRAR_MANIFESTO.IDPRODUTO =       PRODUTO_SEPARACAO_SALDO.IDPRODUTO AND
                                        PRODUTO_RETIRAR_MANIFESTO.IDSUBPRODUTO =    PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AND
                                       PRODUTO_RETIRAR_MANIFESTO.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                                       PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA =    PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA),0) AS IDMANIFESTO,
                                            LOCAL_RETIRADA.FLAGMANIFESTO,
                                            PRODUTO.VALGRAMASAIDA,
                                            PRODUTO.EMBALAGEMSAIDA,
                                            PRODUTO.FLAGCALCULAVLRVENDAM3,
                                            ALTURA,
                                            LARGURA,
                                            COMPRIMENTO,
                                                        PRODUTO_SEPARACAO_SALDO.ORDEMSEPARACAO,
                                                        LOCAL_RETIRADA.FLAGGERASEPARACAO,
                                                        LOCAL_RETIRADA.FLAGUTILIZAWMSFULLSOFT,
                                                        WMS.TB_WMS_PEDIDOS.PEDIDO_ID AS WMS_PEDIDO_ID,
                    VENDEDOR.IDCLIFOR AS IDVENDEDOR,
                    VENDEDOR.NOME AS NOMEVENDEDOR,
                    (SELECT
                                ORCAMENTO_PROD.TIPOENTREGA
                    FROM
                                                                ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                    WHERE
                                                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                                                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND
                                                                ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                                                                ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND
                                                                ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                                                                ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                                                                ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                                                ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                    ) AS TIPOENTREGA,
                                                  CASE WHEN :tipodoc = 'O' AND
                                                                        EXISTS(SELECT
                                                                                1
                                                                        FROM
                                                                                ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                                                                        WHERE
                                                                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                                                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                                                                ORCAMENTO_PROD.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                                                                                ORCAMENTO_PROD.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                                                                ORCAMENTO_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                                                                                ORCAMENTO_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                                                                ORCAMENTO_PROD.NUMSEQUENCIA =  PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                                                                ORCAMENTO_PROD.FLAGENTREGAPROGRAMADA = 'T')
                                                                THEN
                                                                  'IMAGENS\000000405.GIF'
                                                                ELSE
                                                                  ''
                                                  END AS ENTREGAPROGRAMADA,
                                 (COALESCE((SELECT ORP.NUMSEQUENCIAORIGEM
                        FROM    ORCAMENTO_ROTEIRO_PROD ORP,
                                ORCAMENTO_PROD OP,
                                ORCAMENTO_PRE_NOTA
                        WHERE
                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                OP.IDEMPRESA            = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                                OP.IDORCAMENTO          = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                OP.IDPRODUTO            = PRODUTO_RETIRAR.IDPRODUTO AND
                                OP.IDSUBPRODUTO         = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                OP.NUMSEQUENCIA         = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                OP.IDEMPRESA            = ORP.IDEMPRESA AND
                                OP.IDORCAMENTO          = ORP.IDORCAMENTO AND
                                OP.IDPRODUTO            = ORP.IDPRODUTO AND
                                OP.IDSUBPRODUTO         = ORP.IDSUBPRODUTO AND
                                OP.NUMSEQUENCIA         = ORP.NUMSEQUENCIA ), PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM)
                        ) AS NUMSEQUENCIAORIGEMML,
                        CASE WHEN ( :tipodoc = 'O' ) THEN
                    (SELECT
                        CAST((ORCAMENTO_PROD.VALTOTLIQUIDO / ORCAMENTO_PROD.QTDPRODUTO) AS DECIMAL(14,6))
                    FROM
                           ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                    WHERE
                         ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                         ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND
                         ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                         ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND
                         ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                         ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                         ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                         ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                            FETCH FIRST 1 ROWS ONLY)
                    ELSE
                    CAST((EA.VALTOTLIQUIDO / EA.QTDPRODUTO) AS DECIMAL(14,6))
                  END AS VALORUNITARIO,
                CASE WHEN ( :tipodoc = 'O' ) THEN
                    (SELECT
                        MAX(SERV_AGREG_ITEM_ORC_PROD.IDSERVAGREGADOITEM)
                    FROM
                        SERV_AGREG_ITEM_ORC_PROD,
                        ORCAMENTO_PRE_NOTA
                    WHERE
                        ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                        ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                        SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                        SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                        SERV_AGREG_ITEM_ORC_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                        SERV_AGREG_ITEM_ORC_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                        SERV_AGREG_ITEM_ORC_PROD.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM)
                ELSE
                    ((SELECT
                            1 AS SERVICO
                        FROM
                            SERV_AGREG_ITEM_EST_ANA
                        WHERE
                            SERV_AGREG_ITEM_EST_ANA.IDEMPRESA = :empresa AND
                            SERV_AGREG_ITEM_EST_ANA.IDPLANILHA = :planilha AND
                            SERV_AGREG_ITEM_EST_ANA.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                            FETCH FIRST 1 ROWS ONLY)
                    UNION ALL
                        SELECT
                            1 AS SERVICO
                        FROM
                            SERV_AGREG_ITEM_ORC_PROD,
                            ORCAMENTO_PROD_NOTA
                        WHERE
                            ORCAMENTO_PROD_NOTA.IDEMPRESAVENDA = PRODUTO_RETIRAR.IDEMPRESA AND
                            ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA = PRODUTO_RETIRAR.IDPLANILHA AND
                            ORCAMENTO_PROD_NOTA.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                            SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_PROD_NOTA.IDORCAMENTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA = ORCAMENTO_PROD_NOTA.IDEMPRESAORCAMENTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDPRODUTO = ORCAMENTO_PROD_NOTA.IDPRODUTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDSUBPRODUTO = ORCAMENTO_PROD_NOTA.IDSUBPRODUTO AND
                            SERV_AGREG_ITEM_ORC_PROD.NUMSEQUENCIA = ORCAMENTO_PROD_NOTA.NUMSEQUENCIAVENDA
                            FETCH FIRST 1 ROWS ONLY)
                END AS UTILIZASERVICOAGREGADO,
                (SELECT NOTAS_ENTRADA_SAIDA.TIPOITEMCATEGORIA
                        FROM NOTAS_ENTRADA_SAIDA
                        WHERE  NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                 NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA ) AS TIPOITEMCATEGORIA,
            (SELECT
                                'T' AS FLAGNOTAANTECIPADA
                            FROM
                                ORCAMENTO_PROD_NOTA_ANTECIPADA, ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                            WHERE
                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND
                                ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                                ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND
                                ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                                ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                                ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM     AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDEMPRESAORCAMENTO   = ORCAMENTO_PROD.IDEMPRESA    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO  AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDPRODUTO            = ORCAMENTO_PROD.IDPRODUTO    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDSUBPRODUTO         = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.NUMSEQUENCIA         = ORCAMENTO_PROD.NUMSEQUENCIA
                    ) AS FLAGNOTAANTECIPADA,

                     (SELECT
                                IDPLANILHANOTA AS NOTAANTECIPADA
                            FROM
                                ORCAMENTO_PROD_NOTA_ANTECIPADA, ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                            WHERE
                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND

                                ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                                ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND

                                ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                                ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                                ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM     AND

                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDEMPRESAORCAMENTO   = ORCAMENTO_PROD.IDEMPRESA    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO  AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDPRODUTO            = ORCAMENTO_PROD.IDPRODUTO    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDSUBPRODUTO         = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.NUMSEQUENCIA         = ORCAMENTO_PROD.NUMSEQUENCIA
                         ) AS NOTAANTECIPADA,
                                        COALESCE(DESCRMATERIAL, '') AS DESCRMATERIAL,

                          CASE WHEN ( :tipodoc = 'O' ) THEN
                            (SELECT
                                ORCAMENTO_PROD.FLAGROTEIROIMPRESSO
                            FROM
                                   ORCAMENTO_PROD, ORCAMENTO_PRE_NOTA
                            WHERE
                                 ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA      = PRODUTO_RETIRAR.IDEMPRESA    AND
                                 ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA     = PRODUTO_RETIRAR.IDPLANILHA   AND
                                 ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO    = ORCAMENTO_PROD.IDEMPRESA     AND
                                 ORCAMENTO_PRE_NOTA.IDORCAMENTO           = ORCAMENTO_PROD.IDORCAMENTO   AND
                                 ORCAMENTO_PROD.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                                 ORCAMENTO_PROD.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                                 ORCAMENTO_PROD.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                 ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                                    FETCH FIRST 1 ROWS ONLY)
                          ELSE
                                'F'
                          END AS FLAGROTEIROIMPRESSO,
					   PRODUTO_GRADE.VALMULTIVENDAS
            FROM
                    PRODUTO_RETIRAR,
                    PRODUTO_GRADE
						  LEFT JOIN PRODUTO_MATERIAL AS PM ON
                                (PM.IDMATERIAL = PRODUTO_GRADE.IDMATERIAL),
                    LOCAL_RETIRADA,
                    PRODUTO,
                    PRODUTO_SEPARACAO_SALDO
						  LEFT OUTER JOIN WMS.TB_WMS_PEDIDOS ON (  WMS.TB_WMS_PEDIDOS.SAIDA_ID =
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDEMPRESA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDSEPARAR AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDPRODUTO AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.ORDEMSEPARACAO AS CHAR(20))))
                    LEFT JOIN ESTOQUE_ANALITICO EA ON
                        PRODUTO_SEPARACAO_SALDO.IDEMPRESA = EA.IDEMPRESA AND
                        PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA = EA.IDPLANILHA AND
                        PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA = EA.NUMSEQUENCIA
                    LEFT JOIN CLIENTE_FORNECEDOR VENDEDOR ON
                        EA.IDVENDEDOR = VENDEDOR.IDCLIFOR
            WHERE
                    ( PRODUTO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO ) AND
                    ( LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA ) AND
                ( PRODUTO_RETIRAR.IDEMPRESABAIXAEST = :empresa OR :empresa = -1) AND
                    ( PRODUTO_RETIRAR.IDPLANILHA = :planilha ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PRODUTO_RETIRAR.IDEMPRESABAIXAEST ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)  AND
                    ( PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PRODUTO_RETIRAR.IDSEPARAR)  AND
                    ( PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM) AND
                    ( (PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0 OR PRODUTO_SEPARACAO_SALDO.SALDOSEPARAR > 0 )AND PRODUTO_RETIRAR.QTDPRODUTO > 0 )) AS TMP1
) AS TMP
WHERE
   4=4 AND
    (FLAGPERMITEPRECARGASEMSEPARA = 'T' ) AND
   (QTDSALDOENTREGAR - QTDPRECARGA) > 0

UNION ALL

SELECT
    CAST('F' AS CHAR(1)) AS FLAGSELECIONAR,
    CAST('Imagens\PNG\Edit.png' AS CHAR(30)) AS BOTAOOBS,
    FLAGPRODUTOPAGO,
    IDEMPRESA,
    DESCRICAO,
    IDCODBARPROD,
    IDSUBPRODUTO,
    IDPRODUTO,
    PESOBRUTO,
    PESOLIQUIDO,
    DESCRLOCALRETIRADA,
    IDLOCALRETIRADA,
    IDLOCALESTOQUE,
    QTDSALDO - QTDPRECARGA AS QTDSALDODISP,
    QTDSALDO - QTDPRECARGA AS QTDPRODUTO,
    IDPLANILHA,
    NUMSEQUENCIA,
    DTPREVENTREGA,
    DTMOVIMENTO,
    NUMNOTA,
    SERIENOTA,
    FOTO,
    SALDO,
    IDEMPRESABAIXAEST,
    OBSPRODUTO,
    IDLOTE,
    IDCLIFOR,
    REFERENCIA,
    FABRICANTE,
    FLAGLACRE,
    TIPOBAIXAMESTRE,
    TAMANHO/ 1000000 as Tamanho,
    :tipodoc AS TIPODOCUMENTO,
    IDSEPARAR,
    NUMSEQUENCIAORIGEM,
    IDLISTAPRESENTE,
    CAST('F' AS CHAR(1)) AS FLAGFILTRADO,
    CAST(0 AS DECIMAL(12,3)) AS QTDSALDOENTREGAR,
    QTDPRECARGA,
    QTDMANIFESTO,
    IDMANIFESTO,
    FLAGMANIFESTO,
    VALGRAMASAIDA,
    EMBALAGEMSAIDA,
    FLAGCALCULAVLRVENDAM3,
    ALTURA,
    LARGURA,
    COMPRIMENTO,
    IDROTEIRO,
    IDLOCALRETIRADAENTREGA,
    PROXIMOPONTORETIRADA,
    (
    SELECT
        LR.DESCRLOCALRETIRADA
    FROM
        DBA.LOCAL_RETIRADA LR
    WHERE
        IDLOCALRETIRADA = PROXIMOPONTORETIRADA
    ) AS DESCRPROXIMOPONTORETIRADA,
    COALESCE(NUMCUPOMFISCAL,0) AS NUMCUPOMFISCAL,
    NOME,
    CAST(0 AS INTEGER) AS ORDEMSEPARACAO,
    FLAGGERASEPARACAO,
    FLAGUTILIZAWMSFULLSOFT,
    CAST(0 AS INTEGER) AS WMS_PEDIDO_ID,
    IDVENDEDOR,
    NOMEVENDEDOR,
    GERARREENTREGA,
    TIPOENTREGA,
    ENTREGAPROGRAMADA,
    NUMSEQUENCIAORIGEMML,
    CAST('F' AS CHAR(1)) AS SEPARACAO,
    FLAGPERMITEPRECARGASEMSEPARA,
     CAST(0 AS DECIMAL(12,3)) AS QTDANALISECREDIARIO,
     VALORUNITARIO,
    CAST('Imagens\PNG\Calculadora.png' AS CHAR(30)) AS BTNCALC,
    UTILIZASERVICOAGREGADO,
    CAST('Imagens\PNG\Edit.png' AS CHAR(30)) AS SERVICO,
    FLAGBLOQUEIAWMS,
    tipoitemcategoria,
    COALESCE(FLAGNOTAANTECIPADA,'F') AS FLAGNOTAANTECIPADA,
    COALESCE(NOTAANTECIPADA,0) AS NOTAANTECIPADA,
     CAST(0 AS INTEGER) AS ORDEMLANCAMENTO,
    CASE WHEN COALESCE((SELECT COUNT(1) FROM DBA.ROTEIRO_ENTREGA_LOCAL WHERE IDROTEIRO = IDROTEIRO AND FLAGENTREGACLIENTE = 'T'), 0) > 0 THEN
         'T'
    ELSE
         'F'
    END AS FLAGENTREGACLIENTE,
    flagroteiroimpresso,
        cast(0 as integer) as idproximopontoretirada,
        cast(0 as integer) as idempresaproxpontoretirada,
	cast(0 as integer) as idempresaultimopontoretirada,
        DESCRMATERIAL,
	CAST('' AS CHAR(1)) AS TIPOPEDIDOVENDA,
	cast(0 as integer) as IDORCAMENTOCONTROLE,
	CAST(0 AS INTEGER) AS ORDEMCARREGAMENTO,
	VALMULTIVENDAS,
	CAST (0 AS INTEGER) AS VALUNITBRUTO
FROM
    (
    SELECT
        TMP.FLAGPRODUTOPAGO,
        TMP.IDEMPRESA,
        TMP.DESCRICAO,
        TMP.IDCODBARPROD,
        TMP.IDSUBPRODUTO,
        TMP.IDPRODUTO,
        TMP.PESOBRUTO,
        TMP.PESOLIQUIDO,
        TMP.DESCRLOCALRETIRADA,
        TMP.IDLOCALRETIRADA,
        TMP.IDLOCALESTOQUE,
        TMP.IDPLANILHA,
        TMP.NUMSEQUENCIA,
        TMP.DTPREVENTREGA,
        TMP.DTMOVIMENTO,
        TMP.NUMNOTA,
        TMP.SERIENOTA,
        TMP.FOTO,
        TMP.SALDO,
        TMP.IDEMPRESABAIXAEST,
        TMP.OBSPRODUTO,
        TMP.IDLOTE,
        TMP.IDCLIFOR,
        TMP.REFERENCIA,
        TMP.FABRICANTE,
        TMP.FLAGLACRE,
        TMP.TIPOBAIXAMESTRE,
        CAST(TMP.ALTURA * TMP.LARGURA * TMP.COMPRIMENTO AS DECIMAL(20,6)) AS TAMANHO,
        TMP.IDSEPARAR,
        TMP.NUMSEQUENCIAORIGEM,
        TMP.IDLISTAPRESENTE,
        TMP.QTDMANIFESTO,
        TMP.IDMANIFESTO,
        TMP.FLAGMANIFESTO,
        TMP.VALGRAMASAIDA,
        TMP.EMBALAGEMSAIDA,
        TMP.FLAGCALCULAVLRVENDAM3,
        TMP.ALTURA,
        TMP.LARGURA,
        TMP.COMPRIMENTO,
        TMP.IDROTEIRO,
        TMP.IDLOCALRETIRADAENTREGA,
        UF_PROXIMOLOCALRETIRADA(TMP.IDROTEIRO, TMP.IDLOCALRETIRADA) AS PROXIMOPONTORETIRADA,
        TMP.NUMCUPOMFISCAL,
        TMP.NOME,
        TMP.FLAGGERASEPARACAO,
        TMP.FLAGUTILIZAWMSFULLSOFT,
        TMP.QTDSALDO,
        TMP.QTDPRECARGA,
        ( SELECT NOME FROM CLIENTE_FORNECEDOR WHERE IDCLIFOR = TMP.IDVENDEDOR ) NOMEVENDEDOR,
        TMP.IDVENDEDOR,
        TMP.GERARREENTREGA,
        TMP.TIPOENTREGA,
        TMP.ENTREGAPROGRAMADA,
        TMP.NUMSEQUENCIAORIGEMML,
        TMP.VALORUNITARIO,
        TMP.FLAGPERMITEPRECARGASEMSEPARA,
          TMP.UTILIZASERVICOAGREGADO,
          TMP.FLAGBLOQUEIAWMS,
          tmp.tipoitemcategoria,
          TMP.FLAGNOTAANTECIPADA,
          TMP.NOTAANTECIPADA,
          TMP.DESCRMATERIAL,
          TMP.FLAGROTEIROIMPRESSO,
		 TMP.VALMULTIVENDAS
    FROM
        (
        SELECT
            RETIRAR.FLAGPRODUTOPAGO,
            RETIRAR.IDEMPRESA,
            PRODUTO.DESCRCOMPRODUTO || ' ' || COALESCE(PRODUTO_GRADE.SUBDESCRICAO, '') AS DESCRICAO,
            PRODUTO_GRADE.IDCODBARPROD,
            PRODUTO_GRADE.IDSUBPRODUTO,
            PRODUTO_GRADE.IDPRODUTO,
            PRODUTO_GRADE.PESOBRUTO,
            PRODUTO_GRADE.PESOLIQUIDO,
            LOCAL_RETIRADA.DESCRLOCALRETIRADA,
            LOCAL_RETIRADA.IDLOCALRETIRADA,
            LOCAL_RETIRADA.IDLOCALESTOQUE,
            LOCAL_RETIRADA.FLAGPERMITEPRECARGASEMSEPARA,
            RETIRAR.QTDSALDO,
            RETIRAR.IDPLANILHA,
            RETIRAR.NUMSEQUENCIA,
            RETIRAR.DTPREVENTREGA,
            RETIRAR.DTMOVIMENTO,
            RETIRAR.NUMNOTA,
            NOTAS.NUMCUPOMFISCAL,
            RETIRAR.SERIENOTA,
            CAST('Imagens\PNG\desc_prod.png' as varchar(25)) AS FOTO,
            CAST('Imagens\PNG\Produto.png' as varchar(23)) AS SALDO,
		   RETIRAR.IDEMPRESABAIXAEST,
            CAST(SPACE(600) AS VARCHAR(600)) AS OBSPRODUTO,
            CASE WHEN :tipodoc = 'O' THEN
                ORCAMENTO_PROD.IDLOTE
            ELSE
                ESTOQUE_ANALITICO.IDLOTE
            END AS IDLOTE,
            CASE WHEN :tipodoc = 'O' THEN
                ORCAMENTO.IDCLIFOR
            ELSE
                NOTAS.IDCLIFOR
            END AS IDCLIFOR,
            CASE :tipodoc
                WHEN 'O' THEN
                    ORCAMENTO.NOME
                WHEN 'C' THEN
                    ( SELECT NOME FROM CLIENTE_FORNECEDOR WHERE IDCLIFOR = NOTAS.IDCLIFOR )
                ELSE
                    ( SELECT NOME FROM NOTAS_ENTRADA_SAIDA WHERE IDEMPRESA = RETIRAR.IDEMPRESA AND IDPLANILHA  = RETIRAR.IDPLANILHA )
            END AS NOME,
            PRODUTO_GRADE.REFERENCIA,
            PRODUTO.FABRICANTE,
            PRODUTO_GRADE.FLAGLACRE,
            PRODUTO.TIPOBAIXAMESTRE,
            RETIRAR.QTDPRECARGA,
            RETIRAR.IDSEPARAR,
            RETIRAR.NUMSEQUENCIAORIGEM,
            RETIRAR.IDLISTAPRESENTE,
            COALESCE(PRODUTO_RETIRAR_MANIFESTO.QTDPRODUTO,0) AS QTDMANIFESTO,
            COALESCE(PRODUTO_RETIRAR_MANIFESTO.IDMANIFESTO,0) AS IDMANIFESTO,
            LOCAL_RETIRADA.FLAGMANIFESTO,
            PRODUTO.VALGRAMASAIDA,
            PRODUTO.EMBALAGEMSAIDA,
            PRODUTO.FLAGCALCULAVLRVENDAM3,
            CASE
                WHEN (:tipodoc = 'O') AND ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ORCAMENTO_PROD.ALTURA * ORCAMENTO_PROD.LARGURA * ORCAMENTO_PROD.COMPRIMENTO > 0 ) THEN
                    ORCAMENTO_PROD.ALTURA
                ELSE
                    CASE
                        WHEN ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ESTOQUE_ANALITICO_MEDIDAS.ALTURA * ESTOQUE_ANALITICO_MEDIDAS.LARGURA * ESTOQUE_ANALITICO_MEDIDAS.COMPRIMENTO > 0 ) THEN
                            ESTOQUE_ANALITICO_MEDIDAS.ALTURA
                        ELSE
                            PRODUTO_GRADE.ALTURA
                    END
            END AS ALTURA,
            CASE
                WHEN (:tipodoc = 'O') AND ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ORCAMENTO_PROD.ALTURA * ORCAMENTO_PROD.LARGURA * ORCAMENTO_PROD.COMPRIMENTO > 0 ) THEN
                    ORCAMENTO_PROD.LARGURA
                ELSE
                    CASE
                        WHEN ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ESTOQUE_ANALITICO_MEDIDAS.ALTURA * ESTOQUE_ANALITICO_MEDIDAS.LARGURA * ESTOQUE_ANALITICO_MEDIDAS.COMPRIMENTO > 0 ) THEN
                            ESTOQUE_ANALITICO_MEDIDAS.LARGURA
                        ELSE
                            PRODUTO_GRADE.LARGURA
                    END
            END AS LARGURA,
            CASE
                WHEN (:tipodoc = 'O') AND ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ORCAMENTO_PROD.ALTURA * ORCAMENTO_PROD.LARGURA * ORCAMENTO_PROD.COMPRIMENTO > 0 ) THEN
                    ORCAMENTO_PROD.COMPRIMENTO
                ELSE
                    CASE
                        WHEN ( PRODUTO.FLAGCALCULAVLRVENDAM3 = 'T' ) AND (ESTOQUE_ANALITICO_MEDIDAS.ALTURA * ESTOQUE_ANALITICO_MEDIDAS.LARGURA * ESTOQUE_ANALITICO_MEDIDAS.COMPRIMENTO > 0 ) THEN
                            ESTOQUE_ANALITICO_MEDIDAS.COMPRIMENTO
                        ELSE
                            PRODUTO_GRADE.COMPRIMENTO
                    END
            END AS COMPRIMENTO,
            LOCAL_RETIRADA.FLAGGERASEPARACAO,
            LOCAL_RETIRADA.FLAGUTILIZAWMSFULLSOFT,
            (
            SELECT
                ORCAMENTO_ROTEIRO_PROD.IDROTEIRO
            FROM
                ORCAMENTO_PROD,
                ORCAMENTO_ROTEIRO_PROD,
                ORCAMENTO_PRE_NOTA
            WHERE
                ORCAMENTO_ROTEIRO_PROD.IDEMPRESA        = RETIRAR.IDEMPRESA                     AND
                ORCAMENTO_ROTEIRO_PROD.IDPRODUTO        = RETIRAR.IDPRODUTO                     AND
                ORCAMENTO_ROTEIRO_PROD.IDSUBPRODUTO     = RETIRAR.IDSUBPRODUTO                  AND
                ORCAMENTO_ROTEIRO_PROD.NUMSEQUENCIA     = RETIRAR.NUMSEQUENCIAORIGEM            AND
                ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO      = ORCAMENTO_PROD.IDORCAMENTO            AND
                ORCAMENTO_PROD.IDEMPRESA                = RETIRAR.IDEMPRESA                     AND
                ORCAMENTO_PROD.IDPRODUTO                = RETIRAR.IDPRODUTO                     AND
                ORCAMENTO_PROD.IDSUBPRODUTO             = RETIRAR.IDSUBPRODUTO                  AND
                ORCAMENTO_PROD.NUMSEQUENCIA             = RETIRAR.NUMSEQUENCIAORIGEM            AND
                ORCAMENTO_PROD.IDORCAMENTO              = ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO    AND
                ORCAMENTO_PRE_NOTA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO            AND
                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA    = RETIRAR.IDPLANILHA
            ) AS IDROTEIRO,
            ORCAMENTO_PROD.IDLOCALRETIRADAENTREGA,
            CASE WHEN ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA IS NOT NULL THEN
                ORCAMENTO_PROD.IDVENDEDOR
            ELSE
                ESTOQUE_ANALITICO.IDVENDEDOR
            END AS IDVENDEDOR,
            CASE WHEN EXISTS(   SELECT
                                    1
                                FROM
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO
                                WHERE
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.IDEMPRESA             = RETIRAR.IDEMPRESA     AND
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPLANILHADOCORI      = RETIRAR.IDPLANILHA    AND
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPRODUTO             = RETIRAR.IDPRODUTO     AND
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.IDSUBPRODUTO          = RETIRAR.IDSUBPRODUTO  AND
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.NUMSEQUENCIADOC       = RETIRAR.NUMSEQUENCIA  AND
                                    DEVOLUCAO_LOGISTICA_MOVIMENTO.FLAGGERARREENTREGA    = 'T') THEN
                                        'REENTREGA'
                                        WHEN EXISTS(    SELECT
                                                                                          1
                                                                                FROM
                                                                                          CANCELAMENTO_LOGISTICA_MOVIMENTO CLM
                                                                                                         INNER JOIN HISTORICO_LOGISTICA_MOVIMENTO HLM ON (HLM.ORIGEMMOVIMENTO = 'CANNFS' AND
                                                                                                                                                                                                                                          HLM.IDDOCUMENTO = CLM.IDPLANILHA AND
                                                                                                                                                                                                                                          HLM.IDEMPRESA = CLM.IDEMPRESA AND
                                                                                                                                                                                                                                          HLM.IDMOVLOGISTICA = CLM.IDMOVLOGISTICA AND
                                                                                                                                                                                                                                          HLM.IDPRODUTO = RETIRAR.IDPRODUTO AND
                                                                                                                                                                                                                                          HLM.IDSUBPRODUTO = RETIRAR.IDSUBPRODUTO AND
                                                                                                                                                                                                                                          HLM.NUMSEQUENCIAPROD = RETIRAR.NUMSEQUENCIA)
                                                                                WHERE
                                                                                          CLM.IDORCAMENTO = ORCAMENTO_PROD.IDORCAMENTO AND
                                                                                          CLM.IDEMPRESAORCAMENTO = ORCAMENTO_PROD.IDEMPRESA) THEN
                                        'REENTREGA'
            ELSE
                'ENTREGA'
            END AS GERARREENTREGA,
            CASE WHEN :tipodoc = 'O' THEN
                ORCAMENTO_PROD.TIPOENTREGA
            ELSE
                ''
            END AS TIPOENTREGA,
            CASE WHEN :tipodoc = 'O' AND ORCAMENTO_PROD.FLAGENTREGAPROGRAMADA = 'T' THEN
                'IMAGENS\000000405.GIF'
            ELSE
                ''
            END AS ENTREGAPROGRAMADA,
            NUMSEQUENCIAORIGEMML,
            CASE WHEN :tipodoc = 'O' THEN
                    CAST((ORCAMENTO_PROD.VALTOTLIQUIDO / ORCAMENTO_PROD.QTDPRODUTO) AS DECIMAL(14,6))
            ELSE
                    CAST((ESTOQUE_ANALITICO.VALTOTLIQUIDO / ESTOQUE_ANALITICO.QTDPRODUTO) AS DECIMAL(14,6))
            END AS VALORUNITARIO,
            RETIRAR.UTILIZASERVICOAGREGADO,

                (SELECT
                    CASE WHEN (PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0 OR PRODUTO_SEPARACAO_SALDO.QTDPRODUTOWMS > 0) AND LOCAL_RETIRADA.FLAGUTILIZAWMSFULLSOFT = 'T' THEN
                            'T'
                    ELSE
                            'F'
                    END AS FLAGBLOQUEIAWMS
            FROM
                PRODUTO_SEPARACAO_SALDO
            WHERE
                     PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = RETIRAR.IDEMPRESABAIXAEST AND
                     PRODUTO_SEPARACAO_SALDO.IDPRODUTO = RETIRAR.IDPRODUTO AND
                     PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = RETIRAR.IDSUBPRODUTO AND
                     PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = RETIRAR.IDLOCALRETIRADA AND
                     PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  RETIRAR.IDSEPARAR AND
                     PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  RETIRAR.NUMSEQUENCIAORIGEM) AS FLAGBLOQUEIAWMS,
                TIPOITEMCATEGORIA,

                    (SELECT
                            'T' AS FLAGNOTAANTECIPADA
                            FROM
                                ORCAMENTO_PROD_NOTA_ANTECIPADA
                            WHERE
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDEMPRESAORCAMENTO   = ORCAMENTO_PROD.IDEMPRESA AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDPRODUTO            = ORCAMENTO_PROD.IDPRODUTO    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDSUBPRODUTO         = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.NUMSEQUENCIA         = ORCAMENTO_PROD.NUMSEQUENCIA) AS FLAGNOTAANTECIPADA,
                    (SELECT
                                IDPLANILHANOTA AS NOTAANTECIPADA
                            FROM
                                ORCAMENTO_PROD_NOTA_ANTECIPADA
                            WHERE
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDEMPRESAORCAMENTO   = ORCAMENTO_PROD.IDEMPRESA AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDPRODUTO            = ORCAMENTO_PROD.IDPRODUTO    AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.IDSUBPRODUTO         = ORCAMENTO_PROD.IDSUBPRODUTO AND
                                ORCAMENTO_PROD_NOTA_ANTECIPADA.NUMSEQUENCIA         = ORCAMENTO_PROD.NUMSEQUENCIA
                         ) AS NOTAANTECIPADA,
                DESCRMATERIAL,
                CASE WHEN :tipodoc = 'O' THEN
                    ORCAMENTO_PROD.FLAGROTEIROIMPRESSO
            ELSE
                    'F'
            END AS FLAGROTEIROIMPRESSO,
		   PRODUTO_GRADE.VALMULTIVENDAS
        FROM
            (
            SELECT
                PRODUTOSALDO.IDEMPRESA,
                PRODUTOSALDO.IDEMPRESABAIXAEST,
                PRODUTOSALDO.IDPLANILHA,
                PRODUTOSALDO.NUMSEQUENCIA,
                PRODUTOSALDO.NUMSEQUENCIAORIGEM,
                PRODUTOSALDO.IDPRODUTO,
                PRODUTOSALDO.IDSUBPRODUTO,
                PRODUTOSALDO.QTDPRODUTO,
                PRODUTOSALDO.FLAGPRODUTOPAGO,
                PRODUTOSALDO.IDLOCALRETIRADA,
                PRODUTOSALDO.DTPREVENTREGA,
                PRODUTOSALDO.DTMOVIMENTO,
                PRODUTOSALDO.NUMNOTA,
                PRODUTOSALDO.SERIENOTA,
                PRODUTOSALDO.IDSEPARAR,
                PRODUTOSALDO.IDLISTAPRESENTE,
                PRODUTOSALDO.QTDSALDO,
                COALESCE((PCARGA.QTDPRECARGA),0) AS QTDPRECARGA,
                NUMSEQUENCIAORIGEMML,
                UTILIZASERVICOAGREGADO,
                TIPOITEMCATEGORIA
            FROM
                (
                SELECT
                    PRODUTO_RETIRAR.IDEMPRESA,
                    PRODUTO_RETIRAR.IDEMPRESABAIXAEST,
                    PRODUTO_RETIRAR.IDPLANILHA,
                    PRODUTO_RETIRAR.NUMSEQUENCIA,
                    PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM,
                    PRODUTO_RETIRAR.IDPRODUTO,
                    PRODUTO_RETIRAR.IDSUBPRODUTO,
                    PRODUTO_RETIRAR.QTDPRODUTO,
                    PRODUTO_RETIRAR.FLAGPRODUTOPAGO,
                    PRODUTO_RETIRAR.IDLOCALRETIRADA,
                    PRODUTO_RETIRAR.DTPREVENTREGA,
                    PRODUTO_RETIRAR.DTMOVIMENTO,
                    PRODUTO_RETIRAR.NUMNOTA,
                    PRODUTO_RETIRAR.SERIENOTA,
                    PRODUTO_RETIRAR.IDSEPARAR,
                    CASE
                        WHEN (:tipodoc = 'O') THEN
                           (SELECT OP.IDLISTAPRESENTE
                           FROM    ORCAMENTO_PROD OP,
                                 ORCAMENTO_PRE_NOTA
                           WHERE
                                 ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                 ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                 OP.IDEMPRESA            = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                                 OP.IDORCAMENTO          = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                 OP.IDPRODUTO            = PRODUTO_RETIRAR.IDPRODUTO AND
                                 OP.IDSUBPRODUTO         = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                 OP.NUMSEQUENCIA         = PRODUTO_RETIRAR.NUMSEQUENCIA)
                        ELSE
                           PRODUTO_RETIRAR.IDLISTAPRESENTE
                    END AS IDLISTAPRESENTE,
                    PRODUTO_RETIRAR.QTDPRODUTO
                    -
                    COALESCE((
                        SELECT
                            SUM(PRODUTO_RETIRADO.QTDPRODUTO)
                        FROM
                            DBA.PRODUTO_RETIRADO
                        WHERE
                            PRODUTO_RETIRADO.IDEMPRESA          = PRODUTO_RETIRAR.IDEMPRESA     AND
                            PRODUTO_RETIRADO.IDPLANILHADOCORI   = PRODUTO_RETIRAR.IDPLANILHA    AND
                            PRODUTO_RETIRADO.IDPRODUTO          = PRODUTO_RETIRAR.IDPRODUTO     AND
                            PRODUTO_RETIRADO.IDSUBPRODUTO       = PRODUTO_RETIRAR.IDSUBPRODUTO  AND
                            PRODUTO_RETIRADO.NUMSEQUENCIA       = PRODUTO_RETIRAR.NUMSEQUENCIA  AND
                            PRODUTO_RETIRADO.IDLOCALRETIRADA    = PRODUTO_RETIRAR.IDLOCALRETIRADA
                    ),0) AS QTDSALDO,
                    (COALESCE((SELECT ORP.NUMSEQUENCIAORIGEM
                        FROM ORCAMENTO_ROTEIRO_PROD ORP,
                                ORCAMENTO_PROD OP,
                                ORCAMENTO_PRE_NOTA
                        WHERE
                                ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                                ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                                OP.IDEMPRESA            = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                                OP.IDORCAMENTO          = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                                OP.IDPRODUTO            = PRODUTO_RETIRAR.IDPRODUTO AND
                                OP.IDSUBPRODUTO         = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                OP.NUMSEQUENCIA         = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                OP.IDEMPRESA            = ORP.IDEMPRESA AND
                                OP.IDORCAMENTO          = ORP.IDORCAMENTO AND
                                OP.IDPRODUTO            = ORP.IDPRODUTO AND
                                OP.IDSUBPRODUTO         = ORP.IDSUBPRODUTO AND
                                OP.NUMSEQUENCIA         = ORP.NUMSEQUENCIA ), PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM)
                        ) AS NUMSEQUENCIAORIGEMML,
                    CASE WHEN ( :tipodoc = 'O' ) THEN
                        (SELECT
                            MAX(SERV_AGREG_ITEM_ORC_PROD.IDSERVAGREGADOITEM)
                        FROM
                            SERV_AGREG_ITEM_ORC_PROD,
                            ORCAMENTO_PRE_NOTA
                        WHERE
                            ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_RETIRAR.IDEMPRESA AND
                            ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_RETIRAR.IDPLANILHA AND
                            SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA= ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                            SERV_AGREG_ITEM_ORC_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                            SERV_AGREG_ITEM_ORC_PROD.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                            FETCH FIRST 1 ROWS ONLY)
                    ELSE
                        ((SELECT
                            1 AS SERVICO
                        FROM
                            SERV_AGREG_ITEM_EST_ANA
                        WHERE
                            SERV_AGREG_ITEM_EST_ANA.IDEMPRESA = :empresa AND
                            SERV_AGREG_ITEM_EST_ANA.IDPLANILHA = :planilha AND
                            SERV_AGREG_ITEM_EST_ANA.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM FETCH FIRST 1 ROWS ONLY)
                        UNION ALL
                            SELECT
                                1 AS SERVICO
                            FROM
                                SERV_AGREG_ITEM_ORC_PROD,
                                ORCAMENTO_PROD_NOTA
                            WHERE
                                ORCAMENTO_PROD_NOTA.IDEMPRESAVENDA = PRODUTO_RETIRAR.IDEMPRESA AND
                                ORCAMENTO_PROD_NOTA.IDPLANILHAVENDA = PRODUTO_RETIRAR.IDPLANILHA AND
                                ORCAMENTO_PROD_NOTA.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_PROD_NOTA.IDORCAMENTO AND
                                SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA = ORCAMENTO_PROD_NOTA.IDEMPRESAORCAMENTO AND
                                SERV_AGREG_ITEM_ORC_PROD.IDPRODUTO = ORCAMENTO_PROD_NOTA.IDPRODUTO AND
                                SERV_AGREG_ITEM_ORC_PROD.IDSUBPRODUTO = ORCAMENTO_PROD_NOTA.IDSUBPRODUTO AND
                                SERV_AGREG_ITEM_ORC_PROD.NUMSEQUENCIA = ORCAMENTO_PROD_NOTA.NUMSEQUENCIAVENDA
                                FETCH FIRST 1 ROWS ONLY)
                        END AS UTILIZASERVICOAGREGADO,
                    CASE WHEN :tipodoc = 'O' THEN
                           'P1'
                        ELSE
                            (SELECT NOTAS_ENTRADA_SAIDA.TIPOITEMCATEGORIA
                                FROM NOTAS_ENTRADA_SAIDA
                                WHERE  NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                        NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA )
                        END AS TIPOITEMCATEGORIA
                FROM
                    PRODUTO_RETIRAR
                WHERE
                    ( PRODUTO_RETIRAR.IDEMPRESABAIXAEST = :empresa  OR :empresa = -1)   AND
                    ( PRODUTO_RETIRAR.IDPLANILHA IN (:planilha) )   AND
                    PRODUTO_RETIRAR.QTDPRODUTO
                    -
                    COALESCE((
                        SELECT
                            SUM(PRODUTO_RETIRADO.QTDPRODUTO)
                        FROM
                            DBA.PRODUTO_RETIRADO
                        WHERE
                            PRODUTO_RETIRADO.IDEMPRESA          = PRODUTO_RETIRAR.IDEMPRESA     AND
                            PRODUTO_RETIRADO.IDPLANILHADOCORI   = PRODUTO_RETIRAR.IDPLANILHA    AND
                            PRODUTO_RETIRADO.IDPRODUTO          = PRODUTO_RETIRAR.IDPRODUTO     AND
                            PRODUTO_RETIRADO.IDSUBPRODUTO       = PRODUTO_RETIRAR.IDSUBPRODUTO  AND
                            PRODUTO_RETIRADO.NUMSEQUENCIA       = PRODUTO_RETIRAR.NUMSEQUENCIA  AND
                            PRODUTO_RETIRADO.IDLOCALRETIRADA    = PRODUTO_RETIRAR.IDLOCALRETIRADA
                    ),0)  > 0
                ) AS PRODUTOSALDO LEFT OUTER JOIN (
                    SELECT
                        PRE_CARGA_PROD.IDEMPRESAVENDA,
                        PRE_CARGA_PROD.IDPLANILHAVENDA,
                        PRE_CARGA_PROD.IDPRODUTO,
                        PRE_CARGA_PROD.IDSUBPRODUTO,
                        PRE_CARGA_PROD.NUMSEQUENCIAVENDA,
                        SUM(PRE_CARGA_PROD.QTDPRODUTO) AS QTDPRECARGA
                    FROM
                        PRE_CARGA_PROD
                    WHERE
                        PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL AND
                        (PRE_CARGA_PROD.IDPLANILHAVENDA IN (:planilha) )
                    GROUP BY
                        PRE_CARGA_PROD.IDEMPRESAVENDA,
                        PRE_CARGA_PROD.IDPLANILHAVENDA,
                        PRE_CARGA_PROD.IDPRODUTO,
                        PRE_CARGA_PROD.IDSUBPRODUTO,
                        PRE_CARGA_PROD.NUMSEQUENCIAVENDA
                ) AS PCARGA ON
                    (PCARGA.IDEMPRESAVENDA      = PRODUTOSALDO.IDEMPRESA    AND
                     PCARGA.IDPLANILHAVENDA     = PRODUTOSALDO.IDPLANILHA   AND
                     PCARGA.IDPRODUTO           = PRODUTOSALDO.IDPRODUTO    AND
                     PCARGA.IDSUBPRODUTO        = PRODUTOSALDO.IDSUBPRODUTO AND
                     PCARGA.NUMSEQUENCIAVENDA   = PRODUTOSALDO.NUMSEQUENCIA)
            WHERE
                PRODUTOSALDO.QTDSALDO > 0 AND (PRODUTOSALDO.QTDSALDO - COALESCE((PCARGA.QTDPRECARGA),0)) > 0
            ) AS RETIRAR LEFT OUTER JOIN PRODUTO_RETIRAR_MANIFESTO ON (
                PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA       =  RETIRAR.IDEMPRESA          AND
                PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA      =  RETIRAR.IDPLANILHA         AND
                PRODUTO_RETIRAR_MANIFESTO.IDPRODUTO       =  RETIRAR.IDPRODUTO          AND
                PRODUTO_RETIRAR_MANIFESTO.IDSUBPRODUTO    =  RETIRAR.IDSUBPRODUTO       AND
                PRODUTO_RETIRAR_MANIFESTO.IDLOCALRETIRADA =  RETIRAR.IDLOCALRETIRADA    AND
                PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA    =  RETIRAR.NUMSEQUENCIA)
            JOIN PRODUTO ON
                (PRODUTO.IDPRODUTO = RETIRAR.IDPRODUTO)
            JOIN PRODUTO_GRADE ON
                (PRODUTO_GRADE.IDPRODUTO    = RETIRAR.IDPRODUTO AND
                 PRODUTO_GRADE.IDSUBPRODUTO = RETIRAR.IDSUBPRODUTO)
            LEFT OUTER JOIN ORCAMENTO_PRE_NOTA ON
                (ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA    = RETIRAR.IDEMPRESA AND
                 ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA   = RETIRAR.IDPLANILHA)
            LEFT OUTER JOIN ORCAMENTO ON
                (ORCAMENTO.IDEMPRESA    = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                 ORCAMENTO.IDORCAMENTO  = ORCAMENTO_PRE_NOTA.IDORCAMENTO)
            LEFT OUTER JOIN ORCAMENTO_PROD ON
                (ORCAMENTO_PROD.IDEMPRESA       = ORCAMENTO.IDEMPRESA   AND
                 ORCAMENTO_PROD.IDORCAMENTO     = ORCAMENTO.IDORCAMENTO AND
                 ORCAMENTO_PROD.IDPRODUTO       = RETIRAR.IDPRODUTO     AND
                 ORCAMENTO_PROD.IDSUBPRODUTO    = RETIRAR.IDSUBPRODUTO  AND
                 ORCAMENTO_PROD.NUMSEQUENCIA    = RETIRAR.NUMSEQUENCIA)
            LEFT OUTER JOIN NOTAS ON
                (NOTAS.IDEMPRESA    = RETIRAR.IDEMPRESA AND
                 NOTAS.IDPLANILHA   = RETIRAR.IDPLANILHA)
            LEFT OUTER JOIN ESTOQUE_ANALITICO ON
                (ESTOQUE_ANALITICO.IDEMPRESA     = RETIRAR.IDEMPRESA     AND
                 ESTOQUE_ANALITICO.IDPLANILHA    = RETIRAR.IDPLANILHA    AND
                 ESTOQUE_ANALITICO.IDPRODUTO     = RETIRAR.IDPRODUTO     AND
                 ESTOQUE_ANALITICO.IDSUBPRODUTO  = RETIRAR.IDSUBPRODUTO  AND
                 ESTOQUE_ANALITICO.NUMSEQUENCIA  = RETIRAR.NUMSEQUENCIA)
            LEFT OUTER JOIN ESTOQUE_ANALITICO_MEDIDAS ON
                (ESTOQUE_ANALITICO.IDEMPRESA     = ESTOQUE_ANALITICO_MEDIDAS.IDEMPRESA     AND
                 ESTOQUE_ANALITICO.IDPLANILHA    = ESTOQUE_ANALITICO_MEDIDAS.IDPLANILHA    AND
                 ESTOQUE_ANALITICO.NUMSEQUENCIA  = ESTOQUE_ANALITICO_MEDIDAS.NUMSEQUENCIA)
                                LEFT JOIN PRODUTO_MATERIAL AS PM ON
                                (PM.IDMATERIAL = PRODUTO_GRADE.IDMATERIAL),
            LOCAL_RETIRADA
        WHERE
            LOCAL_RETIRADA.IDLOCALRETIRADA = RETIRAR.IDLOCALRETIRADA
        ) AS TMP
    )TMP1
WHERE
    FLAGPERMITEPRECARGASEMSEPARA = 'F' AND
    QTDSALDO > 0 AND (QTDSALDO - QTDPRECARGA) > 0
