// Introduces players to each other for WebRTC. No game data goes through here.
const http = require('http');
const { WebSocketServer } = require('ws');

const PORT = process.env.PORT || 8080;
const MAX_PLAYERS = 8;
const LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const rooms = new Map(); // code -> { peers: Map(id -> socket), next }

const server = http.createServer((req, res) => res.end('signaling ok\n'));
const wss = new WebSocketServer({ server, maxPayload: 64 * 1024 });
const send = (ws, msg) => ws && ws.readyState === 1 && ws.send(JSON.stringify(msg));

function newCode() {
  let code;
  do {
    code = Array.from({ length: 5 }, () => LETTERS[Math.floor(Math.random() * LETTERS.length)]).join('');
  } while (rooms.has(code));
  return code;
}

wss.on('connection', (ws) => {
  ws.on('error', () => {});
  ws.on('message', (raw) => {
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!msg || typeof msg !== 'object') return;
    if (msg.t === 'host' && !ws.code) {
      ws.code = newCode();
      ws.id = 1;
      rooms.set(ws.code, { peers: new Map([[1, ws]]), next: 2 });
      send(ws, { t: 'room', code: ws.code });
    } else if (msg.t === 'join' && !ws.code) {
      const code = String(msg.code || '').toUpperCase();
      const room = rooms.get(code);
      if (!room) return send(ws, { t: 'error', text: 'No room with that code.' });
      if (room.peers.size >= MAX_PLAYERS) return send(ws, { t: 'error', text: 'The room is full.' });
      ws.code = code;
      ws.id = room.next++;
      room.peers.set(ws.id, ws);
      send(ws, { t: 'joined', id: ws.id });
      send(room.peers.get(1), { t: 'peer', id: ws.id });
    } else if (msg.t === 'sig' && ws.code) {
      const to = Number(msg.to);
      if (ws.id !== 1 && to !== 1) return; // players only talk to the host
      send(rooms.get(ws.code)?.peers.get(to), { t: 'sig', from: ws.id, data: msg.data });
    }
  });
  ws.on('close', () => {
    const room = rooms.get(ws.code);
    if (!room) return;
    room.peers.delete(ws.id);
    if (ws.id === 1) {
      for (const other of room.peers.values()) other.close();
      rooms.delete(ws.code);
    }
  });
});

server.listen(PORT, () => console.log('signaling on ' + PORT));