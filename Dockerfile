# crocquic QUIC relay image (linux/amd64, linux/arm64).
# Build:  docker build -t crocquic-relay .
# Multi-arch: docker buildx build --platform linux/amd64,linux/arm64 -t crocquic-relay .
FROM --platform=$BUILDPLATFORM golang:1.27.4-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
COPY third_party ./third_party
RUN go mod download
COPY . .
ARG TARGETOS=linux
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -buildvcs=false -trimpath -ldflags="-s -w" -o /out/crocquic .

FROM alpine:3.23
RUN adduser -D -H -u 1000 crocquic \
    && install -d -o 1000 -g 1000 -m 700 /var/lib/crocquic
COPY --from=build /out/crocquic /usr/local/bin/crocquic
COPY --from=build /src/LICENSE /usr/share/licenses/crocquic/LICENSE
COPY --from=build /src/THIRD_PARTY_LICENSES.txt /usr/share/licenses/crocquic/THIRD_PARTY_LICENSES.txt
# CROC_PASS has no default here on purpose: pass a value or a file path
# (for example a Docker secret at /run/secrets/croc_pass) at run time.
ENV CROC_PORT=9009 \
    CROC_CONFIG_DIR=/var/lib/crocquic
USER 1000:1000
EXPOSE 9009/udp
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD crocquic --relay "127.0.0.1:${CROC_PORT}" probe >/dev/null || exit 1
ENTRYPOINT ["crocquic"]
CMD ["relay", "--host", "0.0.0.0"]
