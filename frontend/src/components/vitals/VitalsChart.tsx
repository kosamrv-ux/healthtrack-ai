/**
 * VitalsChart — Recharts-powered time-series chart for a single vital sign.
 * Renders a responsive line chart with normal range reference lines and
 * color-coded data points for values outside the normal range.
 */

import {
  ResponsiveContainer,
  LineChart,
  Line,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ReferenceLine,
  Legend,
} from "recharts";
import { format, parseISO } from "date-fns";
import type { VitalsReading, VitalSignKey, VitalSignMeta } from "@/types";
import { VITAL_SIGN_META } from "@/types";

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

interface VitalsChartProps {
  readings: VitalsReading[];
  vitalSign: VitalSignKey;
  height?: number;
}

interface ChartDataPoint {
  timestamp: string;
  value: number | null;
  isAbnormal: boolean;
}

// ---------------------------------------------------------------------------
// Custom tooltip
// ---------------------------------------------------------------------------

function CustomTooltip({
  active,
  payload,
  label,
  meta,
}: {
  active?: boolean;
  payload?: Array<{ value: number; payload: ChartDataPoint }>;
  label?: string;
  meta: VitalSignMeta;
}) {
  if (!active || !payload?.length) return null;

  const value = payload[0]?.value;
  const point = payload[0]?.payload;

  return (
    <div
      style={{
        backgroundColor: "#ffffff",
        border: "1px solid #e2e8f0",
        borderRadius: "6px",
        padding: "10px 14px",
        boxShadow: "0 4px 6px -1px rgba(0,0,0,0.1)",
      }}
    >
      <div style={{ fontSize: "11px", color: "#6b7280", marginBottom: "4px" }}>
        {label}
      </div>
      <div
        style={{
          fontSize: "16px",
          fontWeight: "700",
          color: point?.isAbnormal ? "#ef4444" : "#111827",
        }}
      >
        {value} {meta.unit}
      </div>
      <div style={{ fontSize: "11px", color: "#9ca3af", marginTop: "2px" }}>
        Normal: {meta.normalMin}–{meta.normalMax} {meta.unit}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Main component
// ---------------------------------------------------------------------------

export function VitalsChart({ readings, vitalSign, height = 240 }: VitalsChartProps) {
  const meta = VITAL_SIGN_META[vitalSign];

  // Transform readings into chart data points
  const data: ChartDataPoint[] = readings
    .filter((r) => r[vitalSign] !== null && r[vitalSign] !== undefined)
    .map((r) => {
      const rawValue = r[vitalSign];
      const value =
        rawValue !== null && rawValue !== undefined
          ? parseFloat(String(rawValue))
          : null;

      const isAbnormal =
        value !== null &&
        (value < meta.normalMin ||
          value > meta.normalMax);

      return {
        timestamp: format(parseISO(r.recorded_at), "HH:mm"),
        value,
        isAbnormal,
      };
    })
    .reverse(); // chronological order

  if (data.length === 0) {
    return (
      <div
        style={{
          height,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          color: "#9ca3af",
          fontSize: "13px",
          backgroundColor: "#f8fafc",
          borderRadius: "6px",
        }}
      >
        No {meta.label} data in selected range
      </div>
    );
  }

  // Color individual dots based on value
  const dotRenderer = (props: {
    cx: number;
    cy: number;
    payload: ChartDataPoint;
  }) => {
    const { cx, cy, payload } = props;
    const fill = payload.isAbnormal ? "#ef4444" : meta.color;
    return <circle cx={cx} cy={cy} r={3} fill={fill} stroke="#fff" strokeWidth={1} />;
  };

  return (
    <div>
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          marginBottom: "8px",
        }}
      >
        <span style={{ fontSize: "13px", fontWeight: "600", color: "#374151" }}>
          {meta.label}
        </span>
        <span style={{ fontSize: "12px", color: "#9ca3af" }}>
          Normal: {meta.normalMin}–{meta.normalMax} {meta.unit}
        </span>
      </div>

      <ResponsiveContainer width="100%" height={height}>
        <LineChart data={data} margin={{ top: 4, right: 8, left: -16, bottom: 0 }}>
          <CartesianGrid strokeDasharray="3 3" stroke="#f1f5f9" />

          <XAxis
            dataKey="timestamp"
            tick={{ fontSize: 11, fill: "#9ca3af" }}
            tickLine={false}
            axisLine={false}
          />

          <YAxis
            tick={{ fontSize: 11, fill: "#9ca3af" }}
            tickLine={false}
            axisLine={false}
            domain={["auto", "auto"]}
          />

          <Tooltip
            content={(props) => (
              <CustomTooltip
                {...props}
                meta={meta}
              />
            )}
          />

          {/* Normal range reference lines */}
          <ReferenceLine
            y={meta.normalMax}
            stroke="#fbbf24"
            strokeDasharray="4 4"
            strokeWidth={1}
          />
          <ReferenceLine
            y={meta.normalMin}
            stroke="#fbbf24"
            strokeDasharray="4 4"
            strokeWidth={1}
          />

          <Line
            type="monotone"
            dataKey="value"
            stroke={meta.color}
            strokeWidth={2}
            dot={dotRenderer}
            activeDot={{ r: 5, fill: meta.color }}
            connectNulls={false}
          />
        </LineChart>
      </ResponsiveContainer>
    </div>
  );
}
