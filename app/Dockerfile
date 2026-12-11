FROM mcr.microsoft.com/dotnet/sdk:8.0-alpine AS build
WORKDIR /src
COPY Bandhan.Poc.Api/Bandhan.Poc.Api.csproj Bandhan.Poc.Api/
RUN dotnet restore Bandhan.Poc.Api/Bandhan.Poc.Api.csproj
COPY Bandhan.Poc.Api/ Bandhan.Poc.Api/
RUN dotnet publish Bandhan.Poc.Api/Bandhan.Poc.Api.csproj -c Release -o /app /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:8.0-alpine
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=true
COPY --from=build /app .
EXPOSE 8080
USER 1654
ENTRYPOINT ["dotnet", "Bandhan.Poc.Api.dll"]
