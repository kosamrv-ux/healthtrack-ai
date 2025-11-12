defmodule Healthtrack.Repo.Migrations.CreateVitalsReadings do
  use Ecto.Migration

  def up do
    # Create the partitioned parent table
    execute """
    CREATE TABLE vitals_readings (
      id                  UUID NOT NULL DEFAULT gen_random_uuid(),
      patient_id          UUID NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
      wearable_device_id  UUID REFERENCES wearable_devices(id) ON DELETE SET NULL,
      heart_rate_bpm      SMALLINT CHECK (heart_rate_bpm BETWEEN 20 AND 300),
      spo2_pct            NUMERIC(4,1) CHECK (spo2_pct BETWEEN 50.0 AND 100.0),
      systolic_bp_mmhg    SMALLINT CHECK (systolic_bp_mmhg BETWEEN 40 AND 300),
      diastolic_bp_mmhg   SMALLINT CHECK (diastolic_bp_mmhg BETWEEN 20 AND 200),
      respiratory_rate_rpm SMALLINT CHECK (respiratory_rate_rpm BETWEEN 4 AND 60),
      temperature_celsius  NUMERIC(4,1) CHECK (temperature_celsius BETWEEN 30.0 AND 45.0),
      glucose_mgdl        SMALLINT CHECK (glucose_mgdl BETWEEN 20 AND 600),
      raw_payload         JSONB,
      source              VARCHAR(20) NOT NULL DEFAULT 'wearable'
                            CHECK (source IN ('wearable', 'manual', 'hl7_import', 'ehr_sync')),
      recorded_at         TIMESTAMPTZ NOT NULL,
      received_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      inserted_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      PRIMARY KEY (id, recorded_at)
    ) PARTITION BY RANGE (recorded_at)
    """

    # Create initial partitions (Nov 2025 through Jan 2026)
    execute """
    CREATE TABLE vitals_readings_2025_11 PARTITION OF vitals_readings
      FOR VALUES FROM ('2025-11-01') TO ('2025-12-01')
    """

    execute """
    CREATE TABLE vitals_readings_2025_12 PARTITION OF vitals_readings
      FOR VALUES FROM ('2025-12-01') TO ('2026-01-01')
    """

    execute """
    CREATE TABLE vitals_readings_2026_01 PARTITION OF vitals_readings
      FOR VALUES FROM ('2026-01-01') TO ('2026-02-01')
    """

    execute """
    CREATE TABLE vitals_readings_2026_02 PARTITION OF vitals_readings
      FOR VALUES FROM ('2026-02-01') TO ('2026-03-01')
    """

    execute """
    CREATE TABLE vitals_readings_2026_03 PARTITION OF vitals_readings
      FOR VALUES FROM ('2026-03-01') TO ('2026-04-01')
    """

    # Indexes on the parent table are automatically applied to all partitions
    execute "CREATE INDEX idx_vitals_patient_time ON vitals_readings(patient_id, recorded_at DESC)"
    execute "CREATE INDEX idx_vitals_device_time ON vitals_readings(wearable_device_id, recorded_at DESC) WHERE wearable_device_id IS NOT NULL"
    execute "CREATE INDEX idx_vitals_recorded_at ON vitals_readings(recorded_at DESC)"
  end

  def down do
    execute "DROP TABLE IF EXISTS vitals_readings CASCADE"
  end
end
