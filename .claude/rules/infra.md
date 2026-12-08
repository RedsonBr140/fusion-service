---
paths:
  - "cargas_fusion/heartbeat.py"
  - "integrations/discord.py"
  - "integrations/auditoria.py"
  - "config.py"
  - "configuracoes.py"
  - "auth/**"
  - "app.py"
  - "frontend/src/tools/cargas_fusion/AdministracaoSection.tsx"
  - "frontend/src/tools/cargas_fusion/SetupInicialForm.tsx"
---

# Heartbeat, Discord, configuração e setup inicial

Movido do `CLAUDE.md` raiz (carrega só ao mexer nos arquivos acima). As regras de "Regras que não se negociam" e "Armadilhas de produção" do raiz continuam valendo.

## Heartbeat ao Fusion: `set_dt_ult_int_erp.php` a cada 5 minutos

`FusionClient.avisar_vivo` → endpoint legado (não SOAP)
`{host}/php/webservice/set_dt_ult_int_erp.php`, só `senha_ws` +
`empresa_id`. **O servidor do Fusion grava a hora em que recebe o aviso**
(decisão do negócio, 2026-12-07) — não vai data. Roda sozinho a cada 5
minutos (`cargas_fusion/heartbeat.py`), não mais no fim do ciclo de envio
automático (pausado ou travado, o ciclo deixava de avisar). Ligado junto do
envio automático, os mesmos ambientes de antes. Chave `SET NX EX` no Redis:
um aviso por intervalo entre os workers. Falha só vira `warning` no log.

## Discord: dois canais — erros e atividade

Decisão do negócio (2026-11-26): o webhook que já existia
(`DISCORD_WEBHOOK_URL`) é o canal de **erros e avisos**; um segundo
(`DISCORD_WEBHOOK_ATIVIDADE_URL`) recebe **toda ação** da integração.

- **Erro** (`discord.erro`): vermelho, **com `@everyone`**.
- **Aviso** (`discord.aviso`): mesmo webhook de erros, amarelo, **sem
  menção** — algo pra alguém olhar, não algo quebrado: pré-carga
  multi-pedido ignorada, tipo de pendência do `getIntErp` não processado
  (ex. `T10_ROMANEIO_CANCELA_CARGA`), entrega com formato de pedido
  desconhecido ou que está em outro romaneio. Cada um sai uma vez só
  (são estados terminais).
- Todo o resto vai com `allowed_mentions: {"parse": []}` explícito — texto
  vindo do CISS/Fusion dentro de um embed nunca vira ping. Erro e aviso
  **nunca dividem a mesma mensagem** na fila (`@everyone` vale pra
  mensagem inteira).
Tudo sai como embed (`integrations/discord.py::montar_embed` — cor por
tipo, autor, campos, rodapé com o hostname pra distinguir local de
produção).

- **Atividade é capturada na fronteira, não em cada call site**:
  `integrations/auditoria.py::ClienteAuditado` envolve `FusionClient` e
  `CissEscritaClient` em `create_app`, então rota manual, ciclo
  automático e rastreio caem no mesmo lugar. Só ação entra (escritas,
  `getIntErp` que consumiu algo, `setIntErp`); leitura e heartbeat não.
  Resposta de recusa do Fusion sem exceção (HTTP 200 com `msg`/`errors`/
  `"Erro..."`) sai amarela — heurística só de cor, nunca de negócio.
  Ação vinda de rota leva o usuário logado ("Por"); do scheduler,
  "automático".
- **Erro/aviso continuam decisão da camada de negócio**
  (`discord.erro`/`discord.aviso(url, ...)`): pendência não gravada/não
  confirmada (um embed por ciclo, não por pendência), falha/exceção do
  envio automático.
- **Fila em thread daemon** (`_Despachante`): até 10 embeds por mensagem,
  respeita 429 (`retry_after`) e o bucket do header. Motivo: no primeiro
  ciclo real, uma mensagem por pendência estourou o rate limit (HTTP 429).
  Fila é por processo (cada worker do gunicorn tem a sua); embed na fila
  se perde se o processo morrer — é notificação, não registro (o
  registro de verdade é o sqlite/CISS).
- **Nunca logar a URL do webhook** — carrega o token. Vazou via
  traceback do `requests.raise_for_status()` em log real (2026-11-26);
  `_postar` só loga tipo da exceção / status HTTP.

## Configuração em banco e setup inicial

Decisão do negócio (2026-11-27): a configuração saiu do `.env` pra tabela
`configuracoes` do sqlite (`configuracoes.py`), editada na aba
Administração. Só `config.CHAVES_INFRA` (`DATABASE_PATH`, `PORT`,
`REDIS_URL`, `LOG_LEVEL`) continua no ambiente. Regras:

- **Mesmos nomes de chave das antigas variáveis.** `config.load_config`
  monta a `Config` igual, a partir de `{**banco, **infra}`. Campo novo
  entra em `configuracoes.CAMPOS` (rótulo, grupo, tipo, `perigoso`), não
  em `.env.example`.
- **Lida uma vez no boot** (escolha do negócio: reinício, não reload ao
  vivo). Exceção única: `CISS_API_URL`/`CISS_CA_BUNDLE`, lidas a cada
  login (`auth/service.py::_default_authenticate`), senão concluir o
  setup inicial exigiria reinício. Não espalhar leitura ao vivo pra
  outras chaves: clients e schedulers são montados no `create_app`.
- **Boot tolerante, salvar estrito.** No boot (`load_config(...,
  estrito=False)`), valor inválido desliga só aquele grupo/flag com aviso.
  Derrubar o boot deixaria o pod em CrashLoop sem tela pra corrigir. Ao
  salvar (`configuracoes.salvar`), o conjunto inteiro passa pelo modo
  estrito antes de gravar qualquer coisa.
- **Flags "perigosas"** (`MOSTRAR_CARGAS_CISS`, `SOMENTE_PEDIDOS_SOLTOS`,
  `AUTO_ENVIO_PRE_CARGA_ATIVO`, `RASTREIO_INT_ERP_*`,
  `AUTO_ENVIO_PRE_CARGA_CORTE`) são editáveis pela tela (decisão do
  negócio), mas exigem `confirmar_perigosos` (409 sem isso), vão pro
  histórico e geram `discord.aviso`. Isso substitui a barreira antiga de
  "só com deploy". Quem liga a escrita no CISS agora é um admin na tela.
- **Segredo em texto puro no sqlite** (decisão do negócio). Mesmo assim:
  a API nunca devolve o valor de um campo `segredo`, o histórico grava
  `NULL` no lugar do valor, e o log de alteração cita só nomes de chave.
- **Semente do ambiente uma vez só** (`importar_ambiente`, marcador
  `_IMPORTADO_DO_AMBIENTE`): apagar um valor na tela não ressuscita o do
  Secret no próximo boot. `SECRET_KEY` também é importada (sessões
  sobrevivem) ou gerada.

**Setup inicial** (`auth/setup.py`): sem admin ativo, ninguém conseguia
entrar numa instalação nova (login exige allow-list, e só admin
concede). Enquanto não houver admin, o boot grava um token de uso único
em `setup-token.txt` ao lado do banco. **Nunca no log**, por causa da
regra de nenhum log registrar token: o log só diz o caminho. `/setup`
pede token + URL do CISS + login do CISS. Login continua só CISS, sem
senha local. Banco de antes dos admins também cai aqui: tem usuários mas
nenhum admin, e quem concluir é promovido.

**Admin** (`usuarios_locais.admin`, `auth/decorators.py::admin_required`):
papel conferido ao vivo no banco, nunca confiado ao token. Gerenciar a
allow-list virou só admin (antes, qualquer logado concedia). `alterar`
nunca deixa a instalação sem admin ativo: o setup só reabre num reinício.
