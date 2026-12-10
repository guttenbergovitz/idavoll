defmodule Idavoll.Audit.Paper do
  @moduledoc """
  Shared `paper_trail` settings for audited resources (domain model, section 4).

      use Idavoll.Audit.Paper, ignore: [:content]
  """

  defmacro __using__(opts) do
    ignore = Keyword.get(opts, :ignore, [])

    quote do
      paper_trail do
        change_tracking_mode(:changes_only)
        store_action_name?(true)
        # No FK to the source row: history must survive removals (as in Ravner).
        reference_source?(false)
        ignore_attributes([:inserted_at, :updated_at | unquote(ignore)])
        mixin(Idavoll.Audit.VersionActor)
        metadata(:channel, :string, allow_nil?: true)
        metadata(:request_id, :string, allow_nil?: true)
        # Action details that are not attributes, for example the teams an asset was shared with.
        metadata(:details, :map, allow_nil?: true)
      end
    end
  end
end
