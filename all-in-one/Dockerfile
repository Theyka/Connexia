# syntax=docker/dockerfile:1

# Build from the repository root, because this uses both servers' code:
#   docker build -f all-in-one/Dockerfile -t connexia-server .

FROM golang:1.26-alpine AS build
WORKDIR /src
COPY sync-server/go.mod sync-server/go.sum sync-server/
COPY web-server/go.mod web-server/go.sum web-server/
COPY all-in-one/go.mod all-in-one/go.sum all-in-one/
RUN cd all-in-one && go mod download
COPY sync-server sync-server
COPY web-server web-server
COPY all-in-one all-in-one
RUN cd all-in-one && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/connexia-server .

FROM alpine:3.21
RUN adduser -D -u 10001 connexia
WORKDIR /app
COPY --from=build /out/connexia-server /app/connexia-server
RUN mkdir -p /data && chown connexia:connexia /data
USER connexia
EXPOSE 8047
ENV PORT=8047 \
    DATA_DIR=/data
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8047/api/health || exit 1
CMD ["/app/connexia-server"]
