defmodule Healthtrack.Vault do
  @moduledoc """
  Cloak vault for PHI field-level encryption.
  Uses AES-256-GCM. Key is loaded from the ENCRYPTION_KEY environment variable
  at runtime (base64-encoded 32-byte key).

  This vault is used by Ecto schema fields typed as `Healthtrack.Encrypted.Binary`,
  `Healthtrack.Encrypted.String`, etc.

  See: https://hex.pm/packages/cloak_ecto
  """

  use Cloak.Vault, otp_app: :healthtrack
end
