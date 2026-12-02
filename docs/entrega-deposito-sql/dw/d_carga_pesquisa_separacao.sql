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
    CIDADE,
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
    ENTREGAPROGRAMADA,
    PESORETIRAR,
    idperfil,
    FLAGATRASADO,
    CAST('IMAGENS\Financeiro.jpg' AS CHAR(30))  titulosematraso,
    CAST(0 AS INTEGER) AS QTDFINANCEIRO,
    IDTRANSPORTADORA,
    NOMETRANSP,
	TIPOPEDIDOVENDA
FROM
    (
        SELECT
            IDCLIFOR,
            IDDOCUMENTO,
            TUDO.IDEMPRESA,
            DTMOVIMENTO,
            ENDERECO,
            TUDO.IDCEP,
            NOME,
            SERIENOTA,
            IDPLANILHA,
            IDCAIXA,
            IDREGIAO,
            TIPODOC,
            TIPODOCUMENTO,
            REGIAO,
            QTDPRECARGA,
            FLAGENTREGABLOQUEADA,
            IDEMPRESABAIXAEST,
            IDLISTAPRESENTE,
            SALDORETIRAR,
            OBSERVACAO,
            BAIRRO,
            OBSCLIENTE,
            NUMERO,
            QTDMANIFESTO,
            QTDPROD,
            CIDADES_IBGE.DESCRCIDADE AS CIDADE,
            TUDO.IDCIDADE,
            ENTREGAPROGRAMADA,
            PESORETIRAR,
            IDPERFIL,
            CASE WHEN CCE.TEMPOCONSIDERAATRASO > 0 AND MINUTOSATRASO > TEMPOCONSIDERAATRASO THEN
                'T'
            ELSE
                'F'
            END AS FLAGATRASADO,
--            IDPERFILPROD,
            IDTRANSPORTADORA,
            NOMETRANSP,
		   TIPOPEDIDOVENDA
        FROM
            (
                (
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
                        IDCIDADE,
                        CAST('' AS CHAR(15)) AS ENTREGAPROGRAMADA,
                        SUM((SALDORETIRAR - QTDPRECARGA)* PESOBRUTO ) AS PESORETIRAR,
                        idperfil,
                        MAX(MINUTOSATRASO) AS MINUTOSATRASO,
--                        IDPERFILPROD,
                        IDTRANSPORTADORA,
                        NOMETRANSP,
					  'V' AS TIPOPEDIDOVENDA
                    FROM
                        (
                            SELECT DISTINCT
                                NOTAS.IDCLIFOR,
                                CASE LEFT(notas.SERIENOTA,1)
                                    WHEN 'E' THEN
                                        NOTAS.NUMCUPOMFISCAL
                                    ELSE
                                        NOTAS.NUMNOTA
                                END  AS IDDOCUMENTO,
                                NOTAS.IDEMPRESA,
                                NOTAS.DTMOVIMENTO AS DTMOVIMENTO,
                                CASE  Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.IDCEP
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.CEPENTREGA,NOTAS_ENTRADA_SAIDA.IDCEP)
                                END  AS IDCEP,
                                CASE  Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.ENDERECO
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.ENDERECO, NOTAS_ENTRADA_SAIDA.ENDERECO)
                                END  AS ENDERECO,
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.NOME
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.NOMECLIENTE, NOTAS_ENTRADA_SAIDA.NOME)
                                END  AS NOME,
                                NOTAS.SERIENOTA,
                                NOTAS.IDPLANILHA,
                                NOTAS.IDCAIXA,
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.IDREGIAO
                                    ELSE
                                        NOTAS_ENTRADA_SAIDA.IDREGIAO
                                END AS IDREGIAO,
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'E' THEN
                                            'CUPOM FISCAL'
                                    WHEN 'C' THEN
                                        'CONDICIONAL'
                                    ELSE
                                         'NOTA FISCAL'
                                END AS TIPODOC,
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'E' THEN
                                        'E'
                                    WHEN 'C' THEN
                                        'C'
                                    ELSE
                                        'N'
                                END AS TIPODOCUMENTO,
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO )
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.ENDERECO,(SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = NOTAS_ENTRADA_SAIDA.IDREGIAO ))
                                END AS REGIAO,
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
                                                PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0
                                ) AS QTDPRECARGA,
                                PR.IDSEPARAR,
                                NOTAS.FLAGENTREGABLOQUEADA,
                                PR.IDEMPRESABAIXAEST,
                                CASE Produto_Separacao_Saldo.TipoDocumento WHEN 'C' THEN
                                    NULL
                                ELSE
                                    NOTAS_ENTRADA_SAIDA.IDLISTAPRESENTE
                                END AS IDLISTAPRESENTE,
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
                                CASE Produto_Separacao_Saldo.TipoDocumento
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
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.BAIRRO
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.BAIRRO,NOTAS_ENTRADA_SAIDA.BAIRRO)
                                END  AS BAIRRO,
                                PR.DTPREVENTREGA,
                                CASE Produto_Separacao_Saldo.TipoDocumento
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
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.NUMERO
                                    ELSE
                                COALESCE(ENTREGA_DOMICILIO.NUMERO,NOTAS_ENTRADA_SAIDA.NUMERO)
                                END AS NUMERO,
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
                                CASE Produto_Separacao_Saldo.TipoDocumento
                                    WHEN 'C' THEN
                                        CLIENTE_FORNECEDOR.IDCIDADE
                                    ELSE
                                        NOTAS_ENTRADA_SAIDA.IDCIDADE
                                END AS IDCIDADE,
                                COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                                (select idperfil
                                    from notas_saida_complemento
                                    where  notas_saida_complemento.idempresa = notas.idempresa and
                                        notas_saida_complemento.idplanilha = notas.idplanilha
                                ) as idperfil,
                                TIMESTAMPDIFF(4, CURRENT TIMESTAMP - PR.DTPREVENTREGA) AS MINUTOSATRASO,
--                                PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                                NSC.IDTRANSPORTADORA,
                                NSC.NOMETRANSP
                            FROM
                                PRODUTO_RETIRAR as PR
                                JOIN PRODUTO_GRADE ON (
                                    PRODUTO_GRADE.IDPRODUTO = PR.IDPRODUTO AND
                                    PRODUTO_GRADE.IDSUBPRODUTO = PR.IDSUBPRODUTO)
                                LEFT OUTER JOIN ORIGEM_PRE_NOTA OPN ON
                                    (PR.IDEMPRESA = OPN.IDEMPRESAPRENOTA AND PR.IDPLANILHA = OPN.IDPLANILHAPRENOTA),
                                CLIENTE_FORNECEDOR,
                                NOTAS
                                LEFT OUTER JOIN NOTAS_ENTRADA_SAIDA ON(
                                    NOTAS_ENTRADA_SAIDA.IDPLANILHA = NOTAS.IDPLANILHA AND NOTAS_ENTRADA_SAIDA.IDEMPRESA = NOTAS.IDEMPRESA)
                                LEFT OUTER JOIN ENTREGA_DOMICILIO ON
                                    ENTREGA_DOMICILIO.IDCLIENTE = NOTAS.IDCLIFOR AND
                                    ENTREGA_DOMICILIO.IDCAIXA = NOTAS.IDCAIXA AND
                                    ENTREGA_DOMICILIO.IDEMPRESA = NOTAS.IDEMPRESA AND
                                    ENTREGA_DOMICILIO.NUMCUPOMFISCAL = (
                                        CASE NOTAS.MODELO WHEN '65' THEN
                                            NOTAS.NUMNOTA
                                        ELSE
                                            NOTAS.NUMCUPOMFISCAL
                                        END)
                                 LEFT OUTER JOIN DBA.NOTAS_SAIDA_COMPLEMENTO NSC ON
                                    NSC.IDEMPRESA = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
                                    NSC.IDPLANILHA = NOTAS_ENTRADA_SAIDA.IDPLANILHA,
                                PRODUTO_SEPARACAO_SALDO
										  /* JOIN CONTAS_RECEBER */
                            WHERE
                                NOTAS.IDEMPRESA = PR.IDEMPRESA AND
                                NOTAS.IDPLANILHA = PR.IDPLANILHA AND
                                CLIENTE_FORNECEDOR.IDCLIFOR = NOTAS.IDCLIFOR AND
                                NOTAS.FLAGNOTACANCEL = 'F' AND
                                COALESCE(NOTAS.IDOPERACAO,0) <> 3000 AND
                                ( PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PR.IDEMPRESABAIXAEST ) AND
                                ( PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PR.IDPRODUTO ) AND
                                ( PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PR.IDSUBPRODUTO)  AND
                                ( PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PR.IDLOCALRETIRADA ) AND
                                ( PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PR.IDSEPARAR)  AND
                                ( PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PR.NUMSEQUENCIAORIGEM) AND
                                ( PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0 AND PR.QTDPRODUTO > 0 ) AND
                                (NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000 ) AND 1=1 AND 0=0 AND 6=6 AND 8=8

                        ) AS TMP1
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
                        FLAGENTREGABLOQUEADA,
                        IDEMPRESABAIXAEST,
                        IDLISTAPRESENTE,
                        OBSERVACAO,
                        BAIRRO,
                        OBSCLIENTE,
                        NUMERO,
                        IDCIDADE,
                        idperfil,
                        MINUTOSATRASO,
--                        IDPERFILPROD,
                        IDTRANSPORTADORA,
                        NOMETRANSP
                    ORDER BY
                        IDDOCUMENTO
                )

                UNION ALL

                (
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
                        QTDPRECARGA,
                        FLAGENTREGABLOQUEADA,
                        IDEMPRESABAIXAEST,
                        IDLISTAPRESENTE,
                        SALDORETIRAR,
                        OBSERVACAO,
                        BAIRRO,
                        OBSCLIENTE,
                        NUMERO,
                        QTDMANIFESTO,
                        QTDPROD,
                        IDCIDADE,
                        ENTREGAPROGRAMADA,
                        PESORETIRAR,
                        idperfil,
                        MINUTOSATRASO,
--                        IDPERFILPROD,
                        IDTRANSPORTADORA,
                        NOMETRANSP,
					  TIPOPEDIDOVENDA
                    FROM
                        (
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
                                IDCIDADE,
                                CASE MAX(FLAGENTREGAPROGRAMADAMAX) OVER (PARTITION BY IDEMPRESA, IDDOCUMENTO, SERIENOTA, IDPLANILHA)
                                WHEN 'T' THEN CAST('IMAGENS\000000405.GIF' AS CHAR(30))
                                ELSE CAST('' AS CHAR(30))
                                END AS ENTREGAPROGRAMADA,
                                SUM((SALDORETIRAR - QTDPRECARGA)* PESOBRUTO) AS PESORETIRAR,
                                idperfil,
                                MAX(MINUTOSATRASO) AS MINUTOSATRASO,
--                                IDPERFILPROD,
                                IDTRANSPORTADORA,
                                NOMETRANSP,
						     TIPOPEDIDOVENDA
                            FROM
                                (
                                    SELECT DISTINCT
                                        orcamento.IDCLIFOR,
                                        orcamento.idorcamento AS IDDOCUMENTO,
                                        COALESCE(OPN.IDEMPRESA,ORCAMENTO.IDEMPRESA) AS IDEMPRESA,
                                        orcamento.DTMOVIMENTO,
                                        ORCAMENTO.IDCEP,
                                        ORCAMENTO.ENDERECO,
                                        ORCAMENTO.NOME,
                                        'PDV' as SERIENOTA,
                                        produto_separacao_saldo.IDPLANILHAVenda as idplanilha,
                                        CASE WHEN COALESCE(OPN.IDPLANILHA,0) > 0 THEN
                                         COALESCE((SELECT
                                                        FRCR.IDCAIXA
                                                    FROM
                                                        FRCAIXA_RECEBIMENTO FRCR
                                                    WHERE
                                                        FRCR.IDPLANILHA = OPN.IDPLANILHA AND
                                                        FRCR.IDEMPRESA = OPN.IDEMPRESA AND
                                                        OPN.ORIGEMMOVIMENTO = 'PRE'
                                                    FETCH FIRST 1 ROWS ONLY) , 0)
                                        ELSE
                                              COALESCE((SELECT
                                                        FRCR.IDCAIXA
                                                    FROM
                                                        FRCAIXA_RECEBIMENTO FRCR
                                                    WHERE
                                                        FRCR.IDPLANILHA = ORPN.IDPLANILHAPRENOTA AND
                                                        FRCR.IDEMPRESA = ORPN.IDEMPRESAPRENOTA
                                                    FETCH FIRST 1 ROWS ONLY) , 0)
                                        END AS IDCAIXA,
                                        CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                                            (SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)
                                        ELSE
                                            CLIENTE_FORNECEDOR.IDREGIAO
                                        END AS IDREGIAO,
                                        'PEDIDO DE VENDA' AS TIPODOC,
                                        Produto_Separacao_Saldo.TipoDocumento AS TIPODOCUMENTO,
                                        CASE WHEN COALESCE(ORCAMENTO.IDLOCALENTREGA,0) > 0 THEN
                                            (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = ((SELECT IDREGIAO FROM LOCAL_ENTREGA WHERE IDCLIFOR = CLIENTE_FORNECEDOR.IDCLIFOR AND IDLOCALENTREGA = ORCAMENTO.IDLOCALENTREGA)) )
                                        ELSE
                                            (SELECT DESCRREGIAO FROM TABELA_REGIAO WHERE TABELA_REGIAO.IDREGIAO = CLIENTE_FORNECEDOR.IDREGIAO )
                                        END AS REGIAO,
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
                                                       PRE_CARGA_PROD.IDPLANILHARETIRADA IS NULL),0
                                        ) AS QTDPRECARGA,
                                        PR.IDSEPARAR,
                                        'F' AS FLAGENTREGABLOQUEADA,
                                        PR.IDEMPRESABAIXAEST,
                                        cast(0 as integer) AS IDLISTAPRESENTE,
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
                                                ),0
                                        ) AS SALDORETIRAR,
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
                                                    PRODUTO_RETIRAR_MANIFESTO.NUMSEQUENCIA = PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA),0
                                        ) AS QTDMANIFESTO,
                                        PRODUTO_SEPARACAO_SALDO.QTDPRODUTO AS QTDPROD,
                                        ORCAMENTO.IDCIDADE AS IDCIDADE,
                                        MAX(OP.FLAGENTREGAPROGRAMADA) OVER (PARTITION BY OP.IDEMPRESA, OP.IDORCAMENTO) AS FLAGENTREGAPROGRAMADAMAX,
                                        COALESCE(PRODUTO_GRADE.PESOBRUTO,0) AS PESOBRUTO,
                                        orcamento.IDPERFIL,
                                        TIMESTAMPDIFF(4, CURRENT TIMESTAMP - PR.DTPREVENTREGA) AS MINUTOSATRASO,
--                                        PRODUTO_GRADE.IDPERFIL AS IDPERFILPROD,
                                        ORCAMENTO.IDTRANSPORTADORA,
                                        TRANSPORTADORA.NOME AS NOMETRANSP,
									 CASE 
											WHEN NOT PC.TIPOCATEGORIA IS NULL THEN
												PC.TIPOCATEGORIA
											WHEN NOT ARD.IDAVARIAREMESSA IS NULL THEN
												'A'
											ELSE 
												'V'
									 END AS TIPOPEDIDOVENDA
                                    FROM
                                        PRODUTO_RETIRAR as PR
                                        JOIN PRODUTO_GRADE ON (
                                            PRODUTO_GRADE.IDPRODUTO = PR.IDPRODUTO AND
                                            PRODUTO_GRADE.IDSUBPRODUTO = PR.IDSUBPRODUTO
                                        ) LEFT OUTER JOIN ORCAMENTO_PROD AS OP ON
                                                OP.IDEMPRESA = PR.IDEMPRESA AND
                                                OP.IDPRODUTO = PR.IDPRODUTO AND
                                                OP.IDSUBPRODUTO = PR.IDSUBPRODUTO AND
                                                OP.NUMSEQUENCIA = PR.NUMSEQUENCIAORIGEM,
                                        CLIENTE_FORNECEDOR,
                                        PRODUTO_SEPARACAO_SALDO,
                                        ORCAMENTO
                                        LEFT OUTER JOIN ORCAMENTO_PRE_NOTA ORPN ON
                                            (ORCAMENTO.IDORCAMENTO = ORPN.IDORCAMENTO AND ORCAMENTO.IDEMPRESA = ORPN.IDEMPRESAORCAMENTO)
                                        LEFT OUTER JOIN ORIGEM_PRE_NOTA OPN ON
                                            (ORPN.IDEMPRESAPRENOTA = OPN.IDEMPRESAPRENOTA AND
                                            ORPN.IDPLANILHAPRENOTA = OPN.IDPLANILHAPRENOTA and
                                            OPN.origemmovimento <> 'PRE')
                                        LEFT OUTER JOIN CLIENTE_FORNECEDOR TRANSPORTADORA ON
                                            ( TRANSPORTADORA.IDCLIFOR = ORCAMENTO.IDTRANSPORTADORA)
									LEFT JOIN ORCAMENTO_PROD_PEDIDO OPP 
						  				ON ( OPP.IDORCAMENTO = ORPN.IDORCAMENTO AND
								 		OPP.IDEMPRESA = ORPN.IDEMPRESAORCAMENTO AND
										OPP.IDPRODUTO = OP.IDPRODUTO AND	
										OPP.IDSUBPRODUTO = OP.IDSUBPRODUTO AND
										OPP.NUMSEQUENCIA = OP.NUMSEQUENCIA)
									LEFT JOIN PEDIDO_COMPRA PC
										ON ( PC.IDEMPRESA = OPP.IDEMPRESAPEDIDO AND 
										PC.IDCLIFOR = OPP.IDCLIFOR AND 
										PC.IDPEDIDO = OPP.IDPEDIDO ) 
									LEFT JOIN AVARIA_REMESSA_DOCUMENTO ARD 
										ON ( ARD.IDPLANILHADOCUMENTO =  ORPN.IDPLANILHAPRENOTA AND
										ARD.IDEMPRESADOCUMENTO = ORPN.IDEMPRESAPRENOTA  AND 
										ARD.TIPODOCUMENTO = 'N'),
                                        ORCAMENTO_PRE_NOTA
									/* JOIN ORCAMENTO_VCTO */

                                    WHERE
                                        orcamento.idempresa = orcamento_pre_nota.idempresaorcamento and
                                        orcamento.idorcamento = orcamento_pre_nota.idorcamento and
                                        orcamento_pre_nota.idempresaprenota = PRODUTO_SEPARACAO_SALDO.idempresa and
                                        orcamento_pre_nota.idplanilhaprenota = PRODUTO_SEPARACAO_SALDO.idplanilhavenda and
                                        CLIENTE_FORNECEDOR.IDCLIFOR = ORCAMENTO.IDCLIFOR AND
                                        ( PRODUTO_SEPARACAO_SALDO.IDEMPRESABAIXAEST = PR.IDEMPRESABAIXAEST ) AND
                                        ( PRODUTO_SEPARACAO_SALDO.IDPRODUTO = PR.IDPRODUTO ) AND
                                        ( PRODUTO_SEPARACAO_SALDO.IDSUBPRODUTO = PR.IDSUBPRODUTO)  AND
                                        ( PRODUTO_SEPARACAO_SALDO.IDLOCALRETIRADA = PR.IDLOCALRETIRADA ) AND
                                        ( PRODUTO_SEPARACAO_SALDO.IDSEPARAR =  PR.IDSEPARAR)  AND
                                        ( PRODUTO_SEPARACAO_SALDO.NUMSEQUENCIA =  PR.NUMSEQUENCIAORIGEM) AND
                                       (OP.IDORCAMENTO = ORCAMENTO.IDORCAMENTO) AND
                                        (OP.IDEMPRESA = ORCAMENTO.IDEMPRESA) AND
                                        ( PRODUTO_SEPARACAO_SALDO.SALDORETIRAR > 0 AND PR.QTDPRODUTO > 0 AND 1=1 AND 0=0 AND 6=6 AND 7=7 AND 8=8)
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
                                FLAGENTREGABLOQUEADA,
                                IDEMPRESABAIXAEST,
                                IDLISTAPRESENTE,
                                OBSERVACAO,
                                BAIRRO,
                                OBSCLIENTE,
                                NUMERO,
                                IDCIDADE,
                                FLAGENTREGAPROGRAMADAMAX,
                                IDPERFIL,
  --                              IDPERFILPROD,
                                IDTRANSPORTADORA,
                                NOMETRANSP,
							 TIPOPEDIDOVENDA
                            ORDER BY
                                IDDOCUMENTO
                        ) TMP3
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
                        QTDPRECARGA,
                        FLAGENTREGABLOQUEADA,
                        IDEMPRESABAIXAEST,
                        IDLISTAPRESENTE,
                        SALDORETIRAR,
                        OBSERVACAO,
                        BAIRRO,
                        OBSCLIENTE,
                        NUMERO,
                        QTDMANIFESTO,
                        QTDPROD,
                        IDCIDADE,
                        ENTREGAPROGRAMADA,
                        PESORETIRAR,
                        idperfil,
                        MINUTOSATRASO,
--                        IDPERFILPROD,
                        IDTRANSPORTADORA,
                        NOMETRANSP,
					 TIPOPEDIDOVENDA
                    ORDER BY
                        IDDOCUMENTO
                )
            ) AS TUDO LEFT OUTER JOIN CIDADES_IBGE
                    ON (TUDO.IDCIDADE = CIDADES_IBGE.IDCIDADE)
            LEFT OUTER JOIN DBA.CONFIG_CONTROLE_ENTREGA CCE ON
                (TUDO.IDEMPRESABAIXAEST = CCE.IDEMPRESA)
        WHERE
            (SALDORETIRAR - QTDPRECARGA) > 0 AND 2=2
    ) AS TESTE
-- ----
