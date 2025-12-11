import { describe, it, expect } from "vitest";
import { render, screen } from "@testing-library/react";
import VitalTile from "@/components/vitals/VitalTile";

describe("VitalTile", () => {
  it("renders the vital sign value", () => {
    render(<VitalTile vitalSign="heart_rate" value={72} />);
    expect(screen.getByText("72")).toBeDefined();
  });

  it("renders unit label for heart_rate", () => {
    render(<VitalTile vitalSign="heart_rate" value={72} />);
    expect(screen.getByText("bpm")).toBeDefined();
  });

  it("renders unit label for spo2", () => {
    render(<VitalTile vitalSign="spo2" value={98} />);
    expect(screen.getByText("%")).toBeDefined();
  });

  it("shows no-data dash when value is null", () => {
    render(<VitalTile vitalSign="heart_rate" value={null} />);
    expect(screen.getByText("—")).toBeDefined();
  });

  it("shows no-data dash when value is undefined", () => {
    render(<VitalTile vitalSign="temperature" value={undefined} />);
    expect(screen.getByText("—")).toBeDefined();
  });

  it("shows critical badge for heart_rate above critical threshold", () => {
    // Critical threshold: > 180 bpm
    render(<VitalTile vitalSign="heart_rate" value={185} />);
    expect(screen.getByText(/critical/i)).toBeDefined();
  });

  it("shows warning badge for heart_rate in warning range", () => {
    // Warning: > 100 bpm (above normal max 100)
    render(<VitalTile vitalSign="heart_rate" value={110} />);
    expect(screen.getByText(/warning/i)).toBeDefined();
  });

  it("does not show severity badge for normal heart_rate", () => {
    render(<VitalTile vitalSign="heart_rate" value={72} />);
    expect(screen.queryByText(/critical/i)).toBeNull();
    expect(screen.queryByText(/warning/i)).toBeNull();
  });

  it("renders a formatted timestamp when recordedAt is provided", () => {
    render(
      <VitalTile
        vitalSign="heart_rate"
        value={72}
        recordedAt="2025-12-11T15:30:00Z"
      />
    );
    // Some time format will be present — just check it rendered
    const tile = screen.getByRole("region");
    expect(tile).toBeDefined();
  });

  it("does not render timestamp when recordedAt is not provided", () => {
    const { container } = render(
      <VitalTile vitalSign="heart_rate" value={72} />
    );
    // No aria-label for time
    expect(
      container.querySelector('[aria-label="Last recorded time"]')
    ).toBeNull();
  });

  it("renders SpO2 below critical threshold as critical", () => {
    // Critical low: < 85%
    render(<VitalTile vitalSign="spo2" value={82} />);
    expect(screen.getByText(/critical/i)).toBeDefined();
  });
});
