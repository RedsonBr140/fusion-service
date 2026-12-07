"""Heartbeat ao Fusion (`set_dt_ult_int_erp.php`) a cada 5 minutos.

Antes ia no fim de cada ciclo do envio automático de pré-carga — atrelado
ao ritmo e à saúde do ciclo (pausado ou travado, parava de avisar). É um
heartbeat de verdade: o servidor do Fusion grava a hora em que recebeu o
aviso, então só importa que chegue com regularidade (decisão do negócio,
2026-12-07).

Os 2 workers do gunicorn têm cada um o seu scheduler: a chave no Redis
(`SET NX EX`) deixa só um aviso passar por intervalo, o outro tick pula.
Expira um pouco antes do intervalo pra uma deriva pequena entre os ticks
não fazer um intervalo inteiro passar sem aviso.
"""

from __future__ import annotations

import logging

logger = logging.getLogger(__name__)

INTERVALO_SEGUNDOS = 300
CHAVE_REDIS = "fusion-service:heartbeat-fusion"
_VALIDADE_CHAVE_SEGUNDOS = INTERVALO_SEGUNDOS - 30


def executar(redis_client, fusion_client) -> dict:
    """Nunca levanta exceção: um heartbeat perdido só vira `warning` no
    log — o próximo tick tenta de novo."""
    if fusion_client is None:
        return {"status": "fusion_nao_configurado"}
    try:
        if not redis_client.set(CHAVE_REDIS, "1", nx=True, ex=_VALIDADE_CHAVE_SEGUNDOS):
            return {"status": "pulado", "motivo": "aviso já enviado por outro worker neste intervalo"}
    except Exception:
        logger.warning("Redis indisponível no heartbeat; enviando sem deduplicar", exc_info=True)
    try:
        fusion_client.avisar_vivo()
    except Exception:
        logger.warning("Falha ao avisar heartbeat (set_dt_ult_int_erp) ao Fusion", exc_info=True)
        return {"status": "falha"}
    return {"status": "enviado"}
