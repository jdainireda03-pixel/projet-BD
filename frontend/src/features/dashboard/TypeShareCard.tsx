import { Cell, Pie, PieChart, ResponsiveContainer, Tooltip } from 'recharts';
import { formatInt } from '../../lib/format';
import type { MonthlyStatRow } from '../../types/api';

interface TypeShareCardProps {
  rows: MonthlyStatRow[];
}

interface TypeSlice {
  name: string;
  value: number;
  sharePct: number;
}

const SLICE_COLORS = [
  '#004b87',
  '#334155',
  '#475569',
  '#64748b',
  '#94a3b8',
  '#cbd5e1',
  '#e2e8f0',
];

export function TypeShareCard({ rows }: TypeShareCardProps) {
  const counts = new Map<string, number>();
  let total = 0;

  for (const row of rows) {
    counts.set(row.type_activite, (counts.get(row.type_activite) || 0) + row.nb_activites);
    total += row.nb_activites;
  }

  const slices: TypeSlice[] = Array.from(counts.entries())
    .map(([name, value]) => ({
      name,
      value,
      sharePct: total > 0 ? Math.round((value / total) * 100) : 0,
    }))
    .sort((a, b) => b.value - a.value || a.name.localeCompare(b.name));

  return (
    <section className="surface-card p-6 flex flex-col justify-between">
      <div className="mb-4">
        <h2 className="text-[16px] font-medium text-[#111827]">Répartition par type</h2>
        <p className="text-[13px] text-[#6b7487] mt-0.5">
          Part de chaque catégorie sur {formatInt(total)} activités
        </p>
      </div>

      {slices.length === 0 ? (
        <div className="h-[240px] flex items-center justify-center border border-dashed border-[#111827]/12 rounded-lg text-[13px] text-[#6b7487]">
          Aucune donnée disponible
        </div>
      ) : (
        <div className="space-y-4">
          <div className="h-[172px] w-full relative">
            <ResponsiveContainer width="100%" height="100%">
              <PieChart>
                <Pie
                  data={slices}
                  dataKey="value"
                  nameKey="name"
                  cx="50%"
                  cy="50%"
                  innerRadius={52}
                  outerRadius={76}
                  paddingAngle={2}
                  strokeWidth={0}
                >
                  {slices.map((slice, idx) => (
                    <Cell key={slice.name} fill={SLICE_COLORS[idx % SLICE_COLORS.length]} />
                  ))}
                </Pie>
                <Tooltip
                  content={({ active, payload }) => {
                    if (!active || !payload?.length) return null;
                    const item = payload[0].payload as TypeSlice;
                    return (
                      <div className="rounded-lg border border-[#111827]/10 bg-white px-3 py-2 shadow-[0_8px_24px_rgba(17,24,39,0.08)] text-[12px]">
                        <p className="font-medium text-[#111827]">{item.name}</p>
                        <p className="font-mono-tabular text-[#4b5565] mt-0.5">
                          {formatInt(item.value)} activités ({item.sharePct} %)
                        </p>
                      </div>
                    );
                  }}
                />
              </PieChart>
            </ResponsiveContainer>
            <div className="absolute inset-0 flex flex-col items-center justify-center pointer-events-none">
              <span className="font-mono-tabular text-[22px] font-medium text-[#111827] leading-none">
                {formatInt(total)}
              </span>
              <span className="text-[12px] text-[#6b7487] mt-1">activités</span>
            </div>
          </div>

          <ul className="space-y-2 border-t border-[#111827]/8 pt-3">
            {slices.map((slice, idx) => (
              <li key={slice.name} className="flex items-center justify-between gap-3 text-[13px]">
                <span className="flex items-center gap-2 min-w-0">
                  <span
                    className="w-2.5 h-2.5 rounded-full shrink-0"
                    style={{ backgroundColor: SLICE_COLORS[idx % SLICE_COLORS.length] }}
                  />
                  <span className="text-[#111827] truncate">{slice.name}</span>
                </span>
                <span className="font-mono-tabular text-[12px] text-[#4b5565] shrink-0">
                  {formatInt(slice.value)} <span className="text-[#6b7487]">({slice.sharePct} %)</span>
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </section>
  );
}
