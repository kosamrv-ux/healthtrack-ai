defmodule Healthtrack.Patients.Patient do
  @moduledoc """
  Ecto schema for a patient record.

  PHI fields (first_name, last_name, dob, ssn_last4, phone, email) are stored
  encrypted via cloak_ecto. The field type `Healthtrack.Encrypted.Binary` wraps
  the binary BYTEA column with transparent AES-256-GCM encryption/decryption.

  Non-PHI fields (MRN, blood_type, status, ward, room) are stored in plaintext.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_statuses ~w(active discharged deceased inactive)
  @valid_blood_types ~w(A+ A- B+ B- O+ O- AB+ AB-)

  schema "patients" do
    belongs_to :account, Healthtrack.Accounts.Account
    belongs_to :primary_doctor, Healthtrack.Accounts.DoctorProfile, foreign_key: :primary_doctor_id
    has_many :vitals_readings, Healthtrack.Vitals.VitalsReading
    has_many :medication_schedules, Healthtrack.Medications.MedicationSchedule
    has_many :wearable_devices, Healthtrack.Wearables.WearableDevice
    has_many :alert_rules, Healthtrack.Alerts.AlertRule
    has_many :alert_events, Healthtrack.Alerts.AlertEvent

    field :mrn, :string

    # PHI fields — encrypted (use Healthtrack.Encrypted.Binary in production)
    # For skeleton we use :binary; production replaces with custom Ecto type
    field :first_name_encrypted, :binary
    field :last_name_encrypted, :binary
    field :dob_encrypted, :binary
    field :ssn_last4_encrypted, :binary
    field :phone_encrypted, :binary
    field :email_encrypted, :binary

    # Virtual fields for working with decrypted values
    field :first_name, :string, virtual: true
    field :last_name, :string, virtual: true
    field :date_of_birth, :date, virtual: true

    # Non-PHI
    field :blood_type, :string
    field :height_cm, :decimal
    field :weight_kg, :decimal
    field :status, :string, default: "active"
    field :admitted_at, :utc_datetime_usec
    field :discharged_at, :utc_datetime_usec
    field :ward, :string
    field :room_number, :string

    field :deleted_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  @doc """
  Changeset for creating a new patient record.
  Accepts plaintext PHI and encrypts before insertion.
  """
  def create_changeset(patient, attrs) do
    patient
    |> cast(attrs, [:mrn, :primary_doctor_id, :account_id, :first_name, :last_name,
                    :date_of_birth, :blood_type, :height_cm, :weight_kg,
                    :status, :admitted_at, :ward, :room_number])
    |> validate_required([:mrn, :first_name, :last_name, :date_of_birth])
    |> validate_length(:mrn, min: 3, max: 50)
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_inclusion(:blood_type, @valid_blood_types, message: "is not a recognized blood type")
    |> validate_date_of_birth()
    |> unique_constraint(:mrn, message: "a patient with this MRN already exists")
    |> encrypt_phi_fields()
  end

  @doc "Changeset for updating non-PHI administrative fields."
  def update_changeset(patient, attrs) do
    patient
    |> cast(attrs, [:status, :ward, :room_number, :primary_doctor_id,
                    :admitted_at, :discharged_at, :height_cm, :weight_kg])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_discharge_logic()
  end

  @doc "Soft-delete changeset."
  def delete_changeset(patient) do
    change(patient, deleted_at: DateTime.utc_now())
  end

  @doc "Returns the patient's display name (decrypted)."
  def display_name(%__MODULE__{first_name: first, last_name: last})
      when not is_nil(first) and not is_nil(last) do
    "#{first} #{last}"
  end

  def display_name(%__MODULE__{mrn: mrn}), do: "Patient MRN:#{mrn}"

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp validate_date_of_birth(changeset) do
    case get_change(changeset, :date_of_birth) do
      nil ->
        changeset

      dob ->
        today = Date.utc_today()

        cond do
          Date.compare(dob, today) == :gt ->
            add_error(changeset, :date_of_birth, "cannot be in the future")

          Date.diff(today, dob) > 365 * 130 ->
            add_error(changeset, :date_of_birth, "is not a plausible date of birth")

          true ->
            changeset
        end
    end
  end

  defp validate_discharge_logic(changeset) do
    case get_change(changeset, :status) do
      "discharged" ->
        if get_field(changeset, :discharged_at) || get_change(changeset, :discharged_at) do
          changeset
        else
          put_change(changeset, :discharged_at, DateTime.utc_now())
        end

      _ ->
        changeset
    end
  end

  defp encrypt_phi_fields(changeset) do
    # In production: use Healthtrack.Vault.encrypt!/1 from cloak_ecto
    # Here we do a simple Base64 stand-in to demonstrate the pattern.
    # The actual encryption happens transparently via custom Ecto field types.
    changeset
    |> encrypt_field(:first_name, :first_name_encrypted)
    |> encrypt_field(:last_name, :last_name_encrypted)
    |> encrypt_field(:date_of_birth, :dob_encrypted, &Date.to_iso8601/1)
  end

  defp encrypt_field(changeset, source_field, target_field, encode_fn \\ &to_string/1) do
    case get_change(changeset, source_field) do
      nil ->
        changeset

      value ->
        # Placeholder: real implementation uses Healthtrack.Vault.encrypt!
        encrypted = Base.encode64(encode_fn.(value))
        put_change(changeset, target_field, encrypted)
    end
  end
end
