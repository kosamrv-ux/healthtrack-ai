defmodule HealthtrackWeb.AuthControllerTest do
  use HealthtrackWeb.ConnCase, async: true

  import Healthtrack.Factory

  @valid_password "TestP@ssword1!"

  describe "POST /api/v1/auth/login" do
    test "returns tokens for valid credentials", %{conn: conn} do
      account = insert(:account,
        email: "clinician@example.com",
        password_hash: Bcrypt.hash_pwd_salt(@valid_password),
        mfa_enabled: false
      )

      params = %{"email" => account.email, "password" => @valid_password}
      response = json_response(post(conn, "/api/v1/auth/login", params), 200)

      assert response["data"]["access_token"]
      assert response["data"]["refresh_token"]
      assert response["data"]["account"]["id"] == account.id
    end

    test "returns 401 for wrong password", %{conn: conn} do
      account = insert(:account,
        email: "doc@example.com",
        password_hash: Bcrypt.hash_pwd_salt(@valid_password)
      )

      params = %{"email" => account.email, "password" => "wrong-password"}
      response = json_response(post(conn, "/api/v1/auth/login", params), 401)

      assert response["errors"]
    end

    test "returns 401 for nonexistent email", %{conn: conn} do
      params = %{"email" => "ghost@example.com", "password" => "anything"}
      response = json_response(post(conn, "/api/v1/auth/login", params), 401)

      assert response["errors"]
    end

    test "returns 401 for locked account", %{conn: conn} do
      account = insert(:account,
        email: "locked@example.com",
        password_hash: Bcrypt.hash_pwd_salt(@valid_password),
        failed_login_attempts: 5,
        locked_until: DateTime.add(DateTime.utc_now(), 900, :second)
      )

      params = %{"email" => account.email, "password" => @valid_password}
      response = post(conn, "/api/v1/auth/login", params)

      assert response.status in [401, 423]
    end
  end

  describe "POST /api/v1/auth/refresh" do
    test "issues new access token for valid refresh token", %{conn: conn} do
      account = insert(:account)
      {:ok, refresh_token} = Healthtrack.Accounts.generate_refresh_token(account)

      params = %{"refresh_token" => refresh_token}
      response = json_response(post(conn, "/api/v1/auth/refresh", params), 200)

      assert response["data"]["access_token"]
      assert response["data"]["refresh_token"]
    end

    test "returns 401 for invalid refresh token", %{conn: conn} do
      params = %{"refresh_token" => "garbage-token"}
      response = json_response(post(conn, "/api/v1/auth/refresh", params), 401)

      assert response["errors"]
    end
  end

  describe "DELETE /api/v1/auth/logout" do
    test "returns 204 when authenticated", %{conn: conn} do
      account = insert(:account)
      conn = auth_as(conn, account)

      response = delete(conn, "/api/v1/auth/logout")
      assert response.status == 204
    end

    test "returns 401 when unauthenticated", %{conn: conn} do
      response = delete(conn, "/api/v1/auth/logout")
      assert response.status == 401
    end
  end
end
