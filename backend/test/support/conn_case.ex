defmodule HealthtrackWeb.ConnCase do
  @moduledoc """
  Test case template for controller tests.
  Sets up a Phoenix connection with Ecto sandbox and provides
  helpers for building authenticated requests.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      use HealthtrackWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import Healthtrack.Factory
      import HealthtrackWeb.ConnCase

      alias Healthtrack.Repo

      @endpoint HealthtrackWeb.Endpoint
    end
  end

  setup tags do
    Healthtrack.DataCase.setup_sandbox(tags)

    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  @doc """
  Build a connection with a valid JWT for the given account.
  Usage: conn |> auth_as(account)
  """
  def auth_as(conn, account) do
    {:ok, token, _claims} = Healthtrack.Guardian.encode_and_sign(account)

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer #{token}")
    |> Plug.Conn.put_req_header("content-type", "application/json")
  end
end

defmodule Healthtrack.DataCase do
  @moduledoc "Test case template for context/domain tests."

  use ExUnit.CaseTemplate

  using do
    quote do
      import Ecto.Query
      import Healthtrack.Factory
      import Healthtrack.DataCase

      alias Healthtrack.Repo
    end
  end

  setup tags do
    setup_sandbox(tags)
    :ok
  end

  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Healthtrack.Repo, shared: not tags[:async])

    on_exit(fn ->
      Ecto.Adapters.SQL.Sandbox.stop_owner(pid)
    end)
  end
end
