defmodule Healthtrack.Organizations do
  @moduledoc """
  Context for multi-tenant organization management.

  Every resource in HealthTrack AI is scoped to an organization.
  This context handles org creation, membership, plan enforcement,
  and tenant-scoped query helpers.
  """

  import Ecto.Query
  alias Healthtrack.Repo
  alias Healthtrack.Organizations.Organization

  # ---------------------------------------------------------------------------
  # CRUD
  # ---------------------------------------------------------------------------

  def get_organization!(id), do: Repo.get!(Organization, id)

  def get_organization_by_slug!(slug), do: Repo.get_by!(Organization, slug: slug, active: true)

  def list_organizations(opts \\ []) do
    Organization
    |> maybe_filter_active(opts[:active])
    |> maybe_filter_plan(opts[:plan])
    |> order_by(asc: :name)
    |> Repo.all()
  end

  def create_organization(attrs) do
    %Organization{}
    |> Organization.changeset(attrs)
    |> Repo.insert()
  end

  def update_organization(%Organization{} = org, attrs) do
    org
    |> Organization.changeset(attrs)
    |> Repo.update()
  end

  def deactivate_organization(%Organization{} = org) do
    org
    |> Ecto.Changeset.change(active: false)
    |> Repo.update()
  end

  # ---------------------------------------------------------------------------
  # Tenant scoping helpers
  # ---------------------------------------------------------------------------

  @doc """
  Scopes a query to a specific organization.

  Usage:
      Patient |> Organizations.scope(org_id) |> Repo.all()
  """
  def scope(queryable, org_id) when is_binary(org_id) do
    where(queryable, [r], r.org_id == ^org_id)
  end

  # ---------------------------------------------------------------------------
  # Plan enforcement
  # ---------------------------------------------------------------------------

  def enforce_patient_limit(%Organization{} = org) do
    count = Repo.aggregate(
      from(p in Healthtrack.Patients.Patient, where: p.org_id == ^org.id),
      :count
    )

    if count >= org.max_patients do
      {:error, :patient_limit_reached}
    else
      :ok
    end
  end

  def enforce_user_limit(%Organization{} = org) do
    count = Repo.aggregate(
      from(u in Healthtrack.Accounts.User, where: u.org_id == ^org.id),
      :count
    )

    if count >= org.max_users do
      {:error, :user_limit_reached}
    else
      :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Private helpers
  # ---------------------------------------------------------------------------

  defp maybe_filter_active(query, nil), do: query
  defp maybe_filter_active(query, active), do: where(query, [o], o.active == ^active)

  defp maybe_filter_plan(query, nil), do: query
  defp maybe_filter_plan(query, plan), do: where(query, [o], o.plan == ^plan)
end
