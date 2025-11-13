defmodule HealthtrackWeb.FallbackController do
  @moduledoc """
  Central error handler for controller action_fallback.
  Maps domain-layer error tuples to HTTP responses with consistent JSON envelope.
  """

  use HealthtrackWeb, :controller

  # Ecto changeset validation errors
  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    errors =
      Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
        Regex.replace(~r"%{(\w+)}", message, fn _, key ->
          opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
        end)
      end)
      |> Enum.flat_map(fn {field, messages} ->
        Enum.map(messages, fn msg ->
          %{code: "VALIDATION_ERROR", field: field, message: msg}
        end)
      end)

    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: errors})
  end

  # Auth / access errors
  def call(conn, {:error, :not_found}) do
    conn
    |> put_status(:not_found)
    |> json(%{errors: [%{code: "NOT_FOUND", message: "Resource not found"}]})
  end

  def call(conn, {:error, :forbidden}) do
    conn
    |> put_status(:forbidden)
    |> json(%{errors: [%{code: "FORBIDDEN", message: "You do not have permission to access this resource"}]})
  end

  def call(conn, {:error, :unauthorized}) do
    conn
    |> put_status(:unauthorized)
    |> json(%{errors: [%{code: "UNAUTHORIZED", message: "Authentication required"}]})
  end

  # Validation tuple from controllers
  def call(conn, {:error, {:validation, field, message}}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: [%{code: "VALIDATION_ERROR", field: field, message: message}]})
  end

  # Business rule violations
  def call(conn, {:error, :conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: [%{code: "CONFLICT", message: "The resource already exists or conflicts with existing data"}]})
  end

  def call(conn, {:error, :service_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{errors: [%{code: "SERVICE_UNAVAILABLE", message: "A downstream service is temporarily unavailable. Please retry."}]})
  end

  def call(conn, {:error, :cache_unavailable}) do
    # Non-fatal: degrade gracefully where possible
    conn
    |> put_status(:service_unavailable)
    |> json(%{errors: [%{code: "SERVICE_UNAVAILABLE", message: "Cache service is temporarily unavailable"}]})
  end

  # Catch-all for unexpected errors
  def call(conn, {:error, reason}) do
    require Logger
    Logger.error("Unhandled fallback error", reason: inspect(reason))

    conn
    |> put_status(:internal_server_error)
    |> json(%{errors: [%{code: "INTERNAL_ERROR", message: "An unexpected error occurred"}]})
  end
end
