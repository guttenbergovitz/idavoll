defmodule IdavollWeb.TeamsLive do
  @moduledoc """
  "My Team": teams, their members, and membership management.
  Buttons are hints only; Ash policies decide every change (ADR 0006, threat model T5).
  """
  use IdavollWeb, :live_view

  alias Idavoll.Accounts

  @roles %{"member" => :member, "maintainer" => :maintainer}

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    {:ok, teams} = Accounts.list_teams(scope)

    {:ok,
     socket
     |> assign(:page_title, "My Team")
     |> assign(:admin?, Accounts.User.governance_admin?(scope.user))
     |> assign(:team_count, length(teams))
     |> assign(:users_by_id, users_by_id(teams))
     |> assign_team_form()
     |> stream(:teams, teams)}
  end

  @impl true
  def handle_event("validate_team", %{"team" => params}, socket) do
    {:noreply,
     assign(socket, :team_form, AshPhoenix.Form.validate(socket.assigns.team_form, params))}
  end

  def handle_event("create_team", %{"team" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.team_form, params: params) do
      {:ok, team} ->
        {:noreply,
         socket
         |> put_flash(:info, "Team #{team.name} created.")
         |> update(:team_count, &(&1 + 1))
         |> assign_team_form()
         |> refresh_team(team.id)}

      {:error, form} ->
        {:noreply, assign(socket, :team_form, form)}
    end
  end

  def handle_event(
        "add_member",
        %{"team_id" => team_id, "email" => email, "role" => role},
        socket
      ) do
    scope = socket.assigns.current_scope

    case Accounts.add_member(scope, team_id, String.trim(email), Map.get(@roles, role, :member)) do
      {:ok, _membership} ->
        {:noreply, socket |> put_flash(:info, "Member added.") |> refresh_team(team_id)}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, error_message(reason))}
    end
  end

  def handle_event(
        "remove_member",
        %{"team_id" => team_id, "membership_id" => membership_id},
        socket
      ) do
    scope = socket.assigns.current_scope

    with {:ok, team} when not is_nil(team) <- Accounts.get_team(scope, team_id),
         %{} = membership <- Enum.find(team.memberships, &(&1.id == membership_id)),
         :ok <- Accounts.remove_member(scope, membership) do
      {:noreply, socket |> put_flash(:info, "Member removed.") |> refresh_team(team_id)}
    else
      {:error, reason} -> {:noreply, put_flash(socket, :error, error_message(reason))}
      _ -> {:noreply, put_flash(socket, :error, "That member no longer exists.")}
    end
  end

  defp refresh_team(socket, team_id) do
    {:ok, team} = Accounts.get_team(socket.assigns.current_scope, team_id)

    socket
    |> update(:users_by_id, &Map.merge(&1, users_by_id([team])))
    |> stream_insert(:teams, team)
  end

  defp assign_team_form(socket) do
    if socket.assigns.admin?,
      do:
        assign(
          socket,
          :team_form,
          to_form(Accounts.create_team_form(socket.assigns.current_scope))
        ),
      else: assign(socket, :team_form, nil)
  end

  defp users_by_id(teams) do
    teams
    |> Enum.flat_map(& &1.memberships)
    |> Enum.map(& &1.user_id)
    |> Enum.uniq()
    |> Accounts.list_users_by_ids()
    |> Map.new(&{&1.id, &1})
  end

  defp error_message(:user_not_found), do: "Nobody with that email has signed in yet."
  defp error_message(%Ash.Error.Forbidden{}), do: "You cannot manage this team."

  defp error_message(%Ash.Error.Invalid{} = error) do
    if Enum.any?(error.errors, &match?(%Ash.Error.Changes.InvalidChanges{}, &1)) or
         String.contains?(Exception.message(error), "unique"),
       do: "That person is already a member.",
       else: "That change is not valid."
  end

  defp error_message(_), do: "Something went wrong. Try again."

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:teams}>
      <section class="mx-auto max-w-6xl px-6 py-16">
        <p class="mb-6 text-2xs font-normal uppercase tracking-[0.25em] text-neutral-500">
          My Team
        </p>
        <h1 class="mb-4 text-4xl font-thin tracking-tight">Teams</h1>
        <p class="mb-12 max-w-xl text-sm font-light leading-relaxed text-neutral-500 dark:text-neutral-400">
          Assets can be shared with teams. Maintainers decide who belongs to their team.
        </p>

        <.form
          :if={@team_form}
          for={@team_form}
          id="create-team-form"
          phx-change="validate_team"
          phx-submit="create_team"
          class="mb-12 flex flex-col gap-3 border border-neutral-200 p-6 sm:flex-row sm:items-end dark:border-neutral-800"
        >
          <div class="flex-1">
            <.input field={@team_form[:name]} label="New team" placeholder="Finance" />
          </div>
          <div class="mb-4"><.button variant="primary">Create team</.button></div>
        </.form>

        <p :if={@team_count == 0} id="teams-empty" class="text-sm font-light text-neutral-500">
          No teams yet.<span :if={!@admin?}> A governance administrator creates them.</span>
        </p>

        <div id="teams" phx-update="stream" class="space-y-8">
          <article
            :for={{dom_id, team} <- @streams.teams}
            id={dom_id}
            class="border border-neutral-200 dark:border-neutral-800"
          >
            <header class="flex items-center justify-between border-b border-neutral-200 px-6 py-4 dark:border-neutral-800">
              <h2 class="text-xl font-thin tracking-tight">{team.name}</h2>
              <span class="text-2xs uppercase tracking-widest text-neutral-400">
                {member_count(team.memberships)}
              </span>
            </header>

            <ul class="divide-y divide-neutral-100 dark:divide-neutral-800">
              <li :if={team.memberships == []} class="px-6 py-4 text-sm font-light text-neutral-500">
                No members yet.
              </li>
              <li
                :for={m <- Enum.sort_by(team.memberships, &(&1.role != :maintainer))}
                id={"membership-#{m.id}"}
                class="flex items-center justify-between gap-4 px-6 py-3"
              >
                <div class="min-w-0">
                  <p class="truncate text-sm">{member_name(@users_by_id, m.user_id)}</p>
                  <p class="truncate text-xs font-light text-neutral-500">
                    {member_email(@users_by_id, m.user_id)}
                  </p>
                </div>
                <div class="flex items-center gap-4">
                  <span class={[
                    "border px-2 py-0.5 text-2xs uppercase tracking-widest",
                    m.role == :maintainer &&
                      "border-neutral-500 text-neutral-600 dark:text-neutral-300",
                    m.role == :member && "border-neutral-200 text-neutral-400 dark:border-neutral-700"
                  ]}>
                    {m.role}
                  </span>
                  <button
                    :if={Accounts.can_manage_team?(@current_scope, team)}
                    id={"remove-#{m.id}"}
                    type="button"
                    phx-click="remove_member"
                    phx-value-team_id={team.id}
                    phx-value-membership_id={m.id}
                    data-confirm="Remove this member from the team?"
                    aria-label="Remove member"
                    class="cursor-pointer text-neutral-400 transition-colors hover:text-red-600"
                  >
                    <.icon name="lucide-user-minus" class="size-4" />
                  </button>
                </div>
              </li>
            </ul>

            <form
              :if={Accounts.can_manage_team?(@current_scope, team)}
              id={"add-member-#{team.id}"}
              phx-submit="add_member"
              class="flex flex-col gap-3 border-t border-neutral-200 px-6 py-4 sm:flex-row sm:items-center dark:border-neutral-800"
            >
              <input type="hidden" name="team_id" value={team.id} />
              <label class="sr-only" for={"add-email-#{team.id}"}>Email</label>
              <input
                id={"add-email-#{team.id}"}
                name="email"
                type="email"
                required
                placeholder="colleague@example.com"
                class="flex-1 border border-neutral-300 bg-white px-3 py-2 text-sm font-light outline-none focus:border-neutral-900 dark:border-neutral-700 dark:bg-neutral-900 dark:focus:border-neutral-100"
              />
              <label class="sr-only" for={"add-role-#{team.id}"}>Role</label>
              <select
                id={"add-role-#{team.id}"}
                name="role"
                class="border border-neutral-300 bg-white px-3 py-2 text-sm font-light dark:border-neutral-700 dark:bg-neutral-900"
              >
                <option value="member">Member</option>
                <option value="maintainer">Maintainer</option>
              </select>
              <.button>Add member</.button>
            </form>
          </article>
        </div>
      </section>
    </Layouts.app>
    """
  end

  defp member_count([_]), do: "1 member"
  defp member_count(memberships), do: "#{length(memberships)} members"

  defp member_name(users, id), do: (users[id] && users[id].display_name) || "Unknown user"
  defp member_email(users, id), do: (users[id] && users[id].email) || ""
end
