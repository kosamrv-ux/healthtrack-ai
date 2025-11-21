import { useState } from "react";
import { useParams, Link } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { subHours, formatISO } from "date-fns";
import { patientsApi, vitalsApi, alertsApi } from "@/api/client";
import { VitalsChart } from "@/components/vitals/VitalsChart";
import { AlertBadge } from "@/components/alerts/AlertBadge";
import type { VitalSignKey } from "@/types";
import { VITAL_SIGN_META } from "@/types";
import {
  ArrowLeft,
  Activity,
  Bell,
  Pill,
  Cpu,
  AlertCircle,
  Heart,
  Thermometer,
  Wind,
  Droplets,
} from "lucide-react";

// ---------------------------------------------------------------------------
// Time range selector
// ---------------------------------------------------------------------------

type TimeRange = "1h" | "6h" | "12h" | "24h";

const TIME_RANGES: { value: TimeRange; label: string; hours: number }[] = [
  { value: "1h", label: "1h", hours: 1 },
  { value: "6h", label: "6h", hours: 6 },
  { value: "12h", label: "12h", hours: 12 },
  { value: "24h", label: "24h", hours: 24 },
];

// ---------------------------------------------------------------------------
// Latest vital tile
// ---------------------------------------------------------------------------

function VitalTile({
  vitalKey,
  value,
}: {
  vitalKey: VitalSignKey;
  value: string | number | null | undefined;
}) {
  const meta = VITAL_SIGN_META[vitalKey];
  const numValue = value !== null && value !== undefined ? parseFloat(String(value)) : null;
  const isAbnormal =
    numValue !== null &&
    (numValue < meta.normalMin || numValue > meta.normalMax);

  const icons: Partial<Record<VitalSignKey, React.ReactNode>> = {
    heart_rate_bpm: <Heart size={16} />,
    temperature_celsius: <Thermometer size={16} />,
    respiratory_rate_rpm: <Wind size={16} />,
    glucose_mgdl: <Droplets size={16} />,
  };

  return (
    <div
      style={{
        backgroundColor: "#ffffff",
        border: `1px solid ${isAbnormal ? "#fecaca" : "#e2e8f0"}`,
        borderRadius: "8px",
        padding: "16px",
        display: "flex",
        flexDirection: "column",
        gap: "8px",
      }}
    >
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: "6px",
          color: "#6b7280",
          fontSize: "12px",
          fontWeight: "500",
        }}
      >
        {icons[vitalKey] && (
          <span style={{ color: meta.color }}>{icons[vitalKey]}</span>
        )}
        {meta.label}
      </div>
      <div>
        <span
          style={{
            fontSize: "24px",
            fontWeight: "700",
            color: isAbnormal ? "#ef4444" : "#111827",
          }}
        >
          {numValue !== null ? numValue.toFixed(vitalKey.includes("pct") || vitalKey.includes("celsius") ? 1 : 0) : "—"}
        </span>
        <span style={{ fontSize: "12px", color: "#9ca3af", marginLeft: "4px" }}>
          {meta.unit}
        </span>
      </div>
      {numValue !== null && (
        <div style={{ fontSize: "11px", color: isAbnormal ? "#ef4444" : "#22c55e" }}>
          {isAbnormal ? "Out of range" : "Normal"}
        </div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Main page
// ---------------------------------------------------------------------------

export function PatientDetailPage() {
  const { patientId } = useParams<{ patientId: string }>();
  const [timeRange, setTimeRange] = useState<TimeRange>("6h");
  const [activeTab, setActiveTab] = useState<"vitals" | "alerts" | "medications">(
    "vitals",
  );

  const now = new Date();
  const hours = TIME_RANGES.find((r) => r.value === timeRange)?.hours ?? 6;
  const from = formatISO(subHours(now, hours));
  const to = formatISO(now);

  // Patient data
  const { data: patient, isLoading: patientLoading } = useQuery({
    queryKey: ["patient", patientId],
    queryFn: () => patientsApi.get(patientId!),
    enabled: !!patientId,
  });

  // Latest vitals
  const { data: latestVitals } = useQuery({
    queryKey: ["vitals-latest", patientId],
    queryFn: () => vitalsApi.latest(patientId!),
    enabled: !!patientId,
    refetchInterval: 60_000, // Refresh every minute (WebSocket handles real-time push)
  });

  // Vitals history for chart
  const { data: vitalsData, isLoading: vitalsLoading } = useQuery({
    queryKey: ["vitals-history", patientId, timeRange],
    queryFn: () => vitalsApi.list(patientId!, { from, to }),
    enabled: !!patientId && activeTab === "vitals",
  });

  // Active alerts
  const { data: alertsData } = useQuery({
    queryKey: ["patient-alerts", patientId],
    queryFn: () => alertsApi.listForPatient(patientId!),
    enabled: !!patientId,
    refetchInterval: 30_000,
  });

  const vitals = latestVitals?.vitals;
  const readings = vitalsData?.data ?? [];
  const activeAlerts = alertsData ?? [];

  if (patientLoading) {
    return (
      <div style={{ padding: "32px", color: "#9ca3af" }}>Loading patient...</div>
    );
  }

  if (!patient) {
    return (
      <div style={{ padding: "32px" }}>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: "8px",
            color: "#ef4444",
          }}
        >
          <AlertCircle size={18} />
          Patient not found.
        </div>
      </div>
    );
  }

  return (
    <div style={{ padding: "32px", maxWidth: "1200px" }}>
      {/* Back link + header */}
      <div style={{ marginBottom: "24px" }}>
        <Link
          to="/patients"
          style={{
            display: "inline-flex",
            alignItems: "center",
            gap: "6px",
            fontSize: "13px",
            color: "#6b7280",
            marginBottom: "12px",
          }}
        >
          <ArrowLeft size={14} />
          Back to patients
        </Link>

        <div
          style={{
            display: "flex",
            alignItems: "flex-start",
            justifyContent: "space-between",
            gap: "16px",
          }}
        >
          <div>
            <h1 style={{ fontSize: "22px", fontWeight: "700", color: "#111827" }}>
              {patient.first_name} {patient.last_name}
            </h1>
            <div
              style={{
                display: "flex",
                gap: "16px",
                marginTop: "4px",
                fontSize: "13px",
                color: "#6b7280",
              }}
            >
              <span>MRN: {patient.mrn}</span>
              {patient.ward && <span>Ward: {patient.ward}</span>}
              {patient.room_number && (
                <span>Room: {patient.room_number}</span>
              )}
            </div>
          </div>

          {activeAlerts.length > 0 && (
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: "8px",
                backgroundColor: "#fef2f2",
                border: "1px solid #fecaca",
                color: "#dc2626",
                borderRadius: "8px",
                padding: "10px 16px",
                fontSize: "13px",
                fontWeight: "600",
              }}
            >
              <Bell size={16} />
              {activeAlerts.length} active alert{activeAlerts.length !== 1 ? "s" : ""}
            </div>
          )}
        </div>
      </div>

      {/* Latest vitals grid */}
      <div
        style={{
          display: "grid",
          gridTemplateColumns: "repeat(auto-fit, minmax(150px, 1fr))",
          gap: "12px",
          marginBottom: "28px",
        }}
      >
        {(
          [
            "heart_rate_bpm",
            "spo2_pct",
            "systolic_bp_mmhg",
            "respiratory_rate_rpm",
            "temperature_celsius",
            "glucose_mgdl",
          ] as VitalSignKey[]
        ).map((key) => (
          <VitalTile
            key={key}
            vitalKey={key}
            value={vitals ? vitals[key] : null}
          />
        ))}
      </div>

      {/* Tabs */}
      <div style={{ borderBottom: "1px solid #e2e8f0", marginBottom: "24px" }}>
        <div style={{ display: "flex", gap: "0" }}>
          {(
            [
              { key: "vitals", label: "Vitals History", icon: <Activity size={14} /> },
              { key: "alerts", label: `Alerts (${activeAlerts.length})`, icon: <Bell size={14} /> },
              { key: "medications", label: "Medications", icon: <Pill size={14} /> },
            ] as const
          ).map(({ key, label, icon }) => (
            <button
              key={key}
              onClick={() => setActiveTab(key)}
              style={{
                display: "flex",
                alignItems: "center",
                gap: "6px",
                padding: "10px 16px",
                fontSize: "13px",
                fontWeight: "500",
                color: activeTab === key ? "#2563eb" : "#6b7280",
                borderBottom: activeTab === key ? "2px solid #2563eb" : "2px solid transparent",
                background: "none",
                border: "none",
                borderBottom: activeTab === key ? "2px solid #2563eb" : "2px solid transparent",
                cursor: "pointer",
                marginBottom: "-1px",
              }}
            >
              {icon}
              {label}
            </button>
          ))}
        </div>
      </div>

      {/* Tab content */}
      {activeTab === "vitals" && (
        <div>
          {/* Time range selector */}
          <div
            style={{
              display: "flex",
              gap: "8px",
              marginBottom: "20px",
              alignItems: "center",
            }}
          >
            <span style={{ fontSize: "13px", color: "#6b7280", marginRight: "4px" }}>
              Show:
            </span>
            {TIME_RANGES.map((r) => (
              <button
                key={r.value}
                onClick={() => setTimeRange(r.value)}
                style={{
                  padding: "5px 12px",
                  borderRadius: "6px",
                  border: "1px solid",
                  borderColor: timeRange === r.value ? "#2563eb" : "#e2e8f0",
                  backgroundColor: timeRange === r.value ? "#eff6ff" : "#fff",
                  color: timeRange === r.value ? "#2563eb" : "#374151",
                  fontSize: "13px",
                  fontWeight: timeRange === r.value ? "600" : "400",
                  cursor: "pointer",
                }}
              >
                {r.label}
              </button>
            ))}
          </div>

          {vitalsLoading ? (
            <div style={{ color: "#9ca3af", fontSize: "13px" }}>
              Loading vitals...
            </div>
          ) : (
            <div style={{ display: "flex", flexDirection: "column", gap: "28px" }}>
              {(
                [
                  "heart_rate_bpm",
                  "spo2_pct",
                  "systolic_bp_mmhg",
                  "respiratory_rate_rpm",
                  "temperature_celsius",
                ] as VitalSignKey[]
              ).map((key) => (
                <VitalsChart key={key} readings={readings} vitalSign={key} />
              ))}
            </div>
          )}
        </div>
      )}

      {activeTab === "alerts" && (
        <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
          {activeAlerts.length === 0 ? (
            <div style={{ color: "#6b7280", fontSize: "13px", padding: "20px 0" }}>
              No active alerts for this patient.
            </div>
          ) : (
            activeAlerts.map((alert) => (
              <AlertBadge key={alert.id} alert={alert} showAcknowledge />
            ))
          )}
        </div>
      )}

      {activeTab === "medications" && (
        <div style={{ color: "#9ca3af", fontSize: "13px", padding: "20px 0" }}>
          Medication schedule management coming in the next sprint.
        </div>
      )}
    </div>
  );
}
