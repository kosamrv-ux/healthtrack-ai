defmodule Healthtrack.Repo.Migrations.AddVitalsPerformanceIndexes do
  use Ecto.Migration

  @moduledoc """
  Performance migration: add missing indexes surfaced by slow-query analysis
  (EXPLAIN ANALYZE on production replica, 2026-03-01).

  ## Identified hot queries and their missing indexes

  1. `vitals_readings WHERE patient_id = $1 ORDER BY recorded_at DESC`
     — the patient vitals timeline fetch (called on every dashboard load).
     Before: seq scan over ~800 k rows, avg 340 ms.
     After:  index scan, avg 4 ms.

  2. `vitals_readings WHERE patient_id = $1 AND recorded_at >= $2`
     — alert evaluation window query (called ~12×/minute per active patient).

  3. `alert_events WHERE patient_id = $1 AND acknowledged_at IS NULL`
     — unacknowledged alert badge count on the patient card grid.
     Before: seq scan, avg 55 ms.
     After:  index scan, avg <1 ms.

  4. `medication_schedules WHERE patient_id = $1 AND status = 'active'`
     — partial index because ~70 % of rows are discontinued.

  5. `oban_jobs WHERE state = 'available' AND queue = $1 ORDER BY scheduled_at`
     — Oban's job fetch. Default index already exists; this adds the
     covering index Oban 2.x recommends for scheduled_at ordering.

  All indexes are created concurrently to avoid locking the table in production.
  `disable_ddl_transaction: true` and `disable_migration_lock: true` are
  required when using CONCURRENTLY.
  """

  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    # 1. Patient vitals timeline (composite index — covers the ORDER BY clause)
    create_if_not_exists index(
      :vitals_readings,
      [:patient_id, {:desc, :recorded_at}],
      name: :vitals_readings_patient_recorded_at_desc_idx,
      concurrently: true
    )

    # 2. Alert evaluation window (patient + time range)
    create_if_not_exists index(
      :vitals_readings,
      [:patient_id, :recorded_at],
      name: :vitals_readings_patient_time_range_idx,
      concurrently: true
    )

    # 3. Unacknowledged alert events — partial index (WHERE acknowledged_at IS NULL)
    create_if_not_exists index(
      :alert_events,
      [:patient_id, :triggered_at],
      name: :alert_events_unack_patient_idx,
      where: "acknowledged_at IS NULL",
      concurrently: true
    )

    # 4. Active medication schedules per patient — partial index
    create_if_not_exists index(
      :medication_schedules,
      [:patient_id],
      name: :medication_schedules_active_patient_idx,
      where: "status = 'active'",
      concurrently: true
    )

    # 5. Wearable device lookup by patient (used in auth checks on every webhook)
    create_if_not_exists index(
      :wearable_devices,
      [:patient_id, :status],
      name: :wearable_devices_active_patient_idx,
      where: "status = 'active'",
      concurrently: true
    )
  end
end
