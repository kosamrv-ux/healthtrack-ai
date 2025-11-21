import { useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { alertsApi } from "@/api/client";
import { AlertBadge } from "@/components/alerts/AlertBadge";
import type { AlertSeverity } from "@/types";
import { Bell, CheckCheck, RefreshCw, Filter } from "lucide-react";

type SeverityFilter = AlertSeverity | "all";

export function AlertQueuePage() {
  const queryClient = useQueryClient();
  const [severityFilter, setSeverityFilter] = useState<SeverityFilter>("all");
  const [showAcknowledged, setShowAcknowledged] = useState(false);

  const { data: alerts, isLoading, refetch } = useQuery({
    queryKey: ["alerts-all"],
    queryFn: () => alertsApi.listAll(),
    refetchInterval: 30_000,
  });

  const filtered = (alerts ?? []).filter((a) => {
    if (!showAcknowledged && a.acknowledged_at) return false;
    if (severityFilter !== "all" && a.severity !== severityFilter) return false;
    return true;
  });

  const unacknowledgedCount = (alerts ?? []).filter((a) => !a.acknowledged_at).length;

  const severities: { value: SeverityFilter; label: string; color: string }[] = [
    { value: "all", label: "All", color: "#6b7280" },
    { value: "critical", label: "Critical", color: "#7c3aed" },
    { value: "high", label: "High", color: "#ea580c" },
    { value: "medium", label: "Medium", color: "#d97706" },
    { value: "low", label: "Low", color: "#6b7280" },
  ];

  return (
    <div style={{ padding: "32px" }}>
      {/* Header */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          marginBottom: "24px",
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: "10px" }}>
          <Bell size={24} color={unacknowledgedCount > 0 ? "#ef4444" : "#2563eb"} />
          <div>
            <h1
              style={{ fontSize: "20px", fontWeight: "700", color: "#111827" }}
            >
              Alert Queue
            </h1>
            <p style={{ fontSize: "13px", color: "#6b7280", marginTop: "2px" }}>
              {unacknowledgedCount} unacknowledged alert
              {unacknowledgedCount !== 1 ? "s" : ""}
            </p>
          </div>
        </div>

        <button
          onClick={() => refetch()}
          style={{
            display: "flex",
            alignItems: "center",
            gap: "6px",
            padding: "8px 14px",
            border: "1px solid #e2e8f0",
            borderRadius: "6px",
            backgroundColor: "#fff",
            fontSize: "13px",
            color: "#374151",
            cursor: "pointer",
          }}
        >
          <RefreshCw size={14} />
          Refresh
        </button>
      </div>

      {/* Filters */}
      <div
        style={{
          display: "flex",
          gap: "8px",
          marginBottom: "20px",
          flexWrap: "wrap",
          alignItems: "center",
        }}
      >
        <span
          style={{
            display: "flex",
            alignItems: "center",
            gap: "4px",
            fontSize: "13px",
            color: "#6b7280",
          }}
        >
          <Filter size={14} />
          Severity:
        </span>

        {severities.map((s) => (
          <button
            key={s.value}
            onClick={() => setSeverityFilter(s.value)}
            style={{
              padding: "5px 12px",
              borderRadius: "6px",
              border: "1px solid",
              borderColor:
                severityFilter === s.value ? s.color : "#e2e8f0",
              backgroundColor:
                severityFilter === s.value ? `${s.color}15` : "#fff",
              color: severityFilter === s.value ? s.color : "#374151",
              fontSize: "13px",
              fontWeight: severityFilter === s.value ? "600" : "400",
              cursor: "pointer",
            }}
          >
            {s.label}
          </button>
        ))}

        <div style={{ marginLeft: "auto", display: "flex", alignItems: "center", gap: "8px" }}>
          <label
            style={{ display: "flex", alignItems: "center", gap: "6px", fontSize: "13px", color: "#374151", cursor: "pointer" }}
          >
            <input
              type="checkbox"
              checked={showAcknowledged}
              onChange={(e) => setShowAcknowledged(e.target.checked)}
            />
            Show acknowledged
          </label>
        </div>
      </div>

      {/* Alert list */}
      <div style={{ display: "flex", flexDirection: "column", gap: "10px" }}>
        {isLoading && (
          <div style={{ color: "#9ca3af", fontSize: "13px" }}>
            Loading alerts...
          </div>
        )}

        {!isLoading && filtered.length === 0 && (
          <div
            style={{
              padding: "40px",
              textAlign: "center",
              color: "#9ca3af",
              fontSize: "13px",
            }}
          >
            {showAcknowledged
              ? "No alerts match your filters."
              : "No unacknowledged alerts. All clear!"}
          </div>
        )}

        {filtered.map((alert) => (
          <AlertBadge key={alert.id} alert={alert} showAcknowledge />
        ))}
      </div>
    </div>
  );
}
