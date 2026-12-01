# Dedicated online server for Tunnel Breach 2.5D.
# Runs this same Godot project headless and accepts WebSocket clients on $PORT.
#   docker build -t tunnel-breach-server .
#   docker run -p 9080:9080 tunnel-breach-server
FROM ubuntu:22.04

ARG GODOT_VERSION=4.3
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 \
    && rm -rf /var/lib/apt/lists/* \
    && wget -q https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip \
    && unzip -q Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip \
    && mv Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot \
    && rm Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip

WORKDIR /app
COPY . .
# Import assets once at build time so the server starts instantly.
RUN godot --headless --path /app --editor --quit || true

ENV PORT=9080
EXPOSE 9080
# Kills to win per round can be changed with --kills N, the map with --map <id>.
CMD godot --headless --path /app -- --server --port ${PORT} --kills 10
