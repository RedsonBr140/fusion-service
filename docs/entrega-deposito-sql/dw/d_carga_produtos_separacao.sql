SELECT
    CAST('F' AS CHAR(1)) AS FLAGSELECIONAR,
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
    TAMANHO,
     AS TIPODOCUMENTO,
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
    PROXIMOPONTORETIRADA,
    (SELECT
        LR.DESCRLOCALRETIRADA
    FROM
        DBA.LOCAL_RETIRADA LR
    WHERE
        LR.IDLOCALRETIRADA = PROXIMOPONTORETIRADA
    ) AS DESCRPROXIMOPONTORETIRADA,
    COALESCE(NUMCUPOMFISCAL,0) AS NUMCUPOMFISCAL ,
    IDROTEIRO,
    NOME,
    ORDEMSEPARACAO,
    FLAGGERASEPARACAO,
    FLAGUTILIZAWMSFULLSOFT,
     IDLOCALRETIRADAENTREGA,
    WMS_PEDIDO_ID,
    TIPOENTREGA,
     ENTREGAPROGRAMADA,
     NUMSEQUENCIAORIGEMML,
     VALORUNITARIO,
     FLAGPERMITEPRECARGASEMSEPARA,
     UTILIZASERVICOAGREGADO,
    CAST('imagens\PNG\Edit.png' as varchar (20)) AS SERVICO,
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
	CAST(0 AS INTEGER) AS ORDEMCARREGAMENTO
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
        TMP1.TAMANHO/ 1000000 as tamanho,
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
        TMP1.TIPOENTREGA,
          TMP1.ENTREGAPROGRAMADA,
          TMP1.NUMSEQUENCIAORIGEMML,
         TMP1.VALORUNITARIO,
          TMP1.FLAGPERMITEPRECARGASEMSEPARA,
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
         TMP1.FLAGROTEIROIMPRESSO
    FROM (
            SELECT
                    PRODUTO_RETIRAR.FLAGPRODUTOPAGO,
                    PRODUTO_RETIRAR.IDEMPRESA,
                    PRODUTO.DESCRCOMPRODUTO||' '||PRODUTO_GRADE.SUBDESCRICAO AS DESCRICAO,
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
                          (SELECT
                                QTDPRODUTOWMS
                            FROM
                                PRODUTO_SEPARACAO_SALDO
                            WHERE
                              PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PRODUTO_RETIRAR.IDEMPRESABAIXAEST AND
                              PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                              PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                              PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA AND
                              PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PRODUTO_RETIRAR.IDSEPARAR AND
                              PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                            ) AS QTDPRODUTOWMS,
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
                        ORCAMENTO_PRE_NOTA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO          AND
                        ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA    = PRODUTO_RETIRAR.IDPLANILHA
                    ) AS IDROTEIRO,
                     PRODUTO_RETIRAR.SERIENOTA,
                    CAST('Imagens\PNG\desc_prod.png' as varchar(25)) AS FOTO,
                    CAST('Imagens\PNG\Produto.png' as varchar(23)) AS SALDO,
                    PRODUTO_RETIRAR.IDEMPRESABAIXAEST,
                    CAST(SPACE(600) AS VARCHAR(600)) AS OBSPRODUTO,
                    PRODUTO_SEPARACAO_SALDO.IDLOTE,
                      CASE 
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
                  CASE 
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
                    CAST(ALTURA * LARGURA * COMPRIMENTO AS DECIMAL(20,3)) AS TAMANHO,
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
                    CASE
                        WHEN ( = 'O') THEN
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
                                    COALESCE(  PRODUTO_SEPARACAO_SALDO.SALDORETIRAR,0) AS QTDSALDOENTREGAR,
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
                                                        PRODUTO_SEPARACAO_SALDO.ORDEMSEPARACAO,
                                                        LOCAL_RETIRADA.FLAGGERASEPARACAO,
                                                        LOCAL_RETIRADA.FLAGUTILIZAWMSFULLSOFT,
                                                        WMS.TB_WMS_PEDIDOS.PEDIDO_ID AS WMS_PEDIDO_ID,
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
                                                  CASE WHEN  = 'O' AND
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

                    CASE WHEN (  = 'O' ) THEN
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
                         ORCAMENTO_PROD.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM )
                    ELSE
                    (SELECT
                        CAST((ESTOQUE_ANALITICO.VALTOTLIQUIDO / ESTOQUE_ANALITICO.QTDPRODUTO) AS DECIMAL(14,6))
                    FROM
                        ESTOQUE_ANALITICO
                    WHERE
                         ESTOQUE_ANALITICO.IDPLANILHA                 = PRODUTO_RETIRAR.IDPLANILHA    AND
                         ESTOQUE_ANALITICO.IDEMPRESA                 = PRODUTO_RETIRAR.IDEMPRESA    AND
                         ESTOQUE_ANALITICO.IDPRODUTO                 = PRODUTO_RETIRAR.IDPRODUTO    AND
                         ESTOQUE_ANALITICO.IDSUBPRODUTO              = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                         ESTOQUE_ANALITICO.NUMSEQUENCIA              = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                     FETCH FIRST 1 ROWS ONLY
                    ) END AS VALORUNITARIO,
                         (SELECT
                        1
                    FROM
                        ORCAMENTO_PROD,
                        ORCAMENTO_ROTEIRO_PROD,
                        ORCAMENTO_PRE_NOTA,
                        SERV_AGREG_ITEM_ORC_PROD
                    WHERE
                       (( ORCAMENTO_ROTEIRO_PROD.IDEMPRESA        = PRODUTO_RETIRAR.IDEMPRESA          AND
                        ORCAMENTO_ROTEIRO_PROD.IDPRODUTO        = PRODUTO_RETIRAR.IDPRODUTO          AND
                        ORCAMENTO_ROTEIRO_PROD.IDSUBPRODUTO     = PRODUTO_RETIRAR.IDSUBPRODUTO       AND
                        ORCAMENTO_ROTEIRO_PROD.NUMSEQUENCIA     = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO      = ORCAMENTO_PROD.IDORCAMENTO         AND
                        ORCAMENTO_PROD.IDORCAMENTO              = ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO )
                        OR
                       ( ORCAMENTO_PROD.IDEMPRESA        = PRODUTO_RETIRAR.IDEMPRESA          AND
                        ORCAMENTO_PROD.IDPRODUTO        = PRODUTO_RETIRAR.IDPRODUTO          AND
                        ORCAMENTO_PROD.IDSUBPRODUTO     = PRODUTO_RETIRAR.IDSUBPRODUTO       AND
                        ORCAMENTO_PROD.NUMSEQUENCIA     = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        ORCAMENTO_PROD.IDORCAMENTO      = ORCAMENTO_PROD.IDORCAMENTO         AND
                        ORCAMENTO_PROD.IDORCAMENTO              = ORCAMENTO_PRE_NOTA.IDORCAMENTO )) AND


                        ORCAMENTO_PROD.IDEMPRESA                = PRODUTO_RETIRAR.IDEMPRESA          AND
                        ORCAMENTO_PROD.IDPRODUTO                = PRODUTO_RETIRAR.IDPRODUTO          AND
                        ORCAMENTO_PROD.IDSUBPRODUTO             = PRODUTO_RETIRAR.IDSUBPRODUTO       AND
                        ORCAMENTO_PROD.NUMSEQUENCIA             = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        ORCAMENTO_PRE_NOTA.IDORCAMENTO          = ORCAMENTO_PROD.IDORCAMENTO          AND
                        ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA    = PRODUTO_RETIRAR.IDPLANILHA AND

                       (( SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA = ORCAMENTO_ROTEIRO_PROD.IDEMPRESA AND
                        SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_ROTEIRO_PROD.IDORCAMENTO)
                        OR
                        (SERV_AGREG_ITEM_ORC_PROD.IDEMPRESA =  ORCAMENTO_PROD.IDEMPRESA   AND
                        SERV_AGREG_ITEM_ORC_PROD.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO)) AND
                        SERV_AGREG_ITEM_ORC_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                        SERV_AGREG_ITEM_ORC_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                        SERV_AGREG_ITEM_ORC_PROD.NUMSEQUENCIA = PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM
                        FETCH FIRST 1 ROWS ONLY)AS UTILIZASERVICOAGREGADO,
                        CASE WHEN (  = 'O' ) THEN
                            'P1'
                        ELSE
                            (SELECT NOTAS_ENTRADA_SAIDA.TIPOITEMCATEGORIA
                            FROM NOTAS_ENTRADA_SAIDA
                            WHERE  NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                                 NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA )
                        END AS TIPOITEMCATEGORIA,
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
                         CASE WHEN (  = 'O' ) THEN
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
                          END AS FLAGROTEIROIMPRESSO

            FROM
                    PRODUTO_RETIRAR,
                    PRODUTO_GRADE,
                    LOCAL_RETIRADA,
                    PRODUTO,
                    PRODUTO_SEPARACAO_SALDO 
				LEFT JOIN PRODUTO_MATERIAL AS PM ON
				(PM.IDMATERIAL = PRODUTO_GRADE.IDMATERIAL)
				LEFT OUTER JOIN
                    WMS.TB_WMS_PEDIDOS ON (  WMS.TB_WMS_PEDIDOS.SAIDA_ID =
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDEMPRESA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDSEPARAR AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDPRODUTO AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA AS CHAR(20)))||'|'||
                        TRIM(CAST(PRODUTO_SEPARACAO_SALDO.ORDEMSEPARACAO AS CHAR(20))))
            WHERE
                    ( PRODUTO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO ) AND
                    ( LOCAL_RETIRADA.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA ) AND
                ( PRODUTO_RETIRAR.IDEMPRESABAIXAEST =  OR  = -1) AND
                    ( PRODUTO_RETIRAR.IDPLANILHA =  ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PRODUTO_RETIRAR.IDEMPRESABAIXAEST ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO)  AND
                    ( PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA ) AND
                    ( PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PRODUTO_RETIRAR.IDSEPARAR)  AND
                    ( PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM) AND
                    ( PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0 AND PRODUTO_RETIRAR.QTDPRODUTO > 0 )) AS TMP1
) AS TMP
WHERE
    (QTDSALDOENTREGAR - QTDPRECARGA) > 0
-- ----
