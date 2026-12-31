import { FileText } from 'lucide-react';
import { formatInt, formatMad, toNumber } from '../../lib/format';
import type { ClubStatRow } from '../../types/api';

interface ClubsLedgerProps {
  rows: ClubStatRow[];
  onOpenTrombinoscope: (clubId: number) => void;
}

export function ClubsLedger({ rows, onOpenTrombinoscope }: ClubsLedgerProps) {
  if (rows.length === 0) {
    return (
      <div className="py-10 text-center text-[13px] text-[#6b7487]">
        Aucune statistique disponible pour cette période
      </div>
    );
  }

  return (
    <div className="overflow-x-auto">
      <table className="w-full border-collapse text-left">
        <thead>
          <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
            <th className="py-2.5 pl-4 pr-2 font-medium">Rang</th>
            <th className="py-2.5 px-2 font-medium">Année</th>
            <th className="py-2.5 px-2 font-medium">Club</th>
            <th className="py-2.5 px-2 font-medium text-right">Act.</th>
            <th className="py-2.5 px-2 font-medium text-right">Réal.</th>
            <th className="py-2.5 px-2 font-medium text-right">Part.</th>
            <th className="py-2.5 px-2 font-medium text-right">Prévu</th>
            <th className="py-2.5 px-2 font-medium text-right">Réel</th>
            <th className="py-2.5 px-2 font-medium text-right">Écart</th>
            <th className="py-2.5 px-2 font-medium text-right">Prix</th>
            <th className="py-2.5 pl-2 pr-4 font-medium text-right">Trombinoscope</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-[#111827]/6 text-[13px]">
          {rows.map((row) => {
            const ecart = toNumber(row.ecart_budget);
            const ecartColor =
              ecart > 0 ? 'text-[#dc2626]' : ecart < 0 ? 'text-[#16a34a]' : 'text-[#6b7487]';
            const doneCount = row.nb_realisees + row.nb_cloturees + (row.nb_archivees || 0);

            return (
              <tr
                key={`${row.annee_univ}-${row.id_club}`}
                className="hover:bg-[#f5f7fa] transition-colors duration-150"
              >
                <td className="py-2.5 pl-4 pr-2 font-mono-tabular text-[12px] text-[#6b7487] whitespace-nowrap">
                  <span className={row.classement === 1 ? 'text-[#004b87] font-medium' : ''}>
                    #{row.classement}
                  </span>
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                  {row.annee_univ}
                </td>
                <td className="py-2.5 px-2 min-w-[160px]">
                  <p className="font-medium text-[#111827] leading-snug">{row.club_nom}</p>
                  <p className="text-[12px] text-[#6b7487] leading-snug">
                    {row.club_sigle ? `${row.club_sigle} · ` : ''}
                    {row.domaine}
                  </p>
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#111827] whitespace-nowrap">
                  {formatInt(row.nb_activites)}
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#4b5565] whitespace-nowrap">
                  {formatInt(doneCount)}
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#111827] whitespace-nowrap">
                  {formatInt(row.participants_reels_total)}
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#4b5565] whitespace-nowrap">
                  {formatMad(row.budget_prevu_total)}
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#111827] whitespace-nowrap">
                  {formatMad(row.budget_reel_total)}
                </td>
                <td className={`py-2.5 px-2 font-mono-tabular text-right whitespace-nowrap ${ecartColor}`}>
                  {formatMad(row.ecart_budget, true)}
                </td>
                <td className="py-2.5 px-2 font-mono-tabular text-right text-[#4b5565] whitespace-nowrap">
                  {formatInt(row.nb_prix_obtenus)}
                </td>
                <td className="py-2.5 pl-2 pr-4 text-right whitespace-nowrap">
                  <button
                    type="button"
                    onClick={() => onOpenTrombinoscope(row.id_club)}
                    className="btn-compact"
                    title={`Trombinoscope PDF — ${row.club_nom}`}
                  >
                    <FileText size={14} strokeWidth={1.5} />
                    <span>PDF</span>
                  </button>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
