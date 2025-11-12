defmodule Healthtrack.Accounts.DoctorProfile do
  @moduledoc "Doctor-specific profile data linked to an Account."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "doctor_profiles" do
    belongs_to :account, Healthtrack.Accounts.Account
    has_many :patients, Healthtrack.Patients.Patient, foreign_key: :primary_doctor_id
    has_many :alert_rules, Healthtrack.Alerts.AlertRule, foreign_key: :created_by_id

    field :npi_number, :string
    field :first_name, :string
    field :last_name, :string
    field :specialty, :string
    field :license_number, :string
    field :license_state, :string
    field :department, :string
    field :phone_direct, :string
    field :on_call, :boolean, default: false

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(profile, attrs) do
    profile
    |> cast(attrs, [:account_id, :npi_number, :first_name, :last_name, :specialty,
                    :license_number, :license_state, :department, :phone_direct, :on_call])
    |> validate_required([:account_id, :npi_number, :first_name, :last_name])
    |> validate_length(:npi_number, is: 10, message: "NPI must be exactly 10 digits")
    |> validate_format(:npi_number, ~r/^\d{10}$/, message: "NPI must contain only digits")
    |> validate_length(:license_state, is: 2)
    |> unique_constraint(:account_id)
    |> unique_constraint(:npi_number, message: "this NPI number is already registered")
  end

  @doc "Returns the doctor's full name."
  def full_name(%__MODULE__{first_name: first, last_name: last}), do: "#{first} #{last}"
end
