"""cargas_fusion/heartbeat.py — `fakeredis`, nenhuma chamada ao Fusion."""

import fakeredis

from cargas_fusion import heartbeat


class FusionFalso:
    def __init__(self, falha: Exception | None = None):
        self.chamadas = 0
        self.falha = falha

    def avisar_vivo(self):
        self.chamadas += 1
        if self.falha:
            raise self.falha


def test_envia_uma_vez_por_intervalo_entre_workers():
    redis_client = fakeredis.FakeRedis()
    fusion = FusionFalso()

    assert heartbeat.executar(redis_client, fusion)["status"] == "enviado"
    assert heartbeat.executar(redis_client, fusion)["status"] == "pulado"
    assert fusion.chamadas == 1
    assert 0 < redis_client.ttl(heartbeat.CHAVE_REDIS) < heartbeat.INTERVALO_SEGUNDOS


def test_envia_de_novo_depois_que_a_chave_expira():
    redis_client = fakeredis.FakeRedis()
    fusion = FusionFalso()

    heartbeat.executar(redis_client, fusion)
    redis_client.delete(heartbeat.CHAVE_REDIS)
    heartbeat.executar(redis_client, fusion)

    assert fusion.chamadas == 2


def test_falha_do_fusion_nao_propaga():
    fusion = FusionFalso(falha=RuntimeError("fora do ar"))

    assert heartbeat.executar(fakeredis.FakeRedis(), fusion)["status"] == "falha"


def test_sem_fusion_configurado_nao_faz_nada():
    assert heartbeat.executar(fakeredis.FakeRedis(), None)["status"] == "fusion_nao_configurado"


def test_redis_fora_do_ar_ainda_envia():
    class RedisQuebrado:
        def set(self, *a, **kw):
            raise ConnectionError("redis fora")

    fusion = FusionFalso()

    assert heartbeat.executar(RedisQuebrado(), fusion)["status"] == "enviado"
    assert fusion.chamadas == 1
