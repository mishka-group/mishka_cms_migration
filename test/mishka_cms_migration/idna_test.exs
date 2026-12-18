# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.IdnaTest do
  @moduledoc """
  International domain names in the migration: a run's source host is kept in its ACE (`xn--`)
  form whichever way an admin writes it, so the Unicode and the ACE spelling of a site are one
  host and a malformed name is refused in words. The conversion is the core's
  `MishkaCmsCore.Runtime.Idna`.
  """
  use MishkaCmsMigration.DataCase, async: false

  alias MishkaCmsCore.Runtime.Idna
  alias MishkaCmsMigration.MigrationRun

  @ace "xn--bcher-kva.de"
  setup do
    for {plugin, event} <- fake_plugins(), do: register_plugin!(plugin, event)

    site = create_site!()
    %{site: site, admin: migration_admin!(site)}
  end

  defp source_hosts(errors),
    do: for(%{field: :source_host, message: message} <- errors, do: message)

  describe "a run's source host" do
    test "is stored in ACE form, so the Unicode and the ACE spelling are one host", %{
      site: site,
      admin: admin
    } do
      spellings = ["Bücher.de", @ace, " BÜCHER.DE ", "bücher.de."]

      assert spellings
             |> Enum.map(&create_run!(site, admin, %{}, %{source_host: &1}).source_host)
             |> Enum.uniq() == [@ace]

      assert create_run!(site, admin, %{}, %{source_host: "Bücher.de:8443"}).source_host ==
               @ace <> ":8443"
    end

    test "is stored in ACE form when a master creates the run", %{site: site} do
      master = create_user_with_permissions!(["admin:dashboard:migration"])

      run =
        MigrationRun
        |> Ash.Changeset.for_create(
          :master_create,
          %{
            site_id: site.id,
            source: "fake",
            source_host: "bücher.de",
            connection: %{"items" => %{}},
            secret: "letmein"
          },
          actor: master
        )
        |> Ash.create!()

      assert run.source_host == @ace
    end

    test "is refused with a sentence when its name is not valid", %{site: site, admin: admin} do
      for {host, reason} <- [{"xn--zz.com", :punycode_invalid}, {"ab--cd.com", :hyphen_violation}] do
        assert {:error, %Ash.Error.Invalid{errors: errors}} =
                 MishkaCmsMigration.create_run(
                   %{source: "fake", source_host: host, connection: %{"items" => %{}}},
                   actor: admin,
                   tenant: site.id
                 )

        assert source_hosts(errors) == [Idna.message(reason)], host
      end

      assert [] == Ash.read!(MigrationRun, actor: admin, tenant: site.id)
    end
  end
end
