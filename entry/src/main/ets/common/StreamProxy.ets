import { http, socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Session } from './Session';

// 流式转发：拿到上游响应头就开始向播放器发数据，不再等整块下载完。
// 单次向上游请求的响应上限：避免暂停播放时上游持续灌入导致内存无界增长。
const MAX_RANGE_BYTES: number = 1024 * 1024;
const CONNECT_TIMEOUT_MS: number = 12000;
const READ_TIMEOUT_MS: number = 20000;

function toArrayBuffer(u8: Uint8Array): ArrayBuffer {
  const buf: ArrayBuffer = new ArrayBuffer(u8.byteLength);
  new Uint8Array(buf).set(u8);
  return buf;
}

function encodeText(text: string): ArrayBuffer {
  return toArrayBuffer(new util.TextEncoder().encodeInto(text));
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
  // 每个连接当前进行中的上游流取消回调，客户端断开（如拖动进度）时立即停止上游下载
  private cancels: Map<socket.TCPSocketConnection, () => void> =
    new Map<socket.TCPSocketConnection, () => void>();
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
        this.cancelFor(conn);
      });
      conn.on('error', (err: BusinessError): void => {
        console.info('BiliLite', `proxy conn error ${err.code}`);
        this.connections.delete(conn);
        this.cancelFor(conn);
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
      this.cancelFor(list[i]);
      await this.closeConn(list[i]);
    }
    this.cancels.clear();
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

  private cancelFor(conn: socket.TCPSocketConnection): void {
    const cancel: (() => void) | undefined = this.cancels.get(conn);
    this.cancels.delete(conn);
    if (cancel !== undefined) {
      cancel();
    }
  }

  private async closeConn(conn: socket.TCPSocketConnection): Promise<void> {
    try {
      await conn.close();
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      if (err.code !== 2301100) {
        console.info('BiliLite', `close proxy conn failed: ${JSON.stringify(e)}`);
      }
    }
  }

  private async replyText(conn: socket.TCPSocketConnection, code: number, message: string): Promise<void> {
    const bodyBuf: ArrayBuffer = encodeText(message);
    const head: string = `HTTP/1.1 ${code} Error\r\nContent-Length: ${bodyBuf.byteLength}\r\n` +
      `Connection: close\r\n\r\n${message}`;
    await conn.send({ data: encodeText(head) });
  }

  private async replyAndClose(conn: socket.TCPSocketConnection, code: number, message: string): Promise<void> {
    try {
      await this.replyText(conn, code, message);
    } catch (e) {
      console.info('BiliLite', `reply error failed: ${JSON.stringify(e)}`);
    }
    await this.closeConn(conn);
  }

  // 把播放器的 Range 头规范化；后缀范围 bytes=-N 也要保留，不能退化成从头请求。
  // 对开放区间/过大区间按 MAX_RANGE_BYTES 截断，播放器会根据 Content-Range 继续请求下一段。
  private normalizeRange(raw: string): string {
    const m: RegExpExecArray | null = /^bytes=(\d*)-(\d*)$/.exec(raw.trim());
    if (m === null) {
      return '';
    }
    const startText: string = m[1];
    const endText: string = m[2];
    if (startText.length === 0 && endText.length === 0) {
      return '';
    }
    if (startText.length === 0) {
      // bytes=-N：请求最后 N 字节
      const suffixRaw: number = Number(endText);
      if (!Number.isFinite(suffixRaw) || suffixRaw <= 0) {
        return '';
      }
      const suffix: number = Math.min(Math.floor(suffixRaw), MAX_RANGE_BYTES);
      return `bytes=-${suffix}`;
    }
    const start: number = Number(startText);
    if (!Number.isFinite(start) || start < 0) {
      return '';
    }
    const maxEnd: number = start + MAX_RANGE_BYTES - 1;
    let end: number = endText.length > 0 ? Number(endText) : maxEnd;
    if (!Number.isFinite(end) || end > maxEnd) {
      end = maxEnd;
    }
    if (end < start) {
      return '';
    }
    return `bytes=${Math.floor(start)}-${Math.floor(end)}`;
  }

  private buildVideoHeader(code: number, respHeader: Record<string, string>): string {
    const reason: string = code === 206 ? 'Partial Content' : 'OK';
    const contentType: string = headerIgnoreCase(respHeader, 'content-type');
    const contentRange: string = headerIgnoreCase(respHeader, 'content-range');
    let contentLength: string = headerIgnoreCase(respHeader, 'content-length');
    if (contentLength.length === 0 && contentRange.length > 0) {
      const range: RegExpExecArray | null = /^bytes (\d+)-(\d+)\/(\d+|\*)$/.exec(contentRange.trim());
      if (range !== null) {
        contentLength = String(Number(range[2]) - Number(range[1]) + 1);
      }
    }
    let head: string = `HTTP/1.1 ${code} ${reason}\r\n` +
      `Content-Type: ${contentType.length > 0 ? contentType : 'video/mp4'}\r\n` +
      'Accept-Ranges: bytes\r\n';
    if (contentRange.length > 0) {
      head += `Content-Range: ${contentRange}\r\n`;
    }
    if (contentLength.length > 0) {
      head += `Content-Length: ${contentLength}\r\n`;
    }
    head += 'Connection: close\r\n\r\n';
    return head;
  }

  private async handle(conn: socket.TCPSocketConnection, reqHead: string): Promise<void> {
    const lines: string[] = reqHead.split('\r\n');
    const first: string = lines.length > 0 ? lines[0] : '';
    const parts: string[] = first.split(' ');
    const method: string = parts.length > 0 ? parts[0] : '';
    if (method !== 'GET' && method !== 'HEAD') {
      await this.replyAndClose(conn, 405, 'method not allowed');
      return;
    }

    let rawRange: string = '';
    for (let i: number = 1; i < lines.length; i++) {
      const line: string = lines[i];
      const idx: number = line.indexOf(':');
      if (idx <= 0) {
        continue;
      }
      if (line.substring(0, idx).toLowerCase().trim() === 'range') {
        rawRange = line.substring(idx + 1).trim();
      }
    }

    const headers: Record<string, string> = Session.getHeaders(this.referer);
    const rangeHeader: string = this.normalizeRange(rawRange);
    if (rangeHeader.length > 0) {
      headers['Range'] = rangeHeader;
    }
    console.info('BiliLite',
      `[perf] proxy ${method} range=${rawRange.length > 0 ? rawRange : '-'} -> ` +
      `${rangeHeader.length > 0 ? rangeHeader : '-'}`);

    if (method === 'HEAD') {
      await this.handleHead(conn, headers);
    } else {
      await this.handleGet(conn, headers);
    }
  }

  private async handleHead(conn: socket.TCPSocketConnection, headers: Record<string, string>): Promise<void> {
    const startedAt: number = Date.now();
    const req: http.HttpRequest = http.createHttp();
    let completed: boolean = false;
    try {
      const resp: http.HttpResponse = await req.request(this.upstreamUrl, {
        method: http.RequestMethod.HEAD,
        header: headers,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        usingCache: false
      });
      const code: number = resp.responseCode as number;
      if (code !== 200 && code !== 206) {
        console.info('BiliLite', `[perf] proxy HEAD upstream status=${code} ${Date.now() - startedAt}ms`);
        await this.replyText(conn, 502, `upstream ${code}`);
      } else {
        const respHeader: Record<string, string> = resp.header as Record<string, string>;
        const head: string = this.buildVideoHeader(code, respHeader);
        await conn.send({ data: encodeText(head) });
        console.info('BiliLite',
          `[perf] proxy HEAD done status=${code} ${Date.now() - startedAt}ms ` +
          `len=${headerIgnoreCase(respHeader, 'content-length')}`);
      }
      completed = true;
    } catch (e) {
      console.info('BiliLite', `[perf] proxy HEAD failed ${Date.now() - startedAt}ms: ${JSON.stringify(e)}`);
    } finally {
      req.destroy();
    }
    if (completed) {
      await this.closeConn(conn);
    } else {
      await this.replyAndClose(conn, 502, 'upstream failed');
    }
  }

  private async handleGet(conn: socket.TCPSocketConnection, headers: Record<string, string>): Promise<void> {
    const startedAt: number = Date.now();
    const req: http.HttpRequest = http.createHttp();
    let status: number = 0;
    let statusKnown: boolean = false;
    let respHeaders: Record<string, string> = {};
    let headersKnown: boolean = false;
    let headerSent: boolean = false;
    let upstreamEnded: boolean = false;
    let draining: boolean = false;
    let cancelled: boolean = false;
    let queue: ArrayBuffer[] = [];
    let sentBytes: number = 0;
    let firstDataAt: number = 0;
    let headerAt: number = 0;
    let codeAt: number = 0;
    let provisional: boolean = false;

    const stopUpstream = (): void => {
      try {
        req.off('headersReceive');
        req.off('dataReceive');
        req.off('dataEnd');
      } catch (e) {
        console.info('BiliLite', `proxy off event failed: ${JSON.stringify(e)}`);
      }
      try {
        req.destroy();
      } catch (e) {
        console.info('BiliLite', `proxy destroy failed: ${JSON.stringify(e)}`);
      }
    };

    const cancel = (): void => {
      if (cancelled) {
        return;
      }
      cancelled = true;
      queue = [];
      this.cancels.delete(conn);
      stopUpstream();
    };
    this.cancels.set(conn, cancel);

    const drain = async (): Promise<void> => {
      if (draining || cancelled) {
        return;
      }
      draining = true;
      try {
        if (!headerSent) {
          if (!headersKnown || !statusKnown) {
            return;
          }
          if (status !== 200 && status !== 206) {
            headerSent = true;
            console.info('BiliLite',
              `[perf] proxy upstream status=${status} after ${Date.now() - startedAt}ms`);
            cancel();
            await this.replyAndClose(conn, 502, `upstream ${status}`);
            return;
          }
          headerSent = true;
          const head: string = this.buildVideoHeader(status, respHeaders);
          const sendStartAt: number = Date.now();
          await conn.send({ data: encodeText(head) });
          console.info('BiliLite',
            `[perf] proxy headers ${Date.now() - startedAt}ms status=${status} provisional=${provisional} ` +
            `hdr=${headerAt > 0 ? headerAt - startedAt : -1}ms code=${codeAt > 0 ? codeAt - startedAt : -1}ms ` +
            `send=${Date.now() - sendStartAt}ms ` +
            `range=${headerIgnoreCase(respHeaders, 'content-range')} ` +
            `len=${headerIgnoreCase(respHeaders, 'content-length')}`);
        }
        while (!cancelled && queue.length > 0) {
          const chunk: ArrayBuffer | undefined = queue.shift();
          if (chunk === undefined) {
            break;
          }
          await conn.send({ data: chunk });
          sentBytes += chunk.byteLength;
        }
        if (!cancelled && upstreamEnded && queue.length === 0) {
          console.info('BiliLite',
            `[perf] proxy stream done bytes=${sentBytes} ` +
            `firstData=${firstDataAt > 0 ? firstDataAt - startedAt : -1}ms ` +
            `total=${Date.now() - startedAt}ms`);
          cancel();
          await this.closeConn(conn);
        }
      } catch (e) {
        if (!cancelled) {
          console.info('BiliLite',
            `[perf] proxy stream failed bytes=${sentBytes} ${Date.now() - startedAt}ms: ${JSON.stringify(e)}`);
          cancel();
          await this.closeConn(conn);
        }
      } finally {
        draining = false;
      }
    };

    const maybeStart = (): void => {
      if (!cancelled && !draining && headersKnown && statusKnown) {
        void drain();
      }
    };

    req.on('headersReceive', (header: Object): void => {
      if (cancelled || headerSent) {
        return;
      }
      if (headerAt === 0) {
        headerAt = Date.now();
      }
      respHeaders = header as Record<string, string>;
      headersKnown = true;
      if (!statusKnown) {
        // 视频 CDN 成功响应的头有明显特征：带 Content-Range 或 video 类型 + Content-Length。
        // requestInStream 的状态码回调通常比响应头晚约 200ms，是流式转发的最大额外等待；
        // 对明确的视频响应先按 206/200 试发，等真实状态码到达后再校验，错误响应不会有这些头，仍走原判断。
        const contentRange: string = headerIgnoreCase(respHeaders, 'content-range');
        const contentType: string = headerIgnoreCase(respHeaders, 'content-type').toLowerCase();
        const contentLength: string = headerIgnoreCase(respHeaders, 'content-length');
        const videoType: boolean = contentType.startsWith('video/') ||
          contentType.startsWith('application/octet-stream');
        if (contentRange.length > 0 && (contentType.length === 0 || videoType)) {
          provisional = true;
          status = 206;
          statusKnown = true;
        } else if (contentRange.length === 0 && videoType && contentLength.length > 0) {
          provisional = true;
          status = 200;
          statusKnown = true;
        }
      }
      maybeStart();
    });
    req.on('dataReceive', (data: ArrayBuffer): void => {
      if (cancelled) {
        return;
      }
      if (firstDataAt === 0) {
        firstDataAt = Date.now();
      }
      queue.push(data);
      maybeStart();
    });
    req.on('dataEnd', (): void => {
      if (cancelled) {
        return;
      }
      upstreamEnded = true;
      maybeStart();
    });

    try {
      req.requestInStream(this.upstreamUrl, {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        usingCache: false
      }).then((code: number): void => {
        if (cancelled) {
          return;
        }
        codeAt = Date.now();
        if (provisional) {
          if (code !== 200 && code !== 206) {
            console.info('BiliLite',
              `[perf] proxy provisional mismatch status=${code} after ${Date.now() - startedAt}ms`);
            cancel();
            void this.closeConn(conn);
          }
          return;
        }
        status = code;
        statusKnown = true;
        maybeStart();
      }).catch((err: Error): void => {
        if (cancelled) {
          return;
        }
        console.info('BiliLite',
          `[perf] proxy upstream error after ${Date.now() - startedAt}ms: ${JSON.stringify(err)}`);
        const hadHeaders: boolean = headerSent && statusKnown && (status === 200 || status === 206);
        cancel();
        if (hadHeaders) {
          void this.closeConn(conn);
        } else {
          void this.replyAndClose(conn, 502, 'upstream failed');
        }
      });
    } catch (e) {
      if (!cancelled) {
        console.info('BiliLite',
          `[perf] proxy request failed after ${Date.now() - startedAt}ms: ${JSON.stringify(e)}`);
        cancel();
        void this.replyAndClose(conn, 502, 'upstream failed');
      }
    }
  }
}
