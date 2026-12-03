// Botão "Movimento de Entrega" da Entrega Depósito: o relatório "Movimento de
// Entrega Avançado" do CISSPoder (composto d_historico_nota_logistica_avancada),
// as mesmas seções, colunas e totais, na ordem da folha. Só leitura.
import { useQuery } from "@tanstack/react-query";
import { LoaderCircle, Printer } from "lucide-react";
import { useRef, type ReactNode } from "react";

import { getMovimentoEntrega, type LinhaCiss } from "@/api";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";

const num = (v: unknown) => Number(v ?? 0) || 0;
const txt = (v: unknown) => (v === null || v === undefined ? "" : String(v).trim());
const fmt3 = (v: unknown) => num(v).toLocaleString("pt-BR", { minimumFractionDigits: 3, maximumFractionDigits: 3 });

/** "2026-12-02T11:09:28.123-03:00" → "02/12/2026 11:09:28", sem mexer no fuso. */
function fmtData(v: unknown, comHora = true): string {
  const m = String(v ?? "").match(/^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}:\d{2}:\d{2}))?/);
  if (!m) return "";
  return `${m[3]}/${m[2]}/${m[1]}${comHora && m[4] ? ` ${m[4]}` : ""}`;
}

interface Coluna {
  titulo: string;
  valor: (l: LinhaCiss) => ReactNode;
  direita?: boolean;
}

function Tabela({ titulo, colunas, linhas, totais }: { titulo: ReactNode; colunas: Coluna[]; linhas: LinhaCiss[]; totais?: ReactNode[] }) {
  return (
    <section className="flex flex-col gap-1">
      <h3 className="text-sm font-semibold">{titulo}</h3>
      <table className="w-full border-collapse text-xs">
        <thead>
          <tr className="border-b border-border text-muted-foreground">
            {colunas.map((c) => (
              <th key={c.titulo} className={`px-1.5 py-1 font-medium ${c.direita ? "text-right" : "text-left"}`}>
                {c.titulo}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {linhas.length === 0 ? (
            <tr>
              <td colSpan={colunas.length} className="px-1.5 py-1.5 text-muted-foreground">
                Nenhum registro.
              </td>
            </tr>
          ) : (
            linhas.map((l, i) => (
              <tr key={i} className="border-b border-border/50">
                {colunas.map((c) => (
                  <td key={c.titulo} className={`px-1.5 py-1 align-top ${c.direita ? "text-right tabular-nums" : ""}`}>
                    {c.valor(l)}
                  </td>
                ))}
              </tr>
            ))
          )}
        </tbody>
        {totais && linhas.length > 0 && (
          <tfoot>
            <tr className="font-medium">
              {totais.map((t, i) => (
                <td key={i} className="px-1.5 py-1 text-right tabular-nums">
                  {t}
                </td>
              ))}
            </tr>
          </tfoot>
        )}
      </table>
    </section>
  );
}

const soma = (linhas: LinhaCiss[], f: (l: LinhaCiss) => number) => linhas.reduce((s, l) => s + f(l), 0);

// Totais alinhados à coluna: célula vazia nas outras, "Totais" antes da primeira.
function linhaTotais(qtdColunas: number, valores: Record<number, number>): ReactNode[] {
  const primeira = Math.min(...Object.keys(valores).map(Number));
  return Array.from({ length: qtdColunas }, (_, i) =>
    i in valores ? fmt3(valores[i]) : i === primeira - 1 ? "Totais" : "",
  );
}

export function MovimentoEntregaDialog({
  documento,
  onFechar,
}: {
  documento: { id_empresa: number; id_planilha: number; id_documento: number; serie: string; tipo_documento: string };
  onFechar: () => void;
}) {
  const consulta = useQuery({
    queryKey: ["movimento-entrega", documento],
    queryFn: () => getMovimentoEntrega(documento),
    staleTime: 0,
  });
  const folha = useRef<HTMLDivElement>(null);
  const r = consulta.data;
  const cab = r?.cabecalho[0];
  const vazio = r && !r.situacao.length && !r.pendentes.length && !r.retirados.length && !r.devolvidos.length && !r.devolucao_nota.length;

  function imprimir() {
    const janela = window.open("", "_blank", "width=1000,height=800");
    if (!janela || !folha.current) return;
    janela.document.write(
      `<html><head><title>Movimento de Entrega</title><style>
        body{font-family:Arial,sans-serif;font-size:11px;margin:16px} h2{font-size:15px;margin:0 0 6px}
        h3{font-size:12px;margin:14px 0 3px} table{width:100%;border-collapse:collapse}
        th,td{padding:2px 4px;border-bottom:1px solid #ccc;text-align:left;vertical-align:top}
        .text-right{text-align:right} dl{display:grid;grid-template-columns:auto 1fr auto 1fr;gap:2px 8px;margin:0}
        dt{font-weight:bold} dd{margin:0}
      </style></head><body>${folha.current.innerHTML}</body></html>`,
    );
    janela.document.close();
    janela.focus();
    janela.print();
  }

  // Quantidade a retirar = comprada - já retirada; negativa = devolução
  // pendente na logística (rodapé do DataWindow).
  const pendente = (l: LinhaCiss) => num(l.QTDPRODUTO) - num(l.RETIRADO_QTDPRODUTO);
  const serie = txt(r?.pendentes[0]?.SERIENOTA).toUpperCase();
  const tituloPendentes = serie.startsWith("PRE")
    ? "Produtos do Pedido de Venda"
    : serie.startsWith("EC")
      ? "Produtos do Cupom Fiscal"
      : "Produtos da Nota Fiscal";

  // Retirados: agrupados por carga, com motorista/transportador no grupo.
  const cargas = new Map<string, LinhaCiss[]>();
  for (const l of r?.retirados ?? []) {
    const k = txt(l.IDPLANILHA);
    cargas.set(k, [...(cargas.get(k) ?? []), l]);
  }
  const qtdEntrega = (l: LinhaCiss) => (txt(l.FLAGCONFIRMADA) === "T" ? num(l.QTDRETIRADO) : 0);

  return (
    <Dialog open onOpenChange={(aberto) => !aberto && onFechar()}>
      <DialogContent className="max-h-[90vh] max-w-6xl overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Movimento de Entrega</DialogTitle>
          <DialogDescription>Relatório "Movimento de Entrega Avançado" do CISSPoder, lido agora do CISS.</DialogDescription>
        </DialogHeader>

        {consulta.isPending && (
          <p className="flex items-center gap-2 text-sm text-muted-foreground">
            <LoaderCircle className="size-4 animate-spin" /> Buscando o movimento no CISS…
          </p>
        )}
        {consulta.isError && (
          <p className="rounded-md bg-destructive/10 px-3 py-2.5 text-sm text-destructive-text">
            {consulta.error instanceof Error ? consulta.error.message : "Falha ao buscar o movimento."}
          </p>
        )}

        {r && (
          <>
            <div className="flex justify-end">
              <Button type="button" variant="outline" size="sm" onClick={imprimir}>
                <Printer className="size-4" /> Imprimir
              </Button>
            </div>
            <div ref={folha} className="flex flex-col gap-4">
              <div className="flex items-baseline justify-between border-b border-border pb-1">
                <h2 className="text-base font-semibold">Movimento de Entrega Avançado</h2>
                <span className="text-xs text-muted-foreground">{new Date().toLocaleString("pt-BR")}</span>
              </div>
              {cab && (
                <dl className="grid grid-cols-[auto_1fr_auto_1fr] gap-x-3 gap-y-0.5 text-xs">
                  <dt className="font-medium">Nota/Cupom Nº:</dt>
                  <dd>
                    {num(cab.IDOPERACAO) === 1300 && txt(cab.MODELO) !== "65" ? txt(cab.NUMCUPOMFISCAL) : txt(cab.NUMNOTA)} -{" "}
                    {txt(cab.SERIENOTA)}
                  </dd>
                  <dt className="font-medium">Data de Emissão:</dt>
                  <dd>{fmtData(cab.DTMOVIMENTO, false)}</dd>
                  <dt className="font-medium">Cliente:</dt>
                  <dd>
                    {txt(cab.IDCLIFOR)} - {txt(cab.NOME)}
                  </dd>
                  <dt className="font-medium">Fone:</dt>
                  <dd>{txt(cab.FONE1)}</dd>
                  <dt className="font-medium">Endereço:</dt>
                  <dd>
                    {txt(cab.ENDERECO)}
                    {txt(cab.NUMERO) ? `, ${txt(cab.NUMERO)}` : ""}
                  </dd>
                  <dt className="font-medium">Bairro:</dt>
                  <dd>{txt(cab.BAIRRO)}</dd>
                  <dt className="font-medium">Cidade:</dt>
                  <dd>{txt(cab.CIDADE)}</dd>
                  <dt className="font-medium">Observação:</dt>
                  <dd>{txt(cab.OBSNOTA)}</dd>
                </dl>
              )}

              {vazio && <p className="text-sm text-muted-foreground">Nenhuma entrega realizada.</p>}

              <Tabela
                titulo="Logística de entrega"
                linhas={r.situacao}
                colunas={[
                  { titulo: "Código", valor: (l) => txt(l.IDSUBPRODUTO), direita: true },
                  { titulo: "Produto", valor: (l) => txt(l.DESCRICAOPRODUTO) },
                  { titulo: "Emb. Saída", valor: (l) => txt(l.EMBALAGEMSAIDA) },
                  { titulo: "Quantidade", valor: (l) => fmt3(l.QUANTIDADE), direita: true },
                  { titulo: "Local de retirada", valor: (l) => txt(l.DESCRLOCALRETIRADA) },
                  { titulo: "Situação", valor: (l) => txt(l.SITUACAO) },
                ]}
              />

              <Tabela
                titulo={tituloPendentes}
                linhas={r.pendentes}
                colunas={[
                  { titulo: "Código", valor: (l) => txt(l.IDSUBPRODUTO), direita: true },
                  {
                    titulo: "Descrição Completa do Produto",
                    valor: (l) => (
                      <span className={pendente(l) === 0 ? "text-muted-foreground" : pendente(l) < 0 ? "text-destructive-text" : ""}>
                        {pendente(l) === 0 ? "● " : ""}
                        {txt(l.DESCRICAOPRODUTO)}
                      </span>
                    ),
                  },
                  { titulo: "Marca", valor: (l) => txt(l.FABRICANTE) },
                  { titulo: "Lote", valor: (l) => txt(l.IDLOTE) },
                  { titulo: "Quantidade", valor: (l) => fmt3(l.QTDPRODUTO), direita: true },
                  { titulo: "Quantidade Retirar", valor: (l) => fmt3(pendente(l)), direita: true },
                  { titulo: "Local de Retirada", valor: (l) => txt(l.DESCRLOCALRETIRADA) },
                  { titulo: "Vendedor(a)", valor: (l) => txt(l.NOMEVENDEDOR) },
                ]}
              />
              {r.pendentes.length > 0 && (
                <p className="-mt-3 text-[11px] text-muted-foreground">
                  Observação: ● = Para todos os produtos que já foram totalmente retirados/devolvidos. Quantidade a Retirar
                  negativa: Devolução pendente no Logística. Devolvido somente no Faturamento de Entrada.
                </p>
              )}

              <section className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold">Movimento de Produtos Retirados</h3>
                {cargas.size === 0 && <p className="text-xs text-muted-foreground">Nenhum registro.</p>}
                {[...cargas.entries()].map(([carga, linhas]) => (
                  <Tabela
                    key={carga}
                    titulo={
                      <span className="text-xs font-normal">
                        <b>Carga:</b> {carga} · <b>Motorista:</b> {txt(linhas[0].NOMEMOTORISTA)} · <b>Transportador:</b>{" "}
                        {txt(linhas[0].NOMETRANSPORTADOR)}
                      </span>
                    }
                    linhas={linhas}
                    colunas={[
                      { titulo: "Código", valor: (l) => txt(l.IDSUBPRODUTO), direita: true },
                      { titulo: "Descrição Completa do Produto", valor: (l) => txt(l.DESCRICAOPRODUTO) },
                      { titulo: "Marca", valor: (l) => txt(l.FABRICANTE) },
                      { titulo: "Quantidade", valor: (l) => fmt3(l.QTDRETIRADO), direita: true },
                      { titulo: "Data/Hora Retirada", valor: (l) => fmtData(l.DTMOVIMENTORETIRADO) },
                      { titulo: "Qtd. Entrega", valor: (l) => fmt3(qtdEntrega(l)), direita: true },
                      { titulo: "Local de Retirada", valor: (l) => txt(l.DESCRLOCALRETIRADA) },
                    ]}
                  />
                ))}
                {cargas.size > 0 && (
                  <p className="text-right text-xs font-medium">
                    Totais: Quantidade {fmt3(soma(r.retirados, (l) => num(l.QTDRETIRADO)))} · Qtd. Entrega{" "}
                    {fmt3(soma(r.retirados, qtdEntrega))}
                  </p>
                )}
              </section>

              <Tabela
                titulo="Produtos Devolvidos"
                linhas={r.devolvidos}
                colunas={[
                  { titulo: "Código", valor: (l) => txt(l.IDSUBPRODUTO), direita: true },
                  { titulo: "Descrição do Produto", valor: (l) => txt(l.DESCRICAOPRODUTO) },
                  { titulo: "Quantidade", valor: (l) => fmt3(l.QTDPRODUTO), direita: true },
                  { titulo: "Data/Hora Devolução", valor: (l) => fmtData(l.DTDEVOLUCAO) },
                  { titulo: "Usuário", valor: (l) => txt(l.NOMEUSUARIO) },
                  { titulo: "Motivo", valor: (l) => `${txt(l.IDMOTIVO)} - ${txt(l.DESCRMOTIVO)}` },
                  { titulo: "Observação", valor: (l) => txt(l.OBSERVACAO) },
                ]}
                totais={linhaTotais(7, { 2: soma(r.devolvidos, (l) => num(l.QTDPRODUTO)) })}
              />

              <Tabela
                titulo="Movimento de Produtos Devolvidos"
                linhas={r.devolucao_nota}
                colunas={[
                  { titulo: "Código", valor: (l) => txt(l.IDSUBPRODUTO), direita: true },
                  { titulo: "Descrição Completa do Produto", valor: (l) => txt(l.DESCRICAOPRODUTO) },
                  { titulo: "Nota", valor: (l) => txt(l.NUMNOTA), direita: true },
                  { titulo: "Série", valor: (l) => txt(l.SERIENOTA) },
                  { titulo: "Planilha Origem", valor: (l) => txt(l.IDPLANILHADEVOLUCAO), direita: true },
                  { titulo: "Data", valor: (l) => fmtData(l.DTMOVIMENTO, false) },
                  { titulo: "Quantidade", valor: (l) => fmt3(l.QTDPRODUTO), direita: true },
                ]}
                totais={linhaTotais(7, { 6: soma(r.devolucao_nota, (l) => num(l.QTDPRODUTO)) })}
              />
            </div>
          </>
        )}
      </DialogContent>
    </Dialog>
  );
}
