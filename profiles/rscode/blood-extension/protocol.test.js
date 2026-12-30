"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { encode, Decoder } = require("./protocol");

test("decodes fragmented and consecutive UTF-8 messages", () => {
  const received = [];
  const decoder = new Decoder(message => received.push(message));
  const messages = [{ jsonrpc: "2.0", id: 1, result: "héllo" }, { method: "done" }];
  const bytes = Buffer.concat(messages.map(encode));
  for (let i = 0; i < bytes.length; i += 3) decoder.push(bytes.subarray(i, i + 3));
  assert.deepEqual(received, messages);
});

test("rejects invalid lengths", () => {
  assert.throws(() => new Decoder(() => {}).push(Buffer.from("Bad: 5\r\n\r\n")));
  assert.throws(() => new Decoder(() => {}).push(Buffer.from("Content-Length: 999999999\r\n\r\n")));
});
