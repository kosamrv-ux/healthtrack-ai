defmodule HealthtrackWeb.Router do
  use HealthtrackWeb, :router

  alias HealthtrackWeb.Plugs.{AuthPipeline, RateLimit}

  # ---------------------------------------------------------------------------
  # Pipelines
  # ---------------------------------------------------------------------------

  pipeline :api do
    plug :accepts, ["json"]
    plug :put_resp_content_type, "application/json"
    plug Plug.RequestId
    plug HealthtrackWeb.Plugs.RequestLogger
    plug HealthtrackWeb.Plugs.SecurityHeaders
    plug HealthtrackWeb.Plugs.CORS
    plug HealthtrackWeb.Plugs.InputValidation
    plug HealthtrackWeb.Plugs.PreventMassAssignment
    plug HealthtrackWeb.Plugs.RateLimit, :api_global_ip
  end

  pipeline :authenticated do
    plug AuthPipeline
  end

  pipeline :admin_only do
    plug HealthtrackWeb.Plugs.RequireRole, roles: ["admin"]
  end

  pipeline :clinician_or_admin do
    plug HealthtrackWeb.Plugs.RequireRole, roles: ["admin", "doctor", "nurse"]
  end

  # ---------------------------------------------------------------------------
  # Unauthenticated routes
  # ---------------------------------------------------------------------------

  scope "/api", HealthtrackWeb do
    pipe_through :api

    get "/health", SystemController, :health

    scope "/v1" do
      scope "/auth" do
        pipe_through [
          {RateLimit, :login_ip},
          {RateLimit, :login_user}
        ]
        post "/login", AuthController, :login
        post "/refresh", AuthController, :refresh
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Authenticated API v1 routes
  # ---------------------------------------------------------------------------

  scope "/api/v1", HealthtrackWeb do
    pipe_through [:api, :authenticated]

    # Session management
    delete "/auth/session", AuthController, :logout

    # TOTP / MFA
    post "/auth/totp/setup", AuthController, :totp_setup
    post "/auth/totp/verify", AuthController, :totp_verify

    # Patients
    resources "/patients", PatientController, except: [:new, :edit] do
      # Vitals
      scope "/vitals" do
        get "/", VitalsController, :index
        post "/", VitalsController, :create
        get "/latest", VitalsController, :latest
      end

      # Medications
      resources "/medications", MedicationController, except: [:new, :edit] do
        resources "/logs", MedicationLogController, only: [:index, :create]
      end

      # Alerts (patient-scoped)
      get "/alerts", AlertController, :patient_alerts

      # Wearable devices
      resources "/devices", WearableDeviceController, except: [:new, :edit]
    end

    # Alert management (global / cross-patient)
    get "/alerts", AlertController, :index
    post "/alert-rules", AlertRuleController, :create
    patch "/alert-rules/:id", AlertRuleController, :update
    delete "/alert-rules/:id", AlertRuleController, :deactivate
    post "/alerts/:id/acknowledge", AlertController, :acknowledge

    # AI service proxy — additional rate limit (expensive calls)
    scope "/ai" do
      pipe_through [{RateLimit, :ai_triage_user}]
      get "/triage/:patient_id", AiController, :triage
      post "/chat", AiController, :chat
    end

    # Admin-only
    scope "/admin" do
      pipe_through :admin_only

      get "/audit-logs", AuditLogController, :index
      get "/accounts", AccountController, :index
    end
  end

  # ---------------------------------------------------------------------------
  # Wearable webhook ingest (device-authenticated, not JWT)
  # ---------------------------------------------------------------------------

  scope "/api/v1", HealthtrackWeb do
    pipe_through [:api, HealthtrackWeb.Plugs.WearableAuth, {RateLimit, :wearable_ingest}]

    post "/wearables/:device_id/readings", WearableController, :ingest
  end

  # ---------------------------------------------------------------------------
  # Phoenix LiveDashboard (admin only)
  # ---------------------------------------------------------------------------

  if Mix.env() in [:dev, :test] do
    import Phoenix.LiveDashboard.Router

    scope "/" do
      pipe_through [:fetch_session, :protect_from_forgery]
      live_dashboard "/dashboard", metrics: HealthtrackWeb.Telemetry
    end
  end
end
