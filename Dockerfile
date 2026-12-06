# syntax=docker/dockerfile:1

#############      builder                                  #############
# Run the builder on the native build platform and cross-compile to the target
# arch (GOOS/GOARCH below). This avoids QEMU emulation of the whole Go toolchain.
# Go >= 1.26.11 is required: 1.26.10 hard-distrusts the compromised eMudhra intermediates
# (CVE-2026-111943, golang/go#82345) in crypto/x509, independent of the CA bundle;
# 1.26.11 fixes the net/http MaxBytesReader header race (GO-2026-6859).
FROM --platform=$BUILDPLATFORM golang:1.26.11@sha256:dd1390438221f8eeb6ac8d2c298a22a55a7212a09d2e66bee100f6103e036d62 AS builder

ARG TARGETOS
ARG TARGETARCH
# `local` pins the build to the toolchain baked into the base image above instead of
# silently downloading whatever go.mod asks for mid-build.
ENV CGO_ENABLED=0 \
    GOTOOLCHAIN=local \
    GOOS=$TARGETOS \
    GOARCH=$TARGETARCH

WORKDIR /go/src/github.com/opendefensecloud/machine-controller-manager-provider-hcloud

# cache deps before copying the source so that source changes don't invalidate them
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod \
    go mod download

COPY . .

# `go install` places cross-compiled binaries under $GOPATH/bin/$GOOS_$GOARCH;
# flatten that subdir so the COPY below works for both native and cross builds.
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    make install && \
    if [ -d "/go/bin/${GOOS}_${GOARCH}" ]; then mv "/go/bin/${GOOS}_${GOARCH}/"* /go/bin/; fi

#############      base                                     #############
# debian13: its ca-certificates (20250419+deb13u1) drops the emSign ECC Root CA - G3 and
# AAA Certificate Services roots behind the compromised eMudhra intermediates;
# static-debian12 still ships both.
FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5 AS base
LABEL org.opencontainers.image.source="https://github.com/opendefensecloud/machine-controller-manager-provider-hcloud"

WORKDIR /

#############      machine-controller               #############
FROM base AS machine-controller
WORKDIR /

COPY --from=builder /go/bin/machine-controller /machine-controller
ENTRYPOINT ["/machine-controller"]
