/**
 * useAlertQueue
 *
 * Manages real-time alert queue with WebSocket updates.
 *
 * Bug fix (2026-05-18): The alert queue page was flickering when new alerts
 * arrived via the Phoenix WebSocket channel. The previous implementation
 * replaced the entire `alerts` array on every channel message, which caused
 * React to unmount and remount all AlertCard components — including ones
 * that hadn't changed. With 50+ open alerts the re-render took ~180ms,
 * causing a visible flash.
 *
 * Fixes:
 * 1. Use a Map<id, alert> as the state structure instead of an array.
 *    Updates merge by ID rather than replacing the full array.
 * 2. Derive the sorted display array via useMemo — only recomputes when
 *    the Map reference changes.
 * 3. Add useTransition for sorting changes so they don't block the main thread.
 * 4. Acknowledge alerts optimistically (mark as acknowledged in local state
 *    before the API round-trip confirms it) to eliminate the perceived delay.
 */

import {
  useState,
  useEffect,
  useCallback,
  useMemo,
  useTransition,
  useRef,
} from 'react';
import { Socket, Channel } from 'phoenix';
import { api } from '../api/client';

export interface Alert {
  id: string;
  patient_id: string;
  patient_name: string;
  type: string;
  severity: 'critical' | 'high' | 'medium' | 'low';
  message: string;
  status: 'open' | 'acknowledged' | 'resolved';
  triggered_at: string;
  acknowledged_at: string | null;
  acknowledged_by_id: string | null;
}

type SortKey = 'severity' | 'triggered_at';

const SEVERITY_ORDER: Record<string, number> = {
  critical: 0, high: 1, medium: 2, low: 3,
};

export function useAlertQueue() {
  // Fix 1: Map<id, Alert> for O(1) merge updates
  const [alertMap, setAlertMap] = useState<Map<string, Alert>>(new Map());
  const [sortKey, setSortKey] = useState<SortKey>('severity');
  const [isConnected, setIsConnected] = useState(false);
  const [isPending, startTransition] = useTransition();
  const channelRef = useRef<Channel | null>(null);
  const socketRef = useRef<Socket | null>(null);

  // ---------------------------------------------------------------------------
  // Initial load
  // ---------------------------------------------------------------------------

  useEffect(() => {
    api.get<{ data: Alert[] }>('/api/v1/alerts?status=open&per_page=100')
      .then(res => {
        const map = new Map(res.data.data.map(a => [a.id, a]));
        setAlertMap(map);
      })
      .catch(console.error);
  }, []);

  // ---------------------------------------------------------------------------
  // WebSocket channel
  // ---------------------------------------------------------------------------

  useEffect(() => {
    const token = localStorage.getItem('access_token');
    const socket = new Socket('/socket', { params: { token } });
    socketRef.current = socket;
    socket.connect();

    const channel = socket.channel('alerts:lobby', {});
    channelRef.current = channel;

    channel.on('alert:new', (payload: Alert) => {
      setAlertMap(prev => new Map(prev).set(payload.id, payload));
    });

    channel.on('alert:updated', (payload: Alert) => {
      setAlertMap(prev => {
        const next = new Map(prev);
        if (payload.status === 'resolved') {
          next.delete(payload.id);
        } else {
          next.set(payload.id, payload);
        }
        return next;
      });
    });

    channel.join()
      .receive('ok', () => setIsConnected(true))
      .receive('error', () => setIsConnected(false));

    return () => {
      channel.leave();
      socket.disconnect();
    };
  }, []);

  // ---------------------------------------------------------------------------
  // Fix 2: Derive sorted array via useMemo
  // ---------------------------------------------------------------------------

  const alerts = useMemo(() => {
    const arr = Array.from(alertMap.values());
    return arr.sort((a, b) => {
      if (sortKey === 'severity') {
        const sd = (SEVERITY_ORDER[a.severity] ?? 9) - (SEVERITY_ORDER[b.severity] ?? 9);
        if (sd !== 0) return sd;
        return new Date(b.triggered_at).getTime() - new Date(a.triggered_at).getTime();
      }
      return new Date(b.triggered_at).getTime() - new Date(a.triggered_at).getTime();
    });
  }, [alertMap, sortKey]);

  // ---------------------------------------------------------------------------
  // Fix 4: Optimistic acknowledge
  // ---------------------------------------------------------------------------

  const acknowledgeAlert = useCallback(async (alertId: string) => {
    // Optimistic update — remove flicker by updating local state immediately
    setAlertMap(prev => {
      const next = new Map(prev);
      const alert = next.get(alertId);
      if (alert) {
        next.set(alertId, {
          ...alert,
          status: 'acknowledged',
          acknowledged_at: new Date().toISOString(),
        });
      }
      return next;
    });

    try {
      await api.post(`/api/v1/alerts/${alertId}/acknowledge`, {});
    } catch (err) {
      // Rollback optimistic update on failure
      const res = await api.get<{ data: Alert }>(`/api/v1/alerts/${alertId}`);
      setAlertMap(prev => new Map(prev).set(alertId, res.data.data));
    }
  }, []);

  const resolveAlert = useCallback(async (alertId: string, notes?: string) => {
    setAlertMap(prev => {
      const next = new Map(prev);
      next.delete(alertId); // Optimistically remove resolved alerts from queue
      return next;
    });

    try {
      await api.post(`/api/v1/alerts/${alertId}/resolve`, { notes });
    } catch (err) {
      // Re-add on failure
      const res = await api.get<{ data: Alert }>(`/api/v1/alerts/${alertId}`);
      setAlertMap(prev => new Map(prev).set(alertId, res.data.data));
    }
  }, []);

  // Fix 3: sortKey change uses transition
  const changeSortKey = useCallback((key: SortKey) => {
    startTransition(() => setSortKey(key));
  }, [startTransition]);

  const counts = useMemo(() => ({
    critical: alerts.filter(a => a.severity === 'critical' && a.status === 'open').length,
    high:     alerts.filter(a => a.severity === 'high' && a.status === 'open').length,
    medium:   alerts.filter(a => a.severity === 'medium' && a.status === 'open').length,
    low:      alerts.filter(a => a.severity === 'low' && a.status === 'open').length,
    total:    alerts.length,
  }), [alerts]);

  return {
    alerts,
    counts,
    sortKey,
    setSortKey: changeSortKey,
    isConnected,
    isSorting: isPending,
    acknowledgeAlert,
    resolveAlert,
  };
}
