import { useCallback, useEffect, useState } from 'react';
import { AlertCircle } from 'lucide-react';
import {
  ApiError,
  fetchDashboardBudget,
  fetchDashboardByClub,
  fetchDashboardKpi,
  fetchDashboardMonthly,
  fetchDashboardRooms,
} from '../../lib/api';
import {
  formatDecimal,
  formatInt,
  formatMad,
  formatPercent,
  toNumber,
} from '../../lib/format';
import type {
  BudgetRow,
  ClubStatRow,
  DashboardKpi,
  MonthlyStatRow,
  RoomOccupancyRow,
} from '../../types/api';
import { BudgetLedger } from './BudgetLedger';
import { ClubsLedger } from './ClubsLedger';
import { MonthlyChart } from './MonthlyChart';
import { RoomsLedger } from './RoomsLedger';
import { TopClubsCard } from './TopClubsCard';
import { TypeShareCard } from './TypeShareCard';

type LedgerTab = 'clubs' | 'budget' | 'rooms';

interface DashboardViewProps {
  selectedYear: string;
  refreshSignal: number;
  onYearsLoaded: (years: string[]) => void;
  onOpenClubTrombinoscope: (clubId: number) => void;
}

export function DashboardView({
  selectedYear,
  refreshSignal,
  onYearsLoaded,
  onOpenClubTrombinoscope,
}: DashboardViewProps) {
  const [kpi, setKpi] = useState<DashboardKpi | null>(null);
  const [clubs, setClubs] = useState<ClubStatRow[]>([]);
  const [monthly, setMonthly] = useState<MonthlyStatRow[]>([]);
  const [budget, setBudget] = useState<BudgetRow[]>([]);
  const [rooms, setRooms] = useState<RoomOccupancyRow[]>([]);
  const [roomsMonth, setRoomsMonth] = useState('');
  const [activeTab, setActiveTab] = useState<LedgerTab>('clubs');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const loadDashboard = useCallback(async () => {
    setLoading(true);
    setError(null);
    const yearParam = selectedYear || undefined;
    try {
      const [kpiRes, clubsRes, monthlyRes, budgetRes, roomsRes] = await Promise.all([
        fetchDashboardKpi(yearParam),
        fetchDashboardByClub(yearParam),
        fetchDashboardMonthly(yearParam),
        fetchDashboardBudget(yearParam),
        fetchDashboardRooms(roomsMonth || undefined),
      ]);
      setKpi(kpiRes);
      setClubs(clubsRes);
      setMonthly(monthlyRes);
      setBudget(budgetRes);
      setRooms(roomsRes);
      if (kpiRes.annees_disponibles?.length) {
        onYearsLoaded(kpiRes.annees_disponibles);
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des indicateurs.');
    } finally {
      setLoading(false);
    }
  }, [selectedYear, roomsMonth, onYearsLoaded]);

  useEffect(() => {
    void loadDashboard();
  }, [loadDashboard, refreshSignal]);

  if (error) {
    return (
      <div className="surface-card p-6 flex items-start gap-3 text-[#dc2626]">
        <AlertCircle size={18} strokeWidth={1.5} className="shrink-0 mt-0.5" />
        <div className="space-y-1">
          <p className="text-[14px] font-medium">Chargement impossible</p>
          <p className="text-[13px] text-[#4b5565]">{error}</p>
        </div>
      </div>
    );
  }

  if (loading && !kpi) {
    return (
      <div className="space-y-6">
        <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
          {[0, 1, 2, 3].map((i) => (
            <div key={i} className="surface-card p-5 h-[116px] bg-white" />
          ))}
        </div>
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
          <div className="lg:col-span-8 surface-card h-[380px] bg-white" />
          <div className="lg:col-span-4 surface-card h-[380px] bg-white" />
        </div>
      </div>
    );
  }

  if (!kpi) return null;

  const doneCount = kpi.nb_realisees + kpi.nb_cloturees + kpi.nb_archivees;
  const eligibleCount = doneCount + kpi.nb_validees;
  const ecartValue = toNumber(kpi.ecart_budget_total);
  const ecartTone =
    ecartValue > 0 ? 'text-[#dc2626]' : ecartValue < 0 ? 'text-[#16a34a]' : 'text-[#111827]';

  const lifecycleRows = [
    { label: 'Brouillon', count: kpi.nb_brouillon, dot: '#94a3b8' },
    { label: 'Soumise', count: kpi.nb_soumises, dot: '#b45309' },
    { label: 'En examen', count: kpi.nb_en_examen, dot: '#475569' },
    { label: 'Validée', count: kpi.nb_validees, dot: '#004b87' },
    { label: 'Réalisée', count: kpi.nb_realisees, dot: '#16a34a' },
    { label: 'Clôturée', count: kpi.nb_cloturees, dot: '#111827' },
    { label: 'Refusée', count: kpi.nb_refusees, dot: '#dc2626' },
    { label: 'Annulée', count: kpi.nb_annulees, dot: '#6b7487' },
    { label: 'Archivée', count: kpi.nb_archivees, dot: '#cbd5e1' },
  ];

  const tabs: Array<{ id: LedgerTab; label: string; count: number }> = [
    { id: 'clubs', label: 'Classement des clubs', count: clubs.length },
    { id: 'budget', label: 'Budget comparatif', count: budget.length },
    { id: 'rooms', label: 'Occupation des salles', count: rooms.length },
  ];

  return (
    <div className="space-y-6 view-enter">
      <section aria-label="Indicateurs clés" className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        <div className="surface-card p-5 flex flex-col justify-between min-h-[116px]">
          <p className="text-[13px] text-[#4b5565]">Activités</p>
          <p className="font-mono-tabular text-[30px] leading-none font-medium text-[#111827] my-2">
            {formatInt(kpi.nb_activites_total)}
          </p>
          <p className="text-[12px] text-[#6b7487] font-mono-tabular">
            {formatInt(doneCount)} réalisées ou clôturées
          </p>
        </div>

        <div className="surface-card p-5 flex flex-col justify-between min-h-[116px]">
          <p className="text-[13px] text-[#4b5565]">Taux de réalisation</p>
          <p className="font-mono-tabular text-[30px] leading-none font-medium text-[#004b87] my-2">
            {formatPercent(kpi.taux_realisation_pct)}
          </p>
          <p className="text-[12px] text-[#6b7487] font-mono-tabular">
            {formatInt(doneCount)} sur {formatInt(eligibleCount)} validées
          </p>
        </div>

        <div className="surface-card p-5 flex flex-col justify-between min-h-[116px]">
          <p className="text-[13px] text-[#4b5565]">Participants réels</p>
          <p className="font-mono-tabular text-[30px] leading-none font-medium text-[#111827] my-2">
            {formatInt(kpi.participants_reels_total)}
          </p>
          <p className="text-[12px] text-[#6b7487] font-mono-tabular">
            {formatDecimal(kpi.participants_moyen)} en moyenne sur {formatInt(kpi.nb_bilans)} bilans
          </p>
        </div>

        <div className="surface-card p-5 flex flex-col justify-between min-h-[116px]">
          <p className="text-[13px] text-[#4b5565]">Écart budgétaire (bilans)</p>
          <p className={`font-mono-tabular text-[30px] leading-none font-medium my-2 ${ecartTone}`}>
            {formatMad(kpi.ecart_budget_total, true)}
          </p>
          <p className="text-[12px] text-[#6b7487] font-mono-tabular">
            {formatMad(kpi.budget_reel_total)} réel / {formatMad(kpi.budget_prevu_bilan_total)}&nbsp;prévu
          </p>
        </div>
      </section>

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-stretch">
        <div className="lg:col-span-8 flex flex-col [&>section]:flex-1">
          <MonthlyChart rows={monthly} selectedYear={selectedYear} />
        </div>
        <div className="lg:col-span-4 flex flex-col [&>section]:flex-1">
          <TopClubsCard clubs={kpi.top_5_clubs || []} onGenerateTrombinoscope={onOpenClubTrombinoscope} />
        </div>
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-stretch">
        <div className="lg:col-span-4 flex flex-col [&>section]:flex-1">
          <TypeShareCard rows={monthly} />
        </div>

        <section className="lg:col-span-8 surface-card p-6 flex flex-col justify-between">
          <div>
            <div className="flex flex-wrap items-start justify-between gap-2 mb-5">
              <div>
                <h2 className="text-[16px] font-medium text-[#111827]">État des activités</h2>
                <p className="text-[13px] text-[#6b7487] mt-0.5">
                  Répartition par étape et repères de l&apos;établissement
                </p>
              </div>
              <span className="stamp-ref">{selectedYear || 'Toutes les années'}</span>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-x-6 gap-y-2">
              {lifecycleRows.map((item) => {
                const pct =
                  kpi.nb_activites_total > 0 ? Math.round((item.count / kpi.nb_activites_total) * 100) : 0;
                return (
                  <div key={item.label} className="flex items-center justify-between py-2.5 border-b border-[#111827]/6">
                    <span className="flex items-center gap-2 text-[13px] text-[#4b5565]">
                      <span className="w-2 h-2 rounded-full shrink-0" style={{ backgroundColor: item.dot }} />
                      <span>{item.label}</span>
                    </span>
                    <span className="font-mono-tabular text-[13px] text-[#111827]">
                      {formatInt(item.count)} <span className="text-[12px] text-[#6b7487]">({pct} %)</span>
                    </span>
                  </div>
                );
              })}
            </div>
          </div>

          <div className="mt-6 pt-4 border-t border-[#111827]/8 grid grid-cols-2 sm:grid-cols-4 gap-4">
            <div>
              <p className="text-[12px] text-[#6b7487]">Clubs actifs</p>
              <p className="font-mono-tabular text-[18px] font-medium text-[#111827] mt-1">
                {formatInt(kpi.nb_clubs_actifs)}
              </p>
            </div>
            <div>
              <p className="text-[12px] text-[#6b7487]">Étudiants actifs</p>
              <p className="font-mono-tabular text-[18px] font-medium text-[#111827] mt-1">
                {formatInt(kpi.nb_etudiants_actifs)}
              </p>
            </div>
            <div>
              <p className="text-[12px] text-[#6b7487]">Prix obtenus</p>
              <p className="font-mono-tabular text-[18px] font-medium text-[#111827] mt-1">
                {formatInt(kpi.nb_prix_obtenus)}
              </p>
            </div>
            <div>
              <p className="text-[12px] text-[#6b7487]">Budget prévu global</p>
              <p className="font-mono-tabular text-[18px] font-medium text-[#111827] mt-1">
                {formatMad(kpi.budget_prevu_total)}
              </p>
            </div>
          </div>
        </section>
      </div>

      <section className="surface-card overflow-hidden">
        <div className="px-4 py-3 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-1" role="tablist" aria-label="Détails analytiques">
            {tabs.map((tab) => {
              const isActive = activeTab === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  role="tab"
                  aria-selected={isActive}
                  onClick={() => setActiveTab(tab.id)}
                  className={[
                    'h-8 px-3 rounded-lg text-[13px] inline-flex items-center gap-2 cursor-pointer transition-colors duration-150',
                    isActive
                      ? 'bg-[#edf1f6] text-[#111827] font-medium border border-[#111827]/10'
                      : 'text-[#4b5565] hover:text-[#111827] hover:bg-[#f5f7fa] border border-transparent',
                  ].join(' ')}
                >
                  <span>{tab.label}</span>
                  <span className="font-mono-tabular text-[11px] text-[#6b7487]">
                    {formatInt(tab.count)}
                  </span>
                </button>
              );
            })}
          </div>
        </div>

        {activeTab === 'clubs' && <ClubsLedger rows={clubs} onOpenTrombinoscope={onOpenClubTrombinoscope} />}
        {activeTab === 'budget' && <BudgetLedger rows={budget} />}
        {activeTab === 'rooms' && (
          <RoomsLedger rows={rooms} selectedMonth={roomsMonth} onChangeMonth={setRoomsMonth} />
        )}
      </section>
    </div>
  );
}
