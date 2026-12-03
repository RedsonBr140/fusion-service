-- d_rel_logistica_cabecalho (gerador_relatorios.pbd do CISSPoder), decifrado sem alteração;
-- os argumentos de retrieval (:ra_*) recolocados na ordem do .dwo.
-- Composto `d_historico_nota_logistica_avancada` = botão "Movimento de Entrega".
SELECT
	nota.nome,
   nota.dtmovimento,
   nota.serienota,
   nota.numnota,
   nota.numcupomfiscal,
   nota.idclifor,
   nota.endereco,
   nota.numero,
   nota.bairro,
   nota.uf,
   nota.idcidade,
   nota.idcliforentrega,
   nota.obsnota,
   nota.fone1,
   nota.cidade,
   nota.idoperacao,
   nota.modelo
FROM
	(SELECT
		notas_entrada_saida.nome,
      notas_entrada_saida.dtmovimento,
      notas.serienota,
      notas.numnota,
      notas.numcupomfiscal,
      notas.idclifor,
      notas_entrada_saida.endereco,
      notas_entrada_saida.numero,
      notas_entrada_saida.bairro,
      notas_entrada_saida.uf,
      notas_entrada_saida.idcidade,
      notas_entrada_saida.idcliforentrega,
      Cast(notas_entrada_saida.obsnota as Varchar(1000)) as obsnota,
      coalesce(notas_entrada_saida.fone1,coalesce(cliente_fornecedor.fone1,'')) ||' '|| coalesce(cliente_fornecedor.fonecelular,'') as fone1,
      cidades_ibge.descrcidade as cidade,
      notas_entrada_saida.idoperacao,
      notas.modelo
	FROM
		produto_retirar,
		notas_entrada_saida 
		left join cidades_ibge on
			cidades_ibge.idcidade = notas_entrada_saida.idcidade,
      notas,
      cliente_fornecedor
   WHERE
		( produto_retirar.idempresa = notas_entrada_saida.idempresa ) and
      ( produto_retirar.idplanilha = notas_entrada_saida.idplanilha ) and
      ( notas.idempresa = notas_entrada_saida.idempresa ) and
      ( notas_entrada_saida.idplanilha = notas.idplanilha ) and
      ( cliente_fornecedor.idclifor = notas.idclifor ) and
      ( ( notas_entrada_saida.idempresa = :ra_idempresa ) and
      ( notas_entrada_saida.idplanilha = :ra_idplanilha ) ) AND
		( COALESCE(notas.idoperacao,0) <> 3000 )

	UNION

	SELECT
		orcamento.nome,
      Date(orcamento.dtmovimento) as dtmovimento,
      ('PDV')serienota,
      (orcamento_pre_nota.idorcamento) as numnota,
      (0)numcupomfiscal,
      orcamento.idclifor,
      orcamento.endereco,
      orcamento.numero,
      orcamento.bairro,
      orcamento.uf,
      orcamento.idcidade,
      orcamento.idcliforentrega,
      Cast(orcamento.observacao as Varchar(1000)) as obsnota,
      coalesce(orcamento.fone1,'') ||' '|| coalesce(cliente_fornecedor.fonecelular,'') as fone1,
      cidades_ibge.descrcidade as cidade,
      0 as idoperacao,
      cast('' as varchar(3)) as modelo
	FROM
      orcamento left join cidades_ibge on
				cidades_ibge.idcidade = orcamento.idcidade,
      orcamento_pre_nota,
      cliente_fornecedor
	WHERE
      ( orcamento.idorcamento = orcamento_pre_nota.idorcamento ) and
      ( orcamento.idempresa = orcamento_pre_nota.idempresaorcamento ) and
      ( cliente_fornecedor.idclifor = orcamento.idclifor ) and
      ( ( orcamento_pre_nota.idempresaorcamento = :ra_idempresa ) and
      ( orcamento_pre_nota.idplanilhaprenota = :ra_idplanilha ) )
) AS nota
