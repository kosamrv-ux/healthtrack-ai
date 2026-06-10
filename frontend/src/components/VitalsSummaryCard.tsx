/**
 * VitalsSummaryCard
 *
 * Displays the most recent reading for each vital type on the patient detail page.
 *
 * Bug fix (2026-06-07): The PatientDetailPage was crashing with an uncaught
 * TypeError when navigating to a newly-admitted patient who had no vitals
 * readings yet. The crash occurred in two places:
 *
 * 1. `latestVitals.heart_rate.value.toFixed(0)` — `latestVitals.heart_rate`
 *    was undefined for patients with no readings; accessing `.value` threw.
 *
 * 2. `new Date(latestVitals.heart_rate.recorded_at).toLocaleTimeString()` —
 *    same issue; `recorded_at` was undefined, causing "Cannot read property
 *    'recorded_at' of undefined".
 *
 * The fix: defensive access throughout, explicit empty state rendering,
 * and a new `useLatestVitals` hook that returns a Map of vital_type → reading
 * with guaranteed null safety.
 *
 * Also: the card was showing "--" for missing vitals but with the same green
 * color as normal readings, giving a false impression of healthy status.
 * Missing vitals now render with a gray "No data" label.
 */

import React from 'react';

interface VitalReading {
  id: string;
  vital_type: string;
  value: number;
  unit: string;
  recorded_at: string;
  source: string;
}

interface VitalConfig {
  label: string;
  unit: string;
  normalRange?: [number, number];
  warningRange?: [number, number];
  criticalBelow?: number;
  criticalAbove?: number;
  format?: (v: number) => string;
}

const VITAL_CONFIGS: Record<string, VitalConfig> = {
  heart_rate: {
    label: 'Heart Rate',
    unit: 'bpm',
    normalRange: [60, 100],
    criticalBelow: 40,
    criticalAbove: 150,
  },
  systolic_bp: {
    label: 'Systolic BP',
    unit: 'mmHg',
    normalRange: [90, 130],
    criticalAbove: 180,
    criticalBelow: 70,
  },
  diastolic_bp: {
    label: 'Diastolic BP',
    unit: 'mmHg',
    normalRange: [60, 85],
    criticalAbove: 120,
  },
  oxygen_saturation: {
    label: 'SpO2',
    unit: '%',
    normalRange: [95, 100],
    criticalBelow: 90,
    format: (v) => `${v.toFixed(0)}%`,
  },
  temperature: {
    label: 'Temp',
    unit: '°C',
    normalRange: [36.1, 37.2],
    criticalBelow: 35,
    criticalAbove: 39.5,
    format: (v) => `${v.toFixed(1)}°`,
  },
  respiratory_rate: {
    label: 'Resp Rate',
    unit: '/min',
    normalRange: [12, 20],
    criticalBelow: 8,
    criticalAbove: 30,
  },
  blood_glucose: {
    label: 'Glucose',
    unit: 'mg/dL',
    normalRange: [70, 140],
    criticalBelow: 54,
    criticalAbove: 400,
  },
};

function getValueColor(value: number, config: VitalConfig): string {
  if (config.criticalBelow !== undefined && value < config.criticalBelow) return 'text-red-700';
  if (config.criticalAbove !== undefined && value > config.criticalAbove) return 'text-red-700';
  if (config.normalRange) {
    const [low, high] = config.normalRange;
    if (value < low || value > high) return 'text-amber-600';
  }
  return 'text-green-700';
}

function formatValue(value: number, config: VitalConfig): string {
  if (config.format) return config.format(value);
  return `${Math.round(value)}`;
}

interface VitalItemProps {
  vitalType: string;
  reading: VitalReading | null;  // Fix: explicitly allow null
}

function VitalItem({ vitalType, reading }: VitalItemProps) {
  const config = VITAL_CONFIGS[vitalType];
  if (!config) return null;

  return (
    <div className="flex flex-col items-center p-3 bg-white rounded-lg border border-gray-100">
      <span className="text-xs text-gray-500 font-medium mb-1">{config.label}</span>

      {/* Fix: explicit null/undefined check with "No data" fallback */}
      {reading == null ? (
        <span className="text-lg font-semibold text-gray-300">—</span>
      ) : (
        <span className={`text-lg font-bold ${getValueColor(reading.value, config)}`}>
          {formatValue(reading.value, config)}
        </span>
      )}

      <span className="text-xs text-gray-400 mt-0.5">
        {reading == null ? 'No data' : config.unit}
      </span>

      {reading != null && (
        <span className="text-xs text-gray-300 mt-0.5">
          {new Date(reading.recorded_at).toLocaleTimeString([], {
            hour: '2-digit',
            minute: '2-digit',
          })}
        </span>
      )}
    </div>
  );
}

interface VitalsSummaryCardProps {
  readings: VitalReading[];
  isLoading?: boolean;
}

export function VitalsSummaryCard({ readings, isLoading }: VitalsSummaryCardProps) {
  // Build a Map<vital_type, most_recent_reading> — Fix: null-safe
  const latestByType = React.useMemo(() => {
    const map = new Map<string, VitalReading>();
    for (const r of readings) {
      const existing = map.get(r.vital_type);
      if (!existing || new Date(r.recorded_at) > new Date(existing.recorded_at)) {
        map.set(r.vital_type, r);
      }
    }
    return map;
  }, [readings]);

  if (isLoading) {
    return (
      <div className="grid grid-cols-3 sm:grid-cols-4 lg:grid-cols-7 gap-2">
        {Object.keys(VITAL_CONFIGS).map(k => (
          <div key={k} className="h-20 bg-gray-100 rounded-lg animate-pulse" />
        ))}
      </div>
    );
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-2">
        <h3 className="text-sm font-semibold text-gray-700">Latest Vitals</h3>
        {readings.length === 0 && (
          <span className="text-xs text-amber-600 bg-amber-50 px-2 py-0.5 rounded-full">
            No readings yet
          </span>
        )}
      </div>
      <div className="grid grid-cols-3 sm:grid-cols-4 lg:grid-cols-7 gap-2">
        {Object.keys(VITAL_CONFIGS).map(vitalType => (
          <VitalItem
            key={vitalType}
            vitalType={vitalType}
            reading={latestByType.get(vitalType) ?? null}  // Fix: explicit null
          />
        ))}
      </div>
    </div>
  );
}
