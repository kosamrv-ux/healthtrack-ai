/**
 * VitalTile — compact card showing latest value for a single vital sign.
 *
 * Color-codes the value based on normal / warning / critical thresholds
 * from VITAL_SIGN_META so that clinicians can spot abnormals at a glance.
 */

import React from "react";
import { VITAL_SIGN_META, type VitalSignKey } from "@/types";
import styles from "./VitalTile.module.css";

interface VitalTileProps {
  vitalSign: VitalSignKey;
  value: number | null | undefined;
  recordedAt?: string | null;
}

type Severity = "normal" | "warning" | "critical" | "unknown";

function getSeverity(vitalSign: VitalSignKey, value: number): Severity {
  const meta = VITAL_SIGN_META[vitalSign];
  if (!meta) return "unknown";

  if (
    value < (meta.criticalMin ?? -Infinity) ||
    value > (meta.criticalMax ?? Infinity)
  ) {
    return "critical";
  }

  if (
    value < (meta.normalMin ?? -Infinity) ||
    value > (meta.normalMax ?? Infinity)
  ) {
    return "warning";
  }

  return "normal";
}

function formatLabel(key: VitalSignKey): string {
  const labels: Record<VitalSignKey, string> = {
    heart_rate: "Heart Rate",
    systolic_bp: "Systolic BP",
    diastolic_bp: "Diastolic BP",
    spo2: "SpO₂",
    respiratory_rate: "Resp. Rate",
    temperature: "Temp.",
    blood_glucose: "Glucose",
  };
  return labels[key] ?? key;
}

export const VitalTile: React.FC<VitalTileProps> = ({
  vitalSign,
  value,
  recordedAt,
}) => {
  const meta = VITAL_SIGN_META[vitalSign];
  const severity: Severity =
    value != null ? getSeverity(vitalSign, value) : "unknown";

  const formattedTime = recordedAt
    ? new Date(recordedAt).toLocaleTimeString([], {
        hour: "2-digit",
        minute: "2-digit",
      })
    : null;

  return (
    <div
      className={[styles.tile, styles[`tile--${severity}`]].join(" ")}
      role="region"
      aria-label={`${formatLabel(vitalSign)} vital tile`}
    >
      <span className={styles.label}>{formatLabel(vitalSign)}</span>

      <div className={styles.valueRow}>
        {value != null ? (
          <>
            <span className={styles.value}>{value}</span>
            <span className={styles.unit}>{meta?.unit ?? ""}</span>
          </>
        ) : (
          <span className={styles.noData}>—</span>
        )}
      </div>

      {formattedTime && (
        <span className={styles.timestamp} aria-label="Last recorded time">
          {formattedTime}
        </span>
      )}

      {severity !== "unknown" && severity !== "normal" && (
        <span
          className={styles.badge}
          aria-label={`Severity: ${severity}`}
        >
          {severity}
        </span>
      )}
    </div>
  );
};

export default VitalTile;
