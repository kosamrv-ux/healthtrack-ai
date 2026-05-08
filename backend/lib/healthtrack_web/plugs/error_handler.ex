defmodule HealthtrackWeb.Plugs.ErrorHandler do
  @moduledoc """
  Centralized error normalization plug.

  Production learnings that prompted this module:
  - Ecto.NoResultsError was leaking stack traces to clients (discovered 2026-05-01
    via Sentry alert volume spike after a frontend bug caused repeated 404 calls)
  - Jason.DecodeError on malformed POST bodies returned 500 instead of 400
  - Postgrex timeout errors during RDS failover were surfaced as 500s with no
    retry hint; clients should receive 503 with Retry-After
  - Plug.Parsers.UnsupportedMediaTypeError caused a confusing "internal server
    error" rather than a 415 response
  - Custom Ecto constraint violations (unique_constraint, foreign_key_constraint)
    need consistent JSON formatting across all controllers

  This plug wraps Phoenix's default error rendering and ensures every error
  response follows the { "error": "...", "code": "..." } envelope.
  """

  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]
  require Logger

  def init(opts), do: opts

  def call(conn, opts) do
    Plug.ErrorHandler.call(conn, opts)
  rescue
    e -> handle_error(conn, e, __STACKTRACE__)
  end

  # Called by Phoenix.Controller action_fallback via FallbackController
  def handle_error(conn, error) do
    conn
    |> translate_error(error)
    |> halt()
  end

  def handle_changeset_error(conn, %Ecto.Changeset{} = changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)

    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: "validation_failed", details: errors})
    |> halt()
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp handle_error(conn, error, stacktrace) do
    {status, code, message} = classify_error(error)

    # Log 5xx with full stacktrace; 4xx are just warnings
    if status >= 500 do
      Logger.error(
        "[ErrorHandler] #{code}: #{message}\n#{Exception.format_stacktrace(stacktrace)}"
      )
    else
      Logger.warning("[ErrorHandler] #{code}: #{message}")
    end

    conn
    |> put_status(status)
    |> json(%{error: message, code: code})
    |> halt()
  end

  defp translate_error(conn, {:error, :not_found}),
    do: conn |> put_status(:not_found) |> json(%{error: "not found", code: "not_found"})

  defp translate_error(conn, {:error, :forbidden}),
    do: conn |> put_status(:forbidden) |> json(%{error: "forbidden", code: "forbidden"})

  defp translate_error(conn, {:error, :unauthorized}),
    do: conn |> put_status(:unauthorized) |> json(%{error: "unauthorized", code: "unauthorized"})

  defp translate_error(conn, {:error, :patient_limit_reached}),
    do: conn |> put_status(402) |> json(%{error: "patient limit reached for your plan", code: "plan_limit_exceeded"})

  defp translate_error(conn, {:error, :user_limit_reached}),
    do: conn |> put_status(402) |> json(%{error: "user limit reached for your plan", code: "plan_limit_exceeded"})

  defp translate_error(conn, {:error, %Ecto.Changeset{} = cs}),
    do: handle_changeset_error(conn, cs)

  defp translate_error(conn, _),
    do: conn |> put_status(:internal_server_error) |> json(%{error: "internal server error", code: "server_error"})

  defp classify_error(%Ecto.NoResultsError{}),
    do: {404, "not_found", "the requested resource was not found"}

  defp classify_error(%Jason.DecodeError{} = e),
    do: {400, "invalid_json", "request body is not valid JSON: #{e.data}"}

  defp classify_error(%Plug.Parsers.UnsupportedMediaTypeError{media_type: mt}),
    do: {415, "unsupported_media_type", "content type '#{mt}' is not supported; use application/json"}

  defp classify_error(%Plug.Parsers.ParseError{}),
    do: {400, "parse_error", "failed to parse request body"}

  defp classify_error(%DBConnection.ConnectionError{message: msg}) when msg =~ "timeout",
    do: {503, "database_timeout", "database is temporarily unavailable, please retry"}

  defp classify_error(%Postgrex.Error{postgres: %{code: :unique_violation, constraint: c}}),
    do: {409, "conflict", "a record with this #{c} already exists"}

  defp classify_error(%Postgrex.Error{postgres: %{code: :foreign_key_violation}}),
    do: {422, "foreign_key_violation", "referenced resource does not exist"}

  defp classify_error(%Ecto.ConstraintError{constraint: c}),
    do: {409, "constraint_violation", "constraint '#{c}' violated"}

  defp classify_error(e) when is_exception(e),
    do: {500, "server_error", "an unexpected error occurred"}

  defp classify_error(_),
    do: {500, "server_error", "an unexpected error occurred"}
end
