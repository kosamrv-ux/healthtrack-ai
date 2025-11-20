import React, { useState } from "react";
import { useNavigate } from "react-router-dom";
import { useAuth } from "@/hooks/useAuth";
import { HeartPulse, Lock, Mail, AlertCircle } from "lucide-react";

export function LoginPage() {
  const { login, isLoading, error } = useAuth();
  const navigate = useNavigate();

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [localError, setLocalError] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    setLocalError(null);

    if (!email || !password) {
      setLocalError("Email and password are required.");
      return;
    }

    try {
      await login(email, password);
      navigate("/dashboard");
    } catch {
      // Error is already set in the auth context
    }
  };

  const displayError = localError || error;

  return (
    <div style={styles.page}>
      <div style={styles.card}>
        {/* Logo */}
        <div style={styles.logoArea}>
          <HeartPulse size={40} color="#2563eb" />
          <h1 style={styles.appTitle}>HealthTrack AI</h1>
          <p style={styles.subtitle}>Patient Monitoring Platform</p>
        </div>

        {/* Error message */}
        {displayError && (
          <div style={styles.errorBanner} role="alert">
            <AlertCircle size={16} />
            <span>{displayError}</span>
          </div>
        )}

        {/* Login form */}
        <form onSubmit={handleSubmit} style={styles.form} noValidate>
          <div style={styles.fieldGroup}>
            <label htmlFor="email" style={styles.label}>
              Email address
            </label>
            <div style={styles.inputWrapper}>
              <Mail size={16} style={styles.inputIcon} />
              <input
                id="email"
                type="email"
                autoComplete="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                style={styles.input}
                placeholder="you@hospital.org"
                required
                disabled={isLoading}
              />
            </div>
          </div>

          <div style={styles.fieldGroup}>
            <label htmlFor="password" style={styles.label}>
              Password
            </label>
            <div style={styles.inputWrapper}>
              <Lock size={16} style={styles.inputIcon} />
              <input
                id="password"
                type="password"
                autoComplete="current-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                style={styles.input}
                placeholder="••••••••••••"
                required
                disabled={isLoading}
              />
            </div>
          </div>

          <button type="submit" style={styles.submitButton} disabled={isLoading}>
            {isLoading ? "Signing in..." : "Sign in"}
          </button>
        </form>

        {/* Dev credentials hint */}
        {import.meta.env.DEV && (
          <div style={styles.devHint}>
            <strong>Dev credentials:</strong>
            <br />
            dr.chen@healthtrack.dev / Doctor!Secure2025
          </div>
        )}

        <p style={styles.hipaaNote}>
          This system contains protected health information. Access is logged
          and monitored per HIPAA requirements.
        </p>
      </div>
    </div>
  );
}

// Inline styles to keep the file self-contained (component-specific design)
const styles = {
  page: {
    minHeight: "100vh",
    display: "flex",
    alignItems: "center",
    justifyContent: "center",
    backgroundColor: "#f1f5f9",
    padding: "24px",
  } as React.CSSProperties,

  card: {
    width: "100%",
    maxWidth: "400px",
    backgroundColor: "#ffffff",
    borderRadius: "12px",
    padding: "40px",
    boxShadow: "0 4px 6px -1px rgba(0,0,0,0.1), 0 2px 4px -2px rgba(0,0,0,0.1)",
  } as React.CSSProperties,

  logoArea: {
    textAlign: "center" as const,
    marginBottom: "32px",
  } as React.CSSProperties,

  appTitle: {
    fontSize: "22px",
    fontWeight: "700",
    color: "#111827",
    margin: "8px 0 4px",
  } as React.CSSProperties,

  subtitle: {
    fontSize: "14px",
    color: "#6b7280",
  } as React.CSSProperties,

  errorBanner: {
    display: "flex",
    alignItems: "center",
    gap: "8px",
    backgroundColor: "#fef2f2",
    border: "1px solid #fecaca",
    color: "#dc2626",
    borderRadius: "6px",
    padding: "10px 12px",
    marginBottom: "20px",
    fontSize: "14px",
  } as React.CSSProperties,

  form: {
    display: "flex",
    flexDirection: "column" as const,
    gap: "16px",
  } as React.CSSProperties,

  fieldGroup: {
    display: "flex",
    flexDirection: "column" as const,
    gap: "6px",
  } as React.CSSProperties,

  label: {
    fontSize: "13px",
    fontWeight: "500",
    color: "#374151",
  } as React.CSSProperties,

  inputWrapper: {
    position: "relative" as const,
  } as React.CSSProperties,

  inputIcon: {
    position: "absolute" as const,
    left: "12px",
    top: "50%",
    transform: "translateY(-50%)",
    color: "#9ca3af",
  } as React.CSSProperties,

  input: {
    width: "100%",
    padding: "10px 12px 10px 38px",
    border: "1px solid #d1d5db",
    borderRadius: "6px",
    fontSize: "14px",
    color: "#111827",
    outline: "none",
    transition: "border-color 0.15s",
    boxSizing: "border-box" as const,
  } as React.CSSProperties,

  submitButton: {
    width: "100%",
    padding: "11px",
    backgroundColor: "#2563eb",
    color: "#ffffff",
    border: "none",
    borderRadius: "6px",
    fontSize: "14px",
    fontWeight: "600",
    cursor: "pointer",
    marginTop: "4px",
    transition: "background-color 0.15s",
  } as React.CSSProperties,

  devHint: {
    marginTop: "20px",
    padding: "10px 12px",
    backgroundColor: "#f0fdf4",
    border: "1px solid #bbf7d0",
    borderRadius: "6px",
    fontSize: "12px",
    color: "#166534",
    lineHeight: 1.6,
  } as React.CSSProperties,

  hipaaNote: {
    marginTop: "20px",
    fontSize: "11px",
    color: "#9ca3af",
    textAlign: "center" as const,
    lineHeight: 1.5,
  } as React.CSSProperties,
};
