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
    SALDORETIRAR - QTDPRECARGA AS QTDSALDODISP,
    IDEMPRESABAIXAEST,
    IDLISTAPRESENTE,
    OBSERVACAO,
    BAIRRO,
    OBSCLIENTE,
    NUMERO,
    CASE WHEN QTDMANIFESTO > 0 AND QTDMANIFESTO = QTDPROD THEN
        'GERADO'
    WHEN QTDMANIFESTO > 0 AND QTDMANIFESTO < QTDPROD THEN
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
    CAST('Imagens\PNG\Financeiro.png' AS CHAR(30))  titulosematraso,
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
            IDLOCALRETIRADA,
            SUM(QTDPRECARGA) AS QTDPRECARGA,
            FLAGENTREGABLOQUEADA,
            IDEMPRESABAIXAEST,
            IDLISTAPRESENTE,
            SUM(SALDORETIRAR) AS SALDORETIRAR,
            OBSERVACAO,
            BAIRRO,
            OBSCLIENTE,
            NUMERO,
            SUM(QTDMANIFESTO) AS QTDMANIFESTO,
            SUM(QTDPROD) AS QTDPROD,
            CIDADE,
            IDCIDADE,
            SUM((SALDORETIRAR - QTDPRECARGA)* PESOBRUTO ) AS PESORETIRAR,
            IDPERFIL,
    --      IDPERFILPROD,
            IDTRANSPORTADORA,
            NOMETRANSP
        FROM (
                SELECT DISTINCT
                    NOTAS.IDCLIFOR,
                    CASE LEFT(NOTAS.SERIENOTA, 1)
                        WHEN 'E' THEN
                            NOTAS.NUMCUPOMFISCAL
                        ELSE
                            NOTAS.NUMNOTA
                    END  AS IDDOCUMENTO,
                    NOTAS.IDEMPRESA,
                    NOTAS.DTMOVIMENTO AS DTMOVIMENTO,
                    CASE  PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.IDCEP
                        ELSE
                            NOTAS_ENTRADA_SAIDA.IDCEP
                    END  AS IDCEP,
                    CASE  PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.ENDERECO
                        ELSE
                            NOTAS_ENTRADA_SAIDA.ENDERECO
                    END  AS ENDERECO,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.NOME
                        ELSE
                            NOTAS_ENTRADA_SAIDA.NOME
                    END  AS NOME,
                    NOTAS.SERIENOTA,
                    NOTAS.IDPLANILHA,
                    NOTAS.IDCAIXA,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.IDREGIAO
                        ELSE
                            NOTAS_ENTRADA_SAIDA.IDREGIAO
                    END AS IDREGIAO,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'E' THEN
                                'CUPOM FISCAL'
                        WHEN 'C' THEN
                            'CONDICIONAL'
                        ELSE
                            'NOTA FISCAL'
                    END AS TIPODOC,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'E' THEN
                            'E'
                        WHEN 'C' THEN
                            'C'
                        ELSE
                            'N'
                    END AS TIPODOCUMENTO,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO )
                        ELSE
                            (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = NOTAS_ENTRADA_SAIDA.IDREGIAO )
                    END AS REGIAO,
                    PRODUTO_RETIRAR.IDLOCALRETIRADA,
                    COALESCE((  SELECT
                                        SUM(PRE_CARGA_PROD.QTDPRODUTO)
                                    FROM
                                        PRE_CARGA_PROD, PRE_CARGA
                                    WHERE
                                        PRE_CARGA.IDPRECARGA = PRE_CARGA_PROD.IDPRECARGA AND
                                        PRE_CARGA_PROD.IDEMPRESAVENDA = PRODUTO_RETIRAR.IDEMPRESA AND
                                        PRE_CARGA_PROD.IDPLANILHAVENDA = PRODUTO_RETIRAR.IDPLANILHA AND
                                        PRE_CARGA_PROD.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                                        PRE_CARGA_PROD.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                        PRE_CARGA_PROD.NUMSEQUENCIAVENDA = PRODUTO_RETIRAR.NUMSEQUENCIA AND
                                        PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0) AS QTDPRECARGA,
                    PRODUTO_RETIRAR.IDSEPARAR,
                    NOTAS.FLAGENTREGABLOQUEADA,
                    PRODUTO_RETIRAR.IDEMPRESABAIXAEST,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            NULL
                        ELSE
                            NOTAS_ENTRADA_SAIDA.IDLISTAPRESENTE
                    END AS IDLISTAPRESENTE,
                    COALESCE((
                                SELECT PRODUTO_SEPARACAO_SALDO.SALDORETIRAR
                                FROM PRODUTO_SEPARACAO_SALDO
                                WHERE
                                    PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PRODUTO_RETIRAR.IDEMPRESABAIXAEST AND
                                    PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                                    PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                                    PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA= PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                                    PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA AND
                                    PRODUTO_SEPARACAO_SALDO.IDSEPARAR = PRODUTO_RETIRAR.IDSEPARAR
                            ),0) AS SALDORETIRAR,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                        COALESCE( (
                    SELECT
                        CAST( CONDICIONAL.OBSERVACAO AS VARCHAR(600) )
                    FROM
                        CONDICIONAL
                    WHERE
                        CONDICIONAL.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                        CONDICIONAL.IDCONDICIONAL = PRODUTO_SEPARACAO_SALDO.IDDOCUMENTO AND
                        DATE(CONDICIONAL.DTMOVIMENTO) = PRODUTO_SEPARACAO_SALDO.DTMOVIMENTODOC) , '')
                    ELSE
                        (CAST(NOTAS_ENTRADA_SAIDA.OBSNOTA AS VARCHAR(600) ))
                    END AS OBSERVACAO,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.BAIRRO
                        ELSE
                            NOTAS_ENTRADA_SAIDA.BAIRRO
                    END  AS BAIRRO,
                    PRODUTO_RETIRAR.DTPREVENTREGA,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            COALESCE( CAST(CLIENTE_FORNECEDOR.OBSGERAL AS VARCHAR(600)), '')
                        ELSE
                            CASE COALESCE(NOTAS_ENTRADA_SAIDA.IDLOCALENTREGA, 0)
                                WHEN 0 THEN
                                    COALESCE( CAST(CLIENTE_FORNECEDOR.OBSGERAL AS VARCHAR(600)), '')
                                ELSE
                                    COALESCE((
                                        SELECT CAST(OBSERVACAO AS VARCHAR(600))
                                        FROM LOCAL_ENTREGA
                                        WHERE
                                            LOCAL_ENTREGA.IDLOCALENTREGA = NOTAS_ENTRADA_SAIDA.IDLOCALENTREGA AND
                                            LOCAL_ENTREGA.IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR
                                    ), '')
                                END
                    END AS OBSCLIENTE,
                    CASE PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO
                        WHEN 'C' THEN
                            CLIENTE_FORNECEDOR.NUMERO
                        ELSE
                            NOTAS_ENTRADA_SAIDA.NUMERO
                    END  AS NUMERO,
                    COALESCE((SELECT
                                    SUM(PRODUTO_RETIRAR_MANIFESTO.QTDPRODUTO)
                                FROM
                                    PRODUTO_RETIRAR_MANIFESTO
                                WHERE
                                    PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDPRODUTO = PRODUTO_SEPARACAO_SALDO.IDPRODUTO AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDSUBPRODUTO = PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AND
                                    PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA = PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA),0) AS QTDMANIFESTO,
                    PRODUTO_SEPARACAO_SALDO.QTDPRODUTO AS QTDPROD,
                    CAST('' AS VARCHAR(200)) AS CIDADE,
                    CAST(0 AS INTEGER) AS IDCIDADE,
                    COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                    NSC.IDPERFIL AS IDPERFIL,
        --           PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                    NSC.IDTRANSPORTADORA,
                    NSC.NOMETRANSP
                FROM
                    PRODUTO_RETIRAR
                    JOIN DBA.LOCAL_RETIRADA AS LR ON(
                        LR.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA
                    )
                    JOIN PRODUTO_GRADE ON(
                        PRODUTO_GRADE.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                        PRODUTO_GRADE.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO
                    )
                    JOIN NOTAS ON(
                        NOTAS.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                        NOTAS.IDPLANILHA = PRODUTO_RETIRAR.IDPLANILHA AND
                        NOTAS.FLAGNOTACANCEL = 'F'
                    )
                    JOIN CLIENTE_FORNECEDOR ON(
                        CLIENTE_FORNECEDOR.IDCLIFOR = NOTAS.IDCLIFOR
                    )
                    LEFT OUTER JOIN NOTAS_ENTRADA_SAIDA ON(
                        NOTAS_ENTRADA_SAIDA.IDPLANILHA = NOTAS.IDPLANILHA AND
                        NOTAS_ENTRADA_SAIDA.IDEMPRESA = NOTAS.IDEMPRESA
                    )
                    LEFT OUTER JOIN DBA.NOTAS_SAIDA_COMPLEMENTO NSC ON(
                    NSC.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                    NSC.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA
                    )
                    JOIN PRODUTO_SEPARACAO_SALDO ON(
                        PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PRODUTO_RETIRAR.IDEMPRESABAIXAEST AND
                        PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PRODUTO_RETIRAR.IDPRODUTO AND
                        PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PRODUTO_RETIRAR.IDSUBPRODUTO AND
                        PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PRODUTO_RETIRAR.IDLOCALRETIRADA AND
                        PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PRODUTO_RETIRAR.IDSEPARAR AND
                        PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PRODUTO_RETIRAR.NUMSEQUENCIAORIGEM AND
                        PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0
                    )
                    JOIN CONFIG_SAIDA ON(
                        CONFIG_SAIDA.IDEMPRESA = PRODUTO_RETIRAR.IDEMPRESA AND
                        NOTAS.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR1 AND
                        NOTAS.IDCLIFOR <> CONFIG_SAIDA.IDCONSUMIDOR2 
                    )
                WHERE
                    COALESCE(NOTAS.IDOPERACAO,0) <> 3000
                    AND 1=1

                UNION

                SELECT DISTINCT
                    ORCAMENTO.IDCLIFOR,
                    ORCAMENTO.IDORCAMENTO AS IDDOCUMENTO,
                    COALESCE(OPN.IDEMPRESA,ORCAMENTO.IDEMPRESA) AS IDEMPRESA,
                    ORCAMENTO.DTMOVIMENTO,
                    ORCAMENTO.IDCEP,
                    ORCAMENTO.ENDERECO,
                    ORCAMENTO.NOME,
                    'PDV' AS SERIENOTA,
                    PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AS IDPLANILHA,
                    0 AS IDCAIXA,
                    CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                        (SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)
                    ELSE
                        CLIENTE_FORNECEDOR.IDREGIAO
                    END AS IDREGIAO,
                    'PEDIDO DE VENDA' AS TIPODOC,
                    PRODUTO_SEPARACAO_SALDO.TIPODOCUMENTO AS TIPODOCUMENTO,
                    CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                        (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = ((SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)) )
                    ELSE
                        (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO )
                    END AS REGIAO,
                    PR.IDLOCALRETIRADA,
                    COALESCE((  SELECT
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
                    PR.IDSEPARAR,
                    'F' AS FLAGENTREGABLOQUEADA,
                    PR.IDEMPRESABAIXAEST,
                    CAST(0 AS INTEGER) AS IDLISTAPRESENTE,
                    COALESCE((
                        SELECT PRODUTO_SEPARACAO_SALDO.SALDORETIRAR
                        FROM PRODUTO_SEPARACAO_SALDO
                        WHERE
                            PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PR.IDEMPRESABAIXAEST AND
                            PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PR.IDPRODUTO AND
                            PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                            PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA= PR.NUMSEQUENCIAORIGEM AND
                            PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PR.IDLOCALRETIRADA AND
                            PRODUTO_SEPARACAO_SALDO.IDSEPARAR = PR.IDSEPARAR
                            ),0) AS SALDORETIRAR,
                    CAST( ORCAMENTO.OBSERVACAO AS VARCHAR(600) ) AS OBSERVACAO,
                    ORCAMENTO.BAIRRO AS BAIRRO,
                    PR.DTPREVENTREGA,
                    COALESCE( CAST(CLIENTE_FORNECEDOR.OBSGERAL AS VARCHAR(600)), '') AS OBSCLIENTE,
                    ORCAMENTO.NUMERO,
                    COALESCE((SELECT
                                    SUM(PRODUTO_RETIRAR_MANIFESTO.QTDPRODUTO)
                                FROM
                                    PRODUTO_RETIRAR_MANIFESTO
                                WHERE
                                    PRODUTO_RETIRAR_MANIFESTO.IDPLANILHA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDEMPRESA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDLOCALRETIRADA = PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDPRODUTO = PRODUTO_SEPARACAO_SALDO.IDPRODUTO AND
                                    PRODUTO_RETIRAR_MANIFESTO.IDSUBPRODUTO = PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO AND
                                    PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA = PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA),0) AS QTDMANIFESTO,
                    PRODUTO_SEPARACAO_SALDO.QTDPRODUTO AS QTDPROD,
                    CIDADES_IBGE.DESCRCIDADE AS CIDADE,
                    CIDADES_IBGE.IDCIDADE AS IDCIDADE,
                    COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                    ORCAMENTO.IDPERFIL,
        --          PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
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
                    JOIN PRODUTO_SEPARACAO_SALDO ON(
                        PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PR.IDEMPRESABAIXAEST AND
                        PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PR.IDPRODUTO AND
                        PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                        PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PR.IDLOCALRETIRADA AND
                        PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PR.IDSEPARAR AND
                        PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PR.NUMSEQUENCIAORIGEM AND
                        PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0
                    )
                    JOIN ORCAMENTO_PRE_NOTA ON(
                        ORCAMENTO_PRE_NOTA.IDEMPRESAPRENOTA = PRODUTO_SEPARACAO_SALDO.IDEMPRESA AND
                        ORCAMENTO_PRE_NOTA.IDPLANILHAPRENOTA = PRODUTO_SEPARACAO_SALDO.IDPLANILHAVENDA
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
                    LEFT OUTER JOIN ORIGEM_PRE_NOTA OPN ON(
                        ORPN.IDEMPRESAPRENOTA = OPN.IDEMPRESAPRENOTA AND
                        ORPN.IDPLANILHAPRENOTA = OPN.IDPLANILHAPRENOTA AND
                        OPN.ORIGEMMOVIMENTO <> 'PRE'
                    )
                    LEFT OUTER JOIN CIDADES_IBGE ON( 
                        CIDADES_IBGE.IDCIDADE = ORCAMENTO.IDCIDADE
                    )
                    LEFT OUTER JOIN CLIENTE_FORNECEDOR TRANSPORTADORA ON( 
                        TRANSPORTADORA.IDCLIFOR = ORCAMENTO.IDTRANSPORTADORA
                    )
                WHERE
                    1=1
            ) AS TMP
            GROUP BY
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
                IDLOCALRETIRADA,
                FLAGENTREGABLOQUEADA,
                IDEMPRESABAIXAEST,
                IDLISTAPRESENTE,
                OBSERVACAO,
                BAIRRO,
                OBSCLIENTE,
                NUMERO,
                CIDADE,
                IDCIDADE,
                IDPERFIL,
    --          IDPERFILPROD,
                IDTRANSPORTADORA,
                NOMETRANSP
            ORDER BY
                IDDOCUMENTO
    ) AS TESTE
    WHERE
        (SALDORETIRAR - QTDPRECARGA) > 0
    GROUP BY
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
        IDLOCALRETIRADA,
        QTDPRECARGA,
        FLAGENTREGABLOQUEADA,
        SALDORETIRAR,
        IDEMPRESABAIXAEST,
        IDLISTAPRESENTE,
        OBSERVACAO,
        BAIRRO,
        OBSCLIENTE,
        NUMERO,
        QTDMANIFESTO,
        QTDPROD,
        CIDADE,
        IDCIDADE,
        PESORETIRAR,
        IDPERFIL,
--      IDPERFILPROD,
        IDTRANSPORTADORA,
        NOMETRANSP
-- ----
