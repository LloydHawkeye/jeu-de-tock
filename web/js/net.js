/** Connexion WebSocket avec reconnexion automatique. Événements : open, close, message. */
export class Net extends EventTarget {
  constructor(url) {
    super();
    this.url = url;
    this.ws = null;
    this.retry = 0;
    this.connected = false;
    this.stopped = false;
  }

  connect() {
    if (this.stopped) return;
    let ws;
    try {
      ws = new WebSocket(this.url);
    } catch {
      return this.scheduleReconnect();
    }
    this.ws = ws;
    ws.onopen = () => {
      this.connected = true;
      this.retry = 0;
      this.emit('open');
    };
    ws.onmessage = (ev) => {
      let msg;
      try {
        msg = JSON.parse(ev.data);
      } catch {
        return;
      }
      this.emit('message', msg);
    };
    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.connected = false;
      this.emit('close');
      this.scheduleReconnect();
    };
    ws.onerror = () => {};
  }

  /** Arrête la connexion pour de bon (l'hôte a arrêté la partie) : plus de reconnexion. */
  stop() {
    this.stopped = true;
    const ws = this.ws;
    this.ws = null;
    this.connected = false;
    if (ws) ws.close();
  }

  scheduleReconnect() {
    if (this.stopped) return;
    const delay = Math.min(8000, 400 * 2 ** this.retry++);
    setTimeout(() => this.connect(), delay);
  }

  send(msg) {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify(msg));
      return true;
    }
    return false;
  }

  emit(type, detail) {
    this.dispatchEvent(new CustomEvent(type, { detail }));
  }
}
