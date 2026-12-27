# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigrationWeb.Live.Admin.Dashboard.LeaveGuard do
  @moduledoc """
  Asks "Discard your changes?" before the Migration page is left while its New import form holds
  answers or a chosen file: by a link of the menu, the browser's Back and Forward, and a closed tab,
  which the browser asks about in its own words.

  Closing the window asks nothing, as it loses nothing: the form keeps its answers and its step until
  a run starts or Start over is pressed.

  What counts as a change and the question are the core's (`MishkaCmsCoreWeb.Live.Admin.Windows` and
  `Ask`), and the browser's half is `PbLeaveGuard`, the guard of the admin's own bundle
  (`mishka_cms_builder`), as no `Phoenix.LiveView.JS` command hears a link of another part of the
  page or a tab that closes.

      def mount(_params, _session, socket), do: {:ok, LeaveGuard.attach(socket, "my-form")}

      <.live_component module={MishkaGervaz.Form.Web.Live} id="my-form" notify_dirty ... />

      <LeaveGuard.guard question={@question} changed?={Windows.inline_dirty?(assigns)} />
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  import Phoenix.LiveView,
    only: [
      attach_hook: 4,
      navigation_type: 2,
      push_event: 3,
      push_navigate: 2,
      push_patch: 2,
      redirect: 2
    ]

  alias MishkaCmsCoreWeb.Live.Admin.{Ask, Windows}

  @decide :migration_leave_page

  @doc "Counts the changes of the form with the component id `form_id`, and answers a held link."
  @spec attach(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def attach(socket, form_id) do
    socket
    |> Windows.attach(inline: [form_id])
    |> attach_hook(:migration_leave_guard, :handle_event, &leaving/3)
    |> attach_hook(:migration_leave_guard, :handle_info, &decided/2)
  end

  attr :question, :any, required: true, doc: "the page's `@question`"
  attr :changed?, :boolean, required: true, doc: "whether the form holds changes"

  @doc "The browser's half, armed while the form holds changes, and the question. Drawn last."
  @spec guard(map()) :: Phoenix.LiveView.Rendered.t()
  def guard(assigns) do
    ~H"""
    <span
      id="migration-leave-guard"
      phx-hook="PbLeaveGuard"
      data-armed={to_string(@changed? and is_nil(@question))}
      data-asking={to_string(not is_nil(@question))}
      data-forms="true"
      hidden
    ></span>
    <Ask.window question={@question} />
    """
  end

  @doc "What the question says is lost."
  @spec lost() :: String.t()
  def lost, do: gettext("What you typed or chose for the new import is lost.")

  # The address comes from the browser, so only a path of this site is opened. It is decided one
  # message later, after the form has said that a change made right before the press holds.
  defp leaving("leaving", %{"to" => "/" <> rest = to} = params, socket) do
    unless String.starts_with?(rest, "/") or String.contains?(rest, "\\"),
      do: send(self(), {@decide, to, params})

    {:halt, socket}
  end

  defp leaving("leaving", _nowhere, socket), do: {:halt, socket}
  defp leaving(_event, _params, socket), do: {:cont, socket}

  defp decided({@decide, to, params}, socket) do
    case Windows.inline_dirty?(socket.assigns) and not stays?(socket, to, params) do
      true ->
        {:halt, Ask.discard(socket, lost(), &go(&1, to, params))}

      false ->
        {:halt, go(socket, to, params)}
    end
  end

  defp decided(_message, socket), do: {:cont, socket}

  # A link that only changes the page's own address, such as another page of the runs, keeps the form.
  defp stays?(socket, to, %{"patch" => true}), do: navigation_type(socket, to) == :patch
  defp stays?(_socket, _to, _params), do: false

  defp go(socket, _to, %{"step" => true}), do: push_event(socket, "pb:leave-step", %{})

  # A page of another `live_session` is a page load.
  defp go(socket, to, params) do
    case {navigation_type(socket, to), params} do
      {:href, _params} -> redirect(socket, to: to)
      {:patch, %{"patch" => true}} -> push_patch(socket, to: to)
      _live -> push_navigate(socket, to: to)
    end
  end
end
