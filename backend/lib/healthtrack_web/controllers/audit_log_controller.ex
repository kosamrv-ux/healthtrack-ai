defmodule HealthtrackWeb.AuditLogController do
  @moduledoc """
  Enterprise audit log viewer — provides paginated, filterable access to the
  immutable audit trail required for HIPAA §164.312(b) audit controls.

  Available to org admins and platform administrators only.
  All queries are automatically scoped to the requesting organization.
  """

  use HealthtrackWeb, :controller

  import Ecto.Query
  alias Healthtrack.Repo
  alias Healthtrack.Audit.AuditLog

  action_fallback HealthtrackWeb.FallbackController

  # GET /api/v1/audit-logs
  def index(conn, params) do
    with :ok <- check_admin(conn) do
      org_id = conn.assigns.org_id

      query =
        AuditLog
        |> where([a], a.org_id == ^org_id)
        |> maybe_filter_action(params["action"])
        |> maybe_filter_user(params["user_id"])
        |> maybe_filter_resource(params["resource_type"], params["resource_id"])
        |> maybe_filter_date_range(params["from"], params["to"])
        |> order_by([a], desc: a.inserted_at)

      page = max(1, String.to_integer(params["page"] || "1"))
      per_page = min(100, String.to_integer(params["per_page"] || "50"))
      offset = (page - 1) * per_page

      total = Repo.aggregate(query, :count)
      entries = Repo.all(query |> limit(^per_page) |> offset(^offset))

      json(conn, %{
        data: Enum.map(entries, &format_entry/1),
        meta: %{
          total: total,
          page: page,
          per_page: per_page,
          total_pages: ceil(total / per_page)
        }
      })
    end
  end

  # GET /api/v1/audit-logs/export
  def export(conn, params) do
    with :ok <- check_admin(conn) do
      org = conn.assigns.current_org

      unless org.plan == "enterprise" do
        conn
        |> put_status(:payment_required)
        |> json(%{error: "audit log export requires an Enterprise plan"})
        |> halt()
      end

      org_id = conn.assigns.org_id
      from_dt = parse_datetime(params["from"])
      to_dt = parse_datetime(params["to"]) || DateTime.utc_now()

      entries =
        AuditLog
        |> where([a], a.org_id == ^org_id)
        |> maybe_filter_date_range(params["from"], params["to"])
        |> order_by([a], asc: a.inserted_at)
        |> limit(10_000)
        |> Repo.all()

      csv_body = build_csv(entries)

      conn
      |> put_resp_content_type("text/csv")
      |> put_resp_header(
        "content-disposition",
        ~s(attachment; filename="audit-log-#{Date.to_iso8601(Date.utc_today())}.csv")
      )
      |> send_resp(200, csv_body)
    end
  end

  # ---------------------------------------------------------------------------
  # Private helpers
  # ---------------------------------------------------------------------------

  defp check_admin(conn) do
    user = conn.assigns.current_user
    if user.org_role in ["admin", "owner"] or user.role == "admin" do
      :ok
    else
      {:error, :forbidden}
    end
  end

  defp maybe_filter_action(query, nil), do: query
  defp maybe_filter_action(query, action), do: where(query, [a], a.action == ^action)

  defp maybe_filter_user(query, nil), do: query
  defp maybe_filter_user(query, user_id), do: where(query, [a], a.user_id == ^user_id)

  defp maybe_filter_resource(query, nil, _), do: query
  defp maybe_filter_resource(query, resource_type, nil),
    do: where(query, [a], a.resource_type == ^resource_type)
  defp maybe_filter_resource(query, resource_type, resource_id),
    do: where(query, [a], a.resource_type == ^resource_type and a.resource_id == ^resource_id)

  defp maybe_filter_date_range(query, nil, nil), do: query
  defp maybe_filter_date_range(query, from_str, nil) do
    case parse_datetime(from_str) do
      nil -> query
      dt -> where(query, [a], a.inserted_at >= ^dt)
    end
  end
  defp maybe_filter_date_range(query, from_str, to_str) do
    query
    |> maybe_filter_date_range(from_str, nil)
    |> then(fn q ->
      case parse_datetime(to_str) do
        nil -> q
        dt -> where(q, [a], a.inserted_at <= ^dt)
      end
    end)
  end

  defp parse_datetime(nil), do: nil
  defp parse_datetime(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  defp format_entry(entry) do
    %{
      id: entry.id,
      action: entry.action,
      user_id: entry.user_id,
      user_email: entry.user_email,
      resource_type: entry.resource_type,
      resource_id: entry.resource_id,
      ip_address: entry.ip_address,
      user_agent: entry.user_agent,
      metadata: entry.metadata,
      timestamp: DateTime.to_iso8601(entry.inserted_at)
    }
  end

  defp build_csv(entries) do
    headers = "id,action,user_id,user_email,resource_type,resource_id,ip_address,timestamp\n"

    rows = Enum.map_join(entries, "\n", fn e ->
      [e.id, e.action, e.user_id, e.user_email, e.resource_type, e.resource_id, e.ip_address,
       DateTime.to_iso8601(e.inserted_at)]
      |> Enum.map(&to_string/1)
      |> Enum.map(&csv_escape/1)
      |> Enum.join(",")
    end)

    headers <> rows
  end

  defp csv_escape(s) do
    if String.contains?(s, [",", "\"", "\n"]) do
      ~s("#{String.replace(s, "\"", "\"\"")}")
    else
      s
    end
  end
end
