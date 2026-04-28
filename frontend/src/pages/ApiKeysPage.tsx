import React, { useState } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { api } from '../api/client';

interface ApiKey {
  id: string;
  name: string;
  key_prefix: string;
  scopes: string[];
  active: boolean;
  description: string | null;
  last_used_at: string | null;
  expires_at: string | null;
  inserted_at: string;
}

const ALL_SCOPES = [
  { value: 'read:patients', label: 'Read Patients' },
  { value: 'write:patients', label: 'Write Patients' },
  { value: 'read:vitals', label: 'Read Vitals' },
  { value: 'write:vitals', label: 'Write Vitals' },
  { value: 'read:medications', label: 'Read Medications' },
  { value: 'write:medications', label: 'Write Medications' },
  { value: 'read:alerts', label: 'Read Alerts' },
  { value: 'write:alerts', label: 'Write Alerts' },
  { value: 'read:reports', label: 'Read Reports' },
  { value: 'webhooks:manage', label: 'Manage Webhooks' },
];

export default function ApiKeysPage() {
  const queryClient = useQueryClient();
  const [showCreate, setShowCreate] = useState(false);
  const [newKey, setNewKey] = useState<string | null>(null);
  const [newKeyName, setNewKeyName] = useState('');
  const [newKeyDescription, setNewKeyDescription] = useState('');
  const [selectedScopes, setSelectedScopes] = useState<string[]>([]);
  const [expiresIn, setExpiresIn] = useState('never');

  const { data: keys = [], isLoading } = useQuery({
    queryKey: ['api-keys'],
    queryFn: () => api.get<{ data: ApiKey[] }>('/api-keys').then(r => r.data.data),
  });

  const createMutation = useMutation({
    mutationFn: (payload: object) =>
      api.post<{ data: ApiKey; raw_key: string }>('/api-keys', payload),
    onSuccess: (res) => {
      queryClient.invalidateQueries({ queryKey: ['api-keys'] });
      setNewKey(res.data.raw_key);
      setShowCreate(false);
      setNewKeyName('');
      setNewKeyDescription('');
      setSelectedScopes([]);
    },
  });

  const revokeMutation = useMutation({
    mutationFn: (id: string) => api.delete(`/api-keys/${id}`),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['api-keys'] }),
  });

  const rotateMutation = useMutation({
    mutationFn: (id: string) => api.post<{ data: ApiKey; raw_key: string }>(`/api-keys/${id}/rotate`, {}),
    onSuccess: (res) => {
      queryClient.invalidateQueries({ queryKey: ['api-keys'] });
      setNewKey(res.data.raw_key);
    },
  });

  const handleCreate = () => {
    if (!newKeyName || selectedScopes.length === 0) return;

    const payload: Record<string, unknown> = {
      name: newKeyName,
      description: newKeyDescription || undefined,
      scopes: selectedScopes,
    };

    if (expiresIn !== 'never') {
      const days = parseInt(expiresIn);
      const dt = new Date();
      dt.setDate(dt.getDate() + days);
      payload.expires_at = dt.toISOString();
    }

    createMutation.mutate(payload);
  };

  const toggleScope = (scope: string) => {
    setSelectedScopes(prev =>
      prev.includes(scope) ? prev.filter(s => s !== scope) : [...prev, scope]
    );
  };

  return (
    <div className="max-w-4xl mx-auto p-6">
      <div className="flex items-center justify-between mb-6">
        <div>
          <h1 className="text-2xl font-bold text-gray-900">API Keys</h1>
          <p className="text-gray-500 text-sm mt-1">
            Manage programmatic access to the HealthTrack AI API
          </p>
        </div>
        <button
          onClick={() => setShowCreate(true)}
          className="px-4 py-2 bg-blue-600 text-white text-sm font-medium rounded-md hover:bg-blue-700"
        >
          Create API Key
        </button>
      </div>

      {/* New key reveal banner */}
      {newKey && (
        <div className="mb-6 bg-green-50 border border-green-200 rounded-lg p-4">
          <p className="text-sm font-semibold text-green-800 mb-2">
            API key created. Copy it now — it will not be shown again.
          </p>
          <div className="flex items-center gap-2">
            <code className="flex-1 bg-white border border-green-300 rounded px-3 py-2 text-sm font-mono text-gray-800 break-all">
              {newKey}
            </code>
            <button
              onClick={() => { navigator.clipboard.writeText(newKey); }}
              className="px-3 py-2 text-sm bg-green-600 text-white rounded hover:bg-green-700"
            >
              Copy
            </button>
          </div>
          <button
            onClick={() => setNewKey(null)}
            className="mt-2 text-xs text-green-700 underline"
          >
            I've saved this key
          </button>
        </div>
      )}

      {/* Create form */}
      {showCreate && (
        <div className="mb-6 bg-white border border-gray-200 rounded-lg p-5">
          <h2 className="text-base font-semibold text-gray-900 mb-4">New API Key</h2>
          <div className="space-y-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Name *</label>
              <input
                type="text"
                placeholder="e.g., Production Integration"
                value={newKeyName}
                onChange={e => setNewKeyName(e.target.value)}
                className="w-full border border-gray-300 rounded-md px-3 py-2 text-sm"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Description</label>
              <input
                type="text"
                placeholder="Optional description"
                value={newKeyDescription}
                onChange={e => setNewKeyDescription(e.target.value)}
                className="w-full border border-gray-300 rounded-md px-3 py-2 text-sm"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-2">
                Scopes * (select all that apply)
              </label>
              <div className="grid grid-cols-2 gap-2">
                {ALL_SCOPES.map(scope => (
                  <label key={scope.value} className="flex items-center gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      checked={selectedScopes.includes(scope.value)}
                      onChange={() => toggleScope(scope.value)}
                      className="h-4 w-4 text-blue-600"
                    />
                    {scope.label}
                  </label>
                ))}
              </div>
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Expiry</label>
              <select
                value={expiresIn}
                onChange={e => setExpiresIn(e.target.value)}
                className="border border-gray-300 rounded-md px-3 py-2 text-sm"
              >
                <option value="never">Never expires</option>
                <option value="30">30 days</option>
                <option value="90">90 days</option>
                <option value="365">1 year</option>
              </select>
            </div>
            <div className="flex gap-2">
              <button
                onClick={handleCreate}
                disabled={!newKeyName || selectedScopes.length === 0 || createMutation.isPending}
                className="px-4 py-2 bg-blue-600 text-white text-sm rounded-md hover:bg-blue-700 disabled:opacity-50"
              >
                {createMutation.isPending ? 'Creating...' : 'Create Key'}
              </button>
              <button
                onClick={() => setShowCreate(false)}
                className="px-4 py-2 text-sm text-gray-600 border border-gray-300 rounded-md hover:bg-gray-50"
              >
                Cancel
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Keys list */}
      {isLoading ? (
        <div className="text-center py-12 text-gray-400">Loading...</div>
      ) : keys.length === 0 ? (
        <div className="text-center py-12">
          <p className="text-gray-500 text-sm">No API keys yet. Create one to get started.</p>
        </div>
      ) : (
        <div className="space-y-3">
          {keys.map(key => (
            <ApiKeyRow
              key={key.id}
              apiKey={key}
              onRevoke={() => {
                if (confirm(`Revoke "${key.name}"? This cannot be undone.`)) {
                  revokeMutation.mutate(key.id);
                }
              }}
              onRotate={() => {
                if (confirm(`Rotate "${key.name}"? The current key will stop working immediately.`)) {
                  rotateMutation.mutate(key.id);
                }
              }}
            />
          ))}
        </div>
      )}
    </div>
  );
}

function ApiKeyRow({
  apiKey,
  onRevoke,
  onRotate,
}: {
  apiKey: ApiKey;
  onRevoke: () => void;
  onRotate: () => void;
}) {
  const lastUsed = apiKey.last_used_at
    ? new Date(apiKey.last_used_at).toLocaleDateString()
    : 'Never';

  const expires = apiKey.expires_at
    ? new Date(apiKey.expires_at).toLocaleDateString()
    : 'Never';

  return (
    <div className={`bg-white border rounded-lg p-4 ${!apiKey.active ? 'opacity-50' : ''}`}>
      <div className="flex items-start justify-between">
        <div>
          <div className="flex items-center gap-2">
            <span className="font-medium text-gray-900">{apiKey.name}</span>
            {!apiKey.active && (
              <span className="px-2 py-0.5 text-xs bg-red-100 text-red-700 rounded-full">Revoked</span>
            )}
          </div>
          <code className="text-xs text-gray-500 font-mono">{apiKey.key_prefix}</code>
          {apiKey.description && (
            <p className="text-xs text-gray-400 mt-0.5">{apiKey.description}</p>
          )}
          <div className="flex flex-wrap gap-1 mt-2">
            {apiKey.scopes.map(scope => (
              <span key={scope} className="px-2 py-0.5 text-xs bg-blue-50 text-blue-700 rounded">
                {scope}
              </span>
            ))}
          </div>
          <div className="flex gap-4 mt-2 text-xs text-gray-400">
            <span>Last used: {lastUsed}</span>
            <span>Expires: {expires}</span>
            <span>Created: {new Date(apiKey.inserted_at).toLocaleDateString()}</span>
          </div>
        </div>
        {apiKey.active && (
          <div className="flex gap-2 ml-4">
            <button
              onClick={onRotate}
              className="text-xs px-3 py-1.5 border border-amber-300 text-amber-700 rounded hover:bg-amber-50"
            >
              Rotate
            </button>
            <button
              onClick={onRevoke}
              className="text-xs px-3 py-1.5 border border-red-300 text-red-700 rounded hover:bg-red-50"
            >
              Revoke
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
