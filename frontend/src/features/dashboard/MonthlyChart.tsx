import {
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { formatInt, formatYearMonth } from '../../lib/format';
import type { MonthlyStatRow } from '../../types/api';

interface MonthlyChartProps {
  rows: MonthlyStatRow[];
  selectedYear: string;
}

interface AggregatedMonth {
  annee_mois: string;
  label: string;
  total: number;
  realisees: number;
  participants: number;
}

export function MonthlyChart({ rows, selectedYear }: MonthlyChartProps) {
  const byMonth = new Map<string, AggregatedMonth>();

  for (const row of rows) {
    const existing = byMonth.get(row.annee_mois);
    if (existing) {
      existing.total += row.nb_activites;
      existing.realisees += row.nb_realisees_cloturees;
      existing.participants += row.participants_reels_total;
    } else {
      byMonth.set(row.annee_mois, {
        annee_mois: row.annee_mois,
        label: formatYearMonth(row.annee_mois),
        total: row.nb_activites,
        realisees: row.nb_realisees_cloturees,
        participants: row.participants_reels_total,
      });
    }
  }

  const data = Array.from(byMonth.values()).sort((a, b) =>
    a.annee_mois.localeCompare(b.annee_mois),
  );

  const totalActivities = data.reduce((acc, item) => acc + item.total, 0);
  const totalRealised = data.reduce((acc, item) => acc + item.realisees, 0);

  return (
    <section className="surface-card p-6 flex flex-col justify-between">
      <div className="flex flex-wrap items-start justify-between gap-4 mb-5">
        <div>
          <h2 className="text-[16px] font-medium text-[#111827]">
            Activités par mois
          </h2>
          <p className="text-[13px] text-[#6b7487] mt-0.5">
            {selectedYear || 'Toutes les années'} · {formatInt(totalActivities)} programmées, {formatInt(totalRealised)} réalisées ou clôturées
          </p>
        </div>

        <div className="flex items-center gap-4 text-[12px] text-[#4b5565]">
          <span className="inline-flex items-center gap-2">
            <span className="w-2.5 h-2.5 rounded-[3px] bg-[#cbd5e1]" />
            <span>Total activités</span>
          </span>
          <span className="inline-flex items-center gap-2">
            <span className="w-2.5 h-2.5 rounded-[3px] bg-[#004b87]" />
            <span>Réalisées / clôturées</span>
          </span>
        </div>
      </div>

      {data.length === 0 ? (
        <div className="h-[296px] flex items-center justify-center border border-dashed border-[#111827]/12 rounded-lg text-[13px] text-[#6b7487]">
          Aucune activité enregistrée sur cette période
        </div>
      ) : (
        <div className="h-[296px] w-full">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart
              data={data}
              margin={{ top: 8, right: 16, left: -16, bottom: 4 }}
              barGap={3}
            >
              <CartesianGrid
                vertical={false}
                stroke="rgba(17, 24, 39, 0.08)"
                strokeDasharray="3 3"
              />
              <XAxis
                dataKey="label"
                axisLine={false}
                tickLine={false}
                interval="preserveStartEnd"
                minTickGap={28}
                tick={{ fill: '#6b7487', fontSize: 11, fontFamily: 'IBM Plex Mono, monospace' }}
                dy={8}
              />
              <YAxis
                allowDecimals={false}
                axisLine={false}
                tickLine={false}
                tick={{ fill: '#6b7487', fontSize: 11, fontFamily: 'IBM Plex Mono, monospace' }}
              />
              <Tooltip
                cursor={{ fill: 'rgba(17, 24, 39, 0.03)' }}
                content={({ active, payload }) => {
                  if (!active || !payload?.length) return null;
                  const point = payload[0].payload as AggregatedMonth;
                  return (
                    <div className="rounded-lg border border-[#111827]/10 bg-white px-3 py-2.5 shadow-[0_8px_24px_rgba(17,24,39,0.08)] text-[12px] space-y-1">
                      <p className="font-medium text-[#111827] font-mono-tabular">{point.annee_mois}</p>
                      <div className="flex items-center justify-between gap-6 text-[#4b5565]">
                        <span>Total activités</span>
                        <span className="font-mono-tabular text-[#111827] font-medium">
                          {formatInt(point.total)}
                        </span>
                      </div>
                      <div className="flex items-center justify-between gap-6 text-[#4b5565]">
                        <span>Réalisées / clôturées</span>
                        <span className="font-mono-tabular text-[#004b87] font-medium">
                          {formatInt(point.realisees)}
                        </span>
                      </div>
                      <div className="flex items-center justify-between gap-6 text-[#4b5565]">
                        <span>Participants réels</span>
                        <span className="font-mono-tabular text-[#111827]">
                          {formatInt(point.participants)}
                        </span>
                      </div>
                    </div>
                  );
                }}
              />
              <Bar dataKey="total" name="Total activités" fill="#cbd5e1" radius={[4, 4, 0, 0]} maxBarSize={24} />
              <Bar dataKey="realisees" name="Réalisées / clôturées" fill="#004b87" radius={[4, 4, 0, 0]} maxBarSize={24} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      )}
    </section>
  );
}
