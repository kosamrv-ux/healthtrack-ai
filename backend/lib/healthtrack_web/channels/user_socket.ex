defmodule HealthtrackWeb.UserSocket do
  @moduledoc """
  Phoenix socket endpoint. Authenticates the WebSocket connection
  using the JWT access token passed as a query param or connect_info.

  Clients connect with:
    ws://api/socket/websocket?token=<access_token>
  or via the Authorization header for token-capable WS clients.
  """

  use Phoenix.Socket

  channel "patient:*", HealthtrackWeb.PatientChannel

  @impl Phoenix.Socket
  def connect(%{"token" => token}, socket, _connect_info) do
    case Healthtrack.Guardian.decode_and_verify(token) do
      {:ok, claims} ->
        case Healthtrack.Accounts.get_account(claims["sub"]) do
          nil ->
            {:error, %{reason: "Account not found"}}

          account ->
            socket =
              socket
              |> assign(:current_account, account)
              |> assign(:account_id, account.id)

            {:ok, socket}
        end

      {:error, _reason} ->
        :error
    end
  end

  def connect(_params, _socket, _connect_info), do: :error

  @impl Phoenix.Socket
  def id(socket), do: "accounts_socket:#{socket.assigns.account_id}"
end
