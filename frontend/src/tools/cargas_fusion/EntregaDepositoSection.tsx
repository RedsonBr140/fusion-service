import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CheckCircle2, LoaderCircle, PackagePlus, Search, Send, TriangleAlert } from "lucide-react";
import { useState } from "react";

import {
  ApiError,
  enviarLoteEntregaDeposito,
  gerarPreCargasEntregaDeposito,
  getEmpresasCargasFusion,
  getLocaisEntregaDeposito,
  getLotesEntregaDeposito,
  getProdutosEntregaDeposito,
  pesquisarEntregaDeposito,
  previewLoteEntregaDeposito,
  type FiltrosEntregaDeposito,
  type ItemGerarPreCarga,
  type LinhaCiss,
  type LoteEntregaDeposito,
} from "@/api";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { MotoristaPickerFusion } from "@/tools/cargas_fusion/MotoristaPickerFusion";
import { VeiculoPickerFusion } from "@/tools/cargas_fusion/VeiculoPickerFusion";
import type { MotoristaFusion, VeiculoFusion } from "@/types";

function erro(e: unknown): string | null {
  return e instanceof ApiError ? e.message : e ? "Erro inesperado." : null;
}

function hoje(deslocamentoDias = 0): string {
  const d = new Date();
  d.setDate(d.getDate() + deslocamentoDias);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

const num = (v: unknown) => Number(v ?? 0);
const chaveDoc = (d: LinhaCiss) => `${d.IDEMPRESABAIXAEST}|${d.IDEMPRESA}|${d.IDPLANILHA}|${d.TIPODOCUMENTO}`;
const chaveProd = (p: LinhaCiss) =>
  `${p.IDEMPRESA}|${p.IDPLANILHA}|${p.IDPRODUTO}|${p.IDSUBPRODUTO}|${p.NUMSEQUENCIA}|${p.IDLOCALRETIRADA}`;
const TIPOS: Record<string, string> = { N: "Nota fiscal", C: "Cupom", O: "Pedido", D: "Condicional" };

interface Selecionado {
  doc: LinhaCiss;
  descricao: string;
  produtos: LinhaCiss[] | null;
  quantidades: Record<string, string>;
}

function Erro({ texto }: { texto: string | null }) {
  if (!texto) return null;
  return <p className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive-text">{texto}</p>;
}

function Caixas({
  rotulo,
  opcoes,
  marcados,
  onMudar,
}: {
  rotulo: string;
  opcoes: { id: number; nome: string }[];
  marcados: number[];
  onMudar: (ids: number[]) => void;
}) {
  return (
    <fieldset className="flex flex-col gap-1">
      <legend className="mb-1 flex items-center gap-2 text-sm font-medium">
        {rotulo}
        <button type="button" className="text-xs text-muted-foreground underline" onClick={() => onMudar(opcoes.map((o) => o.id))}>
          todos
        </button>
        <button type="button" className="text-xs text-muted-foreground underline" onClick={() => onMudar([])}>
          nenhum
        </button>
      </legend>
      <div className="grid max-h-40 grid-cols-2 gap-x-3 overflow-y-auto rounded-md border border-border p-2 text-xs">
        {opcoes.map((o) => (
          <label key={o.id} className="flex items-center gap-1.5">
            <input
              type="checkbox"
              checked={marcados.includes(o.id)}
              onChange={(e) => onMudar(e.target.checked ? [...marcados, o.id] : marcados.filter((m) => m !== o.id))}
            />
            {o.id} · {o.nome}
          </label>
        ))}
      </div>
    </fieldset>
  );
}

export function EntregaDepositoSection() {
  const queryClient = useQueryClient();
  const empresas = useQuery({ queryKey: ["empresas"], queryFn: getEmpresasCargasFusion });
  const locais = useQuery({ queryKey: ["entrega-deposito-locais"], queryFn: getLocaisEntregaDeposito });
  const lotes = useQuery({ queryKey: ["entrega-deposito-lotes"], queryFn: getLotesEntregaDeposito });

  const [filtros, setFiltros] = useState<FiltrosEntregaDeposito>({
    empresas_estoque: [],
    empresas_venda: [],
    data_inicial: hoje(-30),
    data_final: hoje(),
    locais_retirada: [],
  });
  const [locaisIniciados, setLocaisIniciados] = useState(false);
  if (!locaisIniciados && locais.data) {
    setLocaisIniciados(true);
    setFiltros((f) => ({ ...f, locais_retirada: locais.data.locais.map((l) => num(l.IDLOCALRETIRADA)) }));
  }

  const pesquisa = useMutation({ mutationFn: pesquisarEntregaDeposito });
  const [selecao, setSelecao] = useState<Record<string, Selecionado>>({});
  const [aberto, setAberto] = useState<string | null>(null);
  const [erroProdutos, setErroProdutos] = useState<string | null>(null);

  async function carregarProdutos(doc: LinhaCiss) {
    const chave = chaveDoc(doc);
    setErroProdutos(null);
    try {
      const { produtos } = await getProdutosEntregaDeposito({
        id_empresa_estoque: num(doc.IDEMPRESABAIXAEST),
        id_planilha: num(doc.IDPLANILHA),
        tipo_documento: String(doc.TIPODOCUMENTO),
        locais_retirada: filtros.locais_retirada,
      });
      setSelecao((s) => {
        const atual = s[chave] ?? { doc, descricao: String(doc.DESCRICAO_SUGERIDA ?? ""), produtos: null, quantidades: {} };
        const quantidades = { ...atual.quantidades };
        for (const p of produtos) {
          const k = chaveProd(p);
          if (quantidades[k] === undefined) quantidades[k] = String(num(p.QTDSALDODISP));
        }
        return { ...s, [chave]: { ...atual, produtos, quantidades } };
      });
    } catch (e) {
      setErroProdutos(erro(e));
    }
  }

  function alternarDoc(doc: LinhaCiss, marcado: boolean) {
    const chave = chaveDoc(doc);
    if (!marcado) {
      setSelecao(({ [chave]: _, ...resto }) => resto);
      return;
    }
    setSelecao((s) => ({
      ...s,
      [chave]: { doc, descricao: String(doc.DESCRICAO_SUGERIDA ?? ""), produtos: null, quantidades: {} },
    }));
    setAberto(chave);
    void carregarProdutos(doc);
  }

  const gerar = useMutation({
    mutationFn: () =>
      gerarPreCargasEntregaDeposito(
        Object.values(selecao).map((sel) => ({
          descricao: sel.descricao,
          itens: (sel.produtos ?? [])
            .map(
              (p): ItemGerarPreCarga => ({
                id_empresa_venda: num(p.IDEMPRESA),
                id_planilha: num(p.IDPLANILHA),
                id_produto: num(p.IDPRODUTO),
                id_subproduto: num(p.IDSUBPRODUTO),
                numsequencia: num(p.NUMSEQUENCIA),
                id_local_retirada: num(p.IDLOCALRETIRADA),
                id_empresa_estoque: num(p.IDEMPRESABAIXAEST),
                tipo_documento: String(sel.doc.TIPODOCUMENTO),
                quantidade: sel.quantidades[chaveProd(p)] || "0",
              }),
            )
            .filter((i) => Number(i.quantidade) > 0),
        })),
      ),
    onSuccess: () => {
      setSelecao({});
      setAberto(null);
      void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-lotes"] });
      if (pesquisa.variables) pesquisa.mutate(pesquisa.variables);
    },
  });

  const listaEmpresas = (empresas.data?.empresas ?? []).map((e) => ({ id: e.id_empresa, nome: e.nome }));
  const listaLocais = (locais.data?.locais ?? []).map((l) => ({
    id: num(l.IDLOCALRETIRADA),
    nome: String(l.DESCRLOCALRETIRADA ?? "").trim(),
  }));
  const texto = (campo: keyof FiltrosEntregaDeposito) => ({
    value: (filtros[campo] as string | undefined) ?? "",
    onChange: (e: React.ChangeEvent<HTMLInputElement>) => setFiltros((f) => ({ ...f, [campo]: e.target.value })),
  });
  const documentos = pesquisa.data?.documentos ?? [];
  const selAberto = aberto ? selecao[aberto] : undefined;
  const qtdSelecionados = Object.keys(selecao).length;
  const carregando = Object.values(selecao).some((s) => s.produtos === null);

  return (
    <div className="flex flex-col gap-5">
      <section className="flex flex-col gap-3 rounded-md border border-border bg-card p-4">
        <h2 className="text-sm font-semibold">Filtros</h2>
        <div className="grid gap-3 md:grid-cols-3">
          <Caixas
            rotulo="Empresas de estoque"
            opcoes={listaEmpresas}
            marcados={filtros.empresas_estoque}
            onMudar={(ids) => setFiltros((f) => ({ ...f, empresas_estoque: ids }))}
          />
          <Caixas
            rotulo="Empresas de venda (opcional)"
            opcoes={listaEmpresas}
            marcados={filtros.empresas_venda}
            onMudar={(ids) => setFiltros((f) => ({ ...f, empresas_venda: ids }))}
          />
          <Caixas
            rotulo="Pontos de retirada"
            opcoes={listaLocais}
            marcados={filtros.locais_retirada}
            onMudar={(ids) => setFiltros((f) => ({ ...f, locais_retirada: ids }))}
          />
        </div>
        <div className="grid gap-3 md:grid-cols-6">
          <div className="flex flex-col gap-1">
            <Label htmlFor="ed-di">Data inicial</Label>
            <Input id="ed-di" type="date" {...texto("data_inicial")} />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="ed-df">Data final</Label>
            <Input id="ed-df" type="date" {...texto("data_final")} />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="ed-tipo">Tipo de documento</Label>
            <select
              id="ed-tipo"
              className="h-9 rounded-md border border-input bg-background px-2 text-sm"
              value={filtros.tipo_documento ?? ""}
              onChange={(e) => setFiltros((f) => ({ ...f, tipo_documento: e.target.value || undefined }))}
            >
              <option value="">Todos</option>
              {Object.entries(TIPOS).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </div>
          {(
            [
              ["numero_pedido", "Nº pedido"],
              ["numero_nota", "Nº nota/cupom"],
              ["numero_documento", "Nº documento"],
              ["id_clifor", "Cód. cliente"],
              ["bairro", "Bairro"],
              ["endereco", "Endereço"],
            ] as const
          ).map(([campo, rotulo]) => (
            <div key={campo} className="flex flex-col gap-1">
              <Label htmlFor={`ed-${campo}`}>{rotulo}</Label>
              <Input id={`ed-${campo}`} {...texto(campo)} />
            </div>
          ))}
        </div>
        <div className="flex items-center gap-3">
          <Button type="button" onClick={() => pesquisa.mutate(filtros)} disabled={pesquisa.isPending}>
            {pesquisa.isPending ? <LoaderCircle className="animate-spin" /> : <Search />}
            Pesquisar
          </Button>
          {pesquisa.isPending && <span className="text-xs text-muted-foreground">A consulta da tela original pode levar até um minuto.</span>}
        </div>
        <Erro texto={erro(pesquisa.error)} />
      </section>

      {pesquisa.isSuccess && (
        <section className="flex flex-col gap-2">
          <h2 className="text-sm font-semibold">Documentos ({documentos.length})</h2>
          <div className="overflow-x-auto rounded-md border border-border">
            <table className="w-full text-xs">
              <thead className="bg-muted text-left">
                <tr>
                  <th className="p-2" />
                  <th className="p-2">Tipo</th>
                  <th className="p-2">Documento</th>
                  <th className="p-2">Emp.</th>
                  <th className="p-2">Data</th>
                  <th className="p-2">Cliente</th>
                  <th className="p-2">Cidade / bairro</th>
                  <th className="p-2">Obs.</th>
                  <th className="p-2">Em pré-carga</th>
                </tr>
              </thead>
              <tbody>
                {documentos.map((d) => {
                  const k = chaveDoc(d);
                  return (
                    <tr
                      key={k}
                      className={`cursor-pointer border-t border-border ${aberto === k ? "bg-accent" : ""} ${d.FLAGENTREGABLOQUEADA === "T" ? "text-destructive-text" : ""}`}
                      onClick={() => {
                        setAberto(k);
                        if (!selecao[k]) void carregarProdutos(d);
                      }}
                    >
                      <td className="p-2" onClick={(e) => e.stopPropagation()}>
                        <input type="checkbox" checked={!!selecao[k]} onChange={(e) => alternarDoc(d, e.target.checked)} />
                      </td>
                      <td className="p-2">{String(d.TIPODOC ?? "").trim()}</td>
                      <td className="p-2">
                        {d.IDDOCUMENTO}
                        {d.SERIENOTA ? `-${String(d.SERIENOTA).trim()}` : ""}
                      </td>
                      <td className="p-2">{d.IDEMPRESA}</td>
                      <td className="p-2">{String(d.DTMOVIMENTO ?? "").slice(0, 10)}</td>
                      <td className="p-2">
                        {d.IDCLIFOR} · {d.NOME}
                      </td>
                      <td className="p-2">
                        {d.CIDADE} / {d.BAIRRO}
                      </td>
                      <td className="p-2">{d.OBSERVACAO}</td>
                      <td className="p-2">{num(d.QTDPRECARGA) > 0 ? num(d.QTDPRECARGA) : ""}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          {documentos.some((d) => d.FLAGENTREGABLOQUEADA === "T") && (
            <p className="text-xs text-destructive-text">Em vermelho: entrega bloqueada (valores financeiros pendentes) — a gravação recusa.</p>
          )}
        </section>
      )}

      {aberto && (
        <section className="flex flex-col gap-2 rounded-md border border-border bg-card p-4">
          <h2 className="text-sm font-semibold">Produtos do documento</h2>
          <Erro texto={erroProdutos} />
          {selAberto?.produtos === null && <LoaderCircle className="size-4 animate-spin" />}
          {!selecao[aberto] && <p className="text-xs text-muted-foreground">Marque o documento para incluir na geração.</p>}
          {selAberto?.produtos && (
            <>
              <div className="flex items-center gap-2">
                <Label htmlFor="ed-desc">Descrição da pré-carga</Label>
                <Input
                  id="ed-desc"
                  className="max-w-sm"
                  maxLength={30}
                  value={selAberto.descricao}
                  onChange={(e) =>
                    setSelecao((s) => ({ ...s, [aberto]: { ...s[aberto], descricao: e.target.value.toUpperCase() } }))
                  }
                />
              </div>
              <table className="w-full text-xs">
                <thead className="bg-muted text-left">
                  <tr>
                    <th className="p-2">Produto</th>
                    <th className="p-2">Descrição</th>
                    <th className="p-2">Local</th>
                    <th className="p-2">Qtd. venda</th>
                    <th className="p-2">Disponível</th>
                    <th className="p-2">Qtd. pré-carga</th>
                  </tr>
                </thead>
                <tbody>
                  {selAberto.produtos.map((p) => {
                    const k = chaveProd(p);
                    return (
                      <tr key={k} className="border-t border-border">
                        <td className="p-2">{p.IDSUBPRODUTO}</td>
                        <td className="p-2">{p.DESCRICAO}</td>
                        <td className="p-2">{String(p.DESCRLOCALRETIRADA ?? "").trim()}</td>
                        <td className="p-2">{num(p.QTDPRODUTO)}</td>
                        <td className="p-2">{num(p.QTDSALDODISP)}</td>
                        <td className="p-2">
                          <Input
                            className="h-7 w-24"
                            inputMode="decimal"
                            value={selAberto.quantidades[k] ?? ""}
                            onChange={(e) =>
                              setSelecao((s) => ({
                                ...s,
                                [aberto]: {
                                  ...s[aberto],
                                  quantidades: { ...s[aberto].quantidades, [k]: e.target.value.replace(",", ".") },
                                },
                              }))
                            }
                          />
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </>
          )}
        </section>
      )}

      {qtdSelecionados > 0 && (
        <div className="flex items-center gap-3 rounded-md border border-border bg-card p-3">
          <span className="text-sm">
            {qtdSelecionados} documento(s) → {qtdSelecionados} pré-carga(s) no CISS, enviadas ao Fusion como uma carga.
          </span>
          <Button
            type="button"
            className="ml-auto"
            disabled={gerar.isPending || carregando}
            onClick={() => {
              if (window.confirm(`Gravar ${qtdSelecionados} pré-carga(s) no CISS?`)) gerar.mutate();
            }}
          >
            {gerar.isPending ? <LoaderCircle className="animate-spin" /> : <PackagePlus />}
            Gerar pré-cargas
          </Button>
        </div>
      )}
      <Erro texto={erro(gerar.error)} />
      {gerar.isSuccess && (
        <p className="flex items-center gap-2 text-sm">
          <CheckCircle2 className="size-4 text-success-text" />
          Pré-cargas {gerar.data.lote.pre_cargas.map((p) => p.id_precarga).join(", ")} gravadas. Envie o lote abaixo.
        </p>
      )}

      <section className="flex flex-col gap-2">
        <h2 className="text-sm font-semibold">Lotes gerados</h2>
        <Erro texto={erro(lotes.error)} />
        {(lotes.data?.lotes ?? []).map((lote) => (
          <LoteCard key={lote.id} lote={lote} />
        ))}
        {lotes.data?.lotes.length === 0 && <p className="text-xs text-muted-foreground">Nenhum lote ainda.</p>}
      </section>
    </div>
  );
}

function LoteCard({ lote }: { lote: LoteEntregaDeposito }) {
  const queryClient = useQueryClient();
  const [aberto, setAberto] = useState(lote.status !== "ENVIADO");
  const [motorista, setMotorista] = useState<MotoristaFusion | null>(null);
  const [veiculo, setVeiculo] = useState<VeiculoFusion | null>(null);
  const [dtSaida, setDtSaida] = useState("");
  const dados = {
    motorista_codigo_erp: motorista?.codigo_erp ?? null,
    veiculo_codigo_erp: veiculo?.codigo_erp ?? null,
    dt_saida: dtSaida ? `${dtSaida.replace("T", " ")}:00` : null,
  };
  const preview = useMutation({ mutationFn: () => previewLoteEntregaDeposito(lote.id, dados) });
  const enviar = useMutation({
    mutationFn: () => enviarLoteEntregaDeposito(lote.id, { ...dados, forcar: lote.status === "ENVIADO" }),
    onSuccess: () => void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-lotes"] }),
  });
  const cor = lote.status === "ENVIADO" ? "text-success-text" : lote.status === "FALHA" ? "text-destructive-text" : "";

  return (
    <div className="flex flex-col gap-2 rounded-md border border-border bg-card p-3 text-sm">
      <button type="button" className="flex flex-wrap items-center gap-3 text-left" onClick={() => setAberto(!aberto)}>
        <span className="font-mono">{lote.codigo_erp}</span>
        <span className={`font-medium ${cor}`}>{lote.status}</span>
        <span className="text-muted-foreground">
          {lote.pre_cargas.map((p) => `${p.id_precarga} ${p.descricao}`).join(" · ")}
        </span>
        <span className="ml-auto text-xs text-muted-foreground">
          {lote.usuario} · {lote.criado_em ? new Date(lote.criado_em).toLocaleString("pt-BR") : ""}
        </span>
      </button>
      {lote.motivo && <p className="text-xs text-destructive-text">{lote.motivo}</p>}
      {lote.status === "ENVIADO" && (
        <p className="text-xs text-muted-foreground">
          Enviado com {lote.motorista_nome} / {lote.veiculo_descricao}
        </p>
      )}
      {aberto && (
        <div className="flex flex-col gap-3 border-t border-border pt-3">
          <div className="grid gap-3 md:grid-cols-2">
            <MotoristaPickerFusion id={`ed-mot-${lote.id}`} sugestao={null} escolhido={motorista} onEscolher={setMotorista} />
            <VeiculoPickerFusion id={`ed-vei-${lote.id}`} sugestao={null} escolhido={veiculo} onEscolher={setVeiculo} />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor={`ed-dt-${lote.id}`}>Data de saída (vazio = amanhã 07:00)</Label>
            <Input
              id={`ed-dt-${lote.id}`}
              type="datetime-local"
              className="max-w-xs"
              value={dtSaida}
              onChange={(e) => setDtSaida(e.target.value)}
            />
          </div>
          <div className="flex gap-2">
            <Button type="button" variant="secondary" size="sm" onClick={() => preview.mutate()} disabled={preview.isPending}>
              {preview.isPending ? <LoaderCircle className="animate-spin" /> : <Search />}
              Conferir
            </Button>
            <Button
              type="button"
              size="sm"
              disabled={enviar.isPending || !motorista || !veiculo}
              onClick={() => {
                const msg = lote.status === "ENVIADO" ? "Este lote já foi enviado. Reenviar ao Fusion?" : "Enviar este lote ao Fusion como uma carga?";
                if (window.confirm(msg)) enviar.mutate();
              }}
            >
              {enviar.isPending ? <LoaderCircle className="animate-spin" /> : <Send />}
              {lote.status === "ENVIADO" ? "Reenviar" : "Enviar ao Fusion"}
            </Button>
          </div>
          {preview.data && (
            <div className="text-xs">
              <p>{preview.data.payload_entregas_servico.length} pedido(s) no lote.</p>
              {[...preview.data.avisos].map((a) => (
                <p key={a} className={preview.data.avisos_bloqueantes.includes(a) ? "text-destructive-text" : "text-muted-foreground"}>
                  <TriangleAlert className="mr-1 inline size-3" />
                  {a}
                </p>
              ))}
            </div>
          )}
          <Erro texto={erro(preview.error) ?? erro(enviar.error)} />
          {enviar.data && enviar.data.status !== "enviado" && <Erro texto={enviar.data.motivo ?? enviar.data.status} />}
        </div>
      )}
    </div>
  );
}
