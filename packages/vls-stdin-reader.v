module main

import io
import os

// os.File.read uses stdio fread, which may wait for the whole buffer on a
// pipe. Editors keep the LSP pipe open, so read from the descriptor directly
// to return each available chunk without waiting for EOF.
struct StdinPipeReader {}

fn (r StdinPipeReader) read(mut buf []u8) !int {
	data, nbytes := os.fd_read(0, buf.len)
	if nbytes < 0 {
		return error('failed to read from stdin')
	}
	if nbytes == 0 {
		return io.Eof{}
	}
	copy(mut buf, data.bytes())
	return nbytes
}
