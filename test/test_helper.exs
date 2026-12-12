# Tests drop and rewrite data: never point them at a shared database (bead idavoll-jnj).
repo_host = Idavoll.Repo.config()[:hostname]

unless repo_host in ["localhost", "127.0.0.1", "::1"] or
         System.get_env("ALLOW_REMOTE_TEST_DB") == "1" do
  raise "tests refuse the database host #{inspect(repo_host)}; set ALLOW_REMOTE_TEST_DB=1 if you really mean it"
end

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Idavoll.Repo, :manual)
