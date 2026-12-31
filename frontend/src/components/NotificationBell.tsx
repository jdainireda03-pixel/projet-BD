import { useCallback, useEffect, useRef, useState } from 'react';
import { Bell, CheckCheck } from 'lucide-react';
import {
  fetchNotifications,
  markAllNotificationsRead,
  markNotificationRead,
} from '../lib/api';
import { formatDateTime } from '../lib/format';
import type { NotificationItem } from '../types/api';

interface NotificationBellProps {
  userId: number;
}

export function NotificationBell({ userId }: NotificationBellProps) {
  const [open, setOpen] = useState(false);
  const [items, setItems] = useState<NotificationItem[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const containerRef = useRef<HTMLDivElement>(null);

  const load = useCallback(async () => {
    try {
      const res = await fetchNotifications(false);
      setItems(res.items);
      setUnreadCount(res.unread_count);
    } catch {
      // ignore transient network failure
    }
  }, []);

  useEffect(() => {
    void load();
    const timer = window.setInterval(() => void load(), 30_000);
    return () => window.clearInterval(timer);
  }, [load]);

  useEffect(() => {
    if (!open) return;
    function handleOutside(event: MouseEvent) {
      if (containerRef.current && !containerRef.current.contains(event.target as Node)) {
        setOpen(false);
      }
    }
    document.addEventListener('mousedown', handleOutside);
    return () => document.removeEventListener('mousedown', handleOutside);
  }, [open]);

  async function handleReadOne(id: number) {
    try {
      await markNotificationRead(id);
      await load();
    } catch {
      // ignore
    }
  }

  async function handleReadAll() {
    try {
      await markAllNotificationsRead(userId);
      await load();
    } catch {
      // ignore
    }
  }

  return (
    <div className="relative" ref={containerRef}>
      <button
        type="button"
        onClick={() => {
          setOpen((v) => !v);
          void load();
        }}
        className="relative h-9 w-9 rounded-lg border border-[#111827]/12 bg-white hover:bg-[#eceff4] flex items-center justify-center text-[#4b5565] hover:text-[#111827] cursor-pointer transition-colors duration-150"
        aria-label="Notifications"
        title="Notifications"
      >
        <Bell size={16} strokeWidth={1.5} />
        {unreadCount > 0 && (
          <span className="absolute -top-1 -right-1 min-w-[18px] h-[18px] px-1 rounded-full bg-[#004b87] text-white font-mono-tabular text-[10px] font-medium flex items-center justify-center">
            {unreadCount > 99 ? '99+' : unreadCount}
          </span>
        )}
      </button>

      {open && (
        <div className="absolute right-0 mt-2 w-[360px] max-w-[90vw] bg-white border border-[#111827]/10 rounded-xl shadow-[0_8px_24px_rgba(17,24,39,0.1)] z-50 overflow-hidden">
          <div className="px-4 py-3 border-b border-[#111827]/8 flex items-center justify-between gap-2">
            <div>
              <p className="text-[14px] font-medium text-[#111827]">Notifications</p>
              <p className="text-[12px] text-[#6b7487] font-mono-tabular">
                {unreadCount} non lue{unreadCount > 1 ? 's' : ''}
              </p>
            </div>
            {unreadCount > 0 && (
              <button type="button" onClick={() => void handleReadAll()} className="btn-compact">
                <CheckCheck size={14} strokeWidth={1.5} />
                <span>Tout lire</span>
              </button>
            )}
          </div>

          <div className="max-h-[360px] overflow-y-auto divide-y divide-[#111827]/6">
            {items.length === 0 ? (
              <div className="py-8 px-4 text-center text-[13px] text-[#6b7487]">
                Aucune notification pour le moment
              </div>
            ) : (
              items.map((item) => (
                <button
                  key={item.id_notification}
                  type="button"
                  onClick={() => {
                    if (!item.lu) void handleReadOne(item.id_notification);
                  }}
                  className={[
                    'w-full text-left px-4 py-3 hover:bg-[#f5f7fa] transition-colors duration-150 cursor-pointer flex items-start gap-2.5',
                    item.lu ? 'bg-white' : 'bg-[#004b87]/[0.03]',
                  ].join(' ')}
                >
                  <span
                    className={[
                      'w-2 h-2 rounded-full mt-1.5 shrink-0',
                      item.lu ? 'bg-transparent' : 'bg-[#004b87]',
                    ].join(' ')}
                  />
                  <div className="min-w-0 flex-1">
                    <p className="text-[13px] font-medium text-[#111827] leading-snug">
                      {item.titre}
                    </p>
                    <p className="text-[12px] text-[#4b5565] mt-0.5 leading-relaxed">
                      {item.message}
                    </p>
                    <p className="text-[11px] text-[#6b7487] font-mono-tabular mt-1">
                      {formatDateTime(item.cree_le)}
                    </p>
                  </div>
                </button>
              ))
            )}
          </div>
        </div>
      )}
    </div>
  );
}
