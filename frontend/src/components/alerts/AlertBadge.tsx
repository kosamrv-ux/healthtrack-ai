/**
 * AlertBadge — displays a single alert event with severity styling
 * and an optional acknowledge button.
 */

import { useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { alertsApi } from "@/api/client";
import type { AlertEvent, AlertSeverity } from "@/types";
import { VITAL_SIGN_META } from "@/types";
import { formatDistanceToNow, parseISO } from "date-fns";
import { AlertTriangle, CheckCircle, Clock } from "lucide-react";

// ---------------------------------------------------------------------------
// Severity styling
// ---------------------------------------------------------------------------

const SEVERITY_STYLES: Record<
  AlertSeverity,
  { bg: string; border: string; iconColor: string; badge: string; badgeText: string }
> = {
  low: {
    bg: "#f9fafb",
    border: "#e5e7eb",
    iconColor: "#6b7280",
    badge: "#f3f4f6",
    badgeText: "#374151",
  },
  medium: {
    bg: "#fffbeb",
    border: "#fde68a",
    iconColor: "#d97706",
    badge: "#fef3c7",
    badgeText: "#92400e",
  },
  high: {
    bg: "#fff7ed",
    border: "#fed7aa",
    iconColor: "#ea580c",
    badge: "#ffedd5",
    badgeText: "#9a3412",
  },
  critical: {
    bg: "#fdf4ff",
    border: "#e9d5ff",
    iconColor: "#7c3aed",
    badge: "#f3e8ff",
    badgeText: "#5b21b6",
  },
};

// ---------------------------------------------------------------------------
// Component
// ---------------------------------------------------------------------------

interface AlertBadgeProps {
  alert: AlertEvent;
  showAcknowledge?: boolean;
}

export function AlertBadge({ alert, showAcknowledge = false }: AlertBadgeProps) {
  const queryClient = useQueryClient();
  const s = SEVERITY_STYLES[alert.severity];
  const vitalMeta = VITAL_SIGN_META[alert.vital_sign];

  const isAcknowledged = !!alert.acknowledged_at;

  const acknowledgeMutation = useMutation({
    mutationFn: () => alertsApi.acknowledge(alert.id),
    onSuccess: () => {
      // Invalidate all alert-related queries to refresh the UI
      queryClient.invalidateQueries({ queryKey: ["patient-alerts"] });
      queryClient.invalidateQueries({ queryKey: ["alerts"] });
    },
  });

  return (
    <div
      style={{
        backgroundColor: isAcknowledged ? "#f9fafb" : s.bg,
        border: `1px solid ${isAcknowledged ? "#e5e7eb" : s.border}`,
        borderRadius: "8px",
        padding: "14px 16px",
        opacity: isAcknowledged ? 0.7 : 1,
      }}
    >
      <div
        style={{
          display: "flex",
          alignItems: "flex-start",
          justifyContent: "space-between",
          gap: "12px",
        }}
      >
        <div style={{ display: "flex", alignItems: "flex-start", gap: "12px", flex: 1 }}>
          {/* Severity icon */}
          <AlertTriangle
            size={18}
            style={{ color: isAcknowledged ? "#9ca3af" : s.iconColor, flexShrink: 0, marginTop: "1px" }}
          />

          {/* Alert content */}
          <div style={{ flex: 1 }}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: "8px",
                marginBottom: "4px",
                flexWrap: "wrap",
              }}
            >
              {/* Severity badge */}
              <span
                style={{
                  padding: "2px 8px",
                  borderRadius: "12px",
                  fontSize: "10px",
                  fontWeight: "700",
                  textTransform: "uppercase" as const,
                  letterSpacing: "0.05em",
                  backgroundColor: isAcknowledged ? "#f3f4f6" : s.badge,
                  color: isAcknowledged ? "#9ca3af" : s.badgeText,
                }}
              >
                {alert.severity}
              </span>

              {/* Vital sign */}
              <span
                style={{
                  fontSize: "13px",
                  fontWeight: "600",
                  color: isAcknowledged ? "#6b7280" : "#111827",
                }}
              >
                {vitalMeta.label}
              </span>
            </div>

            {/* Alert message */}
            <div
              style={{
                fontSize: "13px",
                color: isAcknowledged ? "#9ca3af" : "#374151",
                lineHeight: "1.4",
              }}
            >
              {alert.message}
            </div>

            {/* Metadata */}
            <div
              style={{
                display: "flex",
                gap: "16px",
                marginTop: "8px",
                fontSize: "11px",
                color: "#9ca3af",
                flexWrap: "wrap" as const,
              }}
            >
              <span style={{ display: "flex", alignItems: "center", gap: "4px" }}>
                <Clock size={11} />
                {formatDistanceToNow(parseISO(alert.triggered_at), { addSuffix: true })}
              </span>

              {isAcknowledged && alert.acknowledged_at && (
                <span
                  style={{
                    display: "flex",
                    alignItems: "center",
                    gap: "4px",
                    color: "#22c55e",
                  }}
                >
                  <CheckCircle size={11} />
                  Acknowledged{" "}
                  {formatDistanceToNow(parseISO(alert.acknowledged_at), {
                    addSuffix: true,
                  })}
                </span>
              )}

              {alert.escalation_count > 0 && (
                <span>Escalated {alert.escalation_count}×</span>
              )}
            </div>
          </div>
        </div>

        {/* Acknowledge button */}
        {showAcknowledge && !isAcknowledged && (
          <button
            onClick={() => acknowledgeMutation.mutate()}
            disabled={acknowledgeMutation.isPending}
            style={{
              padding: "6px 12px",
              borderRadius: "6px",
              border: "1px solid #d1d5db",
              backgroundColor: "#ffffff",
              fontSize: "12px",
              fontWeight: "500",
              color: "#374151",
              cursor: acknowledgeMutation.isPending ? "not-allowed" : "pointer",
              flexShrink: 0,
              opacity: acknowledgeMutation.isPending ? 0.6 : 1,
              whiteSpace: "nowrap" as const,
            }}
          >
            {acknowledgeMutation.isPending ? "Acknowledging..." : "Acknowledge"}
          </button>
        )}
      </div>
    </div>
  );
}
