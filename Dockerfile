# Multi-stage Dockerfile cho TLQLG Cloud Server (Dart 3 + Dark Mode Web Dashboard)
FROM dart:stable AS build

WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY lib ./lib
COPY bin ./bin

RUN dart compile exe bin/server.dart -o /app/tlqlg_cloud_server

FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app

COPY --from=build /app/tlqlg_cloud_server /app/tlqlg_cloud_server
COPY web /app/web

RUN mkdir -p /app/data

ENV TLQLG_HOST=0.0.0.0
ENV TLQLG_PORT=8787
ENV TLQLG_DATA=/app/data/tlqlg_cloud.json
ENV TLQLG_WEB=/app/web

EXPOSE 8787

CMD ["/app/tlqlg_cloud_server"]
