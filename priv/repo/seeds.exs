# Sample data for local development (idempotent). Run with `task db-seed`.
# Refuses outside :dev unless IDAVOLL_ALLOW_SEEDS=1, and always refuses in :prod.
Idavoll.DevSeeds.ensure_allowed!(Mix.env(), System.get_env("IDAVOLL_ALLOW_SEEDS"))
Idavoll.DevSeeds.run()
