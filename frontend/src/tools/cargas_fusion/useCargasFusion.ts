import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  buscarCargaFusionPorDocumento,
  cancelarCargaFusion,
  enviarCargaFusion,
  getAppConfig,
  getCargaFusionPreview,
  getCargasFusion,
  getEmpresasCargasFusion,
  getReenviosCargaFusion,
  marcarCargaFusionIntegrada,
  reenviarPedidoCargaFusionSolto,
} from "@/api";
import type { SelecaoEnvioCargaFusion } from "@/types";

/** Flags de `.env` (`GET /api/config`) — hoje só `mostrar_cargas_ciss`,
 * que decide se a aba de carga real (CISS) aparece no frontend. */
export function useAppConfig(habilitado = true) {
  return useQuery({
    queryKey: ["app-config"],
    queryFn: getAppConfig,
    // /api/config exige sessão — sem isto, a tela de login/setup disparava
    // um 401 inútil (e o cache ficava com erro até o reload).
    enabled: habilitado,
  });
}

export function useBuscarCargaPorDocumento() {
  return useMutation({
    mutationFn: (termo: string) => buscarCargaFusionPorDocumento(termo),
  });
}

export function useBuscarCargas() {
  return useMutation({
    mutationFn: ({
      dataInicial,
      dataFinal,
      idEmpresa,
      ocultarEnviadas,
      apenasFusion,
    }: {
      dataInicial: string;
      dataFinal: string;
      idEmpresa?: number | null;
      ocultarEnviadas?: boolean;
      apenasFusion?: boolean;
    }) =>
      getCargasFusion(dataInicial, dataFinal, 100, idEmpresa, ocultarEnviadas, apenasFusion).then(
        (r) => r.cargas
      ),
  });
}

export function useEmpresasCargasFusion() {
  return useQuery({
    queryKey: ["cargas-fusion", "empresas"],
    queryFn: async () => (await getEmpresasCargasFusion()).empresas,
  });
}

/** `selecao` entra na query key — mudar motorista/veículo/itens escolhidos
 * busca uma prévia nova, já refletindo a escolha. */
export function useCargaPreview(
  selecionada: { idEmpresa: number; idPlanilha: number } | null,
  selecao: SelecaoEnvioCargaFusion = {}
) {
  return useQuery({
    queryKey: [
      "cargas-fusion",
      "preview",
      selecionada?.idEmpresa,
      selecionada?.idPlanilha,
      selecao.motoristaCodigoErp,
      selecao.veiculoCodigoErp,
      selecao.itens?.join(","),
      selecao.dtSaida,
    ],
    queryFn: () => getCargaFusionPreview(selecionada!.idEmpresa, selecionada!.idPlanilha, selecao),
    enabled: selecionada !== null,
  });
}

export function useEnviarCarga() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({
      idEmpresa,
      idPlanilha,
      selecao,
      forcar,
    }: {
      idEmpresa: number;
      idPlanilha: number;
      selecao?: SelecaoEnvioCargaFusion;
      forcar?: boolean;
    }) => enviarCargaFusion(idEmpresa, idPlanilha, selecao, forcar),
    // Enviar pode criar ou resolver um item da fila — a lista e a prévia
    // (item_fila) saem de sincronia.
    onSuccess: (_dados, variaveis) => {
      queryClient.invalidateQueries({ queryKey: ["cargas-fusion", "fila"] });
      queryClient.invalidateQueries({
        queryKey: ["cargas-fusion", "preview", variaveis.idEmpresa, variaveis.idPlanilha],
      });
    },
  });
}

/** Histórico de reenvios avulsos (cross-docking) já feitos pra esta carga. */
export function useReenviosCarga(selecionada: { idEmpresa: number; idPlanilha: number } | null) {
  return useQuery({
    queryKey: ["cargas-fusion", "reenvios", selecionada?.idEmpresa, selecionada?.idPlanilha],
    queryFn: async () =>
      (await getReenviosCargaFusion(selecionada!.idEmpresa, selecionada!.idPlanilha)).reenvios,
    enabled: selecionada !== null,
  });
}

/** Reenvio manual avulso de um pedido dentro de uma carga já enviada —
 * cross-docking, ver `reenviarPedidoCargaFusionSolto`. */
export function useReenviarPedidoCargaSolto() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({
      idEmpresa,
      idPlanilha,
      idPedidoOrigem,
      itens,
    }: {
      idEmpresa: number;
      idPlanilha: number;
      idPedidoOrigem: number;
      itens?: number[] | null;
    }) => reenviarPedidoCargaFusionSolto(idEmpresa, idPlanilha, idPedidoOrigem, itens),
    onSuccess: (_dados, variaveis) => {
      queryClient.invalidateQueries({
        queryKey: ["cargas-fusion", "reenvios", variaveis.idEmpresa, variaveis.idPlanilha],
      });
    },
  });
}

export function useCancelarCarga() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({ idEmpresa, idPlanilha }: { idEmpresa: number; idPlanilha: number }) =>
      cancelarCargaFusion(idEmpresa, idPlanilha),
    onSuccess: (_dados, variaveis) => {
      queryClient.invalidateQueries({ queryKey: ["cargas-fusion", "fila"] });
      queryClient.invalidateQueries({
        queryKey: ["cargas-fusion", "preview", variaveis.idEmpresa, variaveis.idPlanilha],
      });
    },
  });
}

export function useMarcarCargaIntegrada() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({ idEmpresa, idPlanilha }: { idEmpresa: number; idPlanilha: number }) =>
      marcarCargaFusionIntegrada(idEmpresa, idPlanilha),
    onSuccess: (_dados, variaveis) => {
      queryClient.invalidateQueries({ queryKey: ["cargas-fusion", "fila"] });
      queryClient.invalidateQueries({
        queryKey: ["cargas-fusion", "preview", variaveis.idEmpresa, variaveis.idPlanilha],
      });
    },
  });
}
