/**
 * Aba "Entrega Depósito" do CISSPoder (w_logistica / uo_preparacao_carga),
 * só o caminho de pré-carga, no visual desta ferramenta. A disposição, os
 * rótulos, as colunas e o comportamento seguem a tela original — o usuário
 * reconhece tudo no mesmo lugar —, mas com os componentes e cores daqui. O
 * que é de outra função do CISS (outras abas, botões do rodapé) aparece
 * desabilitado.
 *
 * Fluxo, como no original:
 * - "Ok" roda a pesquisa (d_carga_pesquisa) com os filtros;
 * - clicar num documento carrega os produtos (d_carga_produtos) em
 *   "Liberados" e os demais itens do pedido em "Outros Itens"
 *   (d_carga_produtos_outros); com "Múltipla Seleção", vários documentos;
 * - as setas passam produtos marcados (→), todos (⇒), e devolvem (←, ⇐);
 * - Gravar (botão ou Ctrl+S) pede a descrição (w_descricao_pre_carga) e
 *   grava UMA pré-carga com os "Produtos selecionados".
 * Depois, "Enviar ao Fusion" junta pré-cargas gravadas aqui numa carga só.
 * Com "Mostrar Pré-cargas e Cargas" (filtro desta ferramenta, não existe no
 * CISSPoder), o envio lista também as cargas já formadas no CISS, e os
 * pedidos delas vão na mesma carga do Fusion.
 */
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  CalendarClock,
  ChevronLeft,
  ChevronRight,
  ChevronsLeft,
  ChevronsRight,
  CircleDollarSign,
  Info,
  Ban,
  LoaderCircle,
  MessageSquareText,
  Save,
  Search,
  Send,
  SlidersHorizontal,
  X,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";

import {
  ApiError,
  buscarCidadesEntregaDeposito,
  enviarEntregaDeposito,
  getCadastrosEntregaDeposito,
  getEmpresasCargasFusion,
  getPreCargasEntregaDeposito,
  getProdutosEntregaDeposito,
  gravarPreCargaEntregaDeposito,
  marcarNaoAplicavelEntregaDeposito,
  pesquisarEntregaDeposito,
  previewEnvioEntregaDeposito,
  reenviarLoteEntregaDeposito,
  roteirizarLoteEntregaDeposito,
  type FiltrosEntregaDeposito,
  type CargaEntregaDeposito,
  type LinhaCiss,
  type LoteEntregaDeposito,
  type PreCargaGerada,
  type ResultadoEnvioEntregaDeposito,
} from "@/api";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { MovimentoEntregaDialog } from "@/tools/cargas_fusion/MovimentoEntregaDialog";
import { MotoristaPickerFusion } from "@/tools/cargas_fusion/MotoristaPickerFusion";
import { VeiculoPickerFusion } from "@/tools/cargas_fusion/VeiculoPickerFusion";
import type { MotoristaFusion, VeiculoFusion } from "@/types";

// --- Formatação -----------------------------------------------------------------

function erroTexto(e: unknown): string {
  return e instanceof ApiError ? e.message : "Erro inesperado.";
}

const num = (v: unknown) => Number(v ?? 0);

function txt(v: unknown): string {
  return v === null || v === undefined ? "" : String(v).trim();
}

function fmt3(v: unknown): string {
  if (v === null || v === undefined || v === "") return "";
  return num(v).toLocaleString("pt-BR", { minimumFractionDigits: 3, maximumFractionDigits: 3 });
}

/** "2026-12-02T11:09:28.123-03:00" → "02/12/2026 11:09:28", sem mexer no fuso. */
function fmtDataHora(v: unknown): string {
  const m = String(v ?? "").match(/^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}:\d{2}:\d{2}))?/);
  if (!m) return "";
  return `${m[3]}/${m[2]}/${m[1]}${m[4] ? ` ${m[4]}` : ""}`;
}

function quantidadeNumero(q: string): number {
  const t = q.trim();
  if (!t) return 0;
  return t.includes(",") ? Number(t.replace(/\./g, "").replace(",", ".")) || 0 : Number(t) || 0;
}

const NAO_DISPONIVEL = "Disponível só no CISSPoder — fora do escopo de pré-carga desta ferramenta.";

// Domínio da coluna TIPOPEDIDOVENDA no d_carga_pesquisa.
const TIPO_VENDA: Record<string, string> = {
  R: "Transferência Revenda",
  S: "Transferência Uso e Consumo",
  A: "Transferência Avaria",
  V: "Venda",
};

const TIPOS_DOC: [string, string][] = [
  ["", "Todos"],
  ["N", "Nota Fiscal"],
  ["E", "Cupom Fiscal"],
  ["O", "Pedido de Venda"],
  ["C", "Condicional"],
];

// --- Peças ----------------------------------------------------------------------

const SELECT =
  "h-8 rounded-md border border-input bg-card px-2 text-sm shadow-xs outline-none focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring/50 disabled:opacity-50 dark:bg-input/30";

function Rotulo({ children, largura = "w-32" }: { children: ReactNode; largura?: string }) {
  return <span className={`${largura} shrink-0 text-right text-sm text-muted-foreground`}>{children}</span>;
}

interface Opcao {
  id: number;
  nome: string;
}

/** O campo recebe um código (Enter troca a seleção por ele); a lupa abre a
 * lista pra marcar vários; ao lado, a seleção atual — como no original. */
function CodigoLista({
  rotulo,
  valores,
  onChange,
  onLupa,
}: {
  rotulo: string;
  valores: number[];
  onChange: (v: number[]) => void;
  onLupa: () => void;
}) {
  const [texto, setTexto] = useState(valores.length ? String(valores[0]) : "");
  useEffect(() => setTexto(valores.length ? String(valores[0]) : ""), [valores]);
  const aplicar = () => {
    const n = Number(texto.trim());
    if (!texto.trim()) onChange([]);
    else if (Number.isInteger(n) && n > 0 && !(valores.length === 1 && valores[0] === n)) onChange([n]);
  };
  return (
    <div className="flex items-center gap-2">
      <Rotulo>{rotulo}</Rotulo>
      <Input
        value={texto}
        onChange={(e) => setTexto(e.target.value.replace(/\D/g, ""))}
        onBlur={aplicar}
        onKeyDown={(e) => e.key === "Enter" && aplicar()}
        className="w-20 tabular-nums"
      />
      <Button type="button" variant="outline" size="icon" onClick={onLupa} title={`Pesquisar ${rotulo.toLowerCase()}`}>
        <Search className="size-4" />
      </Button>
      <span className="max-w-64 truncate text-sm tabular-nums text-foreground" title={valores.join(",")}>
        {valores.join(",") || <span className="text-muted-foreground">—</span>}
      </span>
    </div>
  );
}

function LookupLista({
  titulo,
  opcoes,
  marcados,
  onOk,
  onFechar,
  buscar,
}: {
  titulo: string;
  opcoes: Opcao[];
  marcados: number[];
  onOk: (ids: number[]) => void;
  onFechar: () => void;
  buscar?: (termo: string) => Promise<Opcao[]>;
}) {
  const [sel, setSel] = useState<number[]>(marcados);
  const [filtro, setFiltro] = useState("");
  const [extras, setExtras] = useState<Opcao[]>([]);
  const todas = useMemo(() => {
    const mapa = new Map<number, Opcao>();
    for (const o of [...opcoes, ...extras]) mapa.set(o.id, o);
    return [...mapa.values()].sort((a, b) => a.id - b.id);
  }, [opcoes, extras]);
  // Número procura pelo código (começo do id); texto, pelo nome.
  const termo = filtro.trim().toUpperCase();
  const visiveis = todas.filter((o) =>
    !termo ? true : /^\d+$/.test(termo) ? String(o.id).startsWith(termo) : o.nome.toUpperCase().includes(termo),
  );
  const pesquisarFora = async () => {
    if (buscar && filtro.trim()) setExtras(await buscar(filtro.trim()));
  };

  return (
    <Dialog open onOpenChange={(aberto) => !aberto && onFechar()}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>{titulo}</DialogTitle>
          <DialogDescription>Digite o código ou parte do nome. Marque um ou mais.</DialogDescription>
        </DialogHeader>
        <div className="flex gap-2">
          <Input
            autoFocus
            value={filtro}
            onChange={(e) => setFiltro(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && void pesquisarFora()}
            placeholder="Código ou nome"
          />
          {buscar && (
            <Button type="button" variant="outline" onClick={() => void pesquisarFora()}>
              Buscar
            </Button>
          )}
        </div>
        <div className="h-72 overflow-y-auto rounded-md border border-border">
          <table className="w-full text-sm">
            <thead className="sticky top-0 bg-muted text-left text-muted-foreground">
              <tr>
                <th className="w-8" />
                <th className="w-16 py-1.5 pr-3 text-right font-medium">Código</th>
                <th className="py-1.5 font-medium">Descrição</th>
              </tr>
            </thead>
            <tbody>
              {visiveis.map((o) => (
                <tr
                  key={o.id}
                  className="cursor-pointer border-t border-border/60 hover:bg-muted/50"
                  onClick={() => setSel((s) => (s.includes(o.id) ? s.filter((x) => x !== o.id) : [...s, o.id]))}
                >
                  <td className="text-center">
                    <input type="checkbox" readOnly checked={sel.includes(o.id)} className="accent-primary" />
                  </td>
                  <td className="py-1 pr-3 text-right tabular-nums">{o.id}</td>
                  <td className="py-1">{o.nome}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <DialogFooter className="sm:justify-between">
          <div className="flex gap-2">
            <Button type="button" variant="ghost" size="sm" onClick={() => setSel(visiveis.map((o) => o.id))}>
              Marcar todos
            </Button>
            <Button type="button" variant="ghost" size="sm" onClick={() => setSel([])}>
              Desmarcar todos
            </Button>
          </div>
          <div className="flex gap-2">
            <Button type="button" variant="outline" onClick={onFechar}>
              Cancelar
            </Button>
            <Button type="button" onClick={() => onOk(sel)}>
              Ok
            </Button>
          </div>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// --- Grade ----------------------------------------------------------------------

interface Coluna<T> {
  titulo: ReactNode;
  chave: string;
  largura: number;
  alinhar?: "left" | "right" | "center";
  dica?: string;
  valor: (linha: T) => ReactNode;
}

function Grade<T>({
  colunas,
  linhas,
  chave,
  selecionadas,
  onClicar,
  altura,
  rodape,
  vazia,
  corLinha,
}: {
  colunas: Coluna<T>[];
  linhas: T[];
  chave: (l: T) => string;
  selecionadas?: Set<string>;
  onClicar?: (l: T) => void;
  altura: string;
  rodape?: ReactNode;
  vazia?: ReactNode;
  corLinha?: (l: T) => string | undefined;
}) {
  return (
    <div className={`flex flex-col overflow-hidden rounded-md border border-border bg-card ${altura}`}>
      <div className="min-h-0 flex-1 overflow-auto">
        <table className="border-collapse text-xs" style={{ tableLayout: "fixed" }}>
          <thead className="sticky top-0 z-10 bg-muted text-muted-foreground">
            <tr>
              {colunas.map((c) => (
                <th
                  key={c.chave}
                  title={c.dica}
                  style={{ width: c.largura, minWidth: c.largura, textAlign: c.alinhar ?? "left" }}
                  className="truncate border-b border-border px-2 py-1.5 font-medium"
                >
                  {c.titulo}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {linhas.map((l) => {
              const k = chave(l);
              const sel = selecionadas?.has(k);
              return (
                <tr
                  key={k}
                  onClick={() => onClicar?.(l)}
                  className={`border-b border-border/50 ${onClicar ? "cursor-pointer" : ""} ${
                    sel ? "bg-primary/10 hover:bg-primary/15" : "hover:bg-muted/50"
                  } ${corLinha?.(l) ?? ""}`}
                >
                  {colunas.map((c) => (
                    <td
                      key={c.chave}
                      style={{ textAlign: c.alinhar ?? "left", maxWidth: c.largura }}
                      className="truncate whitespace-nowrap px-2 py-1"
                    >
                      {c.valor(l)}
                    </td>
                  ))}
                </tr>
              );
            })}
          </tbody>
        </table>
        {linhas.length === 0 && <div className="p-3 text-sm text-muted-foreground">{vazia}</div>}
      </div>
      {rodape && <div className="border-t border-border bg-muted/50 px-3 py-1.5 text-xs">{rodape}</div>}
    </div>
  );
}

// --- Tipos locais -----------------------------------------------------------------

type Documento = LinhaCiss;

interface ItemProduto {
  chave: string;
  doc: Documento;
  linha: LinhaCiss;
  marcado: boolean;
  quantidade: string;
}

const chaveDoc = (d: LinhaCiss) => `${d.IDEMPRESABAIXAEST}|${d.IDEMPRESA}|${d.IDPLANILHA}|${d.TIPODOCUMENTO}`;
const chaveProd = (p: LinhaCiss) =>
  `${p.IDEMPRESA}|${p.IDPLANILHA}|${p.IDPRODUTO}|${p.IDSUBPRODUTO}|${p.NUMSEQUENCIA}|${p.IDLOCALRETIRADA}`;

const CHAVE_FILTROS = "entrega-deposito-filtros";

function filtrosIniciais(): FiltrosEntregaDeposito & { multipla: boolean; pre_cargas_e_cargas: boolean } {
  const ano = new Date().getFullYear();
  const padrao = {
    empresas_estoque: [] as number[],
    empresas_venda: [] as number[],
    cidades: [] as number[],
    regioes: [] as number[],
    locais_retirada: [] as number[],
    data_inicial: `${ano}-01-01`,
    data_final: `${ano}-12-31`,
    tipo_busca: "E" as const,
    hora_inicial: "00:00:00",
    hora_final: "00:00:00",
    tipo_documento: "",
    canal_venda: "",
    documento: "",
    id_clifor: "",
    bairro: "",
    endereco: "",
    subprodutos: "",
    cep_inicial: "",
    cep_final: "",
    listas_presente: "",
    multipla: false,
    pre_cargas_e_cargas: false,
  };
  try {
    // Como o n_historico_filtros_usuario do CISSPoder: a tela volta com os
    // últimos filtros usados (documento não, é de uma pesquisa só).
    const salvo = JSON.parse(localStorage.getItem(CHAVE_FILTROS) ?? "null");
    return salvo ? { ...padrao, ...salvo, documento: "" } : padrao;
  } catch {
    return padrao;
  }
}

const iconeEntregaProgramada = (valor: unknown) =>
  txt(valor) === "T" ? (
    <span title="Entrega programada.">
      <CalendarClock className="mx-auto size-3.5 text-primary" />
    </span>
  ) : null;

/** Colunas do d_carga_produtos, na ordem da tela. A mesma grade serve
 * "Produtos" e "Produtos selecionados". */
function colunasProduto(
  editar: (item: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) => void,
): Coluna<ItemProduto>[] {
  const l = (it: ItemProduto) => it.linha;
  return [
    {
      titulo: "",
      chave: "sel",
      largura: 32,
      alinhar: "center",
      valor: (it) => (
        <input
          type="checkbox"
          className="accent-primary"
          checked={it.marcado}
          onClick={(e) => e.stopPropagation()}
          onChange={(e) => editar(it, "marcado", e.target.checked)}
        />
      ),
    },
    { titulo: "Código", chave: "cod", largura: 70, alinhar: "right", valor: (it) => txt(l(it).IDSUBPRODUTO) },
    {
      titulo: "Descrição do Produto",
      chave: "desc",
      largura: 220,
      // Cores do original: vermelho = PDV com separação; azul = em análise de crediário.
      valor: (it) => {
        const p = l(it);
        const cor =
          txt(p.SEPARACAO) === "T" && txt(p.SERIENOTA) === "PDV"
            ? "text-destructive-text"
            : num(p.QTDANALISECREDIARIO) > 0
              ? "text-blue-600 dark:text-blue-400"
              : "";
        return (
          <span className={cor} title={txt(p.DESCRICAO)}>
            {txt(p.DESCRICAO)}
          </span>
        );
      },
    },
    { titulo: "Disponível", chave: "disp", largura: 84, alinhar: "right", valor: (it) => fmt3(l(it).QTDSALDODISP) },
    {
      titulo: "Quantidade",
      chave: "qtd",
      largura: 92,
      alinhar: "right",
      valor: (it) => (
        <input
          value={it.quantidade}
          onClick={(e) => e.stopPropagation()}
          onChange={(e) => editar(it, "quantidade", e.target.value.replace(/[^\d,.]/g, ""))}
          className="h-6 w-20 rounded border border-input bg-card px-1 text-right tabular-nums outline-none focus-visible:border-ring dark:bg-input/30"
        />
      ),
    },
    { titulo: "Cód. Barra", chave: "codbar", largura: 110, alinhar: "right", valor: (it) => txt(l(it).IDCODBARPROD) },
    { titulo: "Previsão Entrega", chave: "prev", largura: 130, alinhar: "center", valor: (it) => fmtDataHora(l(it).DTPREVENTREGA) },
    { titulo: "Peso Bruto", chave: "peso", largura: 86, alinhar: "right", valor: (it) => fmt3(l(it).PESOBRUTO) },
    { titulo: "Tamanho", chave: "tam", largura: 80, alinhar: "right", valor: (it) => fmt3(l(it).TAMANHO) },
    { titulo: "Lote", chave: "lote", largura: 110, valor: (it) => txt(l(it).IDLOTE) },
    { titulo: "Lista Presente", chave: "lista", largura: 96, alinhar: "right", valor: (it) => txt(l(it).IDLISTAPRESENTE) },
    {
      titulo: "Manifesto",
      chave: "manif",
      largura: 76,
      alinhar: "center",
      valor: (it) => {
        const qm = num(l(it).QTDMANIFESTO);
        return qm === 0 ? "NÃO" : num(l(it).QTDPRODUTO) > qm ? "PARCIAL" : "SIM";
      },
    },
    { titulo: "Roteiro", chave: "rot", largura: 70, alinhar: "right", valor: (it) => txt(l(it).IDROTEIRO) },
    { titulo: "Próximo Ponto Retirada", chave: "prox", largura: 170, valor: (it) => txt(l(it).DESCRPROXIMOPONTORETIRADA) },
    { titulo: "Nome do Cliente", chave: "cli", largura: 200, valor: (it) => txt(l(it).NOME) },
    {
      titulo: "Vendedor",
      chave: "vend",
      largura: 170,
      valor: (it) => (l(it).IDVENDEDOR ? `${txt(l(it).IDVENDEDOR)} - ${txt(l(it).NOMEVENDEDOR)}` : ""),
    },
    {
      titulo: <CalendarClock className="mx-auto size-3.5" />,
      chave: "prog",
      largura: 36,
      alinhar: "center",
      dica: "Entrega programada",
      valor: (it) => iconeEntregaProgramada(l(it).ENTREGAPROGRAMADA),
    },
    {
      titulo: "Obs.",
      chave: "obs",
      largura: 44,
      alinhar: "center",
      valor: (it) =>
        txt(l(it).OBSPRODUTO) ? (
          <span title={txt(l(it).OBSPRODUTO)}>
            <MessageSquareText className="mx-auto size-3.5 text-primary" />
          </span>
        ) : null,
    },
    { titulo: "Situação", chave: "sit", largura: 86, valor: (it) => txt(l(it).GERARREENTREGA) },
    {
      titulo: "Qtd. Análise Crediário",
      chave: "cred",
      largura: 140,
      alinhar: "right",
      valor: (it) => (num(l(it).QTDANALISECREDIARIO) ? fmt3(l(it).QTDANALISECREDIARIO) : ""),
    },
    {
      titulo: "S.A.",
      chave: "sa",
      largura: 44,
      alinhar: "center",
      dica: "Serviços Agregados",
      valor: (it) =>
        num(l(it).UTILIZASERVICOAGREGADO) > 0 ? (
          <span className="rounded bg-info/10 px-1 text-[10px] font-medium text-info-text" title="Serviços Agregados">
            S.A.
          </span>
        ) : null,
    },
    {
      titulo: "Documento",
      chave: "doc",
      largura: 90,
      alinhar: "right",
      valor: (it) => (num(l(it).NUMCUPOMFISCAL) > 0 ? txt(l(it).NUMCUPOMFISCAL) : txt(l(it).NUMNOTA)),
    },
    { titulo: "Série", chave: "serie", largura: 54, alinhar: "center", valor: (it) => txt(l(it).SERIENOTA) },
    { titulo: "Material", chave: "mat", largura: 140, valor: (it) => txt(l(it).DESCRMATERIAL) },
  ];
}

// --- Tela -----------------------------------------------------------------------

type Aviso = { tipo: "erro" | "ok"; texto: string } | null;

const porId = (a: Opcao, b: Opcao) => a.id - b.id;
const crescente = (v: number[]) => [...v].sort((a, b) => a - b);

export function EntregaDepositoSection() {
  const queryClient = useQueryClient();
  const empresas = useQuery({ queryKey: ["empresas"], queryFn: getEmpresasCargasFusion });
  const cadastros = useQuery({ queryKey: ["entrega-deposito-cadastros"], queryFn: getCadastrosEntregaDeposito });

  const [filtros, setFiltros] = useState(filtrosIniciais);
  const set = <K extends keyof typeof filtros>(k: K, v: (typeof filtros)[K]) => setFiltros((f) => ({ ...f, [k]: v }));
  useEffect(() => {
    const { documento: _d, ...resto } = filtros;
    localStorage.setItem(CHAVE_FILTROS, JSON.stringify(resto));
  }, [filtros]);

  // Primeira vez: empresas de estoque = todas; pontos de retirada = os com
  // integração Fusion.
  useEffect(() => {
    if (!filtros.empresas_estoque.length && empresas.data)
      set("empresas_estoque", crescente(empresas.data.empresas.map((e) => e.id_empresa)));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [empresas.data]);
  useEffect(() => {
    if (!filtros.locais_retirada.length && cadastros.data)
      set(
        "locais_retirada",
        crescente(
          cadastros.data.locais.filter((l) => l.FLAGUTILIZAINTEGRACAOFUSION === "T").map((l) => num(l.IDLOCALRETIRADA)),
        ),
      );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [cadastros.data]);

  const [aviso, setAviso] = useState<Aviso>(null);
  const erro = (texto: string) => setAviso({ tipo: "erro", texto });
  const [lookup, setLookup] = useState<null | "estoque" | "origem" | "cidade" | "regiao" | "ponto">(null);
  const [avancados, setAvancados] = useState(false);
  const [cidadesConhecidas, setCidadesConhecidas] = useState<Opcao[]>([]);

  const pesquisa = useMutation({ mutationFn: pesquisarEntregaDeposito, onError: (e) => erro(erroTexto(e)) });
  const documentos = (pesquisa.data?.documentos ?? []) as Documento[];

  const [docsSel, setDocsSel] = useState<string[]>([]);
  const [produtosPorDoc, setProdutosPorDoc] = useState<Record<string, { produtos: LinhaCiss[]; outros: LinhaCiss[] }>>({});
  const [esquerda, setEsquerda] = useState<Record<string, ItemProduto>>({});
  const [direita, setDireita] = useState<ItemProduto[]>([]);
  const [abaProdutos, setAbaProdutos] = useState<"liberados" | "outros">("liberados");
  const [pedirDescricao, setPedirDescricao] = useState(false);
  const [enviarAberto, setEnviarAberto] = useState(false);
  // Linha atual da grade de documentos (a última clicada) — o que o
  // "Movimento de Entrega" do CISSPoder usa (`dw_pesquisa.getrow()`).
  const [docAtual, setDocAtual] = useState<string | null>(null);
  const [movimentoAberto, setMovimentoAberto] = useState(false);
  const locaisDaPesquisa = useRef<number[]>([]);

  function ok() {
    const { multipla: _m, pre_cargas_e_cargas: _pc, ...f } = filtros;
    locaisDaPesquisa.current = f.locais_retirada;
    setAviso(null);
    setDocsSel([]);
    setProdutosPorDoc({});
    emCarga.current.clear();
    geracao.current += 1;
    setEsquerda({});
    pesquisa.mutate(f);
  }

  function cancelar() {
    pesquisa.reset();
    setDocsSel([]);
    setProdutosPorDoc({});
    emCarga.current.clear();
    geracao.current += 1;
    setEsquerda({});
    setDireita([]);
  }

  // Documentos já pedidos ao servidor (carregados ou a caminho): clique
  // rápido não dispara a mesma busca duas vezes, e resposta que chega depois
  // de outro clique não apaga nada — a grade só filtra pelo selecionado.
  const emCarga = useRef(new Set<string>());

  // Sobe a cada nova pesquisa/gravação: resposta de antes disso é descartada.
  const geracao = useRef(0);

  const carregarDoc = useCallback(async (doc: Documento) => {
    const k = chaveDoc(doc);
    const minha = geracao.current;
    const r = await getProdutosEntregaDeposito({
      id_empresa_estoque: num(doc.IDEMPRESABAIXAEST),
      id_planilha: num(doc.IDPLANILHA),
      tipo_documento: txt(doc.TIPODOCUMENTO),
      locais_retirada: locaisDaPesquisa.current,
    });
    if (minha !== geracao.current) return;
    setProdutosPorDoc((m) => ({ ...m, [k]: r }));
    setEsquerda((e) => {
      const novo = { ...e };
      for (const p of r.produtos) {
        const kp = chaveProd(p);
        if (!novo[kp]) novo[kp] = { chave: kp, doc, linha: p, marcado: false, quantidade: fmt3(p.QTDSALDODISP) };
      }
      return novo;
    });
  }, []);

  function clicarDoc(doc: Documento) {
    const k = chaveDoc(doc);
    setDocAtual(k);
    setDocsSel((atual) =>
      filtros.multipla ? (atual.includes(k) ? atual.filter((x) => x !== k) : [...atual, k]) : [k],
    );
    if (emCarga.current.has(k)) return;
    emCarga.current.add(k);
    carregarDoc(doc).catch((e) => {
      emCarga.current.delete(k);
      erro(erroTexto(e));
    });
  }

  const carregandoProdutos = docsSel.some((k) => !produtosPorDoc[k]);
  const naDireita = useMemo(() => new Set(direita.map((d) => d.chave)), [direita]);
  const liberados = useMemo(
    () => Object.values(esquerda).filter((it) => docsSel.includes(chaveDoc(it.doc)) && !naDireita.has(it.chave)),
    [esquerda, docsSel, naDireita],
  );
  const outros = useMemo(() => {
    const lista: { doc: Documento; linha: LinhaCiss }[] = [];
    for (const k of docsSel) {
      const r = produtosPorDoc[k];
      const doc = documentos.find((d) => chaveDoc(d) === k);
      if (!r || !doc) continue;
      const libs = new Set(r.produtos.map((p) => `${p.IDSUBPRODUTO}|${txt(p.DESCRLOCALRETIRADA)}`));
      for (const o of r.outros)
        if (!libs.has(`${o.IDSUBPRODUTO}|${txt(o.DESCRLOCALRETIRADA)}`)) lista.push({ doc, linha: o });
    }
    return lista;
  }, [docsSel, produtosPorDoc, documentos]);

  function editarEsquerda(it: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) {
    setEsquerda((e) => ({ ...e, [it.chave]: { ...e[it.chave], [campo]: valor } }));
  }
  function editarDireita(it: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) {
    setDireita((d) => d.map((x) => (x.chave === it.chave ? { ...x, [campo]: valor } : x)));
  }

  /** As validações de `of_adicionarprodutonota` que dá pra fazer na tela;
   * o resto (saldo atual, bloqueio…) o servidor refaz na gravação. */
  function adicionar(todos: boolean) {
    const itens = liberados.filter((it) => todos || it.marcado);
    if (!itens.length) return erro("Nenhum produto selecionado!");
    for (const it of itens) {
      const q = quantidadeNumero(it.quantidade);
      if (q <= 0) return erro("Nenhuma quantidade informada!");
      if (q > num(it.linha.QTDSALDODISP)) return erro("Quantidade digitada é superior a quantidade disponível!");
      if (txt(it.doc.FLAGENTREGABLOQUEADA) === "T") return erro("Documento com entrega bloqueada: financeiro pendente.");
    }
    const todosItens = [...direita, ...itens];
    if (new Set(todosItens.map((it) => txt(it.doc.TIPOPEDIDOVENDA) || "V")).size > 1)
      return erro("Não é possível agrupar pedidos de venda com tipos de vendas diferentes.");
    if (new Set(todosItens.map((it) => num(it.linha.IDEMPRESABAIXAEST))).size > 1)
      return erro("Não é possível adicionar produtos de empresas de estoque diferentes.");
    setAviso(null);
    setDireita(todosItens.map((it) => ({ ...it, marcado: false })));
  }

  function remover(todos: boolean) {
    setDireita((d) => (todos ? [] : d.filter((it) => !it.marcado)));
    setEsquerda((e) => {
      const novo = { ...e };
      for (const it of direita) if (todos || it.marcado) novo[it.chave] = { ...it, marcado: false };
      return novo;
    });
  }

  function gravar() {
    if (!direita.length) return erro("Nenhum produto selecionado para efetuar a gravação!");
    for (const it of direita) {
      const q = quantidadeNumero(it.quantidade);
      if (q <= 0) return erro("Gravação abortada! Nenhuma quantidade informada!");
      if (q > num(it.linha.QTDSALDODISP)) return erro("Quantidade digitada é superior a quantidade disponível!");
    }
    setPedirDescricao(true);
  }

  // Ctrl+S grava, além do botão.
  const gravarRef = useRef(gravar);
  gravarRef.current = gravar;
  useEffect(() => {
    const ouvir = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
        e.preventDefault();
        gravarRef.current();
      }
    };
    window.addEventListener("keydown", ouvir);
    return () => window.removeEventListener("keydown", ouvir);
  }, []);

  const gravacao = useMutation({
    mutationFn: (descricao: string) =>
      gravarPreCargaEntregaDeposito({
        descricao,
        itens: direita.map((it) => ({
          id_empresa_venda: num(it.linha.IDEMPRESA),
          id_planilha: num(it.linha.IDPLANILHA),
          id_produto: num(it.linha.IDPRODUTO),
          id_subproduto: num(it.linha.IDSUBPRODUTO),
          numsequencia: num(it.linha.NUMSEQUENCIA),
          id_local_retirada: num(it.linha.IDLOCALRETIRADA),
          id_empresa_estoque: num(it.linha.IDEMPRESABAIXAEST),
          tipo_documento: txt(it.doc.TIPODOCUMENTO),
          quantidade: String(quantidadeNumero(it.quantidade)),
        })),
      }),
    onSuccess: (r) => {
      setPedirDescricao(false);
      setDireita([]);
      setAviso({ tipo: "ok", texto: `Pré-carga ${r.pre_carga.id_precarga} gravada com sucesso!` });
      void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-pre-cargas"] });
      // Saldo mudou: refaz a pesquisa, como o CISSPoder depois de gravar.
      if (pesquisa.variables) {
        setDocsSel([]);
        setProdutosPorDoc({});
        emCarga.current.clear();
    geracao.current += 1;
        setEsquerda({});
        pesquisa.mutate(pesquisa.variables);
      }
    },
    onError: (e) => {
      setPedirDescricao(false);
      erro(erroTexto(e));
    },
  });

  // Opções dos lookups — sempre em ordem de código.
  const opEmpresas: Opcao[] = (empresas.data?.empresas ?? [])
    .map((e) => ({ id: e.id_empresa, nome: e.nome }))
    .sort(porId);
  const opLocais: Opcao[] = (cadastros.data?.locais ?? [])
    .map((l) => ({
      id: num(l.IDLOCALRETIRADA),
      nome: txt(l.DESCRLOCALRETIRADA) + (l.FLAGUTILIZAINTEGRACAOFUSION === "T" ? "" : " (sem integração Fusion)"),
    }))
    .sort(porId);
  const opRegioes: Opcao[] = (cadastros.data?.regioes ?? [])
    .map((r) => ({ id: num(r.IDREGIAO), nome: txt(r.DESCRREGIAO) }))
    .sort(porId);
  const perfis = useMemo(
    () => new Map((cadastros.data?.perfis_frete ?? []).map((p) => [num(p.IDPERFIL), txt(p.DESCRICAO)])),
    [cadastros.data],
  );
  const docsSelSet = useMemo(() => new Set(docsSel), [docsSel]);
  const documentoAtual = docAtual ? documentos.find((d) => chaveDoc(d) === docAtual) : undefined;
  const pesoSelecionado = documentos
    .filter((d) => docsSelSet.has(chaveDoc(d)))
    .reduce((s, d) => s + num(d.PESORETIRAR), 0);
  const totalDireita = direita.reduce(
    (s, it) => {
      const q = quantidadeNumero(it.quantidade);
      return { peso: s.peso + num(it.linha.PESOBRUTO) * q, tamanho: s.tamanho + num(it.linha.TAMANHO) * q };
    },
    { peso: 0, tamanho: 0 },
  );

  const colunasDoc: Coluna<Documento>[] = [
    {
      titulo: "",
      chave: "sel",
      largura: 32,
      alinhar: "center",
      valor: (d) => <input type="checkbox" readOnly checked={docsSelSet.has(chaveDoc(d))} className="accent-primary" />,
    },
    { titulo: "Documento", chave: "doc", largura: 100, alinhar: "right", valor: (d) => txt(d.IDDOCUMENTO) },
    { titulo: "Série", chave: "serie", largura: 54, alinhar: "center", valor: (d) => txt(d.SERIENOTA) },
    { titulo: "Tipo Documento", chave: "tipo", largura: 116, valor: (d) => txt(d.TIPODOC) },
    { titulo: "Código", chave: "cli", largura: 64, alinhar: "right", valor: (d) => txt(d.IDCLIFOR) },
    { titulo: "Nome Cliente", chave: "nome", largura: 200, valor: (d) => txt(d.NOME) },
    { titulo: "Data", chave: "data", largura: 130, alinhar: "center", valor: (d) => fmtDataHora(d.DTMOVIMENTO) },
    { titulo: "Planilha", chave: "plan", largura: 90, alinhar: "right", valor: (d) => txt(d.IDPLANILHA) },
    { titulo: "Empresa Origem", chave: "eorig", largura: 104, alinhar: "right", valor: (d) => txt(d.IDEMPRESA) },
    { titulo: "Empresa Consolidação", chave: "econs", largura: 140, alinhar: "right", valor: (d) => txt(d.IDEMPRESABAIXAEST) },
    { titulo: "Lista Presente", chave: "lista", largura: 96, alinhar: "right", valor: (d) => txt(d.IDLISTAPRESENTE) },
    { titulo: "Endereço", chave: "end", largura: 220, valor: (d) => txt(d.ENDERECO) },
    { titulo: "Número", chave: "numero", largura: 70, valor: (d) => txt(d.NUMERO) },
    { titulo: "Bairro", chave: "bairro", largura: 170, valor: (d) => txt(d.BAIRRO) },
    {
      titulo: "Região",
      chave: "reg",
      largura: 150,
      valor: (d) => (txt(d.IDREGIAO) ? `${txt(d.IDREGIAO)}.${txt(d.REGIAO)}` : ""),
    },
    { titulo: "Cidade", chave: "cid", largura: 160, valor: (d) => txt(d.CIDADE) },
    { titulo: "Status Manifesto", chave: "manif", largura: 116, valor: (d) => txt(d.STATUSMANIFESTO) },
    {
      titulo: <CalendarClock className="mx-auto size-3.5" />,
      chave: "prog",
      largura: 36,
      alinhar: "center",
      dica: "Entrega programada",
      valor: (d) => iconeEntregaProgramada(d.ENTREGAPROGRAMADA),
    },
    { titulo: "Peso Retirar", chave: "pret", largura: 96, alinhar: "right", valor: (d) => fmt3(d.PESORETIRAR) },
    {
      titulo: <CircleDollarSign className="mx-auto size-3.5" />,
      chave: "fin",
      largura: 36,
      alinhar: "center",
      dica: "Financeiro Pendente",
      valor: (d) =>
        num(d.QTDFINANCEIRO) > 0 ? (
          <span title="Financeiro Pendente">
            <CircleDollarSign
              className={`mx-auto size-3.5 ${txt(d.FLAGENTREGABLOQUEADA) === "T" ? "text-destructive-text" : "text-amber-600"}`}
            />
          </span>
        ) : null,
    },
    {
      titulo: "Perfil do Frete",
      chave: "perfil",
      largura: 130,
      valor: (d) => (txt(d.IDPERFIL) ? perfis.get(num(d.IDPERFIL)) || txt(d.IDPERFIL) : ""),
    },
    { titulo: "Peso", chave: "peso", largura: 90, alinhar: "right", valor: (d) => fmt3(d.PESORETIRAR) },
    { titulo: "Código Transportador", chave: "ctransp", largura: 140, alinhar: "right", valor: (d) => txt(d.IDTRANSPORTADORA) },
    { titulo: "Nome Transportador", chave: "ntransp", largura: 180, valor: (d) => txt(d.NOMETRANSP) },
    {
      titulo: "Tipo Venda",
      chave: "tvenda",
      largura: 180,
      valor: (d) => TIPO_VENDA[txt(d.TIPOPEDIDOVENDA)] ?? txt(d.TIPOPEDIDOVENDA),
    },
  ];

  const setas: [ReactNode, () => void, string][] = [
    [<ChevronRight key="a" className="size-4" />, () => adicionar(false), "Adicionar marcados"],
    [<ChevronsRight key="b" className="size-4" />, () => adicionar(true), "Adicionar todos"],
    [<ChevronLeft key="c" className="size-4" />, () => remover(false), "Remover marcados"],
    [<ChevronsLeft key="d" className="size-4" />, () => remover(true), "Remover todos"],
  ];

  const fecharLookup = (campo: "empresas_estoque" | "empresas_venda" | "locais_retirada" | "regioes" | "cidades") => (v: number[]) => {
    set(campo, crescente(v));
    setLookup(null);
  };

  return (
    <div className="flex flex-col gap-3">
      {/* Abas da janela Logística e ações */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap gap-1 rounded-md bg-muted p-1 text-sm">
          {[
            "Pesquisa",
            "Entrega Pacote",
            "Entrega Depósito",
            "Conferência de Carregamento",
            "Fechamento de Carga",
            "Manutenção de Carga",
            "Manifesto de Carga",
          ].map((aba) => {
            const ativa = aba === "Entrega Depósito";
            return (
              <span
                key={aba}
                title={ativa ? undefined : NAO_DISPONIVEL}
                className={`rounded px-2.5 py-1 ${
                  ativa ? "bg-card font-medium text-foreground shadow-xs" : "cursor-not-allowed text-muted-foreground/60"
                }`}
              >
                {aba}
              </span>
            );
          })}
        </div>
        <div className="flex gap-2">
          <Button type="button" variant="outline" onClick={() => setEnviarAberto(true)}>
            <Send className="size-4" />
            Enviar ao Fusion
          </Button>
          <Button type="button" onClick={gravar} disabled={gravacao.isPending} title="Gravar (Ctrl+S)">
            {gravacao.isPending ? <LoaderCircle className="size-4 animate-spin" /> : <Save className="size-4" />}
            Gravar
          </Button>
        </div>
      </div>

      {aviso && (
        <div
          className={`flex items-start justify-between gap-2 rounded-md px-3 py-2.5 text-sm ${
            aviso.tipo === "erro" ? "bg-destructive/10 text-destructive-text" : "bg-green-500/10 text-foreground"
          }`}
        >
          <span>{aviso.texto}</span>
          <button type="button" onClick={() => setAviso(null)} className="opacity-70 hover:opacity-100">
            <X className="size-4" />
          </button>
        </div>
      )}

      {/* Filtros de Pesquisa */}
      <fieldset className="rounded-md border border-border p-3">
        <legend className="px-1 text-sm font-medium">Filtros de Pesquisa</legend>
        <div className="flex flex-wrap justify-between gap-x-6 gap-y-2">
          <div className="flex flex-col gap-2">
            <CodigoLista rotulo="Empresa Estoque" valores={filtros.empresas_estoque} onChange={(v) => set("empresas_estoque", v)} onLupa={() => setLookup("estoque")} />
            <CodigoLista rotulo="Empresa Origem" valores={filtros.empresas_venda} onChange={(v) => set("empresas_venda", v)} onLupa={() => setLookup("origem")} />
            <CodigoLista rotulo="Cidade" valores={filtros.cidades} onChange={(v) => set("cidades", v)} onLupa={() => setLookup("cidade")} />
            <CodigoLista rotulo="Região" valores={filtros.regioes} onChange={(v) => set("regioes", v)} onLupa={() => setLookup("regiao")} />
          </div>
          <div className="flex flex-col gap-2">
            <div className="flex flex-wrap items-center gap-2">
              <Rotulo largura="w-auto">Período</Rotulo>
              <Input type="date" value={filtros.data_inicial} onChange={(e) => set("data_inicial", e.target.value)} className="w-36" />
              <span className="text-sm text-muted-foreground">a</span>
              <Input type="date" value={filtros.data_final} onChange={(e) => set("data_final", e.target.value)} className="w-36" />
              <Rotulo largura="w-auto">Filtrar por</Rotulo>
              <select value={filtros.tipo_busca} onChange={(e) => set("tipo_busca", e.target.value as "E" | "P")} className={SELECT}>
                <option value="E">Emissão</option>
                <option value="P">Previsão Entrega</option>
              </select>
              <Rotulo largura="w-auto">Horário</Rotulo>
              <Input
                type="time"
                step={1}
                value={filtros.hora_inicial}
                onChange={(e) => set("hora_inicial", e.target.value)}
                disabled={filtros.tipo_busca === "E"}
                className="w-28"
              />
              <Input
                type="time"
                step={1}
                value={filtros.hora_final}
                onChange={(e) => set("hora_final", e.target.value)}
                disabled={filtros.tipo_busca === "E"}
                className="w-28"
              />
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <CodigoLista rotulo="Ponto de Retirada" valores={filtros.locais_retirada} onChange={(v) => set("locais_retirada", v)} onLupa={() => setLookup("ponto")} />
              <Rotulo>Tipo Documento</Rotulo>
              <select value={filtros.tipo_documento} onChange={(e) => set("tipo_documento", e.target.value)} className={`${SELECT} w-40`}>
                {TIPOS_DOC.map(([v, r]) => (
                  <option key={v} value={v}>
                    {r}
                  </option>
                ))}
              </select>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Rotulo>Canal de Venda</Rotulo>
              <select value={filtros.canal_venda} onChange={(e) => set("canal_venda", e.target.value)} className={`${SELECT} w-56`}>
                <option value="">Todas</option>
                {(cadastros.data?.canais_venda ?? []).map((c) => (
                  <option key={String(c.IDTIPOMOVVENDA)} value={String(c.IDTIPOMOVVENDA)}>
                    {txt(c.IDTIPOMOVVENDA)} - {txt(c.DESCRTIPOMOVVENDA)}
                  </option>
                ))}
              </select>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Rotulo>Documento</Rotulo>
              <Input
                value={filtros.documento}
                onChange={(e) => set("documento", e.target.value.replace(/\D/g, ""))}
                onKeyDown={(e) => e.key === "Enter" && ok()}
                className="w-32 tabular-nums"
              />
              <label className="ml-2 flex items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  className="accent-primary"
                  checked={filtros.multipla}
                  onChange={(e) => set("multipla", e.target.checked)}
                />
                Múltipla Seleção
              </label>
              <label
                className="ml-2 flex items-center gap-2 text-sm"
                title="No Enviar ao Fusion, lista também as cargas já formadas no CISS — pré-cargas e pedidos dessas cargas vão juntos numa carga só."
              >
                <input
                  type="checkbox"
                  className="accent-primary"
                  checked={filtros.pre_cargas_e_cargas}
                  onChange={(e) => set("pre_cargas_e_cargas", e.target.checked)}
                />
                Mostrar Pré-cargas e Cargas
              </label>
              <span className="flex-1" />
              <Button type="button" variant="outline" onClick={() => setAvancados(true)}>
                <SlidersHorizontal className="size-4" />
                Filtros Avançados
              </Button>
              <Button type="button" onClick={ok} disabled={pesquisa.isPending}>
                {pesquisa.isPending ? <LoaderCircle className="size-4 animate-spin" /> : <Search className="size-4" />}
                Ok
              </Button>
              <Button type="button" variant="ghost" onClick={cancelar}>
                Cancelar
              </Button>
            </div>
          </div>
        </div>
      </fieldset>

      {/* Documentos */}
      <Grade
        colunas={colunasDoc}
        linhas={documentos}
        chave={chaveDoc}
        selecionadas={docsSelSet}
        onClicar={clicarDoc}
        corLinha={(d) => (txt(d.FLAGATRASADO) === "T" ? "text-destructive-text" : undefined)}
        altura="h-80"
        vazia={pesquisa.isPending ? "Carregando os documentos, aguarde..." : "Nenhum documento. Informe os filtros e clique em Ok."}
        rodape={
          <div className="flex gap-6 tabular-nums">
            <span className="font-medium">Total Registros: {documentos.length}</span>
            {docsSel.length > 0 && <span className="text-muted-foreground">Peso selecionado: {fmt3(pesoSelecionado)}</span>}
          </div>
        }
      />

      {/* Produtos | setas | Produtos selecionados */}
      <div className="flex gap-2">
        <div className="flex min-w-0 flex-1 flex-col gap-1.5">
          <div className="flex items-center justify-between">
            <span className="text-sm font-medium">Produtos</span>
            <div className="flex items-center gap-1">
              <div className="flex gap-1 rounded-md bg-muted p-0.5 text-xs">
                {(
                  [
                    ["liberados", "Liberados"],
                    ["outros", `Outros Itens [ ${outros.length} ]`],
                  ] as const
                ).map(([v, r]) => (
                  <button
                    key={v}
                    type="button"
                    onClick={() => setAbaProdutos(v)}
                    className={`rounded px-2 py-0.5 ${abaProdutos === v ? "bg-card font-medium shadow-xs" : "text-muted-foreground"}`}
                  >
                    {r}
                  </button>
                ))}
              </div>
              <span
                className="text-muted-foreground"
                title="Liberados: produtos com quantidade disponível pra pré-carga nos pontos de retirada da pesquisa. Outros Itens: os demais itens do pedido (outro ponto de retirada, ou sem saldo a liberar)."
              >
                <Info className="size-4" />
              </span>
            </div>
          </div>
          {abaProdutos === "liberados" ? (
            <Grade
              colunas={colunasProduto(editarEsquerda)}
              linhas={liberados}
              chave={(it) => it.chave}
              altura="h-80"
              vazia={
                carregandoProdutos ? (
                  <LoaderCircle className="size-4 animate-spin" />
                ) : docsSel.length ? (
                  "Nenhum produto liberado."
                ) : (
                  "Clique num documento para ver os produtos."
                )
              }
            />
          ) : (
            <Grade
              colunas={[
                { titulo: "Código", chave: "cod", largura: 70, alinhar: "right", valor: (o) => txt(o.linha.IDSUBPRODUTO) },
                { titulo: "Descrição do Produto", chave: "desc", largura: 220, valor: (o) => txt(o.linha.DESCRRESPRODUTO) },
                { titulo: "Ponto de Retirada", chave: "local", largura: 220, valor: (o) => txt(o.linha.DESCRLOCALRETIRADA) },
                { titulo: "Qtd. Vendida", chave: "qv", largura: 90, alinhar: "right", valor: (o) => fmt3(o.linha.QTDPRODUTO) },
                { titulo: "Qtd. Entregar", chave: "qe", largura: 90, alinhar: "right", valor: (o) => fmt3(o.linha.QTDENTREGAR) },
                { titulo: "Qtd. Liberar", chave: "ql", largura: 90, alinhar: "right", valor: (o) => fmt3(o.linha.QTDLIBERAR) },
                { titulo: "Previsão Entrega", chave: "prev", largura: 130, alinhar: "center", valor: (o) => fmtDataHora(o.linha.DTPREVENTREGA) },
              ]}
              linhas={outros}
              chave={(o) => `${chaveDoc(o.doc)}|${o.linha.IDSUBPRODUTO}|${txt(o.linha.DESCRLOCALRETIRADA)}`}
              altura="h-80"
              vazia="Nenhum outro item."
            />
          )}
        </div>

        <div className="flex flex-col justify-center gap-2 pt-6">
          {setas.map(([icone, fn, dica]) => (
            <Button key={dica} type="button" variant="outline" size="icon" onClick={fn} title={dica}>
              {icone}
            </Button>
          ))}
        </div>

        <div className="flex min-w-0 flex-1 flex-col gap-1.5">
          <div className="flex items-center justify-between">
            <span className="text-sm font-medium">Produtos selecionados</span>
            <span className="text-xs tabular-nums text-muted-foreground">
              Peso: {fmt3(totalDireita.peso)} · Tamanho: {fmt3(totalDireita.tamanho)}
            </span>
          </div>
          <Grade
            colunas={colunasProduto(editarDireita)}
            linhas={direita}
            chave={(it) => it.chave}
            altura="h-80"
            vazia="Use as setas para trazer produtos."
          />
        </div>
      </div>

      {/* Rodapé — funções do CISSPoder fora do escopo */}
      <div className="flex flex-wrap gap-1.5">
        {[
          "Alterar Ponto de Retirada",
          "Conferente Responsável",
          "Resumo Carregamento",
          "Exibir Rota",
          "Alterar Dados Entrega",
          "Alterar Observação",
          "Resumo de Separação",
        ].map((b) => (
          <span key={b} title={NAO_DISPONIVEL}>
            <Button type="button" variant="outline" size="sm" disabled>
              {b}
            </Button>
          </span>
        ))}
        <span title={documentoAtual ? undefined : "Clique num documento da grade."}>
          <Button
            type="button"
            variant="outline"
            size="sm"
            disabled={!documentoAtual}
            onClick={() => setMovimentoAberto(true)}
          >
            Movimento de Entrega
          </Button>
        </span>
      </div>

      {/* Popups */}
      {lookup === "estoque" && (
        <LookupLista titulo="Empresa Estoque" opcoes={opEmpresas} marcados={filtros.empresas_estoque} onFechar={() => setLookup(null)} onOk={fecharLookup("empresas_estoque")} />
      )}
      {lookup === "origem" && (
        <LookupLista titulo="Empresa Origem" opcoes={opEmpresas} marcados={filtros.empresas_venda} onFechar={() => setLookup(null)} onOk={fecharLookup("empresas_venda")} />
      )}
      {lookup === "ponto" && (
        <LookupLista titulo="Ponto de Retirada" opcoes={opLocais} marcados={filtros.locais_retirada} onFechar={() => setLookup(null)} onOk={fecharLookup("locais_retirada")} />
      )}
      {lookup === "regiao" && (
        <LookupLista titulo="Região" opcoes={opRegioes} marcados={filtros.regioes} onFechar={() => setLookup(null)} onOk={fecharLookup("regioes")} />
      )}
      {lookup === "cidade" && (
        <LookupLista
          titulo="Cidade"
          opcoes={cidadesConhecidas.filter((c) => filtros.cidades.includes(c.id))}
          marcados={filtros.cidades}
          buscar={async (termo) => {
            const r = await buscarCidadesEntregaDeposito(termo);
            const ops = r.cidades.map((c) => ({ id: num(c.IDCIDADE), nome: `${txt(c.DESCRCIDADE)}/${txt(c.UF)}` }));
            setCidadesConhecidas((k) => [...k, ...ops]);
            return ops;
          }}
          onFechar={() => setLookup(null)}
          onOk={fecharLookup("cidades")}
        />
      )}
      {avancados && (
        <FiltrosAvancados
          filtros={filtros}
          onOk={(f) => {
            setFiltros((x) => ({ ...x, ...f }));
            setAvancados(false);
          }}
          onFechar={() => setAvancados(false)}
        />
      )}
      {pedirDescricao && (
        <DescricaoPreCarga gravando={gravacao.isPending} onOk={(d) => gravacao.mutate(d)} onFechar={() => setPedirDescricao(false)} />
      )}
      {enviarAberto && (
        <EnvioFusion
          comCargas={filtros.pre_cargas_e_cargas}
          onComCargas={(v) => set("pre_cargas_e_cargas", v)}
          onFechar={() => setEnviarAberto(false)}
        />
      )}
      {movimentoAberto && documentoAtual && (
        <MovimentoEntregaDialog
          documento={{
            id_empresa: num(documentoAtual.IDEMPRESA),
            id_planilha: num(documentoAtual.IDPLANILHA),
            id_documento: num(documentoAtual.IDDOCUMENTO),
            serie: txt(documentoAtual.SERIENOTA),
            tipo_documento: txt(documentoAtual.TIPODOCUMENTO),
          }}
          onFechar={() => setMovimentoAberto(false)}
        />
      )}
    </div>
  );
}

// --- Filtros Avançados ----------------------------------------------------------

function FiltrosAvancados({
  filtros,
  onOk,
  onFechar,
}: {
  filtros: FiltrosEntregaDeposito;
  onOk: (f: Partial<FiltrosEntregaDeposito>) => void;
  onFechar: () => void;
}) {
  const vazio = { id_clifor: "", bairro: "", endereco: "", subprodutos: "", cep_inicial: "", cep_final: "", listas_presente: "" };
  const [f, setF] = useState({
    id_clifor: filtros.id_clifor,
    bairro: filtros.bairro,
    endereco: filtros.endereco,
    subprodutos: filtros.subprodutos,
    cep_inicial: filtros.cep_inicial,
    cep_final: filtros.cep_final,
    listas_presente: filtros.listas_presente,
  });
  const linha = (rotulo: string, campo: keyof typeof f, classe = "") => (
    <div className="flex items-center gap-2">
      <Rotulo>{rotulo}</Rotulo>
      <Input value={f[campo]} onChange={(e) => setF((x) => ({ ...x, [campo]: e.target.value }))} className={classe} />
    </div>
  );
  return (
    <Dialog open onOpenChange={(aberto) => !aberto && onFechar()}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Filtros Avançados</DialogTitle>
        </DialogHeader>
        <div className="flex flex-col gap-2">
          {linha("Cliente (código)", "id_clifor", "w-32")}
          {linha("Bairro", "bairro")}
          {linha("Endereço", "endereco")}
          {linha("Produtos (códigos)", "subprodutos")}
          <div className="flex items-center gap-2">
            <Rotulo>CEP</Rotulo>
            <Input value={f.cep_inicial} onChange={(e) => setF((x) => ({ ...x, cep_inicial: e.target.value.replace(/\D/g, "") }))} className="w-32" />
            <span className="text-sm text-muted-foreground">a</span>
            <Input value={f.cep_final} onChange={(e) => setF((x) => ({ ...x, cep_final: e.target.value.replace(/\D/g, "") }))} className="w-32" />
          </div>
          {linha("Lista de presente", "listas_presente", "w-40")}
        </div>
        <DialogFooter className="sm:justify-between">
          <Button type="button" variant="ghost" onClick={() => setF(vazio)}>
            Limpar
          </Button>
          <div className="flex gap-2">
            <Button type="button" variant="outline" onClick={onFechar}>
              Cancelar
            </Button>
            <Button type="button" onClick={() => onOk(f)}>
              Ok
            </Button>
          </div>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// --- w_descricao_pre_carga ------------------------------------------------------

function DescricaoPreCarga({
  gravando,
  onOk,
  onFechar,
}: {
  gravando: boolean;
  onOk: (descricao: string) => void;
  onFechar: () => void;
}) {
  const [descricao, setDescricao] = useState("");
  const [erro, setErro] = useState<string | null>(null);
  const confirmar = () => {
    if (!descricao.trim()) return setErro("Informe a descrição da pré-carga!");
    onOk(descricao.trim());
  };
  return (
    <Dialog open onOpenChange={(aberto) => !aberto && !gravando && onFechar()}>
      <DialogContent className="max-w-sm">
        <DialogHeader>
          <DialogTitle>Pré-Carga</DialogTitle>
          <DialogDescription>Descrição da pré-carga (até 30 caracteres).</DialogDescription>
        </DialogHeader>
        <Input
          autoFocus
          value={descricao}
          maxLength={30}
          onChange={(e) => setDescricao(e.target.value.toUpperCase())}
          onKeyDown={(e) => e.key === "Enter" && confirmar()}
        />
        {erro && <p className="text-sm text-destructive-text">{erro}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" onClick={onFechar} disabled={gravando}>
            Cancelar
          </Button>
          <Button type="button" onClick={confirmar} disabled={gravando}>
            {gravando && <LoaderCircle className="size-4 animate-spin" />}
            Ok
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// --- Envio ao Fusion (não existe no CISSPoder) ----------------------------------

function composicaoLote(l: LoteEntregaDeposito): string {
  const partes = [];
  if (l.pre_cargas.length) partes.push(`pré-cargas ${l.pre_cargas.map((p) => p.id_precarga).join(", ")}`);
  if (l.cargas?.length) partes.push(`cargas ${l.cargas.map((c) => `${c.id_empresa}_${c.id_planilha}`).join(", ")}`);
  return partes.join(" + ");
}

/** Linha da grade do envio: pré-carga desta tela ou (com "Mostrar
 *  Pré-cargas e Cargas") carga já formada no CISS. */
type LinhaEnvio =
  | { tipo: "P"; chave: string; pc: PreCargaGerada }
  | { tipo: "C"; chave: string; carga: CargaEntregaDeposito };

function EnvioFusion({
  comCargas,
  onComCargas,
  onFechar,
}: {
  comCargas: boolean;
  onComCargas: (v: boolean) => void;
  onFechar: () => void;
}) {
  const queryClient = useQueryClient();
  // Sempre do CISS, na hora: pré-carga pode ter sido apagada ou alterada lá.
  const dados = useQuery({
    queryKey: ["entrega-deposito-pre-cargas", comCargas],
    queryFn: () => getPreCargasEntregaDeposito(comCargas),
    staleTime: 0,
    refetchOnMount: "always",
  });
  const [marcadas, setMarcadas] = useState<string[]>([]);
  const [motorista, setMotorista] = useState<MotoristaFusion | null>(null);
  const [veiculo, setVeiculo] = useState<VeiculoFusion | null>(null);
  const [dtSaida, setDtSaida] = useState("");
  const [aviso, setAviso] = useState<Aviso>(null);
  const linhas: LinhaEnvio[] = useMemo(
    () => [
      ...(dados.data?.pre_cargas ?? []).map((pc) => ({ tipo: "P" as const, chave: `P|${pc.id_empresa}|${pc.id_precarga}`, pc })),
      ...(comCargas ? (dados.data?.cargas ?? []) : []).map((carga) => ({
        tipo: "C" as const,
        chave: `C|${carga.id_empresa}|${carga.id_planilha}`,
        carga,
      })),
    ],
    [dados.data, comCargas],
  );
  // Marcada que sumiu do CISS numa atualização (ou carga escondida ao
  // desmarcar o filtro) deixa de contar.
  useEffect(() => {
    if (!dados.data) return;
    const existentes = new Set(linhas.map((l) => l.chave));
    setMarcadas((m) => (m.every((k) => existentes.has(k)) ? m : m.filter((k) => existentes.has(k))));
  }, [dados.data, linhas]);
  const marcadasLinhas = linhas.filter((l) => marcadas.includes(l.chave));
  const escolhidas = marcadasLinhas.flatMap((l) =>
    l.tipo === "P" ? [{ id_empresa: l.pc.id_empresa, id_precarga: l.pc.id_precarga }] : [],
  );
  const cargasEscolhidas = marcadasLinhas.flatMap((l) =>
    l.tipo === "C" ? [{ id_empresa: l.carga.id_empresa, id_planilha: l.carga.id_planilha }] : [],
  );
  const totalEscolhido = escolhidas.length + cargasEscolhidas.length;
  const corpo = {
    pre_cargas: escolhidas,
    cargas: cargasEscolhidas,
    motorista_codigo_erp: motorista?.codigo_erp ?? null,
    veiculo_codigo_erp: veiculo?.codigo_erp ?? null,
    dt_saida: dtSaida ? `${dtSaida.replace("T", " ")}:00` : null,
  };
  const atualizar = () => void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-pre-cargas"] });
  const resultado = (r: ResultadoEnvioEntregaDeposito) => {
    atualizar();
    if (r.status === "enviado") {
      setMarcadas([]);
      const rot = r.roteirizacao;
      if (rot && rot.status !== "roteirizado")
        setAviso({
          tipo: "erro",
          texto: `Carga ${r.lote?.codigo_erp} enviada ao Fusion, mas NÃO roteirizada (não aparece no app do motorista): ${rot.motivo ?? rot.status}. Use "Roteirizar" abaixo.`,
        });
      else
        setAviso({
          tipo: "ok",
          texto: `Carga ${r.lote?.codigo_erp} enviada e roteirizada no Fusion (romaneio ${r.lote?.romaneio_id}) — já aparece no app do motorista.`,
        });
    } else setAviso({ tipo: "erro", texto: r.motivo ?? r.status });
  };
  const roteirizar = useMutation({
    mutationFn: (lote: LoteEntregaDeposito) => roteirizarLoteEntregaDeposito(lote.id),
    onSuccess: (r) => {
      atualizar();
      setAviso(
        r.status === "roteirizado"
          ? { tipo: "ok", texto: `Carga ${r.lote?.codigo_erp} roteirizada (romaneio ${r.lote?.romaneio_id}).` }
          : { tipo: "erro", texto: r.motivo ?? r.status },
      );
    },
    onError: (e: unknown) => setAviso({ tipo: "erro", texto: erroTexto(e) }),
  });
  const falhou = (e: unknown) => setAviso({ tipo: "erro", texto: erroTexto(e) });
  const preview = useMutation({ mutationFn: () => previewEnvioEntregaDeposito(corpo), onError: falhou });
  const enviar = useMutation({ mutationFn: () => enviarEntregaDeposito(corpo), onSuccess: resultado, onError: falhou });
  const reenviar = useMutation({
    mutationFn: (lote: LoteEntregaDeposito) =>
      reenviarLoteEntregaDeposito(lote.id, {
        motorista_codigo_erp: motorista?.codigo_erp ?? lote.motorista_codigo_erp,
        veiculo_codigo_erp: veiculo?.codigo_erp ?? lote.veiculo_codigo_erp,
        dt_saida: corpo.dt_saida,
      }),
    onSuccess: resultado,
    onError: falhou,
  });
  const [verNaoAplicaveis, setVerNaoAplicaveis] = useState(false);
  const naoAplicaveis = dados.data?.nao_aplicaveis ?? [];
  const naoAplicavel = useMutation({
    mutationFn: (v: { pre_cargas: { id_empresa: number; id_precarga: number }[]; nao_aplicavel: boolean }) =>
      marcarNaoAplicavelEntregaDeposito(v),
    onSuccess: (r, v) => {
      atualizar();
      if (v.nao_aplicavel) setMarcadas([]);
      setAviso({
        tipo: "ok",
        texto: v.nao_aplicavel
          ? `${r.alteradas} pré-carga(s) marcada(s) como não aplicável — não vão ao Fusion.`
          : `${r.alteradas} pré-carga(s) de volta ao envio.`,
      });
    },
    onError: falhou,
  });
  const lotesComFalha = (dados.data?.lotes ?? []).filter((l) => l.status !== "ENVIADO");
  const enviados = (dados.data?.lotes ?? []).filter((l) => l.status === "ENVIADO").slice(0, 10);
  const naoRoteirizados = (dados.data?.lotes ?? []).filter(
    // Só lote que passou pela roteirização automática: os anteriores a ela não têm registro (roteirizados na tela 3.1).
    (l) => l.status === "ENVIADO" && !l.roteirizado_em && (l.roteirizacao_erro || l.romaneio_id),
  );
  const fmtIso = (v?: string | null) => (v ? new Date(v).toLocaleString("pt-BR") : "");

  return (
    <Dialog open onOpenChange={(aberto) => !aberto && onFechar()}>
      <DialogContent className="max-h-[90vh] max-w-4xl overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Enviar ao Fusion</DialogTitle>
          <DialogDescription>
            {comCargas
              ? "As pré-cargas e cargas marcadas vão juntas como uma carga só, com o motorista e o veículo escolhidos."
              : "As pré-cargas marcadas vão juntas como uma carga só, com o motorista e o veículo escolhidos."}
          </DialogDescription>
        </DialogHeader>

        {aviso && (
          <p
            className={`rounded-md px-3 py-2.5 text-sm ${
              aviso.tipo === "erro" ? "bg-destructive/10 text-destructive-text" : "bg-green-500/10 text-foreground"
            }`}
          >
            {aviso.texto}
          </p>
        )}

        <label className="-mb-1 flex w-fit items-center gap-2 text-sm">
          <input type="checkbox" className="accent-primary" checked={comCargas} onChange={(e) => onComCargas(e.target.checked)} />
          Mostrar Pré-cargas e Cargas
        </label>
        <Grade<LinhaEnvio>
          colunas={[
            {
              titulo: "",
              chave: "sel",
              largura: 32,
              alinhar: "center",
              valor: (l) => <input type="checkbox" readOnly className="accent-primary" checked={marcadas.includes(l.chave)} />,
            },
            ...(comCargas
              ? [{ titulo: "Tipo", chave: "tipo", largura: 80, valor: (l: LinhaEnvio) => (l.tipo === "P" ? "Pré-carga" : "Carga") }]
              : []),
            {
              titulo: comCargas ? "Código" : "Pré-Carga",
              chave: "id",
              largura: 100,
              alinhar: "right",
              valor: (l) => (l.tipo === "P" ? l.pc.id_precarga : `${l.carga.id_empresa}_${l.carga.id_planilha}`),
            },
            { titulo: "Empresa", chave: "emp", largura: 70, alinhar: "right", valor: (l) => (l.tipo === "P" ? l.pc : l.carga).id_empresa },
            { titulo: "Descrição", chave: "desc", largura: 220, valor: (l) => (l.tipo === "P" ? l.pc : l.carga).descricao },
            { titulo: "Docs.", chave: "docs", largura: 55, alinhar: "right", valor: (l) => (l.tipo === "P" ? (l.pc.documentos ?? "") : "") },
            { titulo: "Itens", chave: "itens", largura: 55, alinhar: "right", valor: (l) => (l.tipo === "P" ? (l.pc.itens ?? "") : "") },
            {
              titulo: comCargas ? "Usuário / Motorista" : "Usuário",
              chave: "usu",
              largura: 140,
              valor: (l) => (l.tipo === "P" ? (l.pc.usuario ?? "") : [l.carga.motorista, l.carga.placa].filter(Boolean).join(" · ")),
            },
            {
              titulo: "Data",
              chave: "em",
              largura: 150,
              alinhar: "center",
              valor: (l) => (l.tipo === "P" ? fmtIso(l.pc.criado_em) : fmtIso(l.carga.criado_em)),
            },
          ]}
          linhas={linhas}
          chave={(l) => l.chave}
          selecionadas={new Set(marcadas)}
          onClicar={(l) => setMarcadas((m) => (m.includes(l.chave) ? m.filter((x) => x !== l.chave) : [...m, l.chave]))}
          altura="h-48"
          vazia={
            dados.isFetching
              ? "Buscando pré-cargas no CISS…"
              : dados.isError
                ? erroTexto(dados.error)
                : comCargas
                  ? "Nenhuma pré-carga desta tela nem carga do CISS pendente de envio."
                  : "Nenhuma pré-carga desta tela pendente de envio (últimos 30 dias)."
          }
        />
        <div className="-mt-2 flex items-center justify-between text-xs text-muted-foreground">
          <span>
            Pré-cargas gravadas nesta tela, conferidas agora no CISS (últimos 30 dias)
            {comCargas ? "; cargas formadas no CISS, ainda não enviadas (últimos 7 dias)." : "."}
          </span>
          <Button type="button" variant="ghost" size="sm" onClick={atualizar} disabled={dados.isFetching}>
            {dados.isFetching ? <LoaderCircle className="size-4 animate-spin" /> : null}
            Atualizar
          </Button>
        </div>

        <div className="grid gap-3 sm:grid-cols-2">
          <MotoristaPickerFusion id="ed-envio-mot" sugestao={null} escolhido={motorista} onEscolher={setMotorista} />
          <VeiculoPickerFusion id="ed-envio-vei" sugestao={null} escolhido={veiculo} onEscolher={setVeiculo} />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Rotulo largura="w-auto">Data de saída</Rotulo>
          <Input type="datetime-local" value={dtSaida} onChange={(e) => setDtSaida(e.target.value)} className="w-56" />
          <span className="text-xs text-muted-foreground">vazio = amanhã 07:00</span>
        </div>

        {preview.data && (
          <div className="rounded-md border border-border p-3 text-sm">
            <p>{preview.data.pedidos} pedido(s) na carga.</p>
            {preview.data.avisos.map((a) => (
              <p key={a} className={preview.data.avisos_bloqueantes.includes(a) ? "text-destructive-text" : "text-muted-foreground"}>
                {a}
              </p>
            ))}
          </div>
        )}

        <DialogFooter>
          <Button
            type="button"
            variant="outline"
            className="sm:mr-auto"
            title="Tira as pré-cargas marcadas do envio ao Fusion (continuam no CISS). Dá pra desfazer."
            onClick={() => naoAplicavel.mutate({ pre_cargas: escolhidas, nao_aplicavel: true })}
            disabled={!escolhidas.length || cargasEscolhidas.length > 0 || naoAplicavel.isPending}
          >
            {naoAplicavel.isPending ? <LoaderCircle className="size-4 animate-spin" /> : <Ban className="size-4" />}
            Não aplicável
          </Button>
          <Button type="button" variant="outline" onClick={() => preview.mutate()} disabled={!totalEscolhido || preview.isPending}>
            {preview.isPending && <LoaderCircle className="size-4 animate-spin" />}
            Conferir
          </Button>
          <Button type="button" onClick={() => enviar.mutate()} disabled={!totalEscolhido || !motorista || !veiculo || enviar.isPending}>
            {enviar.isPending ? <LoaderCircle className="size-4 animate-spin" /> : <Send className="size-4" />}
            {cargasEscolhidas.length
              ? `Enviar ${escolhidas.length} pré-carga(s) e ${cargasEscolhidas.length} carga(s) como uma carga`
              : `Enviar ${escolhidas.length || ""} pré-carga(s) como uma carga`}
          </Button>
        </DialogFooter>

        {naoAplicaveis.length > 0 && (
          <div className="flex flex-col gap-1 text-sm">
            <button
              type="button"
              className="w-fit text-left font-medium text-muted-foreground hover:text-foreground"
              onClick={() => setVerNaoAplicaveis((v) => !v)}
            >
              {verNaoAplicaveis ? "▾" : "▸"} Não aplicáveis ({naoAplicaveis.length})
            </button>
            {verNaoAplicaveis &&
              naoAplicaveis.map((p) => (
                <div key={`${p.id_empresa}|${p.id_precarga}`} className="flex items-center gap-3 rounded-md bg-muted/40 px-3 py-1.5">
                  <span className="font-mono">{p.id_precarga}</span>
                  <span className="min-w-0 flex-1 truncate">{p.descricao}</span>
                  <span className="text-xs text-muted-foreground">
                    {p.nao_aplicavel_por} · {fmtIso(p.nao_aplicavel_em)}
                  </span>
                  <Button
                    type="button"
                    size="sm"
                    variant="ghost"
                    onClick={() =>
                      naoAplicavel.mutate({
                        pre_cargas: [{ id_empresa: p.id_empresa, id_precarga: p.id_precarga }],
                        nao_aplicavel: false,
                      })
                    }
                    disabled={naoAplicavel.isPending}
                  >
                    Devolver ao envio
                  </Button>
                </div>
              ))}
          </div>
        )}
        {lotesComFalha.length > 0 && (
          <div className="flex flex-col gap-1.5">
            <p className="text-sm font-medium text-destructive-text">Cargas com falha no envio</p>
            {lotesComFalha.map((l) => (
              <div key={l.id} className="flex items-center gap-3 rounded-md bg-destructive/5 px-3 py-2 text-sm">
                <span className="font-mono">{l.codigo_erp}</span>
                <span className="text-muted-foreground">{composicaoLote(l)}</span>
                <span className="min-w-0 flex-1 truncate text-destructive-text" title={l.motivo ?? ""}>
                  {l.motivo}
                </span>
                <Button type="button" size="sm" variant="outline" onClick={() => reenviar.mutate(l)} disabled={reenviar.isPending}>
                  Reenviar
                </Button>
              </div>
            ))}
          </div>
        )}
        {naoRoteirizados.length > 0 && (
          <div className="flex flex-col gap-1.5">
            <p className="text-sm font-medium text-destructive-text">Enviadas mas não roteirizadas (não aparecem no app do motorista)</p>
            {naoRoteirizados.map((l) => (
              <div key={l.id} className="flex items-center gap-3 rounded-md bg-destructive/5 px-3 py-2 text-sm">
                <span className="font-mono">{l.codigo_erp}</span>
                <span className="text-muted-foreground">romaneio {l.romaneio_id ?? "?"}</span>
                <span className="min-w-0 flex-1 truncate text-destructive-text" title={l.roteirizacao_erro ?? ""}>
                  {l.roteirizacao_erro}
                </span>
                <Button type="button" size="sm" variant="outline" onClick={() => roteirizar.mutate(l)} disabled={roteirizar.isPending}>
                  Roteirizar
                </Button>
              </div>
            ))}
          </div>
        )}
        {enviados.length > 0 && (
          <div className="flex flex-col gap-1 text-sm">
            <p className="font-medium">Últimas cargas enviadas</p>
            {enviados.map((l) => (
              <p key={l.id} className="text-muted-foreground">
                <span className="font-mono text-foreground">{l.codigo_erp}</span> · {composicaoLote(l)} · {l.motorista_nome} / {l.veiculo_descricao} ·{" "}
                {fmtIso(l.enviado_em)}
                {l.roteirizado_em ? ` · roteirizada (romaneio ${l.romaneio_id})` : l.romaneio_id || l.roteirizacao_erro ? " · não roteirizada" : ""}
              </p>
            ))}
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
}
