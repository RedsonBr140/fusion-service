// Única porta de saída deste app — monolito, uma tool só, então não há
// razão para separar "api genérica" de "api da tool" como meta-natal fazia.
// Sessão própria (não cookie): token de `Authorization: Bearer`, persistido
// em localStorage pra sobreviver a reload de aba — a validade de ~12h é do
// próprio token (auth/tokens.py), não de uma sessão no servidor, então
// guardar e reusar é seguro. `useFusionServiceAuth` confere contra `/api/me`
// no carregamento, pra não entrar "logado" com um token expirado ou de
// usuário desativado na allow-list.

import type {
  AjudanteFusion,
  AppConfig,
  CandidatoPessoaCiss,
  CargaResumo,
  ConfiguracoesAdmin,
  EmpresaEstoque,
  UsuarioAllowList,
  UsuarioSessao,
  DetalheRastreio,
  EnvioAutomaticoEstado,
  ListagemRastreio,
  ResultadoCicloRastreio,
  ExecucaoEnvioAutomatico,
  ItemFilaFusion,
  ItemFilaPreCargaFusion,
  Metricas,
  MotoristaFusion,
  PreCargaResumo,
  PreviewCargaFusion,
  PreviewPreCargaFusion,
  ReenvioPedidoCargaFusion,
  ResultadoCicloManual,
  ResultadoEnvioCargaFusion,
  ResultadoReenvioPedidoCargaFusion,
  SelecaoEnvioCargaFusion,
  SelecaoEnvioPreCargaFusion,
  VeiculoFusion,
} from "@/types";

export class ApiError extends Error {
  status: number;
  corpo: unknown;

  constructor(status: number, message: string, corpo: unknown) {
    super(message);
    this.status = status;
    this.corpo = corpo;
  }
}

const TOKEN_STORAGE_KEY = "fusion_service_token";

function lerTokenPersistido(): string | null {
  try {
    return localStorage.getItem(TOKEN_STORAGE_KEY);
  } catch {
    // Storage bloqueado (aba privada, política do navegador) — sessão
    // volta a durar só a aba, como era antes.
    return null;
  }
}

let token: string | null = lerTokenPersistido();

export function getToken(): string | null {
  return token;
}

export function setToken(novoToken: string | null): void {
  token = novoToken;
  try {
    if (novoToken) localStorage.setItem(TOKEN_STORAGE_KEY, novoToken);
    else localStorage.removeItem(TOKEN_STORAGE_KEY);
  } catch {
    // Mesmo bloqueio acima — a sessão em memória ainda funciona.
  }
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
    ...(init.headers as Record<string, string> | undefined),
  };
  if (token) headers.Authorization = `Bearer ${token}`;

  const response = await fetch(path, { ...init, headers });

  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new ApiError(response.status, body.error ?? "Erro inesperado.", body);
  }

  if (response.status === 204) {
    return undefined as T;
  }

  return response.json() as Promise<T>;
}

// --- Autenticação --------------------------------------------------------

export function login(
  username: string,
  password: string
): Promise<{ token: string; user: UsuarioSessao }> {
  return request("/api/login", {
    method: "POST",
    body: JSON.stringify({ username, password }),
  });
}

/** Confere se o token guardado ainda é válido (não expirou, não foi
 * desativado na allow-list) e devolve quem está logado — usado só no
 * carregamento da página, pra restaurar a sessão sem pedir login de novo. */
export function getMe(): Promise<{ user: UsuarioSessao }> {
  return request("/api/me");
}

/** Sem sessão — a barra de status usa pra mostrar se o backend responde. */
export function getHealth(): Promise<{ status: string }> {
  return request("/api/health");
}

// --- Setup inicial (sem sessão) -------------------------------------------

export function getSetupStatus(): Promise<{ necessario: boolean; ciss_api_url: string | null }> {
  return request("/api/setup");
}

export function concluirSetup(dados: {
  token: string;
  ciss_api_url: string;
  ciss_ca_bundle?: string;
  username: string;
  password: string;
  name?: string;
}): Promise<{ token: string; user: UsuarioSessao }> {
  return request("/api/setup", { method: "POST", body: JSON.stringify(dados) });
}

// --- Administração (só admin) ---------------------------------------------

export function getConfiguracoes(): Promise<ConfiguracoesAdmin> {
  return request("/api/admin/configuracoes");
}

export function salvarConfiguracoes(
  valores: Record<string, string | boolean | null>,
  confirmarPerigosos = false
): Promise<ConfiguracoesAdmin & { alteradas: string[] }> {
  return request("/api/admin/configuracoes", {
    method: "PUT",
    body: JSON.stringify({ valores, confirmar_perigosos: confirmarPerigosos || undefined }),
  });
}

export function reiniciarWorkers(): Promise<{ status: string }> {
  return request("/api/admin/reiniciar", { method: "POST" });
}

export function getUsuarios(): Promise<{ usuarios: UsuarioAllowList[] }> {
  return request("/api/usuarios");
}

export function concederUsuario(dados: {
  username: string;
  ciss_code: string;
  name: string;
}): Promise<{ usuario: UsuarioAllowList }> {
  return request("/api/usuarios", { method: "POST", body: JSON.stringify(dados) });
}

export function alterarUsuario(
  username: string,
  mudanca: { active?: boolean; admin?: boolean }
): Promise<{ usuario: UsuarioAllowList }> {
  return request(`/api/usuarios/${encodeURIComponent(username)}`, {
    method: "PATCH",
    body: JSON.stringify(mudanca),
  });
}

export function getAppConfig(): Promise<AppConfig> {
  return request("/api/config");
}

export function logout(): Promise<void> {
  return request("/api/logout", { method: "POST" });
}

// --- Cargas ------------------------------------------------------------

export function getCargasFusion(
  dataInicial: string,
  dataFinal: string,
  limite = 100,
  idEmpresa?: number | null,
  // false mostra também carga já enviada (de verdade ou marcada
  // manualmente) — omitido/true esconde, o padrão do backend.
  ocultarEnviadas = true,
  // false também mostra cargas de local de retirada sem a integração
  // Fusion marcada (ex. venda balcão/"FR CAIXA") — omitido/true esconde,
  // o padrão do backend (LOCAL_RETIRADA.FLAGUTILIZAINTEGRACAOFUSION).
  apenasFusion = true
): Promise<{ cargas: CargaResumo[] }> {
  const parametros = new URLSearchParams({
    data_inicial: dataInicial,
    data_final: dataFinal,
    limite: String(limite),
    ocultar_enviadas: ocultarEnviadas ? "1" : "0",
    apenas_fusion: apenasFusion ? "1" : "0",
  });
  if (idEmpresa != null) parametros.set("id_empresa", String(idEmpresa));
  return request(`/api/cargas?${parametros}`);
}

export function getEmpresasCargasFusion(): Promise<{ empresas: EmpresaEstoque[] }> {
  return request("/api/empresas");
}

/** Acha a carga a partir do código ("1_22144395"), do pedido (IDORCAMENTO,
 * ex. "616139") ou da NF ("166105-2") — qualquer um dos três. */
export function buscarCargaFusionPorDocumento(
  termo: string
): Promise<{ id_empresa: number; id_planilha: number }> {
  return request(`/api/cargas/busca-documento?termo=${encodeURIComponent(termo)}`);
}

export function getCargaFusionPreview(
  idEmpresa: number,
  idPlanilha: number,
  selecao: SelecaoEnvioCargaFusion = {}
): Promise<PreviewCargaFusion> {
  const parametros = new URLSearchParams();
  if (selecao.motoristaCodigoErp != null) parametros.set("motorista_codigo_erp", selecao.motoristaCodigoErp);
  if (selecao.veiculoCodigoErp != null) parametros.set("veiculo_codigo_erp", selecao.veiculoCodigoErp);
  if (selecao.itens != null) parametros.set("itens", selecao.itens.join(","));
  if (selecao.dtSaida != null) parametros.set("dt_saida", selecao.dtSaida);
  const query = parametros.toString();
  return request(`/api/cargas/${idEmpresa}/${idPlanilha}${query ? `?${query}` : ""}`);
}

export function enviarCargaFusion(
  idEmpresa: number,
  idPlanilha: number,
  selecao: SelecaoEnvioCargaFusion = {},
  // true reenvia mesmo com a carga já marcada como enviada — sem isso o
  // backend recusa sem chamar o Fusion de novo.
  forcar = false
): Promise<ResultadoEnvioCargaFusion> {
  return request(`/api/cargas/${idEmpresa}/${idPlanilha}/enviar`, {
    method: "POST",
    body: JSON.stringify({
      motorista_codigo_erp: selecao.motoristaCodigoErp ?? undefined,
      veiculo_codigo_erp: selecao.veiculoCodigoErp ?? undefined,
      itens: selecao.itens ?? undefined,
      dt_saida: selecao.dtSaida ?? undefined,
      forcar: forcar || undefined,
    }),
  });
}

export function marcarCargaFusionIntegrada(
  idEmpresa: number,
  idPlanilha: number
): Promise<{ fila: ItemFilaFusion }> {
  return request(`/api/cargas/${idEmpresa}/${idPlanilha}/marcar-integrada`, { method: "POST" });
}

/** Cancela no Fusion (cancelaCarga) uma carga já enviada — só carga, nunca
 * pré-carga. O romaneio fica Cancelado no Fusion e as entregas voltam soltas. */
export function cancelarCargaFusion(
  idEmpresa: number,
  idPlanilha: number
): Promise<{ status: "cancelada"; fila: ItemFilaFusion }> {
  return request(`/api/cargas/${idEmpresa}/${idPlanilha}/cancelar`, { method: "POST" });
}

/** Reenvio manual avulso de um pedido dentro de uma carga já enviada —
 * cross-docking. Só `saveEntregaServico` (`podeformarcarga: "S"`), nunca
 * `saveCarga` de novo: fica disponível na tela "Formação de carga" do
 * próprio Fusion pra um despachante formar a carga da perna seguinte.
 * `idPedidoOrigem` é IDPLANILHADOCORI (a pré-nota), não IDORCAMENTO.
 * Cada chamada é um reenvio novo, com `pedido_erp` próprio — nunca
 * sobrescreve um reenvio anterior. */
export function reenviarPedidoCargaFusionSolto(
  idEmpresa: number,
  idPlanilha: number,
  idPedidoOrigem: number,
  itens?: number[] | null
): Promise<ResultadoReenvioPedidoCargaFusion> {
  return request(
    `/api/cargas/${idEmpresa}/${idPlanilha}/pedidos/${idPedidoOrigem}/reenviar-solta`,
    { method: "POST", body: JSON.stringify({ itens: itens ?? undefined }) }
  );
}

export function getReenviosCargaFusion(
  idEmpresa: number,
  idPlanilha: number
): Promise<{ reenvios: ReenvioPedidoCargaFusion[] }> {
  return request(`/api/cargas/${idEmpresa}/${idPlanilha}/reenvios`);
}

export function getFilaCargasFusion(todas = false): Promise<{ fila: ItemFilaFusion[] }> {
  return request(`/api/fila${todas ? "?todas=1" : ""}`);
}

export function removerDaFilaCargasFusion(id: number): Promise<void> {
  return request(`/api/fila/${id}`, { method: "DELETE" });
}

// --- Pré-cargas ----------------------------------------------------------

export function getPreCargasFusion(
  dataInicial: string,
  dataFinal: string,
  limite = 100,
  idEmpresa?: number | null,
  ocultarEnviadas = true,
  apenasFusion = true
): Promise<{ pre_cargas: PreCargaResumo[] }> {
  const parametros = new URLSearchParams({
    data_inicial: dataInicial,
    data_final: dataFinal,
    limite: String(limite),
    ocultar_enviadas: ocultarEnviadas ? "1" : "0",
    apenas_fusion: apenasFusion ? "1" : "0",
  });
  if (idEmpresa != null) parametros.set("id_empresa", String(idEmpresa));
  return request(`/api/pre-cargas?${parametros}`);
}

export function getPreCargaFusionPreview(
  idEmpresa: number,
  idPrecarga: number,
  selecao: SelecaoEnvioPreCargaFusion = {}
): Promise<PreviewPreCargaFusion> {
  const parametros = new URLSearchParams();
  if (selecao.motoristaCodigoErp != null) parametros.set("motorista_codigo_erp", selecao.motoristaCodigoErp);
  if (selecao.veiculoCodigoErp != null) parametros.set("veiculo_codigo_erp", selecao.veiculoCodigoErp);
  if (selecao.itens != null) parametros.set("itens", selecao.itens.join(","));
  if (selecao.dtSaida != null) parametros.set("dt_saida", selecao.dtSaida);
  const query = parametros.toString();
  return request(`/api/pre-cargas/${idEmpresa}/${idPrecarga}${query ? `?${query}` : ""}`);
}

export function enviarPreCargaFusion(
  idEmpresa: number,
  idPrecarga: number,
  selecao: SelecaoEnvioPreCargaFusion = {},
  forcar = false
): Promise<ResultadoEnvioCargaFusion> {
  return request(`/api/pre-cargas/${idEmpresa}/${idPrecarga}/enviar`, {
    method: "POST",
    body: JSON.stringify({
      motorista_codigo_erp: selecao.motoristaCodigoErp ?? undefined,
      veiculo_codigo_erp: selecao.veiculoCodigoErp ?? undefined,
      itens: selecao.itens ?? undefined,
      dt_saida: selecao.dtSaida ?? undefined,
      forcar: forcar || undefined,
    }),
  });
}

/** Modo "solto": só `saveEntregaServico`, nunca `saveCarga` — o pedido
 * fica disponível pra agrupamento manual na tela "Formação de carga" do
 * próprio Fusion, em vez de já chegar empacotado num `cargas[]`. Só
 * permitido quando o preview devolve `permite_envio_solto` (pré-carga
 * de pedido único) — sem motorista/veículo/dt_saida, que não existem
 * nesse modo. */
export function enviarPreCargaFusionSolta(
  idEmpresa: number,
  idPrecarga: number,
  itens?: string[] | null,
  forcar = false
): Promise<ResultadoEnvioCargaFusion> {
  return request(`/api/pre-cargas/${idEmpresa}/${idPrecarga}/enviar-solta`, {
    method: "POST",
    body: JSON.stringify({
      itens: itens ?? undefined,
      forcar: forcar || undefined,
    }),
  });
}

export function getFilaPreCargasFusion(todas = false): Promise<{ fila: ItemFilaPreCargaFusion[] }> {
  return request(`/api/pre-cargas/fila${todas ? "?todas=1" : ""}`);
}

export function removerDaFilaPreCargasFusion(id: number): Promise<void> {
  return request(`/api/pre-cargas/fila/${id}`, { method: "DELETE" });
}

export function getEnvioAutomaticoEstado(): Promise<EnvioAutomaticoEstado> {
  return request("/api/pre-cargas/envio-automatico");
}

export function pausarEnvioAutomatico(): Promise<EnvioAutomaticoEstado> {
  return request("/api/pre-cargas/envio-automatico/pausar", { method: "POST" });
}

export function retomarEnvioAutomatico(): Promise<EnvioAutomaticoEstado> {
  return request("/api/pre-cargas/envio-automatico/retomar", { method: "POST" });
}

export function executarCicloAgora(): Promise<ResultadoCicloManual> {
  return request("/api/pre-cargas/envio-automatico/executar-agora", { method: "POST" });
}

export function getMetricas(dias = 14): Promise<Metricas> {
  return request(`/api/metricas?dias=${dias}`);
}

export function getExecucoesEnvioAutomatico(
  limite = 50
): Promise<{ execucoes: ExecucaoEnvioAutomatico[] }> {
  return request(`/api/pre-cargas/envio-automatico/execucoes?limite=${limite}`);
}

// --- Veículo e motorista: ao vivo no Fusion, sem cadastro local ------------

/** Busca ao vivo no portal do Fusion, por placa ou descrição — veículo não
 * tem cadastro local. `termo` vazio devolve lista vazia. */
export function getVeiculosFusion(termo = ""): Promise<{ veiculos: VeiculoFusion[] }> {
  return request(`/api/veiculos?termo=${encodeURIComponent(termo)}`);
}

/** Busca ao vivo no portal do Fusion, por nome — motorista não tem
 * cadastro local. `termo` vazio devolve lista vazia. */
export function getMotoristasFusion(termo = ""): Promise<{ motoristas: MotoristaFusion[] }> {
  return request(`/api/motoristas?termo=${encodeURIComponent(termo)}`);
}

// --- Ajudantes ---------------------------------------------------------

export function getAjudantesFusion(todos = false): Promise<{ ajudantes: AjudanteFusion[] }> {
  return request(`/api/ajudantes${todos ? "?todos=1" : ""}`);
}

export function criarAjudanteFusion(
  dados: Partial<AjudanteFusion>
): Promise<{ ajudante: AjudanteFusion }> {
  return request("/api/ajudantes", { method: "POST", body: JSON.stringify(dados) });
}

export function atualizarAjudanteFusion(
  id: number,
  dados: Partial<AjudanteFusion>
): Promise<{ ajudante: AjudanteFusion }> {
  return request(`/api/ajudantes/${id}`, { method: "PUT", body: JSON.stringify(dados) });
}

export function getCandidatosAjudanteFusion(
  termo: string
): Promise<{ candidatos: CandidatoPessoaCiss[] }> {
  return request(`/api/ajudantes/candidatos?termo=${encodeURIComponent(termo)}`);
}

export function sincronizarAjudanteFusion(id: number): Promise<{ ajudante: AjudanteFusion }> {
  return request(`/api/ajudantes/${id}/sincronizar`, { method: "POST" });
}

// --- Rastreio Fusion → CISS (getIntErp → DBA.CARGAS_FUSION_TRACK) -------

export function getRastreio(status?: string): Promise<ListagemRastreio> {
  const query = status ? `?status=${encodeURIComponent(status)}` : "";
  return request(`/api/rastreio/int-erp${query}`);
}

export function getItemRastreio(id: number): Promise<DetalheRastreio> {
  return request(`/api/rastreio/int-erp/${id}`);
}

/** DESTRUTIVO do lado do Fusion: getIntErp tira da fila o que devolve. */
export function executarRastreioAgora(): Promise<ResultadoCicloRastreio> {
  return request("/api/rastreio/int-erp/executar-agora", { method: "POST" });
}

// --- Entrega Depósito (geração de pré-carga no CISS) ----------------------

export type LinhaCiss = Record<string, string | number | null>;

export interface PreCargaGerada {
  id_empresa: number;
  id_precarga: number;
  descricao: string;
  usuario?: string | null;
  criado_em?: string | null;
  itens?: number | null;
  documentos?: number | null;
  nao_aplicavel_em?: string | null;
  nao_aplicavel_por?: string | null;
}

export interface LoteEntregaDeposito {
  id: number;
  id_empresa: number;
  codigo_erp: string;
  usuario: string;
  status: "GERADO" | "ENVIADO" | "FALHA";
  motivo: string | null;
  motorista_codigo_erp: string | null;
  motorista_nome: string | null;
  veiculo_codigo_erp: string | null;
  veiculo_descricao: string | null;
  tentativas: number;
  /** Romaneio do Fusion (t10_id) e roteirização automática (atualizaSeqRomaneio). */
  romaneio_id: number | null;
  roteirizado_em: string | null;
  roteirizacao_erro: string | null;
  criado_em: string | null;
  enviado_em: string | null;
  pre_cargas: PreCargaGerada[];
  cargas?: CargaEntregaDeposito[];
}

/** Carga já formada no CISS, oferecida no envio com "Mostrar Pré-cargas e Cargas". */
export interface CargaEntregaDeposito {
  id_empresa: number;
  id_planilha: number;
  descricao: string;
  motorista?: string | null;
  placa?: string | null;
  criado_em?: string | null;
}

export interface FiltrosEntregaDeposito {
  empresas_estoque: number[];
  empresas_venda: number[];
  cidades: number[];
  regioes: number[];
  locais_retirada: number[];
  data_inicial: string;
  data_final: string;
  tipo_busca: "E" | "P";
  hora_inicial: string;
  hora_final: string;
  tipo_documento: string;
  canal_venda: string;
  documento: string;
  // Filtros Avançados
  id_clifor: string;
  bairro: string;
  endereco: string;
  subprodutos: string;
  cep_inicial: string;
  cep_final: string;
  listas_presente: string;
}

export interface ItemGravarPreCarga {
  id_empresa_venda: number;
  id_planilha: number;
  id_produto: number;
  id_subproduto: number;
  numsequencia: number;
  id_local_retirada: number;
  id_empresa_estoque: number;
  tipo_documento: string;
  quantidade: string;
}

export function getCadastrosEntregaDeposito(): Promise<{
  locais: LinhaCiss[];
  regioes: LinhaCiss[];
  canais_venda: LinhaCiss[];
  perfis_frete: LinhaCiss[];
}> {
  return request("/api/entrega-deposito/cadastros");
}

export function buscarCidadesEntregaDeposito(termo: string): Promise<{ cidades: LinhaCiss[] }> {
  return request(`/api/entrega-deposito/cidades?termo=${encodeURIComponent(termo)}`);
}

export function pesquisarEntregaDeposito(filtros: FiltrosEntregaDeposito): Promise<{ documentos: LinhaCiss[] }> {
  const lista = (v: string) =>
    v
      .split(/[,; ]+/)
      .map((x) => x.trim())
      .filter(Boolean);
  return request("/api/entrega-deposito/pesquisa", {
    method: "POST",
    body: JSON.stringify({
      ...filtros,
      subprodutos: lista(filtros.subprodutos),
      listas_presente: lista(filtros.listas_presente),
    }),
  });
}

export function getProdutosEntregaDeposito(dados: {
  id_empresa_estoque: number;
  id_planilha: number;
  tipo_documento: string;
  locais_retirada: number[];
}): Promise<{ produtos: LinhaCiss[]; outros: LinhaCiss[] }> {
  return request("/api/entrega-deposito/produtos", { method: "POST", body: JSON.stringify(dados) });
}

export function gravarPreCargaEntregaDeposito(dados: {
  descricao: string;
  itens: ItemGravarPreCarga[];
}): Promise<{ pre_carga: PreCargaGerada }> {
  return request("/api/entrega-deposito/gravar", { method: "POST", body: JSON.stringify(dados) });
}

export function getPreCargasEntregaDeposito(comCargas = false): Promise<{
  pre_cargas: PreCargaGerada[];
  cargas: CargaEntregaDeposito[];
  nao_aplicaveis: PreCargaGerada[];
  lotes: LoteEntregaDeposito[];
}> {
  return request(`/api/entrega-deposito/pre-cargas${comCargas ? "?cargas=1" : ""}`);
}

export interface MovimentoEntrega {
  cabecalho: LinhaCiss[];
  situacao: LinhaCiss[];
  pendentes: LinhaCiss[];
  retirados: LinhaCiss[];
  devolvidos: LinhaCiss[];
  devolucao_nota: LinhaCiss[];
}

/** Botão "Movimento de Entrega": o relatório "Movimento de Entrega
 *  Avançado" do CISSPoder para um documento da grade. */
export function getMovimentoEntrega(dados: {
  id_empresa: number;
  id_planilha: number;
  id_documento: number;
  serie: string;
  tipo_documento: string;
}): Promise<MovimentoEntrega> {
  return request("/api/entrega-deposito/movimento-entrega", { method: "POST", body: JSON.stringify(dados) });
}

/** Tira (ou devolve, com `nao_aplicavel: false`) pré-cargas desta tela do
 *  envio ao Fusion. Nada muda no CISS. */
export function marcarNaoAplicavelEntregaDeposito(dados: {
  pre_cargas: { id_empresa: number; id_precarga: number }[];
  nao_aplicavel: boolean;
}): Promise<{ alteradas: number }> {
  return request("/api/entrega-deposito/pre-cargas/nao-aplicavel", { method: "POST", body: JSON.stringify(dados) });
}

export interface EnvioEntregaDeposito {
  pre_cargas?: { id_empresa: number; id_precarga: number }[];
  cargas?: { id_empresa: number; id_planilha: number }[];
  motorista_codigo_erp?: string | null;
  veiculo_codigo_erp?: string | null;
  dt_saida?: string | null;
  forcar?: boolean;
}

export interface ResultadoEnvioEntregaDeposito {
  status: string;
  motivo?: string;
  avisos?: string[];
  roteirizacao?: { status: string; motivo?: string; romaneio_id?: number | null };
  lote?: LoteEntregaDeposito;
}

export function previewEnvioEntregaDeposito(
  dados: EnvioEntregaDeposito,
): Promise<{ pedidos: number; avisos: string[]; avisos_bloqueantes: string[] }> {
  return request("/api/entrega-deposito/envio/preview", { method: "POST", body: JSON.stringify(dados) });
}

export function enviarEntregaDeposito(dados: EnvioEntregaDeposito): Promise<ResultadoEnvioEntregaDeposito> {
  return request("/api/entrega-deposito/envio", { method: "POST", body: JSON.stringify(dados) });
}

/** Repete a roteirização no Fusion de um lote já enviado. */
export function roteirizarLoteEntregaDeposito(id: number): Promise<ResultadoEnvioEntregaDeposito> {
  return request(`/api/entrega-deposito/lotes/${id}/roteirizar`, { method: "POST" });
}

export function reenviarLoteEntregaDeposito(
  id: number,
  dados: EnvioEntregaDeposito,
): Promise<ResultadoEnvioEntregaDeposito> {
  return request(`/api/entrega-deposito/lotes/${id}/enviar`, { method: "POST", body: JSON.stringify(dados) });
}
