# Build stage
FROM alpine:latest AS builder

RUN apk add --no-cache curl xz

# Install Zig 0.13.0 (Retry with 0.13.0 but fixed code)
RUN curl -L https://ziglang.org/download/0.13.0/zig-linux-x86_64-0.13.0.tar.xz | tar -xJ && \
    mv zig-linux-x86_64-0.13.0 /usr/local/zig
ENV PATH="/usr/local/zig:${PATH}"

WORKDIR /app
COPY . .

# Build the application
RUN zig build -Doptimize=ReleaseSafe -Dtarget=x86_64-linux-musl

# Runtime stage
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y ca-certificates && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=builder /app/zig-out/bin/zig-cr-gcs /app/server

EXPOSE 8080
CMD ["/app/server"]
