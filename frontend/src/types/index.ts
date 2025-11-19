// =============================================================================
// HealthTrack AI — Core TypeScript Types
// These mirror the API response shapes from RFC-002.
// =============================================================================

// ---------------------------------------------------------------------------
// Auth
// ---------------------------------------------------------------------------

export interface AuthTokens {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  token_type: "Bearer";
}

export interface CurrentUser {
  id: string;
  email: string;
  role: UserRole;
}

export type UserRole = "admin" | "doctor" | "nurse" | "patient";

// ---------------------------------------------------------------------------
// Patients
// ---------------------------------------------------------------------------

export interface Patient {
  id: string;
  mrn: string;
  status: PatientStatus;
  ward: string | null;
  room_number: string | null;
  blood_type: string | null;
  primary_doctor_id: string | null;
  admitted_at: string | null;
  discharged_at: string | null;
  inserted_at: string;
  updated_at: string;
  // Decrypted fields (returned by API after decryption)
  first_name?: string;
  last_name?: string;
}

export type PatientStatus = "active" | "discharged" | "deceased" | "inactive";

export interface PatientSummary {
  patient: Patient;
  latest_vitals: LatestVitals | null;
  active_alert_count: number;
  active_alerts: AlertEvent[];
}

// ---------------------------------------------------------------------------
// Vitals
// ---------------------------------------------------------------------------

export interface VitalsReading {
  id: string;
  patient_id: string;
  wearable_device_id: string | null;
  heart_rate_bpm: number | null;
  spo2_pct: string | null;  // Decimal returned as string from JSON
  systolic_bp_mmhg: number | null;
  diastolic_bp_mmhg: number | null;
  respiratory_rate_rpm: number | null;
  temperature_celsius: string | null;
  glucose_mgdl: number | null;
  source: VitalsSource;
  recorded_at: string;
  received_at: string | null;
}

export type VitalsSource = "wearable" | "manual" | "hl7_import" | "ehr_sync";

export type VitalSignKey =
  | "heart_rate_bpm"
  | "spo2_pct"
  | "systolic_bp_mmhg"
  | "diastolic_bp_mmhg"
  | "respiratory_rate_rpm"
  | "temperature_celsius"
  | "glucose_mgdl";

export interface LatestVitals {
  heart_rate_bpm?: number;
  spo2_pct?: string;
  systolic_bp_mmhg?: number;
  diastolic_bp_mmhg?: number;
  respiratory_rate_rpm?: number;
  temperature_celsius?: string;
  glucose_mgdl?: number;
}

export interface VitalSignMeta {
  key: VitalSignKey;
  label: string;
  unit: string;
  normalMin: number;
  normalMax: number;
  criticalMin?: number;
  criticalMax?: number;
  color: string;
}

export const VITAL_SIGN_META: Record<VitalSignKey, VitalSignMeta> = {
  heart_rate_bpm: {
    key: "heart_rate_bpm",
    label: "Heart Rate",
    unit: "bpm",
    normalMin: 60,
    normalMax: 100,
    criticalMin: 40,
    criticalMax: 150,
    color: "#ef4444",
  },
  spo2_pct: {
    key: "spo2_pct",
    label: "SpO₂",
    unit: "%",
    normalMin: 95,
    normalMax: 100,
    criticalMin: 88,
    color: "#3b82f6",
  },
  systolic_bp_mmhg: {
    key: "systolic_bp_mmhg",
    label: "Systolic BP",
    unit: "mmHg",
    normalMin: 90,
    normalMax: 140,
    criticalMin: 70,
    criticalMax: 180,
    color: "#8b5cf6",
  },
  diastolic_bp_mmhg: {
    key: "diastolic_bp_mmhg",
    label: "Diastolic BP",
    unit: "mmHg",
    normalMin: 60,
    normalMax: 90,
    criticalMin: 40,
    criticalMax: 120,
    color: "#a78bfa",
  },
  respiratory_rate_rpm: {
    key: "respiratory_rate_rpm",
    label: "Respiratory Rate",
    unit: "rpm",
    normalMin: 12,
    normalMax: 20,
    criticalMin: 8,
    criticalMax: 30,
    color: "#22c55e",
  },
  temperature_celsius: {
    key: "temperature_celsius",
    label: "Temperature",
    unit: "°C",
    normalMin: 36.1,
    normalMax: 37.2,
    criticalMax: 39.5,
    color: "#f97316",
  },
  glucose_mgdl: {
    key: "glucose_mgdl",
    label: "Blood Glucose",
    unit: "mg/dL",
    normalMin: 70,
    normalMax: 140,
    criticalMin: 50,
    criticalMax: 250,
    color: "#eab308",
  },
};

// ---------------------------------------------------------------------------
// Medications
// ---------------------------------------------------------------------------

export interface MedicationSchedule {
  id: string;
  patient_id: string;
  drug_name: string;
  drug_code: string | null;
  dosage_amount: string;
  dosage_unit: string;
  route: MedicationRoute;
  frequency: MedicationFrequency;
  scheduled_times: string[];
  start_date: string;
  end_date: string | null;
  reminder_enabled: boolean;
  status: MedicationStatus;
  notes: string | null;
}

export type MedicationRoute =
  | "oral"
  | "iv"
  | "im"
  | "sc"
  | "topical"
  | "inhaled"
  | "sublingual";

export type MedicationFrequency =
  | "once"
  | "daily"
  | "twice_daily"
  | "three_daily"
  | "four_daily"
  | "every_6h"
  | "every_8h"
  | "weekly"
  | "prn";

export type MedicationStatus = "active" | "paused" | "completed" | "discontinued";

// ---------------------------------------------------------------------------
// Alerts
// ---------------------------------------------------------------------------

export interface AlertEvent {
  id: string;
  patient_id: string;
  alert_rule_id: string;
  vital_sign: VitalSignKey;
  severity: AlertSeverity;
  message: string;
  actual_value: string;
  threshold_value: string;
  triggered_at: string;
  acknowledged_at: string | null;
  acknowledged_by_id: string | null;
  resolved_at: string | null;
  escalation_count: number;
}

export type AlertSeverity = "low" | "medium" | "high" | "critical";

export interface AlertRule {
  id: string;
  patient_id: string | null;
  vital_sign: VitalSignKey;
  condition: AlertCondition;
  threshold_value: string;
  consecutive_readings_required: number;
  severity: AlertSeverity;
  escalation_minutes: number;
  notify_doctor: boolean;
  notify_nurse: boolean;
  notify_patient: boolean;
  is_active: boolean;
}

export type AlertCondition = ">" | ">=" | "<" | "<=" | "=";

// ---------------------------------------------------------------------------
// Wearable Devices
// ---------------------------------------------------------------------------

export interface WearableDevice {
  id: string;
  patient_id: string;
  device_type: WearableDeviceType;
  model: string | null;
  firmware_version: string | null;
  is_active: boolean;
  last_synced_at: string | null;
  battery_level: number | null;
}

export type WearableDeviceType =
  | "apple_health"
  | "fitbit"
  | "withings"
  | "garmin"
  | "philips_monitor"
  | "zephyr_patch"
  | "custom";

// ---------------------------------------------------------------------------
// API response wrappers
// ---------------------------------------------------------------------------

export interface ApiResponse<T> {
  data: T;
}

export interface PaginatedResponse<T> {
  data: T[];
  meta: {
    total: number;
    page: number;
    per_page: number;
    total_pages: number;
  };
}

export interface ApiError {
  code: string;
  field?: string;
  message: string;
}

export interface ApiErrorResponse {
  errors: ApiError[];
}
