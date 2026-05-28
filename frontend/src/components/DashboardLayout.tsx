/**
 * DashboardLayout
 *
 * Responsive layout shell for the clinician dashboard.
 *
 * Bug fix (2026-05-24): On mobile (< 768px) the sidebar was overlapping the
 * main content area because it used `position: fixed` with `width: 256px`
 * but the main content's `margin-left: 256px` was not applied responsively.
 * On iPad Pro in landscape the stat cards wrapped at 3 columns creating an
 * orphaned single card on the last row with 100% width — looked broken.
 *
 * Also: the alert badge on the sidebar was not visible on mobile because the
 * sidebar collapsed but the badge had no mobile-equivalent in the top nav.
 *
 * Fixes:
 * 1. Sidebar becomes a bottom sheet drawer on mobile (< lg)
 * 2. Overlay backdrop closes sidebar on tap outside
 * 3. Alert count appears in top nav bar on mobile
 * 4. Stat cards use grid with responsive column count (1 → 2 → 4)
 */

import React, { useState, useEffect, useCallback } from 'react';
import { Link, useLocation, Outlet } from 'react-router-dom';
import {
  HomeIcon,
  UserGroupIcon,
  BellAlertIcon,
  Cog6ToothIcon,
  KeyIcon,
  DocumentTextIcon,
  Bars3Icon,
  XMarkIcon,
} from '@heroicons/react/24/outline';
import { useAlertQueue } from '../hooks/useAlertQueue';

interface NavItem {
  label: string;
  href: string;
  icon: React.ComponentType<{ className?: string }>;
  badge?: number;
}

function useNavItems() {
  const { counts } = useAlertQueue();

  const items: NavItem[] = [
    { label: 'Dashboard',       href: '/',               icon: HomeIcon },
    { label: 'Patients',        href: '/patients',       icon: UserGroupIcon },
    { label: 'Alert Queue',     href: '/alerts',         icon: BellAlertIcon, badge: counts.critical + counts.high },
    { label: 'API Keys',        href: '/settings/api-keys',  icon: KeyIcon },
    { label: 'Audit Log',       href: '/settings/audit',     icon: DocumentTextIcon },
    { label: 'Org Settings',    href: '/settings/org',       icon: Cog6ToothIcon },
  ];

  return items;
}

export function DashboardLayout() {
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const location = useLocation();
  const navItems = useNavItems();

  // Close sidebar on route change (mobile)
  useEffect(() => {
    setSidebarOpen(false);
  }, [location.pathname]);

  // Close on Escape key
  useEffect(() => {
    const handleKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setSidebarOpen(false);
    };
    document.addEventListener('keydown', handleKey);
    return () => document.removeEventListener('keydown', handleKey);
  }, []);

  const totalAlerts = navItems.find(n => n.href === '/alerts')?.badge ?? 0;

  return (
    <div className="min-h-screen bg-gray-50">
      {/* Mobile top bar */}
      <div className="lg:hidden sticky top-0 z-40 bg-white border-b border-gray-200 px-4 py-3 flex items-center justify-between">
        <div className="flex items-center gap-2">
          <img src="/logo.svg" alt="HealthTrack AI" className="h-7 w-7" />
          <span className="font-semibold text-gray-900 text-sm">HealthTrack AI</span>
        </div>
        <div className="flex items-center gap-3">
          {/* Fix 3: Alert count in top bar on mobile */}
          {totalAlerts > 0 && (
            <Link to="/alerts" className="relative">
              <BellAlertIcon className="h-6 w-6 text-red-500" />
              <span className="absolute -top-1 -right-1 bg-red-500 text-white text-xs rounded-full h-4 w-4 flex items-center justify-center">
                {totalAlerts > 9 ? '9+' : totalAlerts}
              </span>
            </Link>
          )}
          <button
            onClick={() => setSidebarOpen(true)}
            className="p-1 rounded-md text-gray-500 hover:text-gray-700"
            aria-label="Open menu"
          >
            <Bars3Icon className="h-6 w-6" />
          </button>
        </div>
      </div>

      {/* Fix 1: Mobile sidebar as overlay drawer */}
      {sidebarOpen && (
        /* Fix 2: Backdrop */
        <div
          className="fixed inset-0 z-50 lg:hidden"
          onClick={() => setSidebarOpen(false)}
          aria-hidden="true"
        >
          <div className="absolute inset-0 bg-gray-600 opacity-50" />
        </div>
      )}

      {/* Sidebar */}
      <div
        className={`
          fixed top-0 left-0 z-50 h-full w-64 bg-white border-r border-gray-200
          transform transition-transform duration-200 ease-in-out
          ${sidebarOpen ? 'translate-x-0' : '-translate-x-full'}
          lg:translate-x-0
        `}
        aria-label="Sidebar navigation"
      >
        {/* Logo */}
        <div className="flex items-center justify-between p-4 border-b border-gray-100">
          <div className="flex items-center gap-2">
            <img src="/logo.svg" alt="HealthTrack AI" className="h-8 w-8" />
            <span className="font-semibold text-gray-900">HealthTrack AI</span>
          </div>
          <button
            onClick={() => setSidebarOpen(false)}
            className="lg:hidden p-1 text-gray-400 hover:text-gray-600"
          >
            <XMarkIcon className="h-5 w-5" />
          </button>
        </div>

        {/* Nav */}
        <nav className="p-3 space-y-1" aria-label="Main navigation">
          {navItems.map(item => {
            const isActive = location.pathname === item.href ||
              (item.href !== '/' && location.pathname.startsWith(item.href));

            return (
              <Link
                key={item.href}
                to={item.href}
                className={`
                  flex items-center gap-3 px-3 py-2 rounded-lg text-sm font-medium transition-colors
                  ${isActive
                    ? 'bg-blue-50 text-blue-700'
                    : 'text-gray-600 hover:bg-gray-50 hover:text-gray-900'}
                `}
                aria-current={isActive ? 'page' : undefined}
              >
                <item.icon className={`h-5 w-5 flex-shrink-0 ${isActive ? 'text-blue-600' : 'text-gray-400'}`} />
                <span className="flex-1">{item.label}</span>
                {item.badge != null && item.badge > 0 && (
                  <span className="bg-red-500 text-white text-xs rounded-full px-1.5 py-0.5 min-w-[1.25rem] text-center">
                    {item.badge > 99 ? '99+' : item.badge}
                  </span>
                )}
              </Link>
            );
          })}
        </nav>
      </div>

      {/* Main content — Fix 1: margin-left only on lg+ */}
      <main className="lg:ml-64 min-h-screen">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-6">
          <Outlet />
        </div>
      </main>
    </div>
  );
}

/**
 * Fix 4: Responsive stat card grid — 1 col mobile, 2 tablet, 4 desktop
 */
export function StatCardGrid({ children }: { children: React.ReactNode }) {
  return (
    <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
      {children}
    </div>
  );
}
