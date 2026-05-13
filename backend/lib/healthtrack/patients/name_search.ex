defmodule Healthtrack.Patients.NameSearch do
  @moduledoc """
  Normalized patient name search with Unicode/encoding fixes.

  Production bug (discovered 2026-05-10 via customer support ticket):
  Patients with names containing diacritics (e.g., "Müller", "García",
  "Nguyen") were not found when searched with ASCII approximations
  ("Muller", "Garcia") or when the EHR import had stripped diacritics.
  The previous `ilike` query did strict byte matching.

  Additionally, the search was treating the `%` character in a user's query
  as a SQL wildcard, causing all records to match when a nurse searched for
  "100%" (trying to find a patient with that in their notes).

  Fixes applied:
  1. Unicode normalization (NFC → NFKD → ASCII approximation) via unaccent()
     PostgreSQL extension
  2. Escape `%` and `_` in user-supplied search terms before building LIKE
  3. Minimum 2-character search requirement to avoid full-table scans

  Requires: CREATE EXTENSION IF NOT EXISTS unaccent; (added in migration)
  """

  import Ecto.Query
  alias Healthtrack.Patients.Patient

  @min_query_length 2

  @doc """
  Applies name/MRN search to a patient query.
  Handles Unicode normalization and SQL wildcard escaping.
  """
  def apply_search(query, nil), do: query
  def apply_search(query, ""), do: query

  def apply_search(query, search_term) when byte_size(search_term) < @min_query_length do
    # Don't search on single characters — returns too many results and stresses DB
    query
  end

  def apply_search(query, search_term) do
    escaped = escape_sql_wildcards(search_term)
    normalized = normalize_term(escaped)
    like_pattern = "%#{normalized}%"

    where(query, [p],
      # Use unaccent() on both sides for diacritic-insensitive matching
      fragment("unaccent(lower(?)) ILIKE unaccent(lower(?))", p.first_name, ^like_pattern)
      or fragment("unaccent(lower(?)) ILIKE unaccent(lower(?))", p.last_name, ^like_pattern)
      or fragment(
        "unaccent(lower(? || ' ' || ?)) ILIKE unaccent(lower(?))",
        p.first_name, p.last_name, ^like_pattern
      )
      or ilike(p.mrn, ^like_pattern)
    )
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  # Escape SQL wildcard characters so user input is treated as literal
  defp escape_sql_wildcards(term) do
    term
    |> String.replace("\\", "\\\\")
    |> String.replace("%", "\\%")
    |> String.replace("_", "\\_")
  end

  # Strip leading/trailing whitespace and collapse internal whitespace
  defp normalize_term(term) do
    term
    |> String.trim()
    |> String.replace(~r/\s+/, " ")
  end
end
