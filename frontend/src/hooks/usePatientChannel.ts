/**
 * usePatientChannel — subscribes to a Phoenix WebSocket channel for a patient
 * and surfaces real-time vitals and alert events.
 *
 * Uses the phoenix.js library bundled with the phoenix hex package
 * (imported as "phoenix" in package.json).
 *
 * Tokens are pulled from localStorage by tokenStorage in api/client.ts.
 * The hook re-connects automatically when the patient ID changes.
 */

import { useEffect, useRef, useCallback, useState } from "react";
import { Socket, Channel } from "phoenix";
import { useQueryClient } from "@tanstack/react-query";
import { tokenStorage } from "@/api/client";
import type { VitalsReading, AlertEvent } from "@/types";

export interface RealtimeVitals {
  patient_id: string;
  vital_sign: string;
  value: number;
  unit: string;
  recorded_at: string;
}

export interface RealtimeAlert {
  alert: AlertEvent;
  vital_reading: VitalsReading;
}

interface UsePatientChannelOptions {
  patientId: string | undefined;
  onVitalsUpdate?: (payload: RealtimeVitals) => void;
  onAlertTriggered?: (payload: RealtimeAlert) => void;
}

interface ChannelState {
  connected: boolean;
  error: string | null;
}

const SOCKET_URL = "/socket";

export function usePatientChannel({
  patientId,
  onVitalsUpdate,
  onAlertTriggered,
}: UsePatientChannelOptions): ChannelState {
  const queryClient = useQueryClient();
  const socketRef = useRef<Socket | null>(null);
  const channelRef = useRef<Channel | null>(null);
  const [state, setState] = useState<ChannelState>({
    connected: false,
    error: null,
  });

  const handleVitalsNew = useCallback(
    (payload: RealtimeVitals) => {
      // Invalidate the vitals query so next poll gets fresh data
      queryClient.invalidateQueries({
        queryKey: ["vitals", patientId],
      });
      onVitalsUpdate?.(payload);
    },
    [queryClient, patientId, onVitalsUpdate]
  );

  const handleAlertTriggered = useCallback(
    (payload: RealtimeAlert) => {
      // Invalidate both alerts queries
      queryClient.invalidateQueries({ queryKey: ["alerts"] });
      queryClient.invalidateQueries({
        queryKey: ["patient-alerts", patientId],
      });
      onAlertTriggered?.(payload);
    },
    [queryClient, patientId, onAlertTriggered]
  );

  const handleAlertAcknowledged = useCallback(
    (_payload: { alert_id: string }) => {
      queryClient.invalidateQueries({ queryKey: ["alerts"] });
      queryClient.invalidateQueries({
        queryKey: ["patient-alerts", patientId],
      });
    },
    [queryClient, patientId]
  );

  useEffect(() => {
    if (!patientId) return;

    const token = tokenStorage.getAccessToken();
    if (!token) return;

    // Create socket once, keyed by token
    const socket = new Socket(SOCKET_URL, {
      params: { token },
    });

    socket.onOpen(() => {
      setState({ connected: true, error: null });
    });

    socket.onError(() => {
      setState((prev) => ({
        ...prev,
        error: "WebSocket connection failed",
      }));
    });

    socket.onClose(() => {
      setState({ connected: false, error: null });
    });

    socket.connect();
    socketRef.current = socket;

    const channel = socket.channel(`patient:${patientId}`, {});

    channel.on("vitals:new", handleVitalsNew);
    channel.on("alert:triggered", handleAlertTriggered);
    channel.on("alert:acknowledged", handleAlertAcknowledged);

    channel
      .join()
      .receive("ok", () => {
        setState({ connected: true, error: null });
      })
      .receive("error", (reason: { reason: string }) => {
        setState({
          connected: false,
          error: reason.reason ?? "Channel join failed",
        });
      })
      .receive("timeout", () => {
        setState({ connected: false, error: "Channel join timed out" });
      });

    channelRef.current = channel;

    return () => {
      channel.leave();
      socket.disconnect();
      socketRef.current = null;
      channelRef.current = null;
      setState({ connected: false, error: null });
    };
  }, [
    patientId,
    handleVitalsNew,
    handleAlertTriggered,
    handleAlertAcknowledged,
  ]);

  return state;
}
