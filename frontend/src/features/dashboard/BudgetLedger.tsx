import { formatInt, formatMad, toNumber } from '../../lib/format';
import type { BudgetRow } from '../../types/api';

interface BudgetLedgerProps {
  rows: BudgetRow[];
}

export function BudgetLedger({ rows }: BudgetLedgerProps) {
  if (rows.length === 0) {
    return (
      <div className="py-10 text-center text-[13px] text-[#6b7487]">
        Aucune donnée budgétaire disponible pour cette période
      </div>
    );
  }

  return (
    <div className="overflow-x-auto">
      <table className="w-full border-collapse text-left">
        <thead>
          <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
            <th className="py-2.5 pl-4 pr-3 font-medium">Année</th>
            <th className="py-2.5 px-3 font-medium">Club / Synthèse</th>
            <th className="py-2.5 px-3 font-medium text-right">Activités</th>
            <th className="py-2.5 px-3 font-medium text-right">Bilans</th>
            <th className="py-2.5 px-3 font-medium text-right">Prévu total</th>
            <th className="py-2.5 px-3 font-medium text-right">Prévu (bilans)</th>
            <th className="py-2.5 px-3 font-medium text-right">Réel (bilans)</th>
            <th className="py-2.5 pl-3 pr-4 font-medium text-right">Écart</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-[#111827]/6 text-[13px]">
          {rows.map((row, idx) => {
            const ecart = toNumber(row.ecart_budget);
            const ecartColor =
              ecart > 0 ? 'text-[#dc2626]' : ecart < 0 ? 'text-[#16a34a]' : 'text-[#6b7487]';

            const label = row.club_nom
              ? row.club_nom
              : row.annee_univ
                ? `Sous-total ${row.annee_univ}`
                : 'Total général';

            return (
              <tr
                key={`${row.annee_univ ?? 'ALL'}-${row.club_nom ?? 'SUB'}-${idx}`}
                className={
                  row.is_sous_total
                    ? 'bg-[#edf1f6]/75 font-medium border-t border-[#111827]/10'
                    : 'hover:bg-[#f5f7fa] transition-colors duration-150'
                }
              >
                <td className="py-2.5 pl-4 pr-3 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                  {row.annee_univ ?? 'Toutes'}
                </td>
                <td className="py-2.5 px-3 text-[#111827]">{label}</td>
                <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565]">
                  {formatInt(row.nb_activites)}
                </td>
                <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565]">
                  {formatInt(row.nb_bilans)}
                </td>
                <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565] whitespace-nowrap">
                  {formatMad(row.budget_prevu_total)}
                </td>
                <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565] whitespace-nowrap">
                  {formatMad(row.budget_prevu_bilan_total)}
                </td>
                <td className="py-2.5 px-3 font-mono-tabular text-right text-[#111827] whitespace-nowrap">
                  {formatMad(row.budget_reel_total)}
                </td>
                <td className={`py-2.5 pl-3 pr-4 font-mono-tabular text-right whitespace-nowrap ${ecartColor}`}>
                  {formatMad(row.ecart_budget, true)}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
