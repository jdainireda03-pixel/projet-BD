import { formatDecimal, formatInt, formatPercent, toNumber } from '../../lib/format';
import type { RoomOccupancyRow } from '../../types/api';

interface RoomsLedgerProps {
  rows: RoomOccupancyRow[];
  selectedMonth: string;
  onChangeMonth: (month: string) => void;
}

export function RoomsLedger({ rows, selectedMonth, onChangeMonth }: RoomsLedgerProps) {
  return (
    <div>
      <div className="px-4 py-3 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-3 bg-[#f5f7fa]/60">
        <p className="text-[13px] text-[#4b5565]">
          Heures réservées rapportées au volume mensuel d&apos;ouverture des salles
        </p>
        <div className="flex items-center gap-2">
          <label htmlFor="rooms-month" className="text-[12px] text-[#6b7487]">
            Mois
          </label>
          <input
            id="rooms-month"
            type="month"
            value={selectedMonth}
            onChange={(e) => onChangeMonth(e.target.value)}
            className="control-input h-8 text-[12px] font-mono-tabular"
          />
          {selectedMonth && (
            <button type="button" onClick={() => onChangeMonth('')} className="btn-compact">
              Tous les mois
            </button>
          )}
        </div>
      </div>

      {rows.length === 0 ? (
        <div className="py-10 text-center text-[13px] text-[#6b7487]">
          Aucune réservation de salle sur cette période
        </div>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full border-collapse text-left">
            <thead>
              <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                <th className="py-2.5 pl-4 pr-3 font-medium">Salle</th>
                <th className="py-2.5 px-3 font-medium">Bâtiment</th>
                <th className="py-2.5 px-3 font-medium">Mois</th>
                <th className="py-2.5 px-3 font-medium text-right">Capacité</th>
                <th className="py-2.5 px-3 font-medium text-right">Réservations</th>
                <th className="py-2.5 px-3 font-medium text-right">Heures réservées</th>
                <th className="py-2.5 pl-3 pr-4 font-medium text-right">Occupation</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#111827]/6 text-[13px]">
              {rows.map((row, idx) => {
                const rate = Math.min(100, Math.max(0, toNumber(row.taux_occupation_pct)));
                return (
                  <tr
                    key={`${row.id_salle}-${row.mois ?? 'm'}-${idx}`}
                    className="hover:bg-[#f5f7fa] transition-colors duration-150"
                  >
                    <td className="py-2.5 pl-4 pr-3 font-medium text-[#111827]">{row.salle_nom}</td>
                    <td className="py-2.5 px-3 text-[#4b5565]">{row.batiment_nom}</td>
                    <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565]">
                      {row.mois ? row.mois.slice(0, 7) : selectedMonth || '—'}
                    </td>
                    <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565]">
                      {formatInt(row.capacite)}
                    </td>
                    <td className="py-2.5 px-3 font-mono-tabular text-right text-[#111827]">
                      {formatInt(row.nb_reservations)}
                    </td>
                    <td className="py-2.5 px-3 font-mono-tabular text-right text-[#4b5565]">
                      {formatDecimal(row.heures_reservees)} h
                    </td>
                    <td className="py-2.5 pl-3 pr-4 text-right">
                      <div className="inline-flex items-center gap-3">
                        <div className="w-20 h-1.5 rounded-full bg-[#eceff4] overflow-hidden">
                          <div
                            className="h-full rounded-full bg-[#004b87]"
                            style={{ width: `${Math.max(rate, rate > 0 ? 4 : 0)}%` }}
                          />
                        </div>
                        <span className="font-mono-tabular text-[12px] text-[#111827] w-12 text-right">
                          {formatPercent(row.taux_occupation_pct)}
                        </span>
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
