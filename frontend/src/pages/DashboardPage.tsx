import { useQuery } from "@tanstack/react-query";
import { Link } from "react-router-dom";
import { patientsApi, alertsApi } from "@/api/client";
import { useAuth } from "@/hooks/useAuth";
import {
  Users,
  Bell,
  Activity,
  AlertTriangle,
  CheckCircle,
  TrendingUp,
} from "lucide-react";
import { formatDistanceToNow, parseISO } from "date-fns";
import type { AlertSeverity } from "@/types";

// ---------------------------------------------------------------------------
// Stat card
// ---------------------------------------------------------------------------

function StatCard({
  icon,
  label,
  value,
  color,
  sublabel,
}: {
  icon: React.ReactNode;
  label: string;
  value: string | number;
  color: string;
  sublabel?: string;
}) {
  return (
    <div
      style={{
        backgroundColor: "#ffffff",
        border: "1px solid #e2e8f0",
        borderRadius: "10px",
        padding: "20px",
        display: "flex",
        gap: "14px",
        alignItems: "flex-start",
      }}
    >
      <div
        style={{
          width: "42px",
          height: "42px",
          borderRadius: "10px",
          backgroundColor: `${color}15`,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          flexShrink: 0,
          color,
        }}
      >
        {icon}
      </div>
      <div>
        <div style={{ fontSize: "26px", fontWeight: "700", color: "#111827" }}>
          {value}
        </div>
        <div style={{ fontSize: "13px", color: "#6b7280", marginTop: "2px" }}>
          {label}
        </div>
        {sublabel && (
          <div style={{ fontSize: "11px", color: "#9ca3af", marginTop: "2px" }}>
            {sublabel}
          </div>
        )}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Severity colors
// ---------------------------------------------------------------------------

const SEVERITY_COLOR: Record<AlertSeverity, string> = {
  low: "#6b7280",
  medium: "#d97706",
  high: "#ea580c",
  critical: "#7c3aed",
};

// ---------------------------------------------------------------------------
// Dashboard page
// ---------------------------------------------------------------------------

export function DashboardPage() {
  const { user } = useAuth();

  const { data: patientsData } = useQuery({
    queryKey: ["patients-summary"],
    queryFn: () => patientsApi.list({ status: "active", per_page: 5 }),
    refetchInterval: 2 * 60 * 1000, // 2 min
  });

  const { data: alertsData } = useQuery({
    queryKey: ["alerts-all"],
    queryFn: () => alertsApi.listAll(),
    refetchInterval: 30_000,
  });

  const activePatients = patientsData?.meta.total ?? 0;
  const unacknowledgedAlerts = alertsData?.filter((a) => !a.acknowledged_at) ?? [];
  const criticalAlerts = unacknowledgedAlerts.filter(
    (a) => a.severity === "critical",
  );

  return (
    <div style={{ padding: "32px" }}>
      {/* Greeting */}
      <div style={{ marginBottom: "28px" }}>
        <h1 style={{ fontSize: "22px", fontWeight: "700", color: "#111827" }}>
          Good morning
          {user?.role === "doctor" ? ", Doctor" : ""}
        </h1>
        <p style={{ fontSize: "14px", color: "#6b7280", marginTop: "4px" }}>
          Here's your patient monitoring overview.
        </p>
      </div>

      {/* Stats grid */}
      <div
        style={{
          display: "grid",
          gridTemplateColumns: "repeat(auto-fit, minmax(200px, 1fr))",
          gap: "16px",
          marginBottom: "32px",
        }}
      >
        <StatCard
          icon={<Users size={20} />}
          label="Active patients"
          value={activePatients}
          color="#2563eb"
        />
        <StatCard
          icon={<Bell size={20} />}
          label="Unacknowledged alerts"
          value={unacknowledgedAlerts.length}
          color={unacknowledgedAlerts.length > 0 ? "#ef4444" : "#22c55e"}
        />
        <StatCard
          icon={<AlertTriangle size={20} />}
          label="Critical alerts"
          value={criticalAlerts.length}
          color="#7c3aed"
          sublabel={criticalAlerts.length > 0 ? "Requires immediate attention" : "All clear"}
        />
        <StatCard
          icon={<Activity size={20} />}
          label="Vitals monitored"
          value="Real-time"
          color="#0ea5e9"
          sublabel="WebSocket connected"
        />
      </div>

      <div
        style={{
          display: "grid",
          gridTemplateColumns: "1fr 1fr",
          gap: "20px",
        }}
      >
        {/* Recent patients */}
        <div
          style={{
            backgroundColor: "#ffffff",
            border: "1px solid #e2e8f0",
            borderRadius: "10px",
            overflow: "hidden",
          }}
        >
          <div
            style={{
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              padding: "16px 20px",
              borderBottom: "1px solid #f1f5f9",
            }}
          >
            <h2
              style={{ fontSize: "14px", fontWeight: "600", color: "#111827" }}
            >
              Recent patients
            </h2>
            <Link
              to="/patients"
              style={{ fontSize: "12px", color: "#2563eb" }}
            >
              View all
            </Link>
          </div>

          {patientsData?.data.length === 0 ? (
            <div
              style={{
                padding: "24px 20px",
                fontSize: "13px",
                color: "#9ca3af",
              }}
            >
              No patients assigned.
            </div>
          ) : (
            patientsData?.data.map((patient) => (
              <Link
                key={patient.id}
                to={`/patients/${patient.id}`}
                style={{
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  padding: "12px 20px",
                  borderBottom: "1px solid #f8fafc",
                  textDecoration: "none",
                  color: "inherit",
                }}
              >
                <div>
                  <div
                    style={{
                      fontSize: "13px",
                      fontWeight: "500",
                      color: "#111827",
                    }}
                  >
                    {patient.first_name} {patient.last_name}
                  </div>
                  <div
                    style={{
                      fontSize: "11px",
                      color: "#9ca3af",
                      marginTop: "1px",
                    }}
                  >
                    {patient.ward} · Room {patient.room_number}
                  </div>
                </div>
                <span
                  style={{
                    fontSize: "11px",
                    padding: "2px 8px",
                    borderRadius: "12px",
                    backgroundColor: "#dcfce7",
                    color: "#166534",
                    fontWeight: "600",
                  }}
                >
                  ACTIVE
                </span>
              </Link>
            ))
          )}
        </div>

        {/* Alert queue */}
        <div
          style={{
            backgroundColor: "#ffffff",
            border: "1px solid #e2e8f0",
            borderRadius: "10px",
            overflow: "hidden",
          }}
        >
          <div
            style={{
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              padding: "16px 20px",
              borderBottom: "1px solid #f1f5f9",
            }}
          >
            <h2
              style={{ fontSize: "14px", fontWeight: "600", color: "#111827" }}
            >
              Active alerts
            </h2>
            <Link to="/alerts" style={{ fontSize: "12px", color: "#2563eb" }}>
              View all
            </Link>
          </div>

          {unacknowledgedAlerts.length === 0 ? (
            <div
              style={{
                padding: "24px 20px",
                display: "flex",
                alignItems: "center",
                gap: "8px",
                fontSize: "13px",
                color: "#22c55e",
              }}
            >
              <CheckCircle size={16} />
              No active alerts
            </div>
          ) : (
            unacknowledgedAlerts.slice(0, 5).map((alert) => (
              <div
                key={alert.id}
                style={{
                  padding: "12px 20px",
                  borderBottom: "1px solid #f8fafc",
                  display: "flex",
                  alignItems: "flex-start",
                  gap: "10px",
                }}
              >
                <div
                  style={{
                    width: "8px",
                    height: "8px",
                    borderRadius: "50%",
                    backgroundColor: SEVERITY_COLOR[alert.severity],
                    flexShrink: 0,
                    marginTop: "4px",
                  }}
                />
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div
                    style={{
                      fontSize: "13px",
                      color: "#111827",
                      overflow: "hidden",
                      textOverflow: "ellipsis",
                      whiteSpace: "nowrap",
                    }}
                  >
                    {alert.message}
                  </div>
                  <div
                    style={{
                      fontSize: "11px",
                      color: "#9ca3af",
                      marginTop: "2px",
                    }}
                  >
                    {formatDistanceToNow(parseISO(alert.triggered_at), {
                      addSuffix: true,
                    })}
                  </div>
                </div>
                <span
                  style={{
                    fontSize: "10px",
                    fontWeight: "700",
                    textTransform: "uppercase",
                    color: SEVERITY_COLOR[alert.severity],
                    flexShrink: 0,
                  }}
                >
                  {alert.severity}
                </span>
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
