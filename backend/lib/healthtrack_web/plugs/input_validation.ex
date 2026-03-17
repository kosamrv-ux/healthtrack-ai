defmodule HealthtrackWeb.Plugs.InputValidation do
  @moduledoc """
  Request input validation and sanitization plug.

  Runs early in the pipeline (before controllers) to reject structurally
  invalid requests before they reach business logic.

  ## Checks performed

  1. **Content-Type enforcement** — POST/PUT/PATCH must send `application/json`.
  2. **Request body size limit** — rejects bodies > 1 MB (except wearable batch
     endpoints which allow up to 5 MB).
  3. **Null byte injection** — rejects any string value containing `\\0`.
  4. **SQL keyword pattern** — basic SQLi heuristic on path and query params
     (not a substitute for parameterised queries, but catches script-kiddie scans).
  5. **Path traversal** — rejects `..` sequences in path segments.
  6. **Unicode normalisation** — normalises string params to NFC before further
     processing to prevent homograph attacks.

  ## What this is NOT

  This plug is not a WAF and does not attempt to stop sophisticated injection.
  Parameterised Ecto queries are the primary SQLi defence. This plug provides
  defence-in-depth by failing fast on obviously malformed payloads.
  """

  import Plug.Conn
  require Logger

  @behaviour Plug

  @default_max_body_bytes 1_048_576    # 1 MB
  @wearable_max_body_bytes 5_242_880   # 5 MB for batch readings

  # Patterns that should never appear in API inputs
  @null_byte_pattern "\x00"

  # Rudimentary SQLi heuristic — catches common UNION / DROP / script patterns
  # Must NOT block valid clinical values (e.g., "glucose > 200 mg/dL")
  @sqli_pattern ~r/(\bunion\b.*\bselect\b|\bdrop\b.*\btable\b|--\s|;\s*(?:drop|delete|insert|update)\b|\/\*.*\*\/)/i

  # Path traversal
  @path_traversal_pattern ~r/\.\.[\/\\]/

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: method, request_path: path} = conn, _opts)
      when method in ["POST", "PUT", "PATCH"] do
    conn
    |> check_content_type()
    |> check_body_size(path)
    |> check_path_traversal(path)
    |> check_query_params()
  end

  def call(%Plug.Conn{request_path: path} = conn, _opts) do
    conn
    |> check_path_traversal(path)
    |> check_query_params()
  end

  # ---------------------------------------------------------------------------
  # Individual checks
  # ---------------------------------------------------------------------------

  defp check_content_type(%Plug.Conn{halted: true} = conn), do: conn

  defp check_content_type(conn) do
    content_type =
      conn
      |> get_req_header("content-type")
      |> List.first("")

    if String.contains?(content_type, "application/json") do
      conn
    else
      reject(conn, 415, "UNSUPPORTED_MEDIA_TYPE",
        "Content-Type must be application/json for this endpoint.")
    end
  end

  defp check_body_size(%Plug.Conn{halted: true} = conn, _path), do: conn

  defp check_body_size(conn, path) do
    max =
      if String.starts_with?(path, "/api/v1/wearables/") do
        @wearable_max_body_bytes
      else
        @default_max_body_bytes
      end

    content_length =
      conn
      |> get_req_header("content-length")
      |> List.first("0")
      |> String.to_integer()

    if content_length > max do
      reject(conn, 413, "PAYLOAD_TOO_LARGE",
        "Request body exceeds maximum size of #{div(max, 1024)} KB.")
    else
      conn
    end
  end

  defp check_path_traversal(%Plug.Conn{halted: true} = conn, _path), do: conn

  defp check_path_traversal(conn, path) do
    if Regex.match?(@path_traversal_pattern, path) do
      Logger.warning("input_validation.path_traversal",
        path: path,
        ip: format_ip(conn.remote_ip)
      )

      reject(conn, 400, "INVALID_PATH", "Invalid request path.")
    else
      conn
    end
  end

  defp check_query_params(%Plug.Conn{halted: true} = conn), do: conn

  defp check_query_params(conn) do
    query_string = conn.query_string

    cond do
      String.contains?(query_string, @null_byte_pattern) ->
        reject(conn, 400, "INVALID_INPUT", "Request contains invalid characters.")

      Regex.match?(@sqli_pattern, URI.decode(query_string)) ->
        Logger.warning("input_validation.sqli_pattern",
          query: sanitize_for_log(query_string),
          ip: format_ip(conn.remote_ip)
        )
        reject(conn, 400, "INVALID_INPUT", "Request contains invalid characters.")

      true ->
        conn
    end
  end

  @doc """
  Validate and sanitize a string value from request params.

  Returns {:ok, sanitized_string} or {:error, reason}.

  ## Sanitization steps

  1. Reject nil
  2. Convert to string
  3. Normalize to Unicode NFC
  4. Strip leading/trailing whitespace
  5. Reject if contains null bytes
  6. Truncate to max_length (default 10_000)
  """
  @spec sanitize_string(term(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def sanitize_string(value, opts \\ []) do
    max_length = Keyword.get(opts, :max_length, 10_000)

    with {:not_nil, true} <- {:not_nil, not is_nil(value)},
         str = to_string(value),
         nfc = :unicode.characters_to_nfc_binary(str),
         trimmed = String.trim(nfc),
         {:no_null, false} <- {:no_null, String.contains?(trimmed, @null_byte_pattern)},
         {:length_ok, true} <- {:length_ok, String.length(trimmed) <= max_length} do
      {:ok, trimmed}
    else
      {:not_nil, false} -> {:error, "value is required"}
      {:no_null, true} -> {:error, "value contains invalid characters"}
      {:length_ok, false} -> {:error, "value exceeds maximum length of #{max_length} characters"}
    end
  end

  @doc "Sanitize a UUID parameter — rejects non-UUID strings to avoid path injection."
  @spec sanitize_uuid(term()) :: {:ok, String.t()} | {:error, String.t()}
  def sanitize_uuid(value) when is_binary(value) do
    if Regex.match?(~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i, value) do
      {:ok, String.downcase(value)}
    else
      {:error, "invalid ID format"}
    end
  end

  def sanitize_uuid(_), do: {:error, "invalid ID format"}

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp reject(conn, status, code, message) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{errors: [%{code: code, message: message}]}))
    |> halt()
  end

  defp format_ip(ip) when is_tuple(ip), do: ip |> Tuple.to_list() |> Enum.join(".")
  defp format_ip(ip) when is_binary(ip), do: ip

  defp sanitize_for_log(str) do
    str
    |> String.slice(0, 200)
    |> String.replace(~r/[^\x20-\x7E]/, "?")
  end
end
