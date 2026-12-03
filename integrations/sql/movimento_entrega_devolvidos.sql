-- d_historico_devolucao_logistica_avancada (gerador_relatorios.pbd do CISSPoder), decifrado sem alteração;
-- os argumentos de retrieval (:ra_*) recolocados na ordem do .dwo.
-- Composto `d_historico_nota_logistica_avancada` = botão "Movimento de Entrega".
(select  dlm.idproduto,
        dlm.idsubproduto,
        PRODUTOS_VIEW.DESCRICAOPRODUTO,
        produtos_view.referencia,
        dlm.qtdproduto,
        dlm.dtdevolucao,
        dlm.idlocalretirada,
        usuario.nomeusuario,
		MOTIVO_DEVOLUCAO_LOGISTICA.idmotivo,
        MOTIVO_DEVOLUCAO_LOGISTICA.Descrmotivo,
        dlm.observacao
from    devolucao_logistica_movimento as dlm,
        PRODUTOS_VIEW,
        NOTAS,
        NOTAS_ENTRADA_SAIDA,
        USUARIO,
        MOTIVO_DEVOLUCAO_LOGISTICA,
	    NOTAS AS NOTAS_DEV	
where   MOTIVO_DEVOLUCAO_LOGISTICA.idmotivo = dlm.idmotivo and
        USUARIO.IDUSUARIO       = DLM.IDUSUARIO AND
        dlm.IDPRODUTO           = PRODUTOS_VIEW.IDPRODUTO AND
        dlm.IDSUBPRODUTO        = PRODUTOS_VIEW.IDSUBPRODUTO AND
        NOTAS.IDEMPRESA         = NOTAS_ENTRADA_SAIDA.IDEMPRESA AND
        NOTAS.IDPLANILHA        = NOTAS_ENTRADA_SAIDA.IDPLANILHA AND
        DLM.IDEMPRESA             = NOTAS.IDEMPRESA AND
        DLM.IDPLANILHADOCORI    =  NOTAS.IDPLANILHA AND
        NOTAS.IDEMPRESA IN (:ra_idempresa) AND
        NOTAS.SERIENOTA = :ra_serie AND
        NOTAS.IDCAIXA = :ra_idcaixa AND
        NOTAS_ENTRADA_SAIDA.DTMOVIMENTO >= :ra_dtmovimento AND
        CASE WHEN NOTAS_ENTRADA_SAIDA.IDOPERACAO = 1300 AND NOTAS.MODELO <> '65' THEN
                NOTAS.NUMCUPOMFISCAL
        ELSE
                NOTAS.NUMNOTA
        END = :ra_numnota AND
        NOTAS_DEV.IDPLANILHA = dlm.IDPLANILHA AND
        NOTAS_DEV.IDEMPRESA = dlm.IDEMPRESA AND
        NOTAS_DEV.FLAGNOTACANCEL = 'F' AND
	   NOTAS_ENTRADA_SAIDA.IDOPERACAO <> 3000
ORDER BY DESCRICAOPRODUTO,dlm.dtdevolucao )

union all

(select  dlm.idproduto,
        dlm.idsubproduto,
        PRODUTOS_VIEW.DESCRICAOPRODUTO,
        produtos_view.referencia,
        dlm.qtdproduto,
        dlm.dtdevolucao,
        dlm.idlocalretirada,
        usuario.nomeusuario,
		MOTIVO_DEVOLUCAO_LOGISTICA.idmotivo,
        MOTIVO_DEVOLUCAO_LOGISTICA.Descrmotivo,
        dlm.observacao
from    devolucao_logistica_movimento as dlm,
        PRODUTOS_VIEW,
        orcamento,
        orcamento_pre_nota,
        USUARIO,
        MOTIVO_DEVOLUCAO_LOGISTICA
where   MOTIVO_DEVOLUCAO_LOGISTICA.idmotivo = dlm.idmotivo and
        USUARIO.IDUSUARIO       = DLM.IDUSUARIO AND
        dlm.IDPRODUTO           = PRODUTOS_VIEW.IDPRODUTO AND
        dlm.IDSUBPRODUTO        = PRODUTOS_VIEW.IDSUBPRODUTO AND
        orcamento.IDEMPRESA     = orcamento_pre_nota.IDEMPRESAorcamento AND
        orcamento.idorcamento   = orcamento_pre_nota.idorcamento AND
        DLM.IDEMPRESA           = orcamento_pre_nota.IDEMPRESAprenota AND
        DLM.IDPLANILHADOCORI    =  orcamento_pre_nota.IDPLANILHAprenota AND
        orcamento_pre_nota.IDEMPRESAprenota IN (:ra_idempresa) AND
        DATE(ORCAMENTO.DTMOVIMENTO) >= :ra_dtmovimento AND
        ORCAMENTO.IDORCAMENTO = :ra_numnota AND
		'PDV' = :ra_serie
ORDER BY DESCRICAOPRODUTO,dlm.dtdevolucao )
