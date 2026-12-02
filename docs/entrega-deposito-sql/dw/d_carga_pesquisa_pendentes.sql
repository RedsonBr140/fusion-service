SELECT DISTINCT
    IDCLIFOR,
    IDDOCUMENTO,
    IDEMPRESA,
    DTMOVIMENTO,
    ENDERECO,
    IDCEP,
    NOME,
    SERIENOTA,
    IDPLANILHA,
    IDCAIXA,
    IDREGIAO,
    TIPODOC,
    TIPODOCUMENTO,
    REGIAO,
    CIDADE,
    IDLOCALRETIRADA,
    QTDPRECARGA,
    FLAGENTREGABLOQUEADA,
    CAST(0 AS DECIMAL(15,3)) AS QTDSALDODISP,
    IDEMPRESABAIXAEST,
    IDLISTAPRESENTE,
    OBSERVACAO,
    BAIRRO,
    OBSCLIENTE,
    NUMERO,
    CASE WHEN QTDMANIFESTO > 0 AND QTDMANIFESTO = QTDPRODUTO THEN
        'GERADO'
    WHEN QTDMANIFESTO > 0 AND QTDMANIFESTO < QTDPRODUTO THEN
        'GERADO PARCIALMENTE'
    ELSE
        'NÃO GERADO'
    END AS STATUSMANIFESTO,
    CAST('F' AS CHAR(1)) AS FLAG,
    IDCIDADE,
    CAST('' AS CHAR(30)) AS ENTREGAPROGRAMADA,
    PESORETIRAR,
    IDPERFIL,
    'F' AS FLAGATRASADO,
    CAST('Imagens\PNG\Financeiro.png' AS CHAR(30)) TITULOSEMATRASO,
    CAST(0 AS INTEGER) AS QTDFINANCEIRO,
    IDTRANSPORTADORA,
    NOMETRANSP,
	CAST('' AS CHAR(1)) AS TIPOPEDIDOVENDA
FROM (
        SELECT
            IDCLIFOR,
            IDDOCUMENTO,
            IDEMPRESA,
            DTMOVIMENTO,
            IDPLANILHA,
            IDCAIXA,
            IDREGIAO,
            SUM(QTDSALDO) AS TOTSALDO,
            TIPODOC,
            TIPODOCUMENTO,
            REGIAO,
            IDLOCALRETIRADA,
            SUM(QTDPRECARGA) AS QTDPRECARGA,
            FLAGENTREGABLOQUEADA,
            IDEMPRESABAIXAEST,
            IDLISTAPRESENTE,
            BAIRRO,
            OBSERVACAO,
            OBSCLIENTE,
            NUMERO,
            CIDADE,
            IDCIDADE,
            ENDERECO,
            IDCEP,
            NOME,
            SERIENOTA,
            COALESCE((SELECT
                        SUM(PRODUTO_RETIRAR_MANIFESTO.QTDPRODUTO)
                        FROM
                        PRODUTO_RETIRAR_MANIFESTO
                        WHERE
                        PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA = TMP.IDEMPRESA AND
                        PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA = TMP.IDPLANILHA),0) AS QTDMANIFESTO,
            COALESCE((SELECT
                        SUM(PRODUTO_RETIRAR_SALDOS_VIEW.QTDPRODUTO)
                        FROM
                        PRODUTO_RETIRAR_SALDOS_VIEW
                        WHERE
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA = TMP.IDEMPRESA AND
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA = TMP.IDPLANILHA ),0) AS QTDPRODUTO,
            SUM((QTDSALDO - QTDPRECARGA) * PESOBRUTO) AS PESORETIRAR,
            IDPERFIL,
    --      IDPERFILPROD,
            IDTRANSPORTADORA,
            NOMETRANSP
        FROM (
                SELECT
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR,
                    CASE WHEN (NOTAS.SERIENOTA = 'ECF') THEN
                        PRODUTO_RETIRAR_SALDOS_VIEW.NUMCUPOMFISCAL
                    ELSE
                        PRODUTO_RETIRAR_SALDOS_VIEW.NUMNOTA
                    END  AS IDDOCUMENTO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA,
                    NOTAS.DTMOVIMENTO AS DTMOVIMENTO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDCAIXA,
                    NOTAS_ENTRADA_SAIDA.IDREGIAO AS IDREGIAO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.QTDSALDO AS QTDSALDO,
                    CASE WHEN (PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA) < 0 THEN
                        'CUPOM FISCAL'
                    ELSE
                        'NOTA FISCAL'
                    END AS TIPODOC,
                    CASE WHEN (PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA) < 0 THEN
                        'E'
                    ELSE
                        'N'
                    END AS TIPODOCUMENTO,
                    (SELECT
                        DESCRREGIAO
                    FROM
                        TABELA_REGIAO
                    WHERE
                        TABELA_REGIAO.IDREGIAO = NOTAS_ENTRADA_SAIDA.IDREGIAO ) AS REGIAO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDLOCALRETIRADA,
                    COALESCE((SELECT
                                SUM(PRE_CARGA_PROD.QTDPRODUTO)
                                FROM
                                PRE_CARGA_PROD, PRE_CARGA
                                WHERE
                                PRE_CARGA.IDPRECARGA = PRE_CARGA_PROD.IDPRECARGA AND
                                PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA AND
                                PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA AND
                                PRE_CARGA_PROD.IDPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDPRODUTO AND
                                PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDSUBPRODUTO AND
                                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.NUMSEQUENCIA AND
                                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0) AS QTDPRECARGA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.DTPREVENTREGA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDSEPARAR,
                    NOTAS.FLAGENTREGABLOQUEADA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESABAIXAEST,
                    (SELECT
                        IDLISTAPRESENTE
                    FROM
                        NOTAS_ENTRADA_SAIDA
                    WHERE
                        NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA AND
                        NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA) AS IDLISTAPRESENTE,
                    COALESCE(ENTREGA_DOMICILIO.BAIRRO, NOTAS_ENTRADA_SAIDA.BAIRRO) AS BAIRRO,
                    (CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(600) )) AS OBSERVACAO,
                    CASE COALESCE(NOTAS_ENTRADA_SAIDA.IDLOCALENTREGA, 0)
                        WHEN 0 THEN
                            COALESCE(ENTREGA_DOMICILIO.OBSERVACAO, COALESCE( (SELECT CAST(OBSGERAL AS VARCHAR(600))
                                        FROM CLIENTE_FORNECEDOR
                                        WHERE CLIENTE_FORNECEDOR.IDCLIFOR = PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR), ''))
                        ELSE
                            COALESCE( (SELECT CAST(OBSERVACAO AS VARCHAR(600))
                                        FROM LOCAL_ENTREGA
                                        WHERE LOCAL_ENTREGA.IDLOCALENTREGA = NOTAS_ENTRADA_SAIDA.IDLOCALENTREGA AND
                                                LOCAL_ENTREGA.IDCLIFOR = PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR), '')
                    END AS OBSCLIENTE,
                    COALESCE(ENTREGA_DOMICILIO.NUMERO, NOTAS_ENTRADA_SAIDA.NUMERO) AS NUMERO,
                    COALESCE(ENTREGA_DOMICILIO.DESCRCIDADE, CAST('' AS VARCHAR(200))) AS CIDADE,
                    CAST(0 AS INTEGER) AS IDCIDADE,
                    COALESCE(ENTREGA_DOMICILIO.ENDERECO, NOTAS_ENTRADA_SAIDA.ENDERECO) AS ENDERECO,
                    COALESCE(ENTREGA_DOMICILIO.CEPENTREGA, NOTAS_ENTRADA_SAIDA.IDCEP) AS IDCEP,
                    COALESCE(ENTREGA_DOMICILIO.NOMECLIENTE, NOTAS_ENTRADA_SAIDA.NOME) AS NOME,
                    PRODUTO_RETIRAR_SALDOS_VIEW.SERIENOTA,
                    COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                    (SELECT IDPERFIL
                            FROM NOTAS_SAIDA_COMPLEMENTO
                            WHERE  NOTAS_SAIDA_COMPLEMENTO.IDEMPRESA = NOTAS.IDEMPRESA AND
                            NOTAS_SAIDA_COMPLEMENTO.IDPLANILHA = NOTAS.IDPLANILHA) AS IDPERFIL,
--                      PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                    NSC.IDTRANSPORTADORA,
                    NSC.NOMETRANSP
                FROM
				    PRODUTO_RETIRAR_SALDOS_VIEW
                    JOIN DBA.LOCAL_RETIRADA AS LR ON(
                        LR.IDLOCALRETIRADA = PRODUTO_RETIRAR_SALDOS_VIEW.IDLOCALRETIRADA
                    )
                    JOIN CLIENTE_FORNECEDOR ON(
                        CLIENTE_FORNECEDOR.IDCLIFOR = PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR
                    )
                    JOIN PRODUTO_GRADE ON(
                        PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDPRODUTO
                        AND PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDSUBPRODUTO
                    )
                    JOIN NOTAS_ENTRADA_SAIDA ON(
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA
                        AND PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA    
                    )
                    LEFT OUTER JOIN DBA.NOTAS_SAIDA_COMPLEMENTO NSC ON(
                        NSC.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                        NSC.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA
                    )
                    JOIN NOTAS ON(
                        NOTAS.IDEMPRESA = PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA
                        AND NOTAS.IDPLANILHA = PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA
                        AND NOTAS.FLAGNOTACANCEL = 'F'
                    )
                    LEFT OUTER JOIN ENTREGA_DOMICILIO ON(
                        ENTREGA_DOMICILIO.IDCLIENTE = NOTAS.IDCLIFOR AND
                        ENTREGA_DOMICILIO.IDCAIXA = NOTAS.IDCAIXA AND
                        ENTREGA_DOMICILIO.IDEMPRESA = NOTAS.IDEMPRESA AND
                        ENTREGA_DOMICILIO.NUMCUPOMFISCAL = (CASE NOTAS.MODELO WHEN '65' THEN
                                                                                NOTAS.NUMNOTA
                                                                        ELSE
                                                                                NOTAS.NUMCUPOMFISCAL
                                                                        END)
                    )
                    JOIN CONFIG_SAIDA ON(
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA = CONFIG_SAIDA.IDEMPRESA
                        AND PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR1
                        AND PRODUTO_RETIRAR_SALDOS_VIEW.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR2
                    )
                WHERE
                    COALESCE(NOTAS.IDOPERACAO,0) <> 3000
                    AND PRODUTO_RETIRAR_SALDOS_VIEW.QTDSALDO > 0
                    AND 1=1

                UNION

                SELECT
                    CONDICIONAL.IDCLIFOR,
                    CONDICIONAL.IDCONDICIONAL AS IDDOCUMENTO,
                    CONDICIONAL.IDEMPRESA,
                    CONDICIONAL.DTMOVIMENTO AS DTMOVIMENTO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA,
                    CAST(0 AS INTEGER ) AS IDCAIXA,
                    CLIENTE_FORNECEDOR.IDREGIAO AS IDREGIAO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.QTDSALDO,
                    CAST('CONDICIONAL' AS CHAR(30)) AS TIPODOC,
                    CAST('C' AS CHAR(1)) AS TIPODOCUMENTO,
                    (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO ) AS REGIAO,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDLOCALRETIRADA,
                    COALESCE((SELECT
                                SUM(PRE_CARGA_PROD.QTDPRODUTO)
                            FROM
                                PRE_CARGA_PROD, PRE_CARGA
                            WHERE
                                PRE_CARGA.IDPRECARGA = PRE_CARGA_PROD.IDPRECARGA AND
                                PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA AND
                                PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA AND
                                PRE_CARGA_PROD.IDPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDPRODUTO AND
                                PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDSUBPRODUTO AND
                                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR_SALDOS_VIEW.NUMSEQUENCIA AND
                                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0) AS QTDPRECARGA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.DTPREVENTREGA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDSEPARAR,
                    CAST('' AS CHAR(1)) AS FLAGENTREGABLOQUEADA,
                    PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESABAIXAEST,
                    NOTAS_ENTRADA_SAIDA.IDLISTAPRESENTE AS IDLISTAPRESENTE,
                    CLIENTE_FORNECEDOR.BAIRRO,
                    CONDICIONAL.OBSERVACAO AS OBSERVACAO,
                    CAST('' AS VARCHAR(600)) AS OBSCLIENTE,
                    CLIENTE_FORNECEDOR.NUMERO AS NUMERO,
                    CAST('' AS VARCHAR(200)) AS CIDADE,
                    CAST(0 AS INTEGER) AS IDCIDADE,
                    CLIENTE_FORNECEDOR.ENDERECO,
                    CLIENTE_FORNECEDOR.IDCEP,
                    CLIENTE_FORNECEDOR.NOME,
                    PRODUTO_RETIRAR_SALDOS_VIEW.SERIENOTA,
                    COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                    0 AS PERFIL,
    --              PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                    NSC.IDTRANSPORTADORA,
                    NSC.NOMETRANSP
                FROM
                    PRODUTO_RETIRAR_SALDOS_VIEW
                    JOIN DBA.LOCAL_RETIRADA AS LR ON(
                        LR.IDLOCALRETIRADA = PRODUTO_RETIRAR_SALDOS_VIEW.IDLOCALRETIRADA
                    )
                    LEFT OUTER JOIN NOTAS_ENTRADA_SAIDA ON(
                        NOTAS_ENTRADA_SAIDA.IDEMPRESA = PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA AND
                        NOTAS_ENTRADA_SAIDA.IDPLANILHA = PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA
                    )
                    LEFT OUTER JOIN DBA.NOTAS_SAIDA_COMPLEMENTO NSC ON(
                        NSC.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                        NSC.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA
                    )
                    JOIN PRODUTO_GRADE ON(
                        PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDPRODUTO AND
                        PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR_SALDOS_VIEW.IDSUBPRODUTO
                    )
                    JOIN CONDICIONAL ON(
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDEMPRESA = CONDICIONAL.IDEMPRESA AND
                        PRODUTO_RETIRAR_SALDOS_VIEW.IDPLANILHA = CONDICIONAL.IDPLANILHA
                    )
                    JOIN CLIENTE_FORNECEDOR ON(
                        CLIENTE_FORNECEDOR.IDCLIFOR = CONDICIONAL.IDCLIFOR
                    )
                    JOIN CONFIG_SAIDA ON(
                        CONFIG_SAIDA.IDEMPRESA = CONDICIONAL.IDEMPRESA AND
                        CONDICIONAL.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR1 AND
                        CONDICIONAL.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR2
                    )
                WHERE
                    PRODUTO_RETIRAR_SALDOS_VIEW.QTDSALDO > 0
                    AND 1=1

                UNION

                SELECT
                    ORCAMENTO.IDCLIFOR,
                    ORCAMENTO.IDORCAMENTO AS IDDOCUMENTO,
                    COALESCE(OPN.IDEMPRESA,ORCAMENTO.IDEMPRESA) AS IDEMPRESA,
                    ORCAMENTO.DTMOVIMENTO,
                    ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA AS IDPLANILHA,
                    CAST(0 AS INTEGER ) AS IDCAIXA,
                    CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                        (SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)
                    ELSE
                        CLIENTE_FORNECEDOR.IDREGIAO
                    END AS IDREGIAO,
                    COALESCE(PR.QTDPRODUTO,0) -  COALESCE((SELECT SUM(PRODUTO_RETIRADO.QTDPRODUTO)
                        FROM   DBA.PRODUTO_RETIRADO
                        WHERE  PRODUTO_RETIRADO.IDEMPRESA = PR.IDEMPRESA AND
                        PRODUTO_RETIRADO.IDPLANILHADOCORI = PR.IDPLANILHA AND
                        PRODUTO_RETIRADO.IDPRODUTO = PR.IDPRODUTO AND
                        PRODUTO_RETIRADO.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                        PRODUTO_RETIRADO.NUMSEQUENCIA = PR.NUMSEQUENCIA AND
                        PRODUTO_RETIRADO.IDLOCALRETIRADA = PR.IDLOCALRETIRADA),0) AS QTDSALDO,
                    CAST('PEDIDO DE VENDA' AS CHAR(30)) AS TIPODOC,
                    CAST('O' AS CHAR(1)) AS TIPODOCUMENTO,
                    CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                        (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = ((SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)) )
                    ELSE
                        (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO )
                    END AS REGIAO,
                    PR.IDLOCALRETIRADA,
                    COALESCE((SELECT
                                SUM(PRE_CARGA_PROD.QTDPRODUTO)
                            FROM
                                PRE_CARGA_PROD, PRE_CARGA
                            WHERE
                                PRE_CARGA.IDPRECARGA = PRE_CARGA_PROD.IDPRECARGA AND
                                PRE_CARGA_PROD.IDEMPRESAVENDA = PR.IDEMPRESA AND
                                PRE_CARGA_PROD.IDPLANILHAVENDA = PR.IDPLANILHA AND
                                PRE_CARGA_PROD.IDPRODUTO = PR.IDPRODUTO AND
                                PRE_CARGA_PROD.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                                PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PR.NUMSEQUENCIA AND
                                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0) AS QTDPRECARGA,
                    PR.DTPREVENTREGA,
                    PR.IDSEPARAR,
                    CAST('' AS CHAR(1)) AS FLAGENTREGABLOQUEADA,
                    PR.IDEMPRESABAIXAEST,
                    0 AS IDLISTAPRESENTE,
                    ORCAMENTO.BAIRRO,
                    ORCAMENTO.OBSERVACAO AS OBSERVACAO,
                    CAST('' AS VARCHAR(600)) AS OBSCLIENTE,
                    ORCAMENTO.NUMERO AS NUMERO,
                    CIDADES_IBGE.DESCRCIDADE AS CIDADE,
                    CIDADES_IBGE.IDCIDADE AS IDCIDADE,
                    ORCAMENTO.ENDERECO,
                    ORCAMENTO.IDCEP,
                    ORCAMENTO.NOME,
                    'PDV' AS SERIENOTA,
                    COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                    ORCAMENTO.IDPERFIL,
    --              PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                    ORCAMENTO.IDTRANSPORTADORA,
                    TRANSPORTADORA.NOME AS NOMETRANSP
                FROM
                    PRODUTO_RETIRAR AS PR
                    JOIN DBA.LOCAL_RETIRADA AS LR ON(
                        LR.IDLOCALRETIRADA = PR.IDLOCALRETIRADA
                    )
                    JOIN PRODUTO_GRADE ON(
                        PRODUTO_GRADE.IDPRODUTO = PR.IDPRODUTO AND
                        PRODUTO_GRADE.IDSUBPRODUTO = PR.IDSUBPRODUTO
                    )
                    JOIN ORCAMENTO_PRE_NOTA ON(
                        PR.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA AND
                        PR.IDPLANILHA = ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA
                    )
                    JOIN ORCAMENTO ON(
                        ORCAMENTO.IDEMPRESA = ORCAMENTO_PRE_NOTA.IDEMPRESAORCAMENTO AND
                        ORCAMENTO.IDORCAMENTO = ORCAMENTO_PRE_NOTA.IDORCAMENTO
                    )
                    JOIN CLIENTE_FORNECEDOR ON(
                        CLIENTE_FORNECEDOR.IDCLIFOR = ORCAMENTO.IDCLIFOR
                    )
                    LEFT OUTER JOIN ORCAMENTO_PRE_NOTA ORPN ON(
                        ORCAMENTO.IDORCAMENTO = ORPN.IDORCAMENTO AND
                        ORCAMENTO.IDEMPRESA = ORPN.IDEMPRESAORCAMENTO
                    )
                    LEFT OUTER JOIN ORIGEM_PRE_NOTA OPN ON (
                        ORPN.IDEMPRESAPRENOTA = OPN.IDEMPRESAPRENOTA AND
                        ORPN.IDPLANILHAPRENOTA = OPN.IDPLANILHAPRENOTA AND
                        OPN.ORIGEMMOVIMENTO = 'PRE'
                    )
                    LEFT JOIN CIDADES_IBGE ON(
                        CIDADES_IBGE.IDCIDADE = ORCAMENTO.IDCIDADE
                    )
                    LEFT OUTER JOIN CLIENTE_FORNECEDOR TRANSPORTADORA ON( 
                        TRANSPORTADORA.IDCLIFOR = ORCAMENTO.IDTRANSPORTADORA
                    )
                    JOIN CONFIG_SAIDA ON(
                        CONFIG_SAIDA.IDEMPRESA = ORCAMENTO.IDEMPRESA AND
                        ORCAMENTO.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR1 AND
                        ORCAMENTO.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR2
                    )
                WHERE
                    1=1
             ) AS TMP
                GROUP BY IDCLIFOR,
                        IDDOCUMENTO,
                        IDEMPRESA,
                        DTMOVIMENTO,
                        IDPLANILHA,
                        IDCAIXA,
                        IDREGIAO,
                        TIPODOC,
                        TIPODOCUMENTO,
                        REGIAO,
                        IDLOCALRETIRADA,
                        FLAGENTREGABLOQUEADA,
                        IDEMPRESABAIXAEST,
                        IDLISTAPRESENTE,
                        BAIRRO,
                        OBSERVACAO,
                        OBSCLIENTE,
                        NUMERO,
                        CIDADE,
                        IDCIDADE,
                        ENDERECO,
                        IDCEP,
                        NOME,
                        SERIENOTA,
                        IDPERFIL,
        --              IDPERFILPROD,
                        IDTRANSPORTADORA,
                        NOMETRANSP
) AS TUDO
-- ----
