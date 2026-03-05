defmodule Healthtrack.Repo.Pagination do
  @moduledoc """
  Cursor-based and offset-based pagination helpers for Ecto queries.

  ## Why cursor-based?

  Offset pagination (`LIMIT n OFFSET k`) is O(n+k) on the DB side — PostgreSQL
  must scan and discard the first k rows. For the vitals timeline (millions of
  rows per patient) this becomes unacceptably slow past page 20.

  Cursor pagination encodes the last-seen `recorded_at` + `id` pair into an
  opaque base64 token. The next page query uses `WHERE (recorded_at, id) < ($1, $2)`
  which hits the composite index directly — O(log n) regardless of page number.

  ## Usage

      # Offset pagination (patient list — relatively small, simple)
      Healthtrack.Repo.paginate(query, page: 2, per_page: 25)
      # => %{entries: [...], page: 2, per_page: 25, total: 143, total_pages: 6}

      # Cursor pagination (vitals — large, append-only)
      Healthtrack.Repo.paginate_cursor(query, cursor: nil, limit: 50)
      # => %{entries: [...], next_cursor: "eyJpZCI6...base64...", has_more: true}

      # Next page:
      Healthtrack.Repo.paginate_cursor(query, cursor: "eyJpZCI6...", limit: 50)
  """

  import Ecto.Query

  @max_per_page 100
  @default_per_page 25

  # ---------------------------------------------------------------------------
  # Offset pagination
  # ---------------------------------------------------------------------------

  @spec paginate(Ecto.Query.t(), keyword()) :: map()
  def paginate(query, opts) do
    page = max(1, Keyword.get(opts, :page, 1))
    per_page = opts |> Keyword.get(:per_page, @default_per_page) |> min(@max_per_page)
    offset = (page - 1) * per_page

    total = Healthtrack.Repo.aggregate(query, :count)

    entries =
      query
      |> limit(^per_page)
      |> offset(^offset)
      |> Healthtrack.Repo.all()

    %{
      entries: entries,
      page: page,
      per_page: per_page,
      total: total,
      total_pages: ceil(total / per_page)
    }
  end

  # ---------------------------------------------------------------------------
  # Cursor pagination (keyset / seek method)
  # ---------------------------------------------------------------------------

  @spec paginate_cursor(Ecto.Query.t(), keyword()) :: map()
  def paginate_cursor(query, opts) do
    limit = opts |> Keyword.get(:limit, @default_per_page) |> min(@max_per_page)
    cursor = Keyword.get(opts, :cursor)

    query_with_cursor =
      case decode_cursor(cursor) do
        nil ->
          query

        {recorded_at, last_id} ->
          # Seek past the cursor using the composite index
          where(query, [r],
            r.recorded_at < ^recorded_at or
              (r.recorded_at == ^recorded_at and r.id < ^last_id)
          )
      end

    # Fetch one extra row to determine has_more
    entries =
      query_with_cursor
      |> limit(^(limit + 1))
      |> Healthtrack.Repo.all()

    has_more = length(entries) > limit
    page_entries = Enum.take(entries, limit)

    next_cursor =
      if has_more do
        last = List.last(page_entries)
        encode_cursor(last.recorded_at, last.id)
      else
        nil
      end

    %{
      entries: page_entries,
      next_cursor: next_cursor,
      has_more: has_more,
      limit: limit
    }
  end

  # ---------------------------------------------------------------------------
  # Cursor encoding / decoding
  # ---------------------------------------------------------------------------

  # Cursor format: base64(json({"t": iso8601, "id": uuid}))
  # Opaque to clients — internal format may change without notice.

  defp encode_cursor(%DateTime{} = recorded_at, id) do
    payload = Jason.encode!(%{"t" => DateTime.to_iso8601(recorded_at), "id" => id})
    Base.url_encode64(payload, padding: false)
  end

  defp decode_cursor(nil), do: nil

  defp decode_cursor(token) when is_binary(token) do
    with {:ok, json} <- Base.url_decode64(token, padding: false),
         {:ok, %{"t" => t, "id" => id}} <- Jason.decode(json),
         {:ok, recorded_at, _} <- DateTime.from_iso8601(t) do
      {recorded_at, id}
    else
      _ -> nil
    end
  end
end
