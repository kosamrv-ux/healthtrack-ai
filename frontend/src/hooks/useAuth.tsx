/**
 * Authentication context and hook.
 * Provides login/logout state and helpers throughout the app.
 */

import React, {
  createContext,
  useContext,
  useState,
  useCallback,
  useEffect,
  type ReactNode,
} from "react";
import { authApi, tokenStorage, extractApiErrors } from "@/api/client";
import type { CurrentUser } from "@/types";

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

interface AuthContextValue {
  user: CurrentUser | null;
  isAuthenticated: boolean;
  isLoading: boolean;
  login: (email: string, password: string, totpCode?: string) => Promise<void>;
  logout: () => Promise<void>;
  error: string | null;
}

// ---------------------------------------------------------------------------
// Context
// ---------------------------------------------------------------------------

const AuthContext = createContext<AuthContextValue | null>(null);

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<CurrentUser | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  // On mount, check if we have a valid stored token and restore session
  useEffect(() => {
    const token = tokenStorage.getAccessToken();

    if (!token) {
      setIsLoading(false);
      return;
    }

    // Decode the JWT payload to extract user info (without verifying signature — server does that)
    try {
      const [, payloadBase64] = token.split(".");
      const payload = JSON.parse(atob(payloadBase64));

      // Check if token is expired
      const isExpired = payload.exp && Date.now() / 1000 > payload.exp;

      if (isExpired) {
        tokenStorage.clearTokens();
        setIsLoading(false);
        return;
      }

      setUser({
        id: payload.sub,
        email: payload.email ?? "",
        role: payload.role,
      });
    } catch {
      tokenStorage.clearTokens();
    } finally {
      setIsLoading(false);
    }
  }, []);

  const login = useCallback(
    async (email: string, password: string, totpCode?: string) => {
      setError(null);
      setIsLoading(true);

      try {
        const tokens = await authApi.login(email, password, totpCode);
        tokenStorage.setTokens(tokens);

        // Decode user from access token
        const [, payloadBase64] = tokens.access_token.split(".");
        const payload = JSON.parse(atob(payloadBase64));

        setUser({
          id: payload.sub,
          email: email,
          role: payload.role,
        });
      } catch (err) {
        const message = extractApiErrors(err);
        setError(message);
        throw err;
      } finally {
        setIsLoading(false);
      }
    },
    [],
  );

  const logout = useCallback(async () => {
    try {
      await authApi.logout();
    } catch {
      // Best-effort logout — clear tokens even if server call fails
    } finally {
      tokenStorage.clearTokens();
      setUser(null);
    }
  }, []);

  const value: AuthContextValue = {
    user,
    isAuthenticated: user !== null,
    isLoading,
    login,
    logout,
    error,
  };

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

// ---------------------------------------------------------------------------
// Hook
// ---------------------------------------------------------------------------

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);

  if (!ctx) {
    throw new Error("useAuth must be used within an AuthProvider");
  }

  return ctx;
}
