/**
 * Cópia da aba "Entrega Depósito" do CISSPoder (w_logistica /
 * uo_preparacao_carga), só o caminho de pré-carga. Layout, rótulos, colunas,
 * setas e comportamento seguem a tela original — o usuário não deveria
 * precisar reaprender nada. O que é de outra função do CISS (outras abas,
 * botões do rodapé) aparece no mesmo lugar, desabilitado.
 *
 * Fluxo, como no original:
 * - "Ok" roda a pesquisa (d_carga_pesquisa) com o grupo de filtros;
 * - clicar num documento carrega os produtos (d_carga_produtos) em
 *   "Liberados" e os demais itens do pedido em "Outros Itens"
 *   (d_carga_produtos_outros); com "Múltipla Seleção", vários documentos;
 * - as setas passam produtos marcados (→), todos (⇒), e devolvem (←, ⇐);
 * - Gravar (barra de ferramentas ou Ctrl+S) pede a descrição
 *   (w_descricao_pre_carga) e grava UMA pré-carga com os
 *   "Produtos selecionados".
 * Depois, "Enviar ao Fusion" junta pré-cargas gravadas aqui numa carga só.
 */
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { LoaderCircle, Save, Search, Send, X } from "lucide-react";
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
  pesquisarEntregaDeposito,
  previewEnvioEntregaDeposito,
  reenviarLoteEntregaDeposito,
  type FiltrosEntregaDeposito,
  type LinhaCiss,
  type LoteEntregaDeposito,
} from "@/api";
import { MotoristaPickerFusion } from "@/tools/cargas_fusion/MotoristaPickerFusion";
import { VeiculoPickerFusion } from "@/tools/cargas_fusion/VeiculoPickerFusion";
import type { MotoristaFusion, VeiculoFusion } from "@/types";

// --- Aparência PowerBuilder ---------------------------------------------------

const FONTE = { fontFamily: "Tahoma, 'Segoe UI', Arial, sans-serif", fontSize: 11 } as const;
const AZUL_CAB = "#3c8ee0";
const AZUL_SEL = "#0a64d6";
const LINHA_PAR = "#e3e6f1";
const LINHA_IMPAR = "#cdd3e6";
const CINZA = "#f0f0f0";

function erroTexto(e: unknown): string {
  return e instanceof ApiError ? e.message : "Erro inesperado.";
}

const num = (v: unknown) => Number(v ?? 0);

/** `###,###.000` do PowerBuilder: 0,800 aparece como ",800". */
function fmt3(v: unknown): string {
  if (v === null || v === undefined || v === "") return "";
  const t = num(v).toLocaleString("pt-BR", { minimumFractionDigits: 3, maximumFractionDigits: 3 });
  return t.startsWith("0,") ? t.slice(1) : t;
}

/** "2026-12-02T11:09:28.123-03:00" → "02/12/2026 11:09:28", sem mexer no fuso. */
function fmtDataHora(v: unknown): string {
  const m = String(v ?? "").match(/^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}:\d{2}:\d{2}))?/);
  if (!m) return "";
  return `${m[3]}/${m[2]}/${m[1]}${m[4] ? ` ${m[4]}` : ""}`;
}

function txt(v: unknown): string {
  return v === null || v === undefined ? "" : String(v).trim();
}

function Botao({
  children,
  onClick,
  disabled,
  title,
  largura,
}: {
  children: ReactNode;
  onClick?: () => void;
  disabled?: boolean;
  title?: string;
  largura?: number;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      title={title}
      style={{ ...FONTE, minWidth: largura }}
      className="h-[22px] border border-[#adadad] bg-[#e1e1e1] px-2 text-black hover:border-[#0078d7] hover:bg-[#e5f1fb] active:bg-[#cce4f7] disabled:cursor-default disabled:border-[#bfbfbf] disabled:bg-[#cccccc] disabled:text-[#838383]"
    >
      {children}
    </button>
  );
}

const NAO_DISPONIVEL = "Disponível só no CISSPoder — fora do escopo de pré-carga desta ferramenta.";

function Campo({
  value,
  onChange,
  largura,
  disabled,
  onEnter,
  type = "text",
  maxLength,
  alinhar,
}: {
  value: string;
  onChange: (v: string) => void;
  largura: number;
  disabled?: boolean;
  onEnter?: () => void;
  type?: string;
  maxLength?: number;
  alinhar?: "right";
}) {
  return (
    <input
      type={type}
      value={value}
      disabled={disabled}
      maxLength={maxLength}
      onChange={(e) => onChange(e.target.value)}
      onKeyDown={(e) => {
        if (e.key === "Enter" && onEnter) {
          e.preventDefault();
          onEnter();
        }
      }}
      style={{ ...FONTE, width: largura, textAlign: alinhar }}
      className="h-[19px] border border-[#7a7a7a] bg-white px-1 text-black outline-none focus:border-[#0078d7] disabled:bg-[#f0f0f0] disabled:text-[#6d6d6d]"
    />
  );
}

function Lupa({ onClick, disabled }: { onClick: () => void; disabled?: boolean }) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className="flex h-[19px] w-[19px] items-center justify-center border border-transparent hover:border-[#7a7a7a]"
      title="Pesquisar"
    >
      <Search className="size-3.5 text-black" strokeWidth={2.5} />
    </button>
  );
}

function Rotulo({ children, largura }: { children: ReactNode; largura?: number }) {
  return (
    <span style={{ ...FONTE, width: largura }} className="inline-block shrink-0 text-right text-black">
      {children}
    </span>
  );
}

/** Janela de diálogo no estilo das popups do CISSPoder. */
function Janela({
  titulo,
  children,
  onFechar,
  largura = 420,
}: {
  titulo: string;
  children: ReactNode;
  onFechar: () => void;
  largura?: number;
}) {
  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/20">
      <div style={{ ...FONTE, width: largura }} className="border border-[#6d6d6d] bg-[#f0f0f0] text-black shadow-xl">
        <div className="flex h-7 items-center justify-between bg-white px-2">
          <span>{titulo}</span>
          <button type="button" onClick={onFechar} className="px-2 hover:bg-[#e81123] hover:text-white">
            <X className="size-3.5" />
          </button>
        </div>
        <div className="p-3">{children}</div>
      </div>
    </div>
  );
}

function Mensagem({ texto, onOk }: { texto: string; onOk: () => void }) {
  return (
    <Janela titulo="Atenção" onFechar={onOk} largura={380}>
      <p className="mb-3 whitespace-pre-line">{texto}</p>
      <div className="flex justify-end">
        <Botao onClick={onOk} largura={75}>
          OK
        </Botao>
      </div>
    </Janela>
  );
}

// --- Lookup de códigos (🔍) --------------------------------------------------

interface Opcao {
  id: number;
  nome: string;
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
    return [...mapa.values()];
  }, [opcoes, extras]);
  const visiveis = todas.filter((o) => !filtro || `${o.id} ${o.nome}`.toUpperCase().includes(filtro.toUpperCase()));

  return (
    <Janela titulo={titulo} onFechar={onFechar} largura={460}>
      <div className="mb-2 flex items-center gap-2">
        <Rotulo>Pesquisar</Rotulo>
        <Campo
          value={filtro}
          onChange={setFiltro}
          largura={260}
          onEnter={async () => {
            if (buscar && filtro.trim()) setExtras(await buscar(filtro.trim()));
          }}
        />
        {buscar && (
          <Botao onClick={async () => filtro.trim() && setExtras(await buscar(filtro.trim()))}>Buscar</Botao>
        )}
      </div>
      <div className="h-72 overflow-y-auto border border-[#7a7a7a] bg-white">
        <table className="w-full border-collapse">
          <thead className="sticky top-0" style={{ background: AZUL_CAB, color: "white" }}>
            <tr>
              <th className="w-6" />
              <th className="px-1 text-center font-bold">Código</th>
              <th className="px-1 text-left font-bold">Descrição</th>
            </tr>
          </thead>
          <tbody>
            {visiveis.map((o, i) => (
              <tr
                key={o.id}
                style={{ background: i % 2 ? LINHA_IMPAR : LINHA_PAR }}
                className="cursor-default"
                onClick={() => setSel((s) => (s.includes(o.id) ? s.filter((x) => x !== o.id) : [...s, o.id]))}
              >
                <td className="text-center">
                  <input type="checkbox" readOnly checked={sel.includes(o.id)} />
                </td>
                <td className="px-1 text-right">{o.id}</td>
                <td className="px-1">{o.nome}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="mt-2 flex items-center gap-2">
        <Botao onClick={() => setSel(visiveis.map((o) => o.id))}>Marcar todos</Botao>
        <Botao onClick={() => setSel([])}>Desmarcar todos</Botao>
        <span className="ml-auto" />
        <Botao onClick={() => onOk(sel)} largura={75}>
          Ok
        </Botao>
        <Botao onClick={onFechar} largura={75}>
          Cancelar
        </Botao>
      </div>
    </Janela>
  );
}

/** "Empresa Estoque [1] 🔍 1,2,3": o campo recebe um código (Enter troca a
 * seleção por ele), a lupa abre a lista pra marcar vários, e ao lado fica a
 * seleção atual. */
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
    <div className="flex items-center gap-1">
      <Rotulo largura={86}>{rotulo}</Rotulo>
      <input
        value={texto}
        onChange={(e) => setTexto(e.target.value.replace(/\D/g, ""))}
        onBlur={aplicar}
        onKeyDown={(e) => e.key === "Enter" && aplicar()}
        style={{ ...FONTE, width: 68 }}
        className="h-[19px] border border-[#7a7a7a] bg-white px-1 text-black outline-none focus:border-[#0078d7]"
      />
      <Lupa onClick={onLupa} />
      <span style={FONTE} className="max-w-[260px] truncate text-black" title={valores.join(",")}>
        {valores.join(",")}
      </span>
    </div>
  );
}

// --- Grades -----------------------------------------------------------------

interface Coluna<T> {
  titulo: string;
  largura: number;
  alinhar?: "left" | "right" | "center";
  valor: (linha: T) => ReactNode;
}

function Grade<T>({
  colunas,
  linhas,
  chave,
  selecionadas,
  onClicar,
  altura,
  indicador = true,
  rodape,
  vazia,
}: {
  colunas: Coluna<T>[];
  linhas: T[];
  chave: (l: T) => string;
  selecionadas?: Set<string>;
  onClicar?: (l: T, e: React.MouseEvent) => void;
  altura: number | string;
  indicador?: boolean;
  rodape?: ReactNode;
  vazia?: ReactNode;
}) {
  return (
    <div className="flex flex-col border border-[#828790] bg-white" style={{ height: altura }}>
      <div className="min-h-0 flex-1 overflow-auto">
        <table className="border-collapse" style={{ ...FONTE, tableLayout: "fixed" }}>
          <thead className="sticky top-0 z-10">
            <tr style={{ background: AZUL_CAB, color: "white" }}>
              {indicador && <th style={{ width: 22 }} className="border-r border-white" />}
              {colunas.map((c) => (
                <th
                  key={c.titulo}
                  style={{ width: c.largura, minWidth: c.largura }}
                  className="h-[18px] truncate border-r border-white px-1 text-center font-bold"
                >
                  {c.titulo}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {linhas.map((l, i) => {
              const k = chave(l);
              const sel = selecionadas?.has(k);
              return (
                <tr
                  key={k}
                  onClick={(e) => onClicar?.(l, e)}
                  style={{ background: sel ? AZUL_SEL : i % 2 ? LINHA_IMPAR : LINHA_PAR, color: sel ? "white" : "black" }}
                  className="h-[17px] cursor-default"
                >
                  {indicador && <td style={{ background: sel ? "black" : undefined }} className="border-r border-white" />}
                  {colunas.map((c) => (
                    <td
                      key={c.titulo}
                      style={{ textAlign: c.alinhar ?? "left", maxWidth: c.largura }}
                      className="truncate whitespace-nowrap border-r border-white/70 px-1"
                    >
                      {c.valor(l)}
                    </td>
                  ))}
                </tr>
              );
            })}
          </tbody>
        </table>
        {linhas.length === 0 && vazia}
      </div>
      {rodape}
    </div>
  );
}

// --- Tipos locais ---------------------------------------------------------------

interface Documento extends LinhaCiss {}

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

const TIPOS_DOC: [string, string][] = [
  ["", "Todos"],
  ["N", "Nota Fiscal"],
  ["E", "Cupom Fiscal"],
  ["O", "Pedido de Venda"],
  ["C", "Condicional"],
];

const CHAVE_FILTROS = "entrega-deposito-filtros";

function filtrosIniciais(): FiltrosEntregaDeposito & { multipla: boolean } {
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

const COLUNAS_PRODUTO = (
  editar: (item: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) => void,
  comLote: boolean,
): Coluna<ItemProduto>[] => [
  {
    titulo: "",
    largura: 20,
    alinhar: "center",
    valor: (it) => (
      <input
        type="checkbox"
        checked={it.marcado}
        onClick={(e) => e.stopPropagation()}
        onChange={(e) => editar(it, "marcado", e.target.checked)}
      />
    ),
  },
  { titulo: "Código", largura: 64, alinhar: "right", valor: (it) => txt(it.linha.IDSUBPRODUTO) },
  { titulo: "Descrição do Produto", largura: 190, valor: (it) => txt(it.linha.DESCRICAO) },
  { titulo: "Disponível", largura: 62, alinhar: "right", valor: (it) => fmt3(it.linha.QTDSALDODISP) },
  {
    titulo: "Quantidade",
    largura: 66,
    alinhar: "right",
    valor: (it) => (
      <input
        value={it.quantidade}
        onClick={(e) => e.stopPropagation()}
        onChange={(e) => editar(it, "quantidade", e.target.value.replace(/[^\d,.]/g, ""))}
        style={{ ...FONTE, width: 58, textAlign: "right" }}
        className="h-[15px] border-0 bg-white px-0.5 text-black outline-none"
      />
    ),
  },
  { titulo: "Cód. Barra", largura: 92, alinhar: "right", valor: (it) => txt(it.linha.IDCODBARPROD) },
  { titulo: "Previsão Entrega", largura: 116, alinhar: "center", valor: (it) => fmtDataHora(it.linha.DTPREVENTREGA) },
  { titulo: "Peso Bruto", largura: 96, alinhar: "right", valor: (it) => fmt3(it.linha.PESOBRUTO) },
  { titulo: "Tamanho", largura: 76, alinhar: "right", valor: (it) => fmt3(it.linha.TAMANHO) },
  ...(comLote ? [{ titulo: "Lote", largura: 150, alinhar: "right" as const, valor: (it: ItemProduto) => txt(it.linha.IDLOTE) }] : []),
];

function quantidadeNumero(q: string): number {
  return Number(q.replace(/\./g, "").replace(",", ".")) || Number(q) || 0;
}

// --- Tela -------------------------------------------------------------------

export function EntregaDepositoSection() {
  const queryClient = useQueryClient();
  const empresas = useQuery({ queryKey: ["empresas"], queryFn: getEmpresasCargasFusion });
  const cadastros = useQuery({ queryKey: ["entrega-deposito-cadastros"], queryFn: getCadastrosEntregaDeposito });
  const pendentes = useQuery({ queryKey: ["entrega-deposito-pre-cargas"], queryFn: getPreCargasEntregaDeposito });

  const [filtros, setFiltros] = useState(filtrosIniciais);
  const set = <K extends keyof typeof filtros>(k: K, v: (typeof filtros)[K]) => setFiltros((f) => ({ ...f, [k]: v }));
  useEffect(() => {
    const { documento: _d, ...resto } = filtros;
    localStorage.setItem(CHAVE_FILTROS, JSON.stringify(resto));
  }, [filtros]);

  // Primeira vez: empresas de estoque = todas, pontos de retirada = os com
  // integração Fusion.
  useEffect(() => {
    if (!filtros.empresas_estoque.length && empresas.data)
      set("empresas_estoque", empresas.data.empresas.map((e) => e.id_empresa));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [empresas.data]);
  useEffect(() => {
    if (!filtros.locais_retirada.length && cadastros.data)
      set(
        "locais_retirada",
        cadastros.data.locais.filter((l) => l.FLAGUTILIZAINTEGRACAOFUSION === "T").map((l) => num(l.IDLOCALRETIRADA)),
      );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [cadastros.data]);

  const [mensagem, setMensagem] = useState<string | null>(null);
  const [lookup, setLookup] = useState<null | "estoque" | "origem" | "cidade" | "regiao" | "ponto">(null);
  const [avancados, setAvancados] = useState(false);
  const [cidadesConhecidas, setCidadesConhecidas] = useState<Opcao[]>([]);

  const pesquisa = useMutation({
    mutationFn: pesquisarEntregaDeposito,
    onError: (e) => setMensagem(erroTexto(e)),
  });
  const documentos = (pesquisa.data?.documentos ?? []) as Documento[];

  const [docsSel, setDocsSel] = useState<string[]>([]);
  const [produtosPorDoc, setProdutosPorDoc] = useState<Record<string, { produtos: LinhaCiss[]; outros: LinhaCiss[] }>>({});
  const [carregandoProdutos, setCarregandoProdutos] = useState(false);
  const [esquerda, setEsquerda] = useState<Record<string, ItemProduto>>({});
  const [direita, setDireita] = useState<ItemProduto[]>([]);
  const [abaProdutos, setAbaProdutos] = useState<"liberados" | "outros">("liberados");
  const [pedirDescricao, setPedirDescricao] = useState(false);
  const [enviarAberto, setEnviarAberto] = useState(false);
  const locaisDaPesquisa = useRef<number[]>([]);

  function ok() {
    const { multipla: _m, ...f } = filtros;
    locaisDaPesquisa.current = f.locais_retirada;
    setDocsSel([]);
    setProdutosPorDoc({});
    setEsquerda({});
    pesquisa.mutate(f);
  }

  function cancelar() {
    pesquisa.reset();
    setDocsSel([]);
    setProdutosPorDoc({});
    setEsquerda({});
    setDireita([]);
  }

  const carregarDoc = useCallback(async (doc: Documento) => {
    const k = chaveDoc(doc);
    const r = await getProdutosEntregaDeposito({
      id_empresa_estoque: num(doc.IDEMPRESABAIXAEST),
      id_planilha: num(doc.IDPLANILHA),
      tipo_documento: txt(doc.TIPODOCUMENTO),
      locais_retirada: locaisDaPesquisa.current,
    });
    setProdutosPorDoc((m) => ({ ...m, [k]: r }));
    setEsquerda((e) => {
      const novo = { ...e };
      for (const p of r.produtos) {
        const kp = chaveProd(p);
        if (!novo[kp]) novo[kp] = { chave: kp, doc, linha: p, marcado: false, quantidade: fmt3(p.QTDSALDODISP).replace(/^,/, "0,") };
      }
      return novo;
    });
  }, []);

  async function clicarDoc(doc: Documento) {
    const k = chaveDoc(doc);
    let nova: string[];
    if (filtros.multipla) nova = docsSel.includes(k) ? docsSel.filter((x) => x !== k) : [...docsSel, k];
    else nova = [k];
    setDocsSel(nova);
    if (!filtros.multipla) {
      // Sem múltipla seleção a grade de produtos mostra só o documento atual.
      setEsquerda((e) => Object.fromEntries(Object.entries(e).filter(([, it]) => chaveDoc(it.doc) === k)));
    }
    if (nova.includes(k) && !produtosPorDoc[k]) {
      setCarregandoProdutos(true);
      try {
        await carregarDoc(doc);
      } catch (e) {
        setMensagem(erroTexto(e));
      } finally {
        setCarregandoProdutos(false);
      }
    }
  }

  const naDireita = useMemo(() => new Set(direita.map((d) => d.chave)), [direita]);
  const liberados = useMemo(
    () =>
      Object.values(esquerda).filter((it) => docsSel.includes(chaveDoc(it.doc)) && !naDireita.has(it.chave)),
    [esquerda, docsSel, naDireita],
  );
  const outros = useMemo(() => {
    const lista: { doc: Documento; linha: LinhaCiss }[] = [];
    for (const k of docsSel) {
      const r = produtosPorDoc[k];
      if (!r) continue;
      const doc = documentos.find((d) => chaveDoc(d) === k);
      if (!doc) continue;
      const libs = new Set(r.produtos.map((p) => `${p.IDSUBPRODUTO}|${p.IDLOCALRETIRADA}`));
      for (const o of r.outros) {
        const lr = cadastros.data?.locais.find((l) => txt(l.DESCRLOCALRETIRADA) === txt(o.DESCRLOCALRETIRADA));
        const idLocal = lr ? lr.IDLOCALRETIRADA : null;
        if (!libs.has(`${o.IDSUBPRODUTO}|${idLocal}`)) lista.push({ doc, linha: o });
      }
    }
    return lista;
  }, [docsSel, produtosPorDoc, documentos, cadastros.data]);

  function editarEsquerda(it: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) {
    setEsquerda((e) => ({ ...e, [it.chave]: { ...e[it.chave], [campo]: valor } }));
  }
  function editarDireita(it: ItemProduto, campo: "marcado" | "quantidade", valor: boolean | string) {
    setDireita((d) => d.map((x) => (x.chave === it.chave ? { ...x, [campo]: valor } : x)));
  }

  /** As validações de `of_adicionarprodutonota` que dá pra fazer na tela;
   * o resto (saldo atual, bloqueio financeiro…) o servidor refaz na gravação. */
  function adicionar(todos: boolean) {
    const itens = liberados.filter((it) => todos || it.marcado);
    if (!itens.length) return setMensagem("Nenhum produto selecionado!");
    for (const it of itens) {
      const q = quantidadeNumero(it.quantidade);
      if (q <= 0) return setMensagem("Nenhuma quantidade informada!");
      if (q > num(it.linha.QTDSALDODISP)) return setMensagem("Quantidade digitada é superior a quantidade disponível!");
      if (txt(it.doc.FLAGENTREGABLOQUEADA) === "T")
        return setMensagem("Documento com entrega bloqueada: valores financeiros pendentes.");
    }
    const todosItens = [...direita, ...itens];
    if (new Set(todosItens.map((it) => txt(it.doc.TIPOPEDIDOVENDA) || "V")).size > 1)
      return setMensagem("Não é possível agrupar pedidos de venda com tipos de vendas diferentes.");
    if (new Set(todosItens.map((it) => num(it.linha.IDEMPRESABAIXAEST))).size > 1)
      return setMensagem("Não é possível adicionar produtos de empresas de estoque diferentes.");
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
    if (!direita.length) return setMensagem("Nenhum produto selecionado para efetuar a gravação!");
    for (const it of direita) {
      const q = quantidadeNumero(it.quantidade);
      if (q <= 0) return setMensagem("Gravação abortada! Nenhuma quantidade informada!");
      if (q > num(it.linha.QTDSALDODISP)) return setMensagem("Quantidade digitada é superior a quantidade disponível!");
    }
    setPedirDescricao(true);
  }

  // Ctrl+S grava, como o atalho de salvar da barra de ferramentas.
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
      setMensagem(`Pré-carga ${r.pre_carga.id_precarga} gravada com sucesso!`);
      void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-pre-cargas"] });
      // Saldo mudou: refaz a pesquisa como o CISSPoder faz depois de gravar.
      if (pesquisa.variables) {
        setDocsSel([]);
        setProdutosPorDoc({});
        setEsquerda({});
        pesquisa.mutate(pesquisa.variables);
      }
    },
    onError: (e) => {
      setPedirDescricao(false);
      setMensagem(erroTexto(e));
    },
  });

  // Opções dos lookups
  const opEmpresas: Opcao[] = (empresas.data?.empresas ?? []).map((e) => ({ id: e.id_empresa, nome: e.nome }));
  const opLocais: Opcao[] = (cadastros.data?.locais ?? []).map((l) => ({
    id: num(l.IDLOCALRETIRADA),
    nome: txt(l.DESCRLOCALRETIRADA) + (l.FLAGUTILIZAINTEGRACAOFUSION === "T" ? "" : "  (sem integração Fusion)"),
  }));
  const opRegioes: Opcao[] = (cadastros.data?.regioes ?? []).map((r) => ({ id: num(r.IDREGIAO), nome: txt(r.DESCRREGIAO) }));
  const docsSelSet = useMemo(() => new Set(docsSel), [docsSel]);
  const qtdPendentes = pendentes.data?.pre_cargas.length ?? 0;

  const colunasDoc: Coluna<Documento>[] = [
    { titulo: "Documento", largura: 162, alinhar: "center", valor: (d) => txt(d.IDDOCUMENTO) },
    { titulo: "Série", largura: 40, alinhar: "center", valor: (d) => txt(d.SERIENOTA) },
    { titulo: "Tipo Documento", largura: 100, valor: (d) => txt(d.TIPODOC) },
    { titulo: "Código", largura: 46, alinhar: "right", valor: (d) => txt(d.IDCLIFOR) },
    { titulo: "Nome Cliente", largura: 168, valor: (d) => txt(d.NOME) },
    { titulo: "Data", largura: 104, alinhar: "center", valor: (d) => fmtDataHora(d.DTMOVIMENTO) },
    { titulo: "Planilha", largura: 96, alinhar: "center", valor: (d) => txt(d.IDPLANILHA) },
    { titulo: "Empresa Origem", largura: 100, alinhar: "right", valor: (d) => txt(d.IDEMPRESA) },
    { titulo: "Empresa Consolidação", largura: 136, alinhar: "right", valor: (d) => txt(d.IDEMPRESABAIXAEST) },
    { titulo: "Lista Presente", largura: 84, alinhar: "right", valor: (d) => txt(d.IDLISTAPRESENTE) },
    { titulo: "Endereço", largura: 220, valor: (d) => txt(d.ENDERECO) },
    { titulo: "Número", largura: 68, valor: (d) => txt(d.NUMERO) },
    { titulo: "Bairro", largura: 200, valor: (d) => txt(d.BAIRRO) },
    {
      titulo: "Região",
      largura: 140,
      valor: (d) => (d.IDREGIAO !== null && d.IDREGIAO !== undefined && d.IDREGIAO !== "" ? `${d.IDREGIAO}.${txt(d.REGIAO)}` : ""),
    },
    { titulo: "Cidade", largura: 170, valor: (d) => txt(d.CIDADE) },
  ];

  return (
    <div style={{ ...FONTE, background: CINZA }} className="flex flex-col border border-[#a0a0a0] text-black">
      {/* Barra de ferramentas (Gravar) e abas da janela Logística */}
      <div className="flex items-center gap-1 border-b border-[#a0a0a0] bg-[#f5f5f5] px-1 py-0.5">
        <button
          type="button"
          onClick={gravar}
          disabled={gravacao.isPending}
          title="Gravar (Ctrl+S)"
          className="flex h-6 items-center gap-1 border border-transparent px-1.5 hover:border-[#7a7a7a] hover:bg-[#e5f1fb]"
        >
          {gravacao.isPending ? <LoaderCircle className="size-4 animate-spin" /> : <Save className="size-4 text-[#1c5fb4]" />}
          Gravar
        </button>
        <span className="mx-1 h-4 w-px bg-[#a0a0a0]" />
        <button
          type="button"
          onClick={() => setEnviarAberto(true)}
          className="flex h-6 items-center gap-1 border border-transparent px-1.5 hover:border-[#7a7a7a] hover:bg-[#e5f1fb]"
          title="Juntar pré-cargas gravadas aqui numa carga e enviar ao Fusion"
        >
          <Send className="size-4 text-[#1c5fb4]" />
          Enviar ao Fusion{qtdPendentes ? ` (${qtdPendentes})` : ""}
        </button>
      </div>
      <div className="flex items-end gap-0 border-b border-[#a0a0a0] px-1 pt-1">
        {["Pesquisa", "Entrega Pacote", "Entrega Depósito", "Conferência de Carregamento", "Fechamento de Carga", "Manutenção de Carga", "Manifesto de Carga"].map(
          (aba) => {
            const ativa = aba === "Entrega Depósito";
            return (
              <span
                key={aba}
                title={ativa ? undefined : NAO_DISPONIVEL}
                className={`-mb-px border border-[#a0a0a0] px-3 py-0.5 ${ativa ? "border-b-[#f0f0f0] bg-[#f0f0f0] font-bold" : "bg-[#e8e8e8] text-[#6d6d6d]"}`}
              >
                {aba}
              </span>
            );
          },
        )}
      </div>

      {/* Filtros de Pesquisa */}
      <fieldset className="mx-1 mt-1 border border-[#d5dfe5] px-2 pb-1.5">
        <legend className="px-1 font-bold text-[#1b3d8f]">Filtros de Pesquisa</legend>
        <div className="flex justify-between gap-4">
          <div className="flex flex-col gap-1">
            <CodigoLista rotulo="Empresa Estoque" valores={filtros.empresas_estoque} onChange={(v) => set("empresas_estoque", v)} onLupa={() => setLookup("estoque")} />
            <CodigoLista rotulo="Empresa Origem" valores={filtros.empresas_venda} onChange={(v) => set("empresas_venda", v)} onLupa={() => setLookup("origem")} />
            <CodigoLista rotulo="Cidade" valores={filtros.cidades} onChange={(v) => set("cidades", v)} onLupa={() => setLookup("cidade")} />
            <CodigoLista rotulo="Região" valores={filtros.regioes} onChange={(v) => set("regioes", v)} onLupa={() => setLookup("regiao")} />
          </div>
          <div className="flex flex-col items-end gap-1">
            <div className="flex items-center gap-1">
              <Rotulo>Período</Rotulo>
              <Campo type="date" value={filtros.data_inicial} onChange={(v) => set("data_inicial", v)} largura={112} />
              <span className="px-1">a</span>
              <Campo type="date" value={filtros.data_final} onChange={(v) => set("data_final", v)} largura={112} />
              <Rotulo>&nbsp;Filtrar por</Rotulo>
              <select
                value={filtros.tipo_busca}
                onChange={(e) => set("tipo_busca", e.target.value as "E" | "P")}
                style={{ ...FONTE, width: 92 }}
                className="h-[19px] border border-[#7a7a7a] bg-white"
              >
                <option value="E">Emissão</option>
                <option value="P">Previsão Entrega</option>
              </select>
              <Rotulo>&nbsp;&nbsp;Horário</Rotulo>
              <Campo type="time" value={filtros.hora_inicial} onChange={(v) => set("hora_inicial", v)} largura={84} disabled={filtros.tipo_busca === "E"} />
              <Campo type="time" value={filtros.hora_final} onChange={(v) => set("hora_final", v)} largura={84} disabled={filtros.tipo_busca === "E"} />
            </div>
            <div className="flex items-center gap-1">
              <CodigoLista rotulo="Ponto de Retirada" valores={filtros.locais_retirada} onChange={(v) => set("locais_retirada", v)} onLupa={() => setLookup("ponto")} />
              <Rotulo largura={110}>Tipo Documento</Rotulo>
              <select
                value={filtros.tipo_documento}
                onChange={(e) => set("tipo_documento", e.target.value)}
                style={{ ...FONTE, width: 120 }}
                className="h-[19px] border border-[#7a7a7a] bg-white"
              >
                {TIPOS_DOC.map(([v, r]) => (
                  <option key={v} value={v}>
                    {r}
                  </option>
                ))}
              </select>
            </div>
            <div className="flex items-center gap-1">
              <Rotulo>Canal de Venda</Rotulo>
              <select
                value={filtros.canal_venda}
                onChange={(e) => set("canal_venda", e.target.value)}
                style={{ ...FONTE, width: 120 }}
                className="h-[19px] border border-[#7a7a7a] bg-white"
              >
                <option value="">Todas</option>
                {(cadastros.data?.canais_venda ?? []).map((c) => (
                  <option key={String(c.IDTIPOMOVVENDA)} value={String(c.IDTIPOMOVVENDA)}>
                    {txt(c.DESCRTIPOMOVVENDA)}
                  </option>
                ))}
              </select>
            </div>
            <div className="flex items-center gap-1">
              <Rotulo>Documento</Rotulo>
              <Campo value={filtros.documento} onChange={(v) => set("documento", v.replace(/\D/g, ""))} largura={90} onEnter={ok} />
              <label className="ml-6 flex items-center gap-1">
                <input type="checkbox" checked={filtros.multipla} onChange={(e) => set("multipla", e.target.checked)} />
                Múltipla Seleção
              </label>
              <Botao onClick={() => setAvancados(true)}>Filtros Avançados</Botao>
              <Botao onClick={ok} largura={64} disabled={pesquisa.isPending}>
                {pesquisa.isPending ? <LoaderCircle className="mx-auto size-3.5 animate-spin" /> : <u>O</u>}
                {!pesquisa.isPending && "k"}
              </Botao>
              <Botao onClick={cancelar} largura={64}>
                <u>C</u>ancelar
              </Botao>
            </div>
          </div>
        </div>
      </fieldset>

      {/* Documentos */}
      <div className="mx-1 mt-1">
        <Grade
          colunas={colunasDoc}
          linhas={documentos}
          chave={chaveDoc}
          selecionadas={docsSelSet}
          onClicar={(d) => void clicarDoc(d)}
          altura={300}
          rodape={
            <div style={{ background: AZUL_SEL }} className="flex h-[19px] items-center pl-10 font-bold text-white">
              Total Registros: {documentos.length}
            </div>
          }
        />
      </div>

      {/* Produtos | setas | Produtos selecionados */}
      <div className="mx-1 mt-1 flex gap-2">
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="font-bold text-[#1b3d8f]">Produtos</span>
          {abaProdutos === "liberados" ? (
            <Grade
              colunas={COLUNAS_PRODUTO(editarEsquerda, false)}
              linhas={liberados}
              chave={(it) => it.chave}
              altura={290}
              vazia={carregandoProdutos ? <LoaderCircle className="m-2 size-4 animate-spin" /> : null}
            />
          ) : (
            <Grade
              colunas={[
                { titulo: "Código", largura: 64, alinhar: "right", valor: (o) => txt(o.linha.IDSUBPRODUTO) },
                { titulo: "Descrição do Produto", largura: 220, valor: (o) => txt(o.linha.DESCRRESPRODUTO) },
                { titulo: "Local de Retirada", largura: 200, valor: (o) => txt(o.linha.DESCRLOCALRETIRADA) },
                { titulo: "Qtd. Vendida", largura: 80, alinhar: "right", valor: (o) => fmt3(o.linha.QTDPRODUTO) },
                { titulo: "Qtd. Entregar", largura: 80, alinhar: "right", valor: (o) => fmt3(o.linha.QTDENTREGAR) },
                { titulo: "Qtd. Liberar", largura: 80, alinhar: "right", valor: (o) => fmt3(o.linha.QTDLIBERAR) },
                { titulo: "Previsão Entrega", largura: 116, alinhar: "center", valor: (o) => fmtDataHora(o.linha.DTPREVENTREGA) },
              ]}
              linhas={outros}
              chave={(o) => `${chaveDoc(o.doc)}|${o.linha.IDSUBPRODUTO}|${txt(o.linha.DESCRLOCALRETIRADA)}`}
              altura={290}
            />
          )}
          <div className="mt-0.5 flex items-center">
            <button
              type="button"
              onClick={() => setAbaProdutos("liberados")}
              className={`border border-t-0 border-[#a0a0a0] px-2 py-0.5 ${abaProdutos === "liberados" ? "bg-[#f0f0f0] font-bold" : "bg-[#e8e8e8]"}`}
            >
              Liberados
            </button>
            <button
              type="button"
              onClick={() => setAbaProdutos("outros")}
              className={`border border-t-0 border-l-0 border-[#a0a0a0] px-2 py-0.5 ${abaProdutos === "outros" ? "bg-[#f0f0f0] font-bold" : "bg-[#e8e8e8]"}`}
            >
              Outros Itens [ {outros.length} ]
            </button>
            <span className="ml-auto" />
            <button
              type="button"
              title="Liberados: produtos com quantidade disponível pra pré-carga nos pontos de retirada da pesquisa. Outros Itens: os demais itens do pedido (outro ponto de retirada, ou sem saldo a liberar)."
              className="flex size-5 items-center justify-center border border-[#adadad] bg-[#e1e1e1] font-serif font-bold italic text-[#1c5fb4]"
            >
              i
            </button>
          </div>
        </div>

        <div className="flex flex-col justify-start gap-2 pt-6">
          {[
            ["→", () => adicionar(false), "Adicionar selecionados"],
            ["⇒", () => adicionar(true), "Adicionar todos"],
            ["←", () => remover(false), "Remover selecionados"],
            ["⇐", () => remover(true), "Remover todos"],
          ].map(([s, fn, t]) => (
            <button
              key={s as string}
              type="button"
              title={t as string}
              onClick={fn as () => void}
              className="flex h-7 w-7 items-center justify-center border border-[#adadad] bg-[#e1e1e1] text-lg font-bold leading-none text-[#1c3f7a] hover:border-[#0078d7] hover:bg-[#e5f1fb]"
            >
              {s as string}
            </button>
          ))}
        </div>

        <div className="flex min-w-0 flex-1 flex-col">
          <span className="font-bold text-[#1b3d8f]">Produtos selecionados</span>
          <Grade
            colunas={COLUNAS_PRODUTO(editarDireita, true)}
            linhas={direita}
            chave={(it) => it.chave}
            altura={290}
            indicador={false}
          />
          <div className="h-[21px]" />
        </div>
      </div>

      {/* Rodapé */}
      <div className="mx-1 my-1 flex items-center gap-0.5">
        <Botao disabled title={NAO_DISPONIVEL}>
          <u>A</u>lterar Ponto de Retirada
        </Botao>
        <span className="ml-auto" />
        {["Conferente Responsável", "Resumo Carregamento", "Exibir Rota", "Alterar Dados Entrega", "Alterar Observação", "Resumo de Separação", "Movimento de Entrega"].map(
          (b) => (
            <Botao key={b} disabled title={NAO_DISPONIVEL}>
              {b}
            </Botao>
          ),
        )}
      </div>

      {/* Popups */}
      {lookup === "estoque" && (
        <LookupLista titulo="Empresas" opcoes={opEmpresas} marcados={filtros.empresas_estoque} onFechar={() => setLookup(null)} onOk={(v) => { set("empresas_estoque", v); setLookup(null); }} />
      )}
      {lookup === "origem" && (
        <LookupLista titulo="Empresas" opcoes={opEmpresas} marcados={filtros.empresas_venda} onFechar={() => setLookup(null)} onOk={(v) => { set("empresas_venda", v); setLookup(null); }} />
      )}
      {lookup === "ponto" && (
        <LookupLista titulo="Pontos de Retirada" opcoes={opLocais} marcados={filtros.locais_retirada} onFechar={() => setLookup(null)} onOk={(v) => { set("locais_retirada", v); setLookup(null); }} />
      )}
      {lookup === "regiao" && (
        <LookupLista titulo="Regiões" opcoes={opRegioes} marcados={filtros.regioes} onFechar={() => setLookup(null)} onOk={(v) => { set("regioes", v); setLookup(null); }} />
      )}
      {lookup === "cidade" && (
        <LookupLista
          titulo="Cidades"
          opcoes={cidadesConhecidas.filter((c) => filtros.cidades.includes(c.id))}
          marcados={filtros.cidades}
          buscar={async (termo) => {
            const r = await buscarCidadesEntregaDeposito(termo);
            const ops = r.cidades.map((c) => ({ id: num(c.IDCIDADE), nome: `${txt(c.DESCRCIDADE)}/${txt(c.UF)}` }));
            setCidadesConhecidas((k) => [...k, ...ops]);
            return ops;
          }}
          onFechar={() => setLookup(null)}
          onOk={(v) => {
            set("cidades", v);
            setLookup(null);
          }}
        />
      )}
      {avancados && <FiltrosAvancados filtros={filtros} onOk={(f) => { setFiltros((x) => ({ ...x, ...f })); setAvancados(false); }} onFechar={() => setAvancados(false)} />}
      {pedirDescricao && (
        <DescricaoPreCarga
          gravando={gravacao.isPending}
          onOk={(d) => gravacao.mutate(d)}
          onFechar={() => setPedirDescricao(false)}
        />
      )}
      {enviarAberto && <EnvioFusion onFechar={() => setEnviarAberto(false)} />}
      {mensagem && <Mensagem texto={mensagem} onOk={() => setMensagem(null)} />}
    </div>
  );
}

// --- Filtros Avançados --------------------------------------------------------

function FiltrosAvancados({
  filtros,
  onOk,
  onFechar,
}: {
  filtros: FiltrosEntregaDeposito;
  onOk: (f: Partial<FiltrosEntregaDeposito>) => void;
  onFechar: () => void;
}) {
  const [f, setF] = useState({
    id_clifor: filtros.id_clifor,
    bairro: filtros.bairro,
    endereco: filtros.endereco,
    subprodutos: filtros.subprodutos,
    cep_inicial: filtros.cep_inicial,
    cep_final: filtros.cep_final,
    listas_presente: filtros.listas_presente,
  });
  const linha = (rotulo: string, campo: keyof typeof f, largura = 220) => (
    <div className="flex items-center gap-2">
      <Rotulo largura={110}>{rotulo}</Rotulo>
      <Campo value={f[campo]} onChange={(v) => setF((x) => ({ ...x, [campo]: v }))} largura={largura} />
    </div>
  );
  return (
    <Janela titulo="Filtros Avançados" onFechar={onFechar} largura={430}>
      <div className="flex flex-col gap-1.5">
        {linha("Cliente (código)", "id_clifor", 90)}
        {linha("Bairro", "bairro")}
        {linha("Endereço", "endereco")}
        {linha("Produtos (códigos)", "subprodutos")}
        <div className="flex items-center gap-2">
          <Rotulo largura={110}>CEP</Rotulo>
          <Campo value={f.cep_inicial} onChange={(v) => setF((x) => ({ ...x, cep_inicial: v.replace(/\D/g, "") }))} largura={90} />
          <span>a</span>
          <Campo value={f.cep_final} onChange={(v) => setF((x) => ({ ...x, cep_final: v.replace(/\D/g, "") }))} largura={90} />
        </div>
        {linha("Lista de presente", "listas_presente", 120)}
      </div>
      <div className="mt-3 flex justify-end gap-1">
        <Botao onClick={() => setF({ id_clifor: "", bairro: "", endereco: "", subprodutos: "", cep_inicial: "", cep_final: "", listas_presente: "" })}>
          Limpar
        </Botao>
        <Botao onClick={() => onOk(f)} largura={75}>
          Ok
        </Botao>
        <Botao onClick={onFechar} largura={75}>
          Cancelar
        </Botao>
      </div>
    </Janela>
  );
}

// --- w_descricao_pre_carga ---------------------------------------------------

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
    <Janela titulo="Pré-Carga" onFechar={onFechar} largura={380}>
      <div className="flex items-center gap-2">
        <Rotulo>Descrição</Rotulo>
        <Campo value={descricao} onChange={(v) => setDescricao(v.toUpperCase())} largura={250} maxLength={30} onEnter={confirmar} />
      </div>
      {erro && <p className="mt-2 text-[#c00000]">{erro}</p>}
      <div className="mt-3 flex justify-end gap-1">
        <Botao onClick={confirmar} largura={75} disabled={gravando}>
          {gravando ? <LoaderCircle className="mx-auto size-3.5 animate-spin" /> : "Ok"}
        </Botao>
        <Botao onClick={onFechar} largura={75} disabled={gravando}>
          Cancelar
        </Botao>
      </div>
    </Janela>
  );
}

// --- Envio ao Fusion (não existe no CISSPoder) --------------------------------

function EnvioFusion({ onFechar }: { onFechar: () => void }) {
  const queryClient = useQueryClient();
  const dados = useQuery({ queryKey: ["entrega-deposito-pre-cargas"], queryFn: getPreCargasEntregaDeposito });
  const [marcadas, setMarcadas] = useState<string[]>([]);
  const [motorista, setMotorista] = useState<MotoristaFusion | null>(null);
  const [veiculo, setVeiculo] = useState<VeiculoFusion | null>(null);
  const [dtSaida, setDtSaida] = useState("");
  const [mensagem, setMensagem] = useState<string | null>(null);
  const pendentes = dados.data?.pre_cargas ?? [];
  const escolhidas = pendentes
    .filter((p) => marcadas.includes(`${p.id_empresa}|${p.id_precarga}`))
    .map((p) => ({ id_empresa: p.id_empresa, id_precarga: p.id_precarga }));
  const corpo = {
    pre_cargas: escolhidas,
    motorista_codigo_erp: motorista?.codigo_erp ?? null,
    veiculo_codigo_erp: veiculo?.codigo_erp ?? null,
    dt_saida: dtSaida ? `${dtSaida.replace("T", " ")}:00` : null,
  };
  const preview = useMutation({ mutationFn: () => previewEnvioEntregaDeposito(corpo), onError: (e) => setMensagem(erroTexto(e)) });
  const atualizar = () => void queryClient.invalidateQueries({ queryKey: ["entrega-deposito-pre-cargas"] });
  const enviar = useMutation({
    mutationFn: () => enviarEntregaDeposito(corpo),
    onSuccess: (r) => {
      atualizar();
      if (r.status === "enviado") {
        setMarcadas([]);
        setMensagem(`Carga ${r.lote?.codigo_erp} enviada ao Fusion.`);
      } else setMensagem(r.motivo ?? r.status);
    },
    onError: (e) => setMensagem(erroTexto(e)),
  });
  const reenviar = useMutation({
    mutationFn: (lote: LoteEntregaDeposito) =>
      reenviarLoteEntregaDeposito(lote.id, {
        motorista_codigo_erp: motorista?.codigo_erp ?? lote.motorista_codigo_erp,
        veiculo_codigo_erp: veiculo?.codigo_erp ?? lote.veiculo_codigo_erp,
        dt_saida: corpo.dt_saida,
      }),
    onSuccess: (r) => {
      atualizar();
      setMensagem(r.status === "enviado" ? `Carga ${r.lote?.codigo_erp} enviada ao Fusion.` : (r.motivo ?? r.status));
    },
    onError: (e) => setMensagem(erroTexto(e)),
  });
  const lotesComFalha = (dados.data?.lotes ?? []).filter((l) => l.status !== "ENVIADO");
  const enviados = (dados.data?.lotes ?? []).filter((l) => l.status === "ENVIADO").slice(0, 10);

  return (
    <Janela titulo="Enviar pré-cargas ao Fusion (uma carga)" onFechar={onFechar} largura={820}>
      <p className="mb-1 font-bold text-[#1b3d8f]">Pré-cargas gravadas nesta tela, ainda não enviadas</p>
      <Grade
        colunas={[
          {
            titulo: "",
            largura: 22,
            alinhar: "center",
            valor: (p) => <input type="checkbox" readOnly checked={marcadas.includes(`${p.id_empresa}|${p.id_precarga}`)} />,
          },
          { titulo: "Pré-Carga", largura: 80, alinhar: "right", valor: (p) => p.id_precarga },
          { titulo: "Empresa", largura: 60, alinhar: "right", valor: (p) => p.id_empresa },
          { titulo: "Descrição", largura: 260, valor: (p) => p.descricao },
          { titulo: "Usuário", largura: 120, valor: (p) => p.usuario ?? "" },
          { titulo: "Gravada em", largura: 140, alinhar: "center", valor: (p) => (p.criado_em ? new Date(p.criado_em).toLocaleString("pt-BR") : "") },
        ]}
        linhas={pendentes}
        chave={(p) => `${p.id_empresa}|${p.id_precarga}`}
        onClicar={(p) => {
          const k = `${p.id_empresa}|${p.id_precarga}`;
          setMarcadas((m) => (m.includes(k) ? m.filter((x) => x !== k) : [...m, k]));
        }}
        altura={180}
        indicador={false}
        vazia={<p className="p-2 text-[#6d6d6d]">Nenhuma pré-carga pendente.</p>}
      />
      <div className="mt-2 grid grid-cols-2 gap-3 rounded-none border border-[#d5dfe5] bg-white p-2 text-sm">
        <MotoristaPickerFusion id="ed-envio-mot" sugestao={null} escolhido={motorista} onEscolher={setMotorista} />
        <VeiculoPickerFusion id="ed-envio-vei" sugestao={null} escolhido={veiculo} onEscolher={setVeiculo} />
      </div>
      <div className="mt-2 flex items-center gap-2">
        <Rotulo>Data de saída</Rotulo>
        <Campo type="datetime-local" value={dtSaida} onChange={setDtSaida} largura={180} />
        <span className="text-[#6d6d6d]">vazio = amanhã 07:00</span>
        <span className="ml-auto" />
        <Botao onClick={() => preview.mutate()} disabled={!escolhidas.length || preview.isPending}>
          Conferir
        </Botao>
        <Botao onClick={() => enviar.mutate()} disabled={!escolhidas.length || !motorista || !veiculo || enviar.isPending}>
          {enviar.isPending ? <LoaderCircle className="mx-auto size-3.5 animate-spin" /> : `Enviar ${escolhidas.length} pré-carga(s) como uma carga`}
        </Botao>
      </div>
      {preview.data && (
        <div className="mt-2 border border-[#d5dfe5] bg-white p-2">
          <p>{preview.data.pedidos} pedido(s) na carga.</p>
          {preview.data.avisos.map((a) => (
            <p key={a} className={preview.data.avisos_bloqueantes.includes(a) ? "text-[#c00000]" : "text-[#6d6d6d]"}>
              {a}
            </p>
          ))}
        </div>
      )}
      {lotesComFalha.length > 0 && (
        <div className="mt-3">
          <p className="mb-1 font-bold text-[#c00000]">Cargas com falha no envio</p>
          {lotesComFalha.map((l) => (
            <div key={l.id} className="flex items-center gap-2 border-b border-[#d5dfe5] py-1">
              <span className="font-mono">{l.codigo_erp}</span>
              <span>{l.pre_cargas.map((p) => p.id_precarga).join(", ")}</span>
              <span className="truncate text-[#c00000]" title={l.motivo ?? ""}>
                {l.motivo}
              </span>
              <span className="ml-auto" />
              <Botao onClick={() => reenviar.mutate(l)} disabled={reenviar.isPending}>
                Reenviar
              </Botao>
            </div>
          ))}
        </div>
      )}
      {enviados.length > 0 && (
        <div className="mt-3">
          <p className="mb-1 font-bold text-[#1b3d8f]">Últimas cargas enviadas</p>
          {enviados.map((l) => (
            <p key={l.id} className="text-[#333]">
              <span className="font-mono">{l.codigo_erp}</span> · pré-cargas {l.pre_cargas.map((p) => p.id_precarga).join(", ")} ·{" "}
              {l.motorista_nome} / {l.veiculo_descricao} · {l.enviado_em ? new Date(l.enviado_em).toLocaleString("pt-BR") : ""}
            </p>
          ))}
        </div>
      )}
      {mensagem && <Mensagem texto={mensagem} onOk={() => setMensagem(null)} />}
    </Janela>
  );
}
