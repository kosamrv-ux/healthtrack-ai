import React, { useState, useEffect } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { api } from '../api/client';

interface Organization {
  id: string;
  name: string;
  slug: string;
  plan: 'starter' | 'professional' | 'enterprise';
  sso_enabled: boolean;
  sso_provider: string | null;
  sso_domain: string | null;
  settings: Record<string, unknown>;
  active: boolean;
  trial_ends_at: string | null;
}

interface OrgUsage {
  plan: string;
  patients: { used: number; limit: number };
  users: { used: number; limit: number };
  trial_ends_at: string | null;
  trial_expired: boolean;
}

const PLAN_LABELS: Record<string, string> = {
  starter: 'Starter',
  professional: 'Professional',
  enterprise: 'Enterprise',
};

const SSO_PROVIDERS = [
  { value: 'okta', label: 'Okta' },
  { value: 'google_workspace', label: 'Google Workspace' },
  { value: 'azure_ad', label: 'Microsoft Azure AD' },
  { value: 'onelogin', label: 'OneLogin' },
];

export default function OrganizationSettingsPage() {
  const queryClient = useQueryClient();
  const [activeTab, setActiveTab] = useState<'general' | 'sso' | 'security' | 'billing'>('general');
  const [editName, setEditName] = useState('');
  const [ssoEnabled, setSsoEnabled] = useState(false);
  const [ssoProvider, setSsoProvider] = useState('');
  const [ssoDomain, setSsoDomain] = useState('');
  const [saveStatus, setSaveStatus] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle');

  const { data: org, isLoading: orgLoading } = useQuery({
    queryKey: ['organization'],
    queryFn: () => api.get<{ data: Organization }>('/organization').then(r => r.data.data),
  });

  const { data: usage } = useQuery({
    queryKey: ['organization', 'usage'],
    queryFn: () => api.get<{ data: OrgUsage }>('/organization/usage').then(r => r.data.data),
  });

  useEffect(() => {
    if (org) {
      setEditName(org.name);
      setSsoEnabled(org.sso_enabled);
      setSsoProvider(org.sso_provider || '');
      setSsoDomain(org.sso_domain || '');
    }
  }, [org]);

  const updateMutation = useMutation({
    mutationFn: (payload: Partial<Organization>) =>
      api.put('/organization', { organization: payload }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['organization'] });
      setSaveStatus('saved');
      setTimeout(() => setSaveStatus('idle'), 2500);
    },
    onError: () => setSaveStatus('error'),
  });

  const handleSaveGeneral = () => {
    setSaveStatus('saving');
    updateMutation.mutate({ name: editName });
  };

  const handleSaveSSO = () => {
    setSaveStatus('saving');
    updateMutation.mutate({
      sso_enabled: ssoEnabled,
      sso_provider: ssoEnabled ? ssoProvider : null,
      sso_domain: ssoEnabled ? ssoDomain : null,
    });
  };

  if (orgLoading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-blue-600" />
      </div>
    );
  }

  return (
    <div className="max-w-4xl mx-auto p-6">
      <div className="mb-6">
        <h1 className="text-2xl font-bold text-gray-900">Organization Settings</h1>
        <p className="text-gray-500 mt-1">{org?.slug}</p>
      </div>

      {/* Plan badge */}
      <div className="mb-6 flex items-center gap-3">
        <span className={`px-3 py-1 rounded-full text-sm font-medium ${
          org?.plan === 'enterprise' ? 'bg-purple-100 text-purple-800' :
          org?.plan === 'professional' ? 'bg-blue-100 text-blue-800' :
          'bg-gray-100 text-gray-700'
        }`}>
          {PLAN_LABELS[org?.plan || 'starter']} Plan
        </span>
        {usage?.trial_ends_at && !usage.trial_expired && (
          <span className="text-sm text-amber-600">
            Trial ends {new Date(usage.trial_ends_at).toLocaleDateString()}
          </span>
        )}
        {usage?.trial_expired && (
          <span className="text-sm font-medium text-red-600">Trial expired</span>
        )}
      </div>

      {/* Usage meters */}
      {usage && (
        <div className="grid grid-cols-2 gap-4 mb-6">
          <UsageMeter label="Patients" used={usage.patients.used} limit={usage.patients.limit} />
          <UsageMeter label="Users" used={usage.users.used} limit={usage.users.limit} />
        </div>
      )}

      {/* Tabs */}
      <div className="border-b border-gray-200 mb-6">
        <nav className="flex gap-6">
          {(['general', 'sso', 'security', 'billing'] as const).map(tab => (
            <button
              key={tab}
              onClick={() => setActiveTab(tab)}
              className={`pb-3 text-sm font-medium border-b-2 transition-colors ${
                activeTab === tab
                  ? 'border-blue-600 text-blue-600'
                  : 'border-transparent text-gray-500 hover:text-gray-700'
              }`}
            >
              {tab.charAt(0).toUpperCase() + tab.slice(1)}
            </button>
          ))}
        </nav>
      </div>

      {/* Tab content */}
      {activeTab === 'general' && (
        <div className="space-y-4">
          <div>
            <label className="block text-sm font-medium text-gray-700 mb-1">
              Organization Name
            </label>
            <input
              type="text"
              value={editName}
              onChange={e => setEditName(e.target.value)}
              className="w-full border border-gray-300 rounded-md px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-blue-500"
            />
          </div>
          <div>
            <label className="block text-sm font-medium text-gray-700 mb-1">
              Slug (read-only)
            </label>
            <input
              type="text"
              value={org?.slug || ''}
              readOnly
              className="w-full border border-gray-200 rounded-md px-3 py-2 text-sm bg-gray-50 text-gray-500"
            />
          </div>
          <SaveButton status={saveStatus} onClick={handleSaveGeneral} />
        </div>
      )}

      {activeTab === 'sso' && (
        <div className="space-y-4">
          {org?.plan !== 'enterprise' && (
            <div className="bg-amber-50 border border-amber-200 rounded-md p-4 text-sm text-amber-800">
              SSO is available on the Enterprise plan. <a href="/billing" className="font-medium underline">Upgrade</a>
            </div>
          )}
          <div className="flex items-center gap-3">
            <input
              id="sso-enabled"
              type="checkbox"
              checked={ssoEnabled}
              onChange={e => setSsoEnabled(e.target.checked)}
              disabled={org?.plan !== 'enterprise'}
              className="h-4 w-4 text-blue-600"
            />
            <label htmlFor="sso-enabled" className="text-sm font-medium text-gray-700">
              Enable Single Sign-On
            </label>
          </div>
          {ssoEnabled && (
            <>
              <div>
                <label className="block text-sm font-medium text-gray-700 mb-1">Provider</label>
                <select
                  value={ssoProvider}
                  onChange={e => setSsoProvider(e.target.value)}
                  className="w-full border border-gray-300 rounded-md px-3 py-2 text-sm"
                >
                  <option value="">Select provider...</option>
                  {SSO_PROVIDERS.map(p => (
                    <option key={p.value} value={p.value}>{p.label}</option>
                  ))}
                </select>
              </div>
              <div>
                <label className="block text-sm font-medium text-gray-700 mb-1">
                  SSO Domain
                </label>
                <input
                  type="text"
                  placeholder="acmecorp.com"
                  value={ssoDomain}
                  onChange={e => setSsoDomain(e.target.value)}
                  className="w-full border border-gray-300 rounded-md px-3 py-2 text-sm"
                />
                <p className="text-xs text-gray-500 mt-1">
                  Users with this email domain will be redirected to your SSO provider.
                </p>
              </div>
            </>
          )}
          <SaveButton status={saveStatus} onClick={handleSaveSSO} />
        </div>
      )}

      {activeTab === 'security' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-500">
            Security settings are managed through your organization's security policy.
            Contact your administrator to configure MFA requirements, session timeouts,
            and IP allowlists.
          </p>
        </div>
      )}

      {activeTab === 'billing' && (
        <div className="space-y-4">
          <p className="text-sm text-gray-500">
            To upgrade your plan or manage billing, contact{' '}
            <a href="mailto:billing@healthtrack-ai.com" className="text-blue-600 underline">
              billing@healthtrack-ai.com
            </a>
          </p>
        </div>
      )}
    </div>
  );
}

function UsageMeter({ label, used, limit }: { label: string; used: number; limit: number }) {
  const pct = Math.min(100, Math.round((used / limit) * 100));
  const color = pct >= 90 ? 'bg-red-500' : pct >= 75 ? 'bg-amber-500' : 'bg-blue-500';

  return (
    <div className="bg-white border border-gray-200 rounded-lg p-4">
      <div className="flex justify-between text-sm mb-2">
        <span className="font-medium text-gray-700">{label}</span>
        <span className="text-gray-500">{used} / {limit}</span>
      </div>
      <div className="h-2 bg-gray-100 rounded-full overflow-hidden">
        <div className={`h-full ${color} rounded-full transition-all`} style={{ width: `${pct}%` }} />
      </div>
    </div>
  );
}

function SaveButton({ status, onClick }: { status: string; onClick: () => void }) {
  return (
    <button
      onClick={onClick}
      disabled={status === 'saving'}
      className="px-4 py-2 bg-blue-600 text-white text-sm font-medium rounded-md hover:bg-blue-700 disabled:opacity-50 transition-colors"
    >
      {status === 'saving' ? 'Saving...' : status === 'saved' ? 'Saved!' : 'Save Changes'}
    </button>
  );
}
