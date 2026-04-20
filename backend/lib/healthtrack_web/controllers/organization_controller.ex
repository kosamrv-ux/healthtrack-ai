defmodule HealthtrackWeb.OrganizationController do
  use HealthtrackWeb, :controller

  alias Healthtrack.Organizations
  alias Healthtrack.Organizations.Organization

  action_fallback HealthtrackWeb.FallbackController

  # GET /api/v1/organization
  def show(conn, _params) do
    org = conn.assigns.current_org
    render(conn, :show, organization: org)
  end

  # PUT /api/v1/organization
  def update(conn, %{"organization" => org_params}) do
    org = conn.assigns.current_org

    # Only org admins may update settings
    with :ok <- check_org_admin(conn),
         {:ok, updated_org} <- Organizations.update_organization(org, org_params) do
      render(conn, :show, organization: updated_org)
    end
  end

  # GET /api/v1/organization/usage
  def usage(conn, _params) do
    org = conn.assigns.current_org

    patient_count = Healthtrack.Repo.aggregate(
      Ecto.Query.from(p in Healthtrack.Patients.Patient, where: p.org_id == ^org.id),
      :count
    )

    user_count = Healthtrack.Repo.aggregate(
      Ecto.Query.from(u in Healthtrack.Accounts.User, where: u.org_id == ^org.id),
      :count
    )

    json(conn, %{
      data: %{
        plan: org.plan,
        patients: %{used: patient_count, limit: org.max_patients},
        users: %{used: user_count, limit: org.max_users},
        trial_ends_at: org.trial_ends_at,
        trial_expired: Organizations.trial_expired?(org)
      }
    })
  end

  defp check_org_admin(conn) do
    user = conn.assigns.current_user

    if user.org_role in ["admin", "owner"] do
      :ok
    else
      {:error, :forbidden}
    end
  end
end
