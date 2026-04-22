defmodule Healthtrack.Webhooks.Webhook do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @events ~w(
    patient.created
    patient.updated
    vital.recorded
    vital.alert_triggered
    medication.adherence_missed
    medication.adherence_taken
    alert.created
    alert.resolved
    user.invited
    user.deactivated
  )

  schema "webhooks" do
    field :url, :string
    field :events, {:array, :string}, default: []
    field :active, :boolean, default: true
    field :description, :string
    field :headers, :map, default: %{}
    field :retry_count, :integer, default: 0
    field :last_success_at, :utc_datetime
    field :last_failure_at, :utc_datetime
    field :last_failure_reason, :string

    belongs_to :organization, Healthtrack.Organizations.Organization, foreign_key: :org_id

    timestamps(type: :utc_datetime)
  end

  def changeset(webhook, attrs) do
    webhook
    |> cast(attrs, [:url, :events, :active, :description, :headers, :org_id])
    |> validate_required([:url, :events, :org_id])
    |> validate_url(:url)
    |> validate_events(:events)
    |> validate_length(:description, max: 255)
    |> validate_headers(:headers)
  end

  def all_events, do: @events

  defp validate_url(changeset, field) do
    url = get_field(changeset, field)
    if url && URI.parse(url).scheme in ["http", "https"] do
      changeset
    else
      add_error(changeset, field, "must be a valid http or https URL")
    end
  end

  defp validate_events(changeset, field) do
    events = get_field(changeset, field) || []
    invalid = Enum.reject(events, &(&1 in @events))
    if invalid == [] do
      changeset
    else
      add_error(changeset, field, "contains unknown events: #{Enum.join(invalid, ", ")}")
    end
  end

  defp validate_headers(changeset, field) do
    headers = get_field(changeset, field) || %{}
    if map_size(headers) > 10 do
      add_error(changeset, field, "cannot have more than 10 custom headers")
    else
      changeset
    end
  end
end
