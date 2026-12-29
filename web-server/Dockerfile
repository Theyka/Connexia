# syntax=docker/dockerfile:1

FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/webserver .

FROM alpine:3.21
RUN adduser -D -u 10001 webserver
WORKDIR /app
COPY --from=build /out/webserver /app/webserver
USER webserver
EXPOSE 8048
ENV PORT=8048
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8048/api/health || exit 1
CMD ["/app/webserver"]
