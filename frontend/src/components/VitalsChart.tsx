/**
 * VitalsChart
 *
 * Recharts-based line chart for vitals time series.
 *
 * Bug fix (2026-05-15): The previous implementation passed ISO-8601 UTC
 * timestamps directly to Recharts' XAxis, which rendered them in the browser's
 * local timezone without adjustment. A nurse in Chicago viewing readings
 * taken at 11:50 PM UTC would see them labeled "6:50 PM" (correct), but a
 * nurse in New York would see "7:50 PM" — confusing when the reading time
 * mattered for clinical context.
 *
 * The fix: all timestamps are now displayed in the PATIENT's timezone, which
 * is stored on the patient object and sent with the readings as `recorded_at_tz`.
 * When timezone is unavailable, we fall back to UTC and show "(UTC)" in the label.
 *
 * Second fix: the chart was not updating when the selected vital type changed
 * because the `data` prop was memoized with a stale dependency array that
 * omitted `vitalType`.
 */

import React, { useMemo } from 'react';
import {
  LineChart,
  Line,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  ReferenceLine,
} from 'recharts';

interface VitalReading {
  id: string;
  vital_type: string;
  value: number;
  unit: string;
  recorded_at: string;
  source: string;
}

interface VitalsChartProps {
  readings: VitalReading[];
  vitalType: string;
  patientTimezone?: string;
  thresholds?: {
    low?: number;
    high?: number;
    criticalLow?: number;
    criticalHigh?: number;
  };
}

const VITAL_COLORS: Record<string, string> = {
  heart_rate:         '#ef4444',
  systolic_bp:        '#3b82f6',
  diastolic_bp:       '#6366f1',
  oxygen_saturation:  '#10b981',
  temperature:        '#f59e0b',
  respiratory_rate:   '#8b5cf6',
  blood_glucose:      '#f97316',
};

const VITAL_LABELS: Record<string, string> = {
  heart_rate:         'Heart Rate',
  systolic_bp:        'Systolic BP',
  diastolic_bp:       'Diastolic BP',
  oxygen_saturation:  'SpO2',
  temperature:        'Temperature',
  respiratory_rate:   'Resp. Rate',
  blood_glucose:      'Blood Glucose',
};

export function VitalsChart({
  readings,
  vitalType,
  patientTimezone,
  thresholds,
}: VitalsChartProps) {
  const tz = patientTimezone || 'UTC';
  const tzLabel = patientTimezone ? '' : ' (UTC)';

  // Fix: include vitalType in deps so chart updates when type changes
  const chartData = useMemo(() => {
    return readings
      .filter(r => r.vital_type === vitalType)
      .map(r => ({
        time: new Date(r.recorded_at).getTime(),
        value: r.value,
        source: r.source,
        rawDate: r.recorded_at,
      }))
      .sort((a, b) => a.time - b.time);
  }, [readings, vitalType]);  // vitalType was missing before

  const formatXAxis = (timestamp: number) => {
    // Fix: display in patient's timezone using Intl.DateTimeFormat
    try {
      return new Intl.DateTimeFormat('en-US', {
        hour: '2-digit',
        minute: '2-digit',
        timeZone: tz,
        hour12: false,
      }).format(new Date(timestamp));
    } catch {
      // Fallback if timezone is invalid
      return new Date(timestamp).toISOString().substring(11, 16) + ' UTC';
    }
  };

  const formatTooltipLabel = (timestamp: number) => {
    try {
      return new Intl.DateTimeFormat('en-US', {
        month: 'short',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
        timeZone: tz,
        hour12: true,
      }).format(new Date(timestamp)) + tzLabel;
    } catch {
      return new Date(timestamp).toISOString() + ' UTC';
    }
  };

  const color = VITAL_COLORS[vitalType] || '#6b7280';
  const label = VITAL_LABELS[vitalType] || vitalType;

  if (chartData.length === 0) {
    return (
      <div className="h-48 flex items-center justify-center text-gray-400 text-sm">
        No {label} readings in this time window
      </div>
    );
  }

  const unit = readings.find(r => r.vital_type === vitalType)?.unit || '';

  return (
    <div className="w-full">
      <div className="flex items-center justify-between mb-2">
        <span className="text-sm font-medium text-gray-700">{label}</span>
        {patientTimezone && (
          <span className="text-xs text-gray-400">Times in {patientTimezone}</span>
        )}
      </div>
      <ResponsiveContainer width="100%" height={200}>
        <LineChart data={chartData} margin={{ top: 4, right: 16, left: 0, bottom: 0 }}>
          <CartesianGrid strokeDasharray="3 3" stroke="#f0f0f0" />
          <XAxis
            dataKey="time"
            type="number"
            domain={['dataMin', 'dataMax']}
            scale="time"
            tickFormatter={formatXAxis}
            tick={{ fontSize: 11, fill: '#6b7280' }}
          />
          <YAxis
            tick={{ fontSize: 11, fill: '#6b7280' }}
            tickFormatter={v => `${v}${unit}`}
            width={52}
          />
          <Tooltip
            labelFormatter={formatTooltipLabel}
            formatter={(value: number) => [`${value} ${unit}`, label]}
            contentStyle={{ fontSize: 12 }}
          />

          {/* Clinical threshold reference lines */}
          {thresholds?.high && (
            <ReferenceLine y={thresholds.high} stroke="#f59e0b" strokeDasharray="4 4" label={{ value: 'High', position: 'right', fontSize: 10 }} />
          )}
          {thresholds?.low && (
            <ReferenceLine y={thresholds.low} stroke="#f59e0b" strokeDasharray="4 4" label={{ value: 'Low', position: 'right', fontSize: 10 }} />
          )}
          {thresholds?.criticalHigh && (
            <ReferenceLine y={thresholds.criticalHigh} stroke="#ef4444" strokeDasharray="4 4" label={{ value: 'Critical', position: 'right', fontSize: 10 }} />
          )}
          {thresholds?.criticalLow && (
            <ReferenceLine y={thresholds.criticalLow} stroke="#ef4444" strokeDasharray="4 4" />
          )}

          <Line
            type="monotone"
            dataKey="value"
            stroke={color}
            strokeWidth={2}
            dot={{ r: 3, fill: color }}
            activeDot={{ r: 5 }}
          />
        </LineChart>
      </ResponsiveContainer>
    </div>
  );
}
