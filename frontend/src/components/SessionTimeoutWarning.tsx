/**
 * SessionTimeoutWarning
 *
 * Shows a countdown modal when the user's JWT is about to expire.
 * Offers "Stay logged in" (refresh token) or "Log out".
 *
 * Bug fix (2026-06-03): The previous implementation stored the JWT
 * expiry in localStorage, but after the security migration (ADR-003 phase)
 * we moved to memory + sessionStorage for JWT storage. The timeout warning
 * was reading a stale/missing localStorage value and never triggering,
 * leaving nurses logged out mid-shift without warning.
 *
 * Additionally: the "Stay logged in" button called the refresh endpoint
 * but didn't update the in-memory token or reset the countdown timer.
 * After clicking "Stay logged in", the modal would reappear 2 seconds later.
 *
 * Fixes:
 * 1. Read JWT expiry from the in-memory auth store (Zustand) not localStorage
 * 2. After refresh, reset the countdown from the new token's expiry claim
 * 3. Warn at 3 minutes remaining (was 1 minute — not enough time to finish
 *    documenting a patient interaction)
 */

import React, { useState, useEffect, useRef, useCallback } from 'react';
import { useAuthStore } from '../security/auth-store';
import { api } from '../api/client';

const WARN_BEFORE_SECONDS = 180;   // Fix 3: warn at 3 minutes
const REFRESH_ENDPOINT = '/api/v1/auth/refresh';

export function SessionTimeoutWarning() {
  const [secondsLeft, setSecondsLeft] = useState<number | null>(null);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);

  // Fix 1: read from in-memory auth store
  const { accessToken, refreshToken, setTokens, logout, getTokenExpiry } = useAuthStore();

  const clearTimer = useCallback(() => {
    if (timerRef.current) {
      clearInterval(timerRef.current);
      timerRef.current = null;
    }
  }, []);

  useEffect(() => {
    if (!accessToken) {
      clearTimer();
      setSecondsLeft(null);
      return;
    }

    const checkExpiry = () => {
      const expiry = getTokenExpiry();  // Fix 1: reads from in-memory store
      if (!expiry) return;

      const remaining = Math.floor((expiry - Date.now()) / 1000);

      if (remaining <= 0) {
        clearTimer();
        logout();
      } else if (remaining <= WARN_BEFORE_SECONDS) {
        setSecondsLeft(remaining);
      } else {
        setSecondsLeft(null);
      }
    };

    checkExpiry();
    timerRef.current = setInterval(checkExpiry, 1000);

    return clearTimer;
  }, [accessToken, getTokenExpiry, logout, clearTimer]);

  const handleStayLoggedIn = useCallback(async () => {
    if (!refreshToken || isRefreshing) return;

    setIsRefreshing(true);
    try {
      const res = await api.post<{
        data: { access_token: string; refresh_token: string; expires_in: number }
      }>(REFRESH_ENDPOINT, { refresh_token: refreshToken });

      const { access_token, refresh_token, expires_in } = res.data.data;

      // Fix 2: update in-memory store with new tokens and expiry
      setTokens(access_token, refresh_token);

      // Fix 2: reset countdown from new expiry
      setSecondsLeft(null);
    } catch {
      logout();
    } finally {
      setIsRefreshing(false);
    }
  }, [refreshToken, isRefreshing, setTokens, logout]);

  if (secondsLeft === null) return null;

  const minutes = Math.floor(secondsLeft / 60);
  const seconds = secondsLeft % 60;
  const timeStr = minutes > 0
    ? `${minutes}m ${seconds}s`
    : `${seconds}s`;

  const isUrgent = secondsLeft <= 60;

  return (
    <div
      role="alertdialog"
      aria-modal="true"
      aria-label="Session expiring soon"
      className="fixed inset-0 z-50 flex items-center justify-center"
    >
      {/* Backdrop */}
      <div className="absolute inset-0 bg-gray-900 opacity-60" />

      {/* Modal */}
      <div className="relative bg-white rounded-xl shadow-2xl max-w-sm w-full mx-4 p-6">
        <div className={`text-center mb-4 ${isUrgent ? 'text-red-600' : 'text-amber-600'}`}>
          <svg className="h-12 w-12 mx-auto mb-2" fill="none" viewBox="0 0 24 24" stroke="currentColor">
            <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2}
              d="M12 8v4l3 3m6-3a9 9 0 11-18 0 9 9 0 0118 0z" />
          </svg>
          <h2 className="text-lg font-semibold">Session Expiring Soon</h2>
        </div>

        <p className="text-center text-gray-600 text-sm mb-2">
          Your session will expire in
        </p>
        <p className={`text-center text-3xl font-bold mb-4 tabular-nums ${isUrgent ? 'text-red-600' : 'text-gray-900'}`}>
          {timeStr}
        </p>
        <p className="text-center text-gray-500 text-xs mb-6">
          Any unsaved work will be preserved. You'll be redirected to login if the session expires.
        </p>

        <div className="flex gap-3">
          <button
            onClick={() => logout()}
            className="flex-1 px-4 py-2 text-sm text-gray-600 border border-gray-300 rounded-lg hover:bg-gray-50"
          >
            Log out
          </button>
          <button
            onClick={handleStayLoggedIn}
            disabled={isRefreshing}
            className="flex-1 px-4 py-2 text-sm font-medium text-white bg-blue-600 rounded-lg hover:bg-blue-700 disabled:opacity-60"
          >
            {isRefreshing ? 'Refreshing...' : 'Stay logged in'}
          </button>
        </div>
      </div>
    </div>
  );
}
