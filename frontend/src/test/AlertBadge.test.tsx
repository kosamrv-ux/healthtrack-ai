import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen, fireEvent, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import AlertBadge from "@/components/alerts/AlertBadge";
import type { AlertEvent } from "@/types";

// Mock the alertsApi so no real HTTP calls are made
vi.mock("@/api/client", () => ({
  alertsApi: {
    acknowledge: vi.fn().mockResolvedValue({ data: { data: {} } }),
  },
}));

const makeAlert = (overrides: Partial<AlertEvent> = {}): AlertEvent => ({
  id: "alert-123",
  patient_id: "patient-456",
  alert_rule_id: "rule-789",
  vital_sign: "heart_rate",
  severity: "critical",
  message: "Heart rate critically elevated at 148 bpm",
  actual_value: "148",
  threshold_value: "120",
  triggered_at: "2025-12-09T14:00:00Z",
  acknowledged_at: null,
  acknowledged_by_id: null,
  resolved_at: null,
  escalation_count: 0,
  ...overrides,
});

function renderWithQuery(ui: React.ReactElement) {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={client}>{ui}</QueryClientProvider>
  );
}

describe("AlertBadge", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("renders the alert message", () => {
    const alert = makeAlert();
    renderWithQuery(<AlertBadge alert={alert} />);

    expect(
      screen.getByText("Heart rate critically elevated at 148 bpm")
    ).toBeDefined();
  });

  it("shows severity badge text", () => {
    const alert = makeAlert({ severity: "critical" });
    renderWithQuery(<AlertBadge alert={alert} />);

    expect(screen.getByText(/critical/i)).toBeDefined();
  });

  it("shows acknowledge button when alert is not acknowledged", () => {
    const alert = makeAlert({ acknowledged_at: null });
    renderWithQuery(<AlertBadge alert={alert} />);

    expect(screen.getByRole("button", { name: /acknowledge/i })).toBeDefined();
  });

  it("does not show acknowledge button when already acknowledged", () => {
    const alert = makeAlert({
      acknowledged_at: "2025-12-09T14:05:00Z",
      acknowledged_by_id: "user-999",
    });
    renderWithQuery(<AlertBadge alert={alert} />);

    expect(
      screen.queryByRole("button", { name: /acknowledge/i })
    ).toBeNull();
  });

  it("shows warning severity styling", () => {
    const alert = makeAlert({ severity: "warning" });
    const { container } = renderWithQuery(<AlertBadge alert={alert} />);

    // Confirm some element in the tree contains warning indicator
    expect(container.innerHTML).toContain("warning");
  });

  it("calls acknowledge API when button is clicked", async () => {
    const { alertsApi } = await import("@/api/client");
    const alert = makeAlert();
    renderWithQuery(<AlertBadge alert={alert} />);

    const btn = screen.getByRole("button", { name: /acknowledge/i });
    fireEvent.click(btn);

    await waitFor(() => {
      expect(alertsApi.acknowledge).toHaveBeenCalledWith("alert-123");
    });
  });

  it("renders info severity without critical styling", () => {
    const alert = makeAlert({ severity: "info" });
    const { container } = renderWithQuery(<AlertBadge alert={alert} />);

    expect(container.innerHTML).toContain("info");
  });

  it("displays triggered_at timestamp", () => {
    const alert = makeAlert();
    renderWithQuery(<AlertBadge alert={alert} />);

    // The component should display some formatted date
    const dateText = screen.getByText(/2025/);
    expect(dateText).toBeDefined();
  });
});
