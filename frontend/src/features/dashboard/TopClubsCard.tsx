import { FileText } from 'lucide-react';
import { formatInt } from '../../lib/format';
import type { TopClubItem } from '../../types/api';

interface TopClubsCardProps {
  clubs: TopClubItem[];
  onGenerateTrombinoscope: (clubId: number) => void;
}

export function TopClubsCard({ clubs, onGenerateTrombinoscope }: TopClubsCardProps) {
  const maxActivities = clubs.reduce((max, c) => Math.max(max, c.nb_activites), 1);

  return (
    <section className="surface-card p-6">
      <div className="mb-4">
        <h2 className="text-[16px] font-medium text-[#111827]">Clubs les plus actifs</h2>
        <p className="text-[13px] text-[#6b7487] mt-0.5">
          Classement par volume d&apos;activités et participation
        </p>
      </div>

      {clubs.length === 0 ? (
        <p className="text-[13px] text-[#6b7487] py-6 text-center">
          Aucun club classé sur cette période
        </p>
      ) : (
        <ol className="space-y-3">
          {clubs.map((club, index) => {
            const pct = Math.max(8, Math.round((club.nb_activites / maxActivities) * 100));
            const isLeader = index === 0;
            return (
              <li key={club.id_club} className="space-y-1.5">
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2 min-w-0">
                    <span
                      className={[
                        'font-mono-tabular text-[12px] w-5 shrink-0',
                        isLeader ? 'text-[#004b87] font-medium' : 'text-[#6b7487]',
                      ].join(' ')}
                    >
                      #{index + 1}
                    </span>
                    <span className="text-[13px] font-medium text-[#111827] truncate">
                      {club.club_nom}
                    </span>
                    {club.club_sigle && (
                      <span className="font-mono-tabular text-[11px] text-[#6b7487] shrink-0">
                        {club.club_sigle}
                      </span>
                    )}
                  </div>
                  <div className="flex items-center gap-2 shrink-0">
                    <span className="font-mono-tabular text-[12px] text-[#111827]">
                      {formatInt(club.nb_activites)}
                    </span>
                    <button
                      type="button"
                      onClick={() => onGenerateTrombinoscope(club.id_club)}
                      className="p-1 rounded-md text-[#6b7487] hover:text-[#111827] hover:bg-[#eceff4] cursor-pointer transition-colors duration-150"
                      title={`Trombinoscope PDF — ${club.club_nom}`}
                      aria-label={`Trombinoscope PDF de ${club.club_nom}`}
                    >
                      <FileText size={14} strokeWidth={1.5} />
                    </button>
                  </div>
                </div>
                <div className="h-1.5 w-full rounded-full bg-[#eceff4] overflow-hidden">
                  <div
                    className="h-full rounded-full"
                    style={{
                      width: `${pct}%`,
                      backgroundColor: isLeader ? '#004b87' : '#94a3b8',
                    }}
                  />
                </div>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
