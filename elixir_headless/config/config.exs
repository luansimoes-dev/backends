import Config
config :shogi_headless, ecto_repos: [Shogi.Repo]
config :shogi_headless, Shogi.Repo, url: System.get_env("DATABASE_URL", "ecto://postgres:postgres@localhost/shogi_headless"), pool_size: 10

