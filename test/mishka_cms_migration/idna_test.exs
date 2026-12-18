# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.IdnaTest do
  @moduledoc """
  International domain names in the migration: a run's source host is kept in its ACE (`xn--`)
  form whichever way an admin writes it, so the Unicode and the ACE spelling of a site are one
  host, a malformed name is refused in words, and an address in Unicode is compared with the run's
  host, reached and downloaded through its ACE host. The conversion is the core's
  `MishkaCmsCore.Runtime.Idna`.
  """
  use MishkaCmsMigration.DataCase, async: false

  alias MishkaCmsCore.Runtime.Idna
  alias MishkaCmsMigration.MigrationRun
  alias MishkaCmsMigration.Resources.Changes.SourceFile
  alias MishkaCmsMigration.Source

  @ace "xn--bcher-kva.de"
  @export """
  <?xml version="1.0" encoding="UTF-8"?>
  <rss version="2.0" xmlns:wp="http://wordpress.org/export/1.2/">
  <channel>
  <title>Small blog</title>
  <link>https://small.example.com/</link>
  <wp:wxr_version>1.2</wp:wxr_version>
  </channel>
  </rss>
  """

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

  describe "the host of an address" do
    test "of a run is taken in ACE form from a connection address written in Unicode", %{
      site: site,
      admin: admin
    } do
      connection = %{"url" => " https://Bücher.de:8443/blog ", "items" => %{}}
      run = create_run!(site, admin, %{}, %{source_host: nil, connection: connection})

      assert run.source_host == @ace <> ":8443"
    end

    test "is in ACE form, with its port, whichever way the address is written" do
      for url <- ["https://Bücher.de:8443/a.png", "https://xn--BCHER-kva.de:8443/a.png"],
          do: assert(Source.url_host(%{"url" => url}) == @ace <> ":8443", url)

      assert Source.url_host(%{"url" => "https://bücher.de/a.png"}) == @ace
      assert Source.url_host(%{"url" => "https://Old.Example.com/a.png"}) == "old.example.com"
    end

    test "is none when the name in the address is not valid" do
      assert Source.url_host(%{"url" => "https://a_b.bücher.de/a.png"}) == nil
    end

    test "is told apart from a look-alike, which keeps its own host" do
      assert Source.url_host(%{"url" => "https://аррӏе.com/a.png"}) == "xn--80ak6aa92e.com"
    end
  end

  describe "an address that is reached" do
    test "is reached at its ACE host when the node allows private addresses" do
      assert {:ok, %{url: "https://" <> @ace <> "/files/a.png", connect_options: []}} =
               Source.reach("https://Bücher.de/files/a.png", %{})
    end

    test "is refused in words when its name is not valid" do
      assert {:error, {:unsafe_address, sentence}} =
               Source.reach("https://a_b.bücher.de/files/a.png", %{})

      assert sentence == Idna.message(:disallowed)
    end
  end

  describe "an export file handed by an address in Unicode" do
    test "is downloaded from its ACE host", %{site: site, admin: admin} do
      test = self()

      Req.Test.stub(SourceFile, fn conn ->
        send(test, {:asked, conn.host, conn.request_path})

        conn
        |> Plug.Conn.put_resp_content_type("text/xml")
        |> Plug.Conn.send_resp(200, @export)
      end)

      assert {:ok, run} =
               MishkaCmsMigration.create_run(
                 %{source: "wordpress_file", file_address: "https://Bücher.de/export.xml"},
                 actor: admin,
                 tenant: site.id
               )

      on_exit(fn -> File.rm(run.connection["file"]) end)

      assert_received {:asked, @ace, "/export.xml"}
      assert File.read!(run.connection["file"]) == @export
    end
  end
end
