FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY benchmark/benchmark/contract/proto/shogi.proto benchmark/benchmark/contract/proto/shogi.proto
COPY orleans_cluster/ orleans_cluster/
RUN dotnet publish orleans_cluster/orleans_cluster.csproj -c Release -o /app/publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app/publish .
EXPOSE 50052 11111 30000
ENTRYPOINT ["dotnet", "orleans_cluster.dll"]
