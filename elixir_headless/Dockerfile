FROM elixir:1.18-otp-27

WORKDIR /app
ENV MIX_ENV=prod
COPY mix.exs mix.lock ./
RUN mix local.hex --force && mix local.rebar --force && mix deps.get --only prod
COPY config ./config
COPY lib ./lib
COPY priv ./priv
RUN mix compile

EXPOSE 50051 4369 9100
CMD ["sh", "-c", "exec elixir --name \"shogi@${NODE_HOST}\" --cookie \"${ERLANG_COOKIE}\" -S mix run --no-halt"]
