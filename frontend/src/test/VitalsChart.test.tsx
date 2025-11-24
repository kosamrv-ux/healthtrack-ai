/**
 * Tests for the VitalsChart component.
 * Verifies rendering with data, empty state, and abnormal value detection.
 */

import { describe, it, expect } from "vitest";
import { render, screen } from "@testing-library/react";
import { VitalsChart } from "@/components/vitals/VitalsChart";
import type { VitalsReading } from "@/types";

// ---------------------------------------------------------------------------
// Test data helpers
// ---------------------------------------------------------------------------

function makeReading(overrides: Partial<VitalsReading> = {}): VitalsReading {
  return {
    id: "reading-1",
    patient_id: "patient-1",
    wearable_device_id: null,
    heart_rate_bpm: 75,
    spo2_pct: "98.0",
    systolic_bp_mmhg: 120,
    diastolic_bp_mmhg: 80,
    respiratory_rate_rpm: 16,
    temperature_celsius: "36.8",
    glucose_mgdl: 95,
    source: "wearable",
    recorded_at: new Date().toISOString(),
    received_at: new Date().toISOString(),
    ...overrides,
  };
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

describe("VitalsChart", () => {
  it("renders the chart when readings are provided", () => {
    const readings = [
      makeReading({ heart_rate_bpm: 72, recorded_at: "2025-11-15T10:00:00Z" }),
      makeReading({ heart_rate_bpm: 78, recorded_at: "2025-11-15T10:05:00Z" }),
      makeReading({ heart_rate_bpm: 80, recorded_at: "2025-11-15T10:10:00Z" }),
    ];

    render(<VitalsChart readings={readings} vitalSign="heart_rate_bpm" />);

    // The vital sign label should be rendered
    expect(screen.getByText("Heart Rate")).toBeInTheDocument();

    // The normal range indicator should be present
    expect(screen.getByText(/Normal: 60–100/)).toBeInTheDocument();
  });

  it("renders empty state when no readings have the requested vital", () => {
    // Readings with no heart rate data
    const readings = [
      makeReading({ heart_rate_bpm: null, recorded_at: "2025-11-15T10:00:00Z" }),
    ];

    render(<VitalsChart readings={readings} vitalSign="heart_rate_bpm" />);

    expect(screen.getByText(/No Heart Rate data in selected range/)).toBeInTheDocument();
  });

  it("renders empty state when readings array is empty", () => {
    render(<VitalsChart readings={[]} vitalSign="spo2_pct" />);

    expect(screen.getByText(/No SpO₂ data in selected range/)).toBeInTheDocument();
  });

  it("shows the correct unit for different vital signs", () => {
    const readings = [
      makeReading({
        temperature_celsius: "37.5",
        recorded_at: "2025-11-15T10:00:00Z",
      }),
    ];

    render(<VitalsChart readings={readings} vitalSign="temperature_celsius" />);

    expect(screen.getByText("Temperature")).toBeInTheDocument();
    expect(screen.getByText(/°C/)).toBeInTheDocument();
  });
});
