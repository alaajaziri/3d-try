FROM debian:bookworm-slim

ARG GODOT_VERSION=4.3-stable
WORKDIR /app

RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		ca-certificates \
		curl \
		unzip \
		libasound2 \
		libdbus-1-3 \
		libfontconfig1 \
		libgl1 \
		libpulse0 \
		libudev1 \
		libvulkan1 \
		libx11-6 \
		libxcursor1 \
		libxinerama1 \
		libxkbcommon0 \
		libxrandr2 \
		libxi6 \
	&& rm -rf /var/lib/apt/lists/*

RUN curl -fsSL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" -o /tmp/godot.zip \
	&& unzip /tmp/godot.zip -d /usr/local/bin \
	&& mv "/usr/local/bin/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot \
	&& chmod +x /usr/local/bin/godot \
	&& rm /tmp/godot.zip

COPY . /app
RUN timeout 600 godot --headless --path /app --import

ENV PORT=10000
CMD ["godot", "--headless", "--path", "/app"]
