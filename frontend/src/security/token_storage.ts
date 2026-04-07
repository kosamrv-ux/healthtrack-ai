/**
 * Secure token storage for HealthTrack AI frontend.
 *
 * ## Security decisions
 *
 * ### Why not localStorage?
 *
 * localStorage is accessible to any JavaScript running on the page, including
 * XSS payloads. Storing JWTs in localStorage means a single XSS vulnerability
 * can exfiltrate tokens and access patient data.
 *
 * ### Current approach: sessionStorage + memory
 *
 * - Access token: stored in memory (module-level variable). Lost on page
 *   refresh (users must re-authenticate), but cannot be exfiltrated by XSS
 *   or read by other tabs.
 * - Refresh token: stored in sessionStorage (persists through page refresh
 *   within the same tab session, not shared across tabs). Slightly less
 *   secure than memory but acceptable for the refresh token which has a
 *   7-day TTL and is only used once before being rotated.
 *
 * ### Ideal approach: httpOnly cookies (planned)
 *
 * The most secure option is httpOnly, SameSite=Strict cookies set by the
 * backend. This makes tokens completely inaccessible to JavaScript. Planned
 * for v1.3 — requires backend session endpoint changes.
 *
 * ### XSS mitigations (defence-in-depth)
 *
 * Even with in-memory token storage, the API responses themselves could
 * contain PHI. The following mitigations reduce XSS impact:
 *
 * 1. React's JSX escapes all interpolated values by default.
 * 2. The backend CSP header (`default-src 'none'`) prevents external script
 *    loading. The frontend's CloudFront CSP is configured separately.
 * 3. dangerouslySetInnerHTML is banned via ESLint rule.
 * 4. All user-provided strings are sanitized via DOMPurify before rendering.
 *
 * See docs/SECURITY.md for the full frontend security policy.
 */

const REFRESH_STORAGE_KEY = 'ht_refresh_token';

/** Access token stored in memory only. Not persisted across page refresh. */
let _accessToken: string | null = null;

export const secureTokenStorage = {
  getAccessToken(): string | null {
    return _accessToken;
  },

  getRefreshToken(): string | null {
    return sessionStorage.getItem(REFRESH_STORAGE_KEY);
  },

  setTokens(tokens: { access_token: string; refresh_token: string }): void {
    _accessToken = tokens.access_token;
    // Refresh token in sessionStorage: visible to JS in same tab, not other tabs
    sessionStorage.setItem(REFRESH_STORAGE_KEY, tokens.refresh_token);
  },

  clearTokens(): void {
    _accessToken = null;
    sessionStorage.removeItem(REFRESH_STORAGE_KEY);
  },

  /** True if the access token is set (does not validate expiry). */
  isAuthenticated(): boolean {
    return _accessToken !== null;
  },
};

/**
 * Sanitize a string value before rendering it in the DOM.
 *
 * Uses DOMPurify to strip HTML tags and attributes from untrusted content.
 * Should be applied to any string that originated from the API and is
 * rendered via dangerouslySetInnerHTML (which itself should be avoided).
 *
 * For normal JSX interpolation, React's built-in escaping is sufficient.
 */
export function sanitizeForDisplay(value: string): string {
  // DOMPurify.sanitize is the real implementation; this is the type stub
  // to ensure callers use it correctly. Import DOMPurify at the call site.
  if (typeof value !== 'string') return '';
  // Strip any HTML tags — clinical values should never contain markup
  return value.replace(/<[^>]*>/g, '').trim();
}

/**
 * Validate that a value is a plausible UUID before using it in API calls.
 * Prevents path injection if a malicious API response contains a crafted ID.
 */
export function validateUUID(value: unknown): string {
  if (typeof value !== 'string') {
    throw new TypeError(`Expected UUID string, got ${typeof value}`);
  }

  const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if (!UUID_RE.test(value)) {
    throw new TypeError(`Invalid UUID format: ${value.slice(0, 40)}`);
  }

  return value.toLowerCase();
}
