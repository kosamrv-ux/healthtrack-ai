defmodule Healthtrack.AccountsTest do
  use Healthtrack.DataCase, async: true

  alias Healthtrack.Accounts

  import Healthtrack.Factory

  describe "authenticate/2" do
    test "returns account for valid credentials" do
      password = "ValidP@ssword1!"
      account = insert(:account, password_hash: Bcrypt.hash_pwd_salt(password))

      assert {:ok, authenticated} = Accounts.authenticate(account.email, password)
      assert authenticated.id == account.id
    end

    test "returns error for wrong password" do
      account = insert(:account, password_hash: Bcrypt.hash_pwd_salt("correct-password"))

      assert {:error, :invalid_credentials} =
               Accounts.authenticate(account.email, "wrong-password")
    end

    test "returns error for nonexistent email" do
      assert {:error, :invalid_credentials} =
               Accounts.authenticate("nobody@example.com", "password123")
    end

    test "returns locked error when account exceeds failed attempts" do
      account =
        insert(:account,
          failed_login_attempts: 5,
          locked_until: DateTime.add(DateTime.utc_now(), 900, :second)
        )

      assert {:error, :account_locked} =
               Accounts.authenticate(account.email, "any-password")
    end

    test "increments failed_login_attempts on wrong password" do
      account = insert(:account, password_hash: Bcrypt.hash_pwd_salt("correct"))

      Accounts.authenticate(account.email, "wrong")

      updated = Repo.get!(Healthtrack.Accounts.Account, account.id)
      assert updated.failed_login_attempts == 1
    end
  end

  describe "generate_refresh_token/1 and validate_refresh_token/1" do
    test "round-trips a refresh token stored in Redis" do
      account = insert(:account)

      {:ok, token} = Accounts.generate_refresh_token(account)
      assert {:ok, validated_account} = Accounts.validate_refresh_token(token)
      assert validated_account.id == account.id
    end

    test "returns error for unknown token" do
      assert {:error, :invalid_token} =
               Accounts.validate_refresh_token("completely-invalid-token")
    end
  end

  describe "get_doctor_profile_by_account/1" do
    test "returns doctor profile for a doctor account" do
      account = insert(:account, role: "doctor")
      profile = insert(:doctor_profile, account_id: account.id)

      fetched = Accounts.get_doctor_profile_by_account(account.id)
      assert fetched.id == profile.id
    end

    test "returns nil for account with no doctor profile" do
      nurse = insert(:account, role: "nurse")
      assert nil == Accounts.get_doctor_profile_by_account(nurse.id)
    end
  end
end
