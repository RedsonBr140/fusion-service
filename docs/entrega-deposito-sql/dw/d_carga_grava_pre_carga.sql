  SELECT pre_carga.idprecarga,   
         pre_carga.descrprecarga,   
         pre_carga.idtransportador,   
         pre_carga.idempresa,   
         pre_carga.idusuario,   
         pre_carga.dtcarregamento,   
         pre_carga.idveiculo,   
         pre_carga.dtmovimento, 
         pre_carga.flagconferida,
         pre_carga.dtalteracao,
			pre_carga.idusuarioconferente
    FROM pre_carga   
where idprecarga in ()
-- ----
