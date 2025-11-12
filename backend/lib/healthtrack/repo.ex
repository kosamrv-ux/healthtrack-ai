defmodule Healthtrack.Repo do
  use Ecto.Repo,
    otp_app: :healthtrack,
    adapter: Ecto.Adapters.Postgres

  @doc """
  Run a function in a transaction, returning {:ok, result} or {:error, reason}.
  Any exception raised inside will roll back the transaction and re-raise.
  """
  def transact(fun) when is_function(fun, 0) do
    transaction(fn ->
      case fun.() do
        {:ok, result} -> result
        {:error, reason} -> rollback(reason)
        result -> result
      end
    end)
  end

  @doc """
  Paginate a query using offset-based pagination.
  Returns %{entries: list, total: integer, page: integer, per_page: integer, total_pages: integer}
  """
  def paginate(query, page, per_page) when page >= 1 and per_page >= 1 do
    total = aggregate(query, :count, :id)
    total_pages = ceil(total / per_page)
    offset = (page - 1) * per_page

    entries =
      query
      |> limit(^per_page)
      |> offset(^offset)
      |> all()

    %{
      entries: entries,
      total: total,
      page: page,
      per_page: per_page,
      total_pages: total_pages
    }
  end
end
