/**
 * HealthTrack AI — Typed API Client
 *
 * Wraps axios with:
 * - Automatic JWT injection from localStorage
 * - Token refresh on 401 (with retry queue to avoid parallel refresh storms)
 * - Typed request/response helpers
 * - Structured error extraction
 */

import axios, {
  AxiosInstance,
  AxiosRequestConfig,
  AxiosResponse,
  InternalAxiosRequestConfig,
} from "axios";
import type {
  AuthTokens,
  Patient,
  VitalsReading,
  AlertEvent,
  AlertRule,
  MedicationSchedule,
  WearableDevice,
  PaginatedResponse,
  ApiResponse,
  ApiErrorResponse,
  LatestVitals,
} from "@/types";

// ---------------------------------------------------------------------------
// Token storage helpers (production: use httpOnly cookies or secure storage)
// ---------------------------------------------------------------------------

const TOKEN_KEY = "ht_access_token";
const REFRESH_KEY = "ht_refresh_token";

export const tokenStorage = {
  getAccessToken: (): string | null => localStorage.getItem(TOKEN_KEY),
  getRefreshToken: (): string | null => localStorage.getItem(REFRESH_KEY),
  setTokens: (tokens: Pick<AuthTokens, "access_token" | "refresh_token">): void => {
    localStorage.setItem(TOKEN_KEY, tokens.access_token);
    localStorage.setItem(REFRESH_KEY, tokens.refresh_token);
  },
  clearTokens: (): void => {
    localStorage.removeItem(TOKEN_KEY);
    localStorage.removeItem(REFRESH_KEY);
  },
};

// ---------------------------------------------------------------------------
// Axios instance
// ---------------------------------------------------------------------------

const BASE_URL =
  import.meta.env.VITE_API_BASE_URL || "http://localhost:4000/api/v1";

const api: AxiosInstance = axios.create({
  baseURL: BASE_URL,
  timeout: 15_000,
  headers: {
    "Content-Type": "application/json",
    Accept: "application/json",
  },
});

// ---------------------------------------------------------------------------
// Request interceptor — inject access token
// ---------------------------------------------------------------------------

api.interceptors.request.use(
  (config: InternalAxiosRequestConfig) => {
    const token = tokenStorage.getAccessToken();
    if (token) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  },
  (error) => Promise.reject(error),
);

// ---------------------------------------------------------------------------
// Response interceptor — handle 401 with token refresh
// ---------------------------------------------------------------------------

let isRefreshing = false;
let failedQueue: Array<{
  resolve: (token: string) => void;
  reject: (error: unknown) => void;
}> = [];

function processQueue(error: unknown, token: string | null = null) {
  failedQueue.forEach(({ resolve, reject }) => {
    if (error) {
      reject(error);
    } else if (token) {
      resolve(token);
    }
  });
  failedQueue = [];
}

api.interceptors.response.use(
  (response: AxiosResponse) => response,
  async (error) => {
    const originalRequest = error.config as InternalAxiosRequestConfig & {
      _retry?: boolean;
    };

    // Only attempt refresh on 401 responses (not for the login/refresh endpoints themselves)
    if (
      error.response?.status === 401 &&
      !originalRequest._retry &&
      !originalRequest.url?.includes("/auth/")
    ) {
      if (isRefreshing) {
        // Queue the request until the refresh completes
        return new Promise((resolve, reject) => {
          failedQueue.push({ resolve, reject });
        }).then((token) => {
          originalRequest.headers.Authorization = `Bearer ${token}`;
          return api(originalRequest);
        });
      }

      originalRequest._retry = true;
      isRefreshing = true;

      const refreshToken = tokenStorage.getRefreshToken();

      if (!refreshToken) {
        tokenStorage.clearTokens();
        window.location.href = "/login";
        return Promise.reject(error);
      }

      try {
        const response = await axios.post<ApiResponse<AuthTokens>>(
          `${BASE_URL}/auth/refresh`,
          null,
          { headers: { Authorization: `Bearer ${refreshToken}` } },
        );

        const tokens = response.data.data;
        tokenStorage.setTokens(tokens);
        processQueue(null, tokens.access_token);

        originalRequest.headers.Authorization = `Bearer ${tokens.access_token}`;
        return api(originalRequest);
      } catch (refreshError) {
        processQueue(refreshError, null);
        tokenStorage.clearTokens();
        window.location.href = "/login";
        return Promise.reject(refreshError);
      } finally {
        isRefreshing = false;
      }
    }

    return Promise.reject(error);
  },
);

// ---------------------------------------------------------------------------
// Error extraction helper
// ---------------------------------------------------------------------------

export function extractApiErrors(error: unknown): string {
  if (axios.isAxiosError(error) && error.response?.data) {
    const data = error.response.data as ApiErrorResponse;
    if (data.errors?.length > 0) {
      return data.errors.map((e) => e.message).join("; ");
    }
  }
  return "An unexpected error occurred. Please try again.";
}

// ---------------------------------------------------------------------------
// Auth endpoints
// ---------------------------------------------------------------------------

export const authApi = {
  login: async (
    email: string,
    password: string,
    totpCode?: string,
  ): Promise<AuthTokens> => {
    const response = await api.post<ApiResponse<AuthTokens>>("/auth/login", {
      email,
      password,
      totp_code: totpCode,
    });
    return response.data.data;
  },

  logout: async (): Promise<void> => {
    const refreshToken = tokenStorage.getRefreshToken();
    await api.delete("/auth/session", { data: { refresh_token: refreshToken } });
    tokenStorage.clearTokens();
  },
};

// ---------------------------------------------------------------------------
// Patient endpoints
// ---------------------------------------------------------------------------

export const patientsApi = {
  list: async (params?: {
    ward?: string;
    status?: string;
    search?: string;
    page?: number;
    per_page?: number;
  }): Promise<PaginatedResponse<Patient>> => {
    const response = await api.get<PaginatedResponse<Patient>>("/patients", {
      params,
    });
    return response.data;
  },

  get: async (id: string): Promise<Patient> => {
    const response = await api.get<ApiResponse<Patient>>(`/patients/${id}`);
    return response.data.data;
  },

  create: async (
    data: Partial<Patient> & { first_name: string; last_name: string; mrn: string; date_of_birth: string },
  ): Promise<Patient> => {
    const response = await api.post<ApiResponse<Patient>>("/patients", {
      patient: data,
    });
    return response.data.data;
  },

  update: async (id: string, data: Partial<Patient>): Promise<Patient> => {
    const response = await api.patch<ApiResponse<Patient>>(`/patients/${id}`, {
      patient: data,
    });
    return response.data.data;
  },

  delete: async (id: string): Promise<void> => {
    await api.delete(`/patients/${id}`);
  },
};

// ---------------------------------------------------------------------------
// Vitals endpoints
// ---------------------------------------------------------------------------

export const vitalsApi = {
  list: async (
    patientId: string,
    params: {
      from: string;
      to: string;
      vital_signs?: string;
      resolution?: string;
    },
  ): Promise<{ data: VitalsReading[]; meta: { count: number } }> => {
    const response = await api.get(`/patients/${patientId}/vitals`, { params });
    return response.data;
  },

  latest: async (
    patientId: string,
  ): Promise<{ patient_id: string; vitals: LatestVitals }> => {
    const response = await api.get<ApiResponse<{ patient_id: string; vitals: LatestVitals }>>(
      `/patients/${patientId}/vitals/latest`,
    );
    return response.data.data;
  },

  createManual: async (
    patientId: string,
    data: Partial<VitalsReading>,
  ): Promise<VitalsReading> => {
    const response = await api.post<ApiResponse<VitalsReading>>(
      `/patients/${patientId}/vitals`,
      { vitals: data },
    );
    return response.data.data;
  },
};

// ---------------------------------------------------------------------------
// Alerts endpoints
// ---------------------------------------------------------------------------

export const alertsApi = {
  listForPatient: async (patientId: string): Promise<AlertEvent[]> => {
    const response = await api.get<ApiResponse<AlertEvent[]>>(
      `/patients/${patientId}/alerts`,
    );
    return response.data.data;
  },

  listAll: async (): Promise<AlertEvent[]> => {
    const response = await api.get<ApiResponse<AlertEvent[]>>("/alerts");
    return response.data.data;
  },

  acknowledge: async (alertId: string): Promise<AlertEvent> => {
    const response = await api.post<ApiResponse<AlertEvent>>(
      `/alerts/${alertId}/acknowledge`,
    );
    return response.data.data;
  },

  createRule: async (data: Partial<AlertRule>): Promise<AlertRule> => {
    const response = await api.post<ApiResponse<AlertRule>>("/alert-rules", {
      alert_rule: data,
    });
    return response.data.data;
  },
};

// ---------------------------------------------------------------------------
// Medications endpoints
// ---------------------------------------------------------------------------

export const medicationsApi = {
  list: async (patientId: string): Promise<MedicationSchedule[]> => {
    const response = await api.get<ApiResponse<MedicationSchedule[]>>(
      `/patients/${patientId}/medications`,
    );
    return response.data.data;
  },

  create: async (
    patientId: string,
    data: Partial<MedicationSchedule>,
  ): Promise<MedicationSchedule> => {
    const response = await api.post<ApiResponse<MedicationSchedule>>(
      `/patients/${patientId}/medications`,
      { medication: data },
    );
    return response.data.data;
  },
};

// ---------------------------------------------------------------------------
// Wearable devices endpoints
// ---------------------------------------------------------------------------

export const devicesApi = {
  list: async (patientId: string): Promise<WearableDevice[]> => {
    const response = await api.get<ApiResponse<WearableDevice[]>>(
      `/patients/${patientId}/devices`,
    );
    return response.data.data;
  },
};

// ---------------------------------------------------------------------------
// AI endpoints
// ---------------------------------------------------------------------------

export const aiApi = {
  getTriage: async (
    patientId: string,
  ): Promise<{ summary: string; model_version: string; generated_at: string }> => {
    const response = await api.get(`/ai/triage/${patientId}`);
    return response.data.data;
  },
};

export default api;
