FROM elixir:1.18-otp-27

WORKDIR /app
ENV MIX_ENV=prod
COPY mix.exs mix.lock ./
RUN mix local.hex --force && mix local.rebar --force && mix deps.get --only prod
COPY config ./config
COPY lib ./lib
COPY priv ./priv
RUN mix compile

EXPOSE 50051
CMD ["mix", "run", "--no-halt"]
