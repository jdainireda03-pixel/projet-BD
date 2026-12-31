import { useCallback, useEffect, useMemo, useState } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { STATUS_DOT_COLORS, StatusBadge } from '../../components/StatusBadge';
import { fetchCalendarEvents, fetchClubs } from '../../lib/api';
import { formatDateTime, STATUS_LABELS } from '../../lib/format';
import type { CalendarEvent, ClubItem } from '../../types/api';

interface CalendarViewProps {
  onOpenActivity: (activityId: number) => void;
}

const WEEKDAYS = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

export function CalendarView({ onOpenActivity }: CalendarViewProps) {
  const [cursor, setCursor] = useState(() => {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth(), 1);
  });
  const [events, setEvents] = useState<CalendarEvent[]>([]);
  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [filterClub, setFilterClub] = useState('');
  const [filterState, setFilterState] = useState('');
  const [loading, setLoading] = useState(true);

  const monthRange = useMemo(() => {
    const start = new Date(cursor.getFullYear(), cursor.getMonth(), 1);
    const end = new Date(cursor.getFullYear(), cursor.getMonth() + 1, 0, 23, 59, 59);
    return { start, end };
  }, [cursor]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [evRes, clubsRes] = await Promise.all([
        fetchCalendarEvents({
          from: monthRange.start.toISOString(),
          to: monthRange.end.toISOString(),
          club: filterClub ? Number(filterClub) : undefined,
          etat: filterState || undefined,
        }),
        fetchClubs({ limit: 100 }),
      ]);
      setEvents(evRes);
      setClubs(clubsRes.items);
    } finally {
      setLoading(false);
    }
  }, [monthRange, filterClub, filterState]);

  useEffect(() => {
    void load();
  }, [load]);

  const days = useMemo(() => {
    const year = cursor.getFullYear();
    const month = cursor.getMonth();
    const firstDay = new Date(year, month, 1);
    const offset = (firstDay.getDay() + 6) % 7; // Monday = 0
    const totalDays = new Date(year, month + 1, 0).getDate();
    const cells: Array<{ date: Date | null; iso: string }> = [];
    for (let i = 0; i < offset; i++) cells.push({ date: null, iso: `empty-${i}` });
    for (let d = 1; d <= totalDays; d++) {
      const date = new Date(year, month, d);
      const iso = `${year}-${String(month + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
      cells.push({ date, iso });
    }
    return cells;
  }, [cursor]);

  const eventsByDate = useMemo(() => {
    const map = new Map<string, CalendarEvent[]>();
    for (const ev of events) {
      const key = ev.start.slice(0, 10);
      const list = map.get(key) || [];
      list.push(ev);
      map.set(key, list);
    }
    return map;
  }, [events]);

  const monthTitle = new Intl.DateTimeFormat('fr-FR', { month: 'long', year: 'numeric' }).format(cursor);

  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => setCursor(new Date(cursor.getFullYear(), cursor.getMonth() - 1, 1))}
            className="btn-secondary px-2.5"
            aria-label="Mois précédent"
          >
            <ChevronLeft size={16} strokeWidth={1.5} />
          </button>
          <span className="text-[15px] font-medium text-[#111827] capitalize min-w-[160px] text-center">
            {monthTitle}
          </span>
          <button
            type="button"
            onClick={() => setCursor(new Date(cursor.getFullYear(), cursor.getMonth() + 1, 1))}
            className="btn-secondary px-2.5"
            aria-label="Mois suivant"
          >
            <ChevronRight size={16} strokeWidth={1.5} />
          </button>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <select value={filterClub} onChange={(e) => setFilterClub(e.target.value)} className="control-input">
            <option value="">Tous les clubs</option>
            {clubs.map((c) => (
              <option key={c.id_club} value={c.id_club}>{c.nom}</option>
            ))}
          </select>
          <select value={filterState} onChange={(e) => setFilterState(e.target.value)} className="control-input">
            <option value="">Tous les états</option>
            {['SOUMISE', 'EN_EXAMEN', 'VALIDEE', 'REALISEE', 'CLOTUREE', 'ANNULEE'].map((s) => (
              <option key={s} value={s}>{STATUS_LABELS[s] || s}</option>
            ))}
          </select>
        </div>
      </div>

      <section className="surface-card overflow-hidden">
        <div className="grid grid-cols-7 border-b border-[#111827]/8 bg-[#f5f7fa]">
          {WEEKDAYS.map((day) => (
            <div key={day} className="py-2 px-3 text-[12px] font-medium text-[#6b7487]">
              {day}
            </div>
          ))}
        </div>

        <div className="grid grid-cols-7 divide-x divide-y divide-[#111827]/6">
          {days.map((cell) => {
            const dayEvents = cell.date ? eventsByDate.get(cell.iso) || [] : [];
            return (
              <div
                key={cell.iso}
                className={[
                  'min-h-[104px] p-2 space-y-1',
                  cell.date ? 'bg-white' : 'bg-[#f5f7fa]/60',
                ].join(' ')}
              >
                {cell.date && (
                  <p className="font-mono-tabular text-[12px] text-[#6b7487]">{cell.date.getDate()}</p>
                )}
                {dayEvents.map((ev) => (
                  <button
                    key={ev.id}
                    type="button"
                    onClick={() => onOpenActivity(ev.extendedProps.id_activite)}
                    className="w-full text-left px-2 py-1 rounded-md bg-[#edf1f6] hover:bg-[#e2e8f0] text-[11px] leading-snug text-[#111827] flex items-start gap-1.5 cursor-pointer transition-colors duration-150"
                    title={`${ev.title} (${STATUS_LABELS[ev.extendedProps.etat] || ev.extendedProps.etat})`}
                  >
                    <span
                      className="w-1.5 h-1.5 rounded-full shrink-0 mt-1"
                      style={{ backgroundColor: STATUS_DOT_COLORS[ev.extendedProps.etat] || '#6b7487' }}
                    />
                    <span className="line-clamp-2 break-words">{ev.title}</span>
                  </button>
                ))}
              </div>
            );
          })}
        </div>
      </section>

      <section className="surface-card overflow-hidden">
        <div className="px-5 py-3.5 border-b border-[#111827]/8 flex items-center justify-between">
          <h2 className="text-[15px] font-medium text-[#111827]">Événements du mois</h2>
          <span className="font-mono-tabular text-[12px] text-[#6b7487]">
            {loading ? '...' : `${events.length} événement${events.length > 1 ? 's' : ''}`}
          </span>
        </div>
        {events.length === 0 ? (
          <div className="py-8 text-center text-[13px] text-[#6b7487]">
            Aucune activité planifiée sur ce mois
          </div>
        ) : (
          <div className="divide-y divide-[#111827]/6">
            {events.map((ev) => (
              <button
                key={ev.id}
                type="button"
                onClick={() => onOpenActivity(ev.extendedProps.id_activite)}
                className="w-full px-5 py-3 text-left hover:bg-[#f5f7fa] flex flex-wrap items-center justify-between gap-3 cursor-pointer"
              >
                <div>
                  <p className="text-[14px] font-medium text-[#111827]">{ev.title}</p>
                  <p className="text-[12px] text-[#6b7487]">
                    {formatDateTime(ev.start)} · {ev.extendedProps.salle || 'Salle à confirmer'}
                  </p>
                </div>
                <StatusBadge status={ev.extendedProps.etat} />
              </button>
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
