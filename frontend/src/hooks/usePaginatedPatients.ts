/**
 * usePaginatedPatients
 *
 * Replaces the inline pagination logic previously in PatientListPage that had
 * two bugs discovered in production:
 *
 * Bug 1: On the last page, if the user deleted a patient and the page became
 * empty, the UI showed an empty list with no way to go back. The hook now
 * detects a stale page (current_page > total_pages after a refetch) and
 * automatically resets to the last valid page.
 *
 * Bug 2: Rapidly clicking "Next" sent multiple concurrent requests, and the
 * last response to arrive (not necessarily the last page requested) would win,
 * causing the list to jump to unexpected pages. Fixed by tracking a request
 * sequence number and ignoring stale responses.
 *
 * Bug 3: Search debounce wasn't resetting the page to 1, so searching for a
 * term with few results on page 5 returned an empty list. Fixed by resetting
 * page to 1 on query change.
 */

import { useState, useEffect, useRef, useCallback } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { api } from '../api/client';

export interface Patient {
  id: string;
  full_name: string;
  first_name: string;
  last_name: string;
  date_of_birth: string | null;
  mrn: string;
  status: string;
  risk_score: number | null;
  risk_level: 'high' | 'medium' | 'low' | 'unknown';
  assigned_doctor_id: string | null;
  last_vital_at: string | null;
  inserted_at: string;
  updated_at: string;
}

export interface PaginationMeta {
  total: number;
  page: number;
  per_page: number;
  total_pages: number;
}

interface Filters {
  status?: string;
  risk_level?: string;
  assigned_doctor_id?: string;
  q?: string;
}

interface UsePaginatedPatientsResult {
  patients: Patient[];
  meta: PaginationMeta | null;
  isLoading: boolean;
  isError: boolean;
  page: number;
  setPage: (page: number) => void;
  perPage: number;
  setPerPage: (n: number) => void;
  filters: Filters;
  setFilters: (f: Filters) => void;
  refetch: () => void;
}

const DEFAULT_PER_PAGE = 25;

export function usePaginatedPatients(): UsePaginatedPatientsResult {
  const [page, setPageRaw] = useState(1);
  const [perPage, setPerPage] = useState(DEFAULT_PER_PAGE);
  const [filters, setFiltersRaw] = useState<Filters>({});
  const queryClient = useQueryClient();

  // Fix Bug 2: track sequence to detect stale responses
  const seqRef = useRef(0);

  // Build query params
  const params = new URLSearchParams({
    page: String(page),
    per_page: String(perPage),
  });
  if (filters.status) params.set('status', filters.status);
  if (filters.risk_level) params.set('risk_level', filters.risk_level);
  if (filters.assigned_doctor_id) params.set('assigned_doctor_id', filters.assigned_doctor_id);
  if (filters.q) params.set('q', filters.q);

  const queryKey = ['patients-v2', page, perPage, filters];

  const { data, isLoading, isError, refetch } = useQuery({
    queryKey,
    queryFn: async () => {
      const seq = ++seqRef.current;
      const res = await api.get<{ items: Patient[]; meta: PaginationMeta }>(
        `/api/v2/patients?${params.toString()}`
      );
      // Fix Bug 2: discard stale responses
      if (seq !== seqRef.current) {
        throw new Error('stale_response');
      }
      return res.data;
    },
    staleTime: 30_000,
    retry: (count, err) => {
      if ((err as Error).message === 'stale_response') return false;
      return count < 2;
    },
  });

  // Fix Bug 1: auto-reset to last valid page if current page is beyond total
  useEffect(() => {
    if (data?.meta && page > data.meta.total_pages && data.meta.total_pages > 0) {
      setPageRaw(data.meta.total_pages);
    }
  }, [data?.meta, page]);

  const setPage = useCallback((p: number) => {
    setPageRaw(p);
  }, []);

  // Fix Bug 3: reset page to 1 when filters change
  const setFilters = useCallback((f: Filters) => {
    setFiltersRaw(f);
    setPageRaw(1);
  }, []);

  return {
    patients: data?.items ?? [],
    meta: data?.meta ?? null,
    isLoading,
    isError,
    page,
    setPage,
    perPage,
    setPerPage,
    filters,
    setFilters,
    refetch,
  };
}
