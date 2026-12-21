# Host the game on Render

The Render service runs the game headlessly and accepts multiplayer connections over WebSockets. The normal in-game **HOST GAME** option still uses ENet/UDP for LAN or VPN play.

## Deploy

1. Push this project to a GitHub repository connected to your Render account.
2. In Render, choose **New → Blueprint**, select the repository, and apply `render.yaml`.
3. Use a paid service plan. The configured `starter` plan stays running; Render's free web services can spin down after 15 minutes without traffic.
4. Wait for the first Docker build and deploy to finish. Render will assign an `onrender.com` address to the service.

The service binds Godot's WebSocket server to Render's `PORT` environment variable. A headless server starts with an empty lobby, starts the match when the first player selects a team, and automatically restarts completed rounds after a short pause.

## Join from the game

Copy the service hostname from Render and enter it in the game's **HOST IP** field as a secure WebSocket URL:

```text
wss://your-service-name.onrender.com
```

Then click **JOIN**. Do not append the old UDP port (`28960`). Render manages TLS, so public clients must use `wss://`.

Deploys and platform restarts interrupt active matches; this setup keeps the service available, but does not preserve a live match across a restart.
