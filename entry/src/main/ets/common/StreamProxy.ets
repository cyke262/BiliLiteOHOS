import { http, socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Session } from './Session';

// 每次最多向 CDN 请求 1MB，保证首播等待短、拖动响应快
const CHUNK_SIZE: number = 1024 * 1024;
const SEND_STEP: number = 64 * 1024;

function toArrayBuffer(u8: Uint8Array): ArrayBuffer {
  const buf: ArrayBuffer = new ArrayBuffer(u8.byteLength);
  new Uint8Array(buf).set(u8);
  return buf;
}

function headerIgnoreCase(header: Record<string, string>, name: string): string {
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(header);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      return header[keys[i]] ?? '';
    }
  }
  return '';
}

export class StreamProxy {
  private server: socket.TCPSocketServer | null = null;
  private connections: Set<socket.TCPSocketConnection> = new Set<socket.TCPSocketConnection>();
  private upstreamUrl: string = '';
  private referer: string = '';
  private port: number = 0;
  private stopped: boolean = true;

  async start(upstreamUrl: string, referer: string): Promise<string> {
    await this.stop();
    this.upstreamUrl = upstreamUrl;
    this.referer = referer;
    this.stopped = false;

    const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    this.server = srv;
    srv.on('connect', (conn: socket.TCPSocketConnection): void => {
      if (this.stopped) {
        void conn.close();
        return;
      }
      this.connections.add(conn);
      let head: Uint8Array = new Uint8Array(0);
      let handled: boolean = false;
      conn.on('message', (info: socket.SocketMessageInfo): void => {
        if (handled || this.stopped) {
          return;
        }
        const chunk: Uint8Array = new Uint8Array(info.message);
        const merged: Uint8Array = new Uint8Array(head.byteLength + chunk.byteLength);
        merged.set(head, 0);
        merged.set(chunk, head.byteLength);
        head = merged;
        const text: string = new util.TextDecoder('utf-8').decodeToString(head);
        const end: number = text.indexOf('\r\n\r\n');
        if (end < 0) {
          if (head.byteLength > 16384) {
            handled = true;
            void conn.close();
          }
          return;
        }
        handled = true;
        void this.handle(conn, text.substring(0, end));
      });
      conn.on('close', (): void => {
        this.connections.delete(conn);
      });
      conn.on('error', (err: BusinessError): void => {
        console.info('BiliLite', `proxy conn error ${err.code}`);
        this.connections.delete(conn);
      });
    });
    srv.on('error', (err: BusinessError): void => {
      console.error('BiliLite', `proxy server error ${err.code} ${err.message}`);
    });

    const addr: socket.NetAddress = { address: '127.0.0.1', family: 1, port: 0 };
    await srv.listen(addr);
    const local: socket.NetAddress = await srv.getLocalAddress();
    this.port = local.port ?? 0;
    if (this.port <= 0) {
      await this.stop();
      throw new Error('proxy listen failed');
    }
    console.info('BiliLite', `proxy listening on 127.0.0.1:${this.port}`);
    return `http://127.0.0.1:${this.port}/video.mp4`;
  }

  async stop(): Promise<void> {
    this.stopped = true;
    const list: socket.TCPSocketConnection[] = Array.from(this.connections);
    this.connections.clear();
    for (let i: number = 0; i < list.length; i++) {
      try {
        await list[i].close();
      } catch (e) {
        const err: BusinessError = e as BusinessError;
        if (err.code !== 2301100) {
          console.info('BiliLite', `close proxy conn failed: ${JSON.stringify(e)}`);
        }
      }
    }
    if (this.server !== null) {
      const srv: socket.TCPSocketServer = this.server;
      this.server = null;
      try {
        await srv.close();
      } catch (e) {
        console.info('BiliLite', `close proxy server failed: ${JSON.stringify(e)}`);
      }
    }
    this.port = 0;
  }

  private async replyText(conn: socket.TCPSocketConnection, code: number, message: string): Promise<void> {
    const body: string = message;
    const head: string = `HTTP/1.1 ${code} Error\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n${body}`;
    await conn.send({ data: toArrayBuffer(new util.TextEncoder().encodeInto(head)) });
  }

  private async handle(conn: socket.TCPSocketConnection, reqHead: string): Promise<void> {
    const lines: string[] = reqHead.split('\r\n');
    const first: string = lines.length > 0 ? lines[0] : '';
    const parts: string[] = first.split(' ');
    const method: string = parts.length > 0 ? parts[0] : '';
    if (method !== 'GET' && method !== 'HEAD') {
      await this.replyText(conn, 405, 'method not allowed');
      await conn.close();
      return;
    }

    let rangeStart: number = -1;
    let rangeEnd: number = -1;
    for (let i: number = 1; i < lines.length; i++) {
      const line: string = lines[i];
      const idx: number = line.indexOf(':');
      if (idx <= 0) {
        continue;
      }
      if (line.substring(0, idx).toLowerCase().trim() === 'range') {
        const val: string = line.substring(idx + 1).trim();
        const m: RegExpExecArray | null = /^bytes=(\d*)-(\d*)$/.exec(val);
        if (m !== null) {
          if (m[1].length > 0) {
            rangeStart = Number(m[1]);
          }
          if (m[2].length > 0) {
            rangeEnd = Number(m[2]);
          }
        }
      }
    }

    let requestRange: string = '';
    if (method === 'GET' && rangeStart >= 0) {
      const start: number = rangeStart;
      let end: number = rangeEnd >= 0 ? Math.min(rangeEnd, start + CHUNK_SIZE - 1) : start + CHUNK_SIZE - 1;
      if (end < start) {
        end = start;
      }
      requestRange = `bytes=${start}-${end}`;
    }

    const headers: Record<string, string> = Session.getHeaders(this.referer);
    if (requestRange.length > 0) {
      headers['Range'] = requestRange;
    }

    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(this.upstreamUrl, {
        method: method === 'HEAD' ? http.RequestMethod.HEAD : http.RequestMethod.GET,
        header: headers,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 12000,
        readTimeout: 20000
      });
      const code: number = resp.responseCode as number;
      if (code !== 200 && code !== 206) {
        console.error('BiliLite', `proxy upstream HTTP ${code}`);
        await this.replyText(conn, 502, `upstream ${code}`);
        return;
      }
      const respHeader: Record<string, string> = resp.header as Record<string, string>;
      let data: ArrayBuffer = new ArrayBuffer(0);
      if (method === 'GET' && resp.result instanceof ArrayBuffer) {
        data = resp.result;
      }
      const contentRange: string = headerIgnoreCase(respHeader, 'content-range');
      const contentLength: string = headerIgnoreCase(respHeader, 'content-length');
      let total: number = 0;
      if (contentRange.length > 0) {
        const slash: number = contentRange.lastIndexOf('/');
        if (slash >= 0) {
          total = Number(contentRange.substring(slash + 1));
        }
      }
      if (total <= 0 && contentLength.length > 0) {
        total = Number(contentLength);
      }

      let statusLine: string = 'HTTP/1.1 200 OK\r\n';
      let respLen: number = data.byteLength;
      if (method === 'GET' && requestRange.length > 0 && rangeStart >= 0) {
        const end: number = rangeStart + data.byteLength - 1;
        statusLine = 'HTTP/1.1 206 Partial Content\r\n';
        if (total > 0) {
          statusLine += `Content-Range: bytes ${rangeStart}-${end}/${total}\r\n`;
        }
      } else if (method === 'HEAD' && total > 0) {
        respLen = total;
      }

      const head: string = statusLine +
        'Content-Type: video/mp4\r\n' +
        `Content-Length: ${respLen}\r\n` +
        'Accept-Ranges: bytes\r\n' +
        'Connection: close\r\n' +
        '\r\n';
      await conn.send({ data: toArrayBuffer(new util.TextEncoder().encodeInto(head)) });

      if (method === 'GET' && data.byteLength > 0) {
        const view: Uint8Array = new Uint8Array(data);
        for (let off: number = 0; off < view.byteLength; off += SEND_STEP) {
          if (this.stopped) {
            return;
          }
          const piece: Uint8Array = view.subarray(off, Math.min(off + SEND_STEP, view.byteLength));
          await conn.send({ data: toArrayBuffer(piece) });
        }
      }
    } catch (e) {
      console.error('BiliLite', `proxy upstream error: ${JSON.stringify(e)}`);
      try {
        await this.replyText(conn, 502, 'upstream failed');
      } catch (e2) {
        console.info('BiliLite', `reply error failed: ${JSON.stringify(e2)}`);
      }
    } finally {
      req.destroy();
      try {
        await conn.close();
      } catch (e) {
        const err: BusinessError = e as BusinessError;
        if (err.code !== 2301100) {
          console.info('BiliLite', `close conn failed: ${JSON.stringify(e)}`);
        }
      }
      this.connections.delete(conn);
    }
  }
}
