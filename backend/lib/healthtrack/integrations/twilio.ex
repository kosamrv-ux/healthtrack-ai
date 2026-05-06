defmodule Healthtrack.Integrations.Twilio do
  @moduledoc """
  Twilio SMS integration for medication reminders and critical alert notifications.

  Uses Twilio's REST API (Messages resource) directly via Req rather than a
  heavy SDK, keeping the dependency tree lean.

  Production config:
    config :healthtrack, :twilio,
      account_sid: System.get_env("TWILIO_ACCOUNT_SID"),
      auth_token:  System.get_env("TWILIO_AUTH_TOKEN"),
      from_number: System.get_env("TWILIO_FROM_NUMBER")  # E.164, e.g. +15551234567

  HIPAA considerations:
    - SMS is NOT a HIPAA-secure channel. Messages must not contain PHI beyond
      the minimum necessary for the reminder (medication name is acceptable;
      diagnosis, lab values, MRN are not).
    - Patients must explicitly opt-in (consent stored in `patients.sms_consent`).
    - All SMS sends are logged to the audit trail with message preview truncated to 20 chars.
  """

  require Logger
  alias Healthtrack.Audit

  @base_url "https://api.twilio.com/2010-04-01"
  @timeout_ms 10_000

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc """
  Sends an SMS medication reminder to a patient's phone number.

  Returns {:ok, message_sid} on success, {:error, reason} on failure.
  Only sends if the patient has opted into SMS notifications.
  """
  def send_medication_reminder(patient, medication_name, scheduled_time) do
    unless patient.sms_consent and patient.phone do
      {:error, :no_consent_or_phone}
    else
      body = build_reminder_body(medication_name, scheduled_time)
      send_sms(patient.phone, body, %{
        type: "medication_reminder",
        patient_id: patient.id,
        medication: medication_name
      })
    end
  end

  @doc """
  Sends a critical alert SMS to a clinician's phone number.
  Clinicians are expected to have verified their phone as part of account setup.
  """
  def send_critical_alert(clinician, patient_id, alert_type) do
    unless clinician.phone do
      {:error, :no_phone_on_record}
    else
      body = "HEALTHTRACK ALERT: Critical #{alert_type} for patient (ID: #{String.slice(patient_id, 0, 8)}). " <>
             "Log in to review. Reply STOP to unsubscribe from alerts."
      send_sms(clinician.phone, body, %{
        type: "critical_alert",
        clinician_id: clinician.id,
        alert_type: alert_type
      })
    end
  end

  # ---------------------------------------------------------------------------
  # Internal
  # ---------------------------------------------------------------------------

  defp send_sms(to_number, body, metadata) do
    config = Application.get_env(:healthtrack, :twilio, [])
    account_sid = Keyword.get(config, :account_sid) || raise "TWILIO_ACCOUNT_SID not set"
    auth_token  = Keyword.get(config, :auth_token)  || raise "TWILIO_AUTH_TOKEN not set"
    from_number = Keyword.get(config, :from_number) || raise "TWILIO_FROM_NUMBER not set"

    url = "#{@base_url}/Accounts/#{account_sid}/Messages.json"

    payload = URI.encode_query(%{
      "To"   => to_number,
      "From" => from_number,
      "Body" => body
    })

    case Req.post(url,
      body: payload,
      auth: {account_sid, auth_token},
      headers: [{"Content-Type", "application/x-www-form-urlencoded"}],
      receive_timeout: @timeout_ms
    ) do
      {:ok, %{status: status, body: resp_body}} when status in 200..201 ->
        sid = resp_body["sid"] || "unknown"
        Logger.info("[Twilio] SMS sent to #{mask_phone(to_number)}, sid=#{sid}")

        Audit.log("sms.sent", Map.merge(metadata, %{
          to_number_masked: mask_phone(to_number),
          message_preview:  String.slice(body, 0, 20),
          twilio_sid:       sid
        }))

        {:ok, sid}

      {:ok, %{status: status, body: resp_body}} ->
        error_msg = resp_body["message"] || "HTTP #{status}"
        Logger.error("[Twilio] SMS failed to #{mask_phone(to_number)}: #{error_msg}")

        Audit.log("sms.failed", Map.merge(metadata, %{
          to_number_masked: mask_phone(to_number),
          error: error_msg
        }))

        {:error, error_msg}

      {:error, exception} ->
        Logger.error("[Twilio] Request error: #{inspect(exception)}")
        {:error, Exception.message(exception)}
    end
  end

  defp build_reminder_body(medication_name, scheduled_time) do
    time_str = Calendar.strftime(scheduled_time, "%I:%M %p")
    "HealthTrack AI: Reminder to take #{medication_name} at #{time_str}. " <>
    "Reply STOP to unsubscribe. For emergencies call 911."
  end

  defp mask_phone(phone) when byte_size(phone) > 4 do
    "***#{String.slice(phone, -4, 4)}"
  end
  defp mask_phone(_), do: "***"
end
