"use strict";

// Encode and decode the byte-counted messages used by the Language Server Protocol.
function encode(message) {
  const body = Buffer.from(JSON.stringify(message), "utf8");
  return Buffer.concat([Buffer.from(`Content-Length: ${body.length}\r\n\r\n`), body]);
}

class Decoder {
  constructor(onMessage) {
    this.onMessage = onMessage;
    this.buffer = Buffer.alloc(0);
    this.length = null;
  }

  push(chunk) {
    this.buffer = Buffer.concat([this.buffer, chunk]);
    while (true) {
      if (this.length === null) {
        const end = this.buffer.indexOf("\r\n\r\n");
        if (end < 0) {
          if (this.buffer.length > 8192) throw new Error("LSP header too large");
          return;
        }
        if (end > 8192) throw new Error("LSP header too large");
        const header = this.buffer.subarray(0, end).toString("ascii");
        const match = /^Content-Length:\s*(\d+)\s*$/im.exec(header);
        if (!match) throw new Error("Missing LSP content length");
        this.length = Number(match[1]);
        if (!Number.isSafeInteger(this.length) || this.length > 16 * 1024 * 1024) {
          throw new Error("Invalid LSP content length");
        }
        this.buffer = this.buffer.subarray(end + 4);
      }
      if (this.buffer.length < this.length) return;
      const body = this.buffer.subarray(0, this.length);
      this.buffer = this.buffer.subarray(this.length);
      this.length = null;
      this.onMessage(JSON.parse(body.toString("utf8")));
    }
  }
}

module.exports = { encode, Decoder };
