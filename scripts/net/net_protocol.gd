class_name NetProtocol
extends RefCounted
## Wire protocol of WORLDS multiplayer (docs/MULTIPLAYER_FOUNDATION.md §3).
## JSON text frames over WebSocket. Every message: {"t": type, ...}.
## client -> server: hello{protocol, player_id, token, name, appearance}
##                   cmd{command}            (a world-authority command)
##                   presence{settlement_id, pos, facing, anim, vehicle}
##                   chat{text}  mod{action, target, minutes}  ping{n}
## server -> client: welcome{player_id, roles, time, settlement_id}
##                   result{command_id, ok, reason, result}
##                   state{settlement_id, rev, hash}   (state changed: fetch)
##                   snapshot{settlement_id, record}
##                   profiles{players: [{id, name, appearance}]}   (on joining)
##                   presence{players: [{id, pos, f (facing), a (anim), v (vehicle)}]}   left{id}
##                   chat{from, name, text, ts}   notice{text}   error{reason}   pong{n}

const VERSION := 1
const TYPES_C := ["hello", "cmd", "presence", "chat", "mod", "ping", "fetch"]


static func encode(msg: Dictionary) -> String:
	return JSON.stringify(msg)


## Parses and validates a client frame. Returns {} when malformed.
static func decode_client(text: String, max_bytes: int) -> Dictionary:
	if text.length() > max_bytes or text.to_utf8_buffer().size() > max_bytes:
		return {}
	var m = JSON.parse_string(text)
	if not m is Dictionary or not str(m.get("t", "")) in TYPES_C:
		return {}
	return m


static func hmac_token(secret: String, player_id: String) -> String:
	var c := HMACContext.new()
	c.start(HashingContext.HASH_SHA256, secret.to_utf8_buffer())
	c.update(player_id.to_utf8_buffer())
	return c.finish().hex_encode()


## Constant-time comparison of two tokens (no timing hints for guessing).
static func same_token(a: String, b: String) -> bool:
	var x := a.to_utf8_buffer()
	var y := b.to_utf8_buffer()
	var diff := x.size() ^ y.size()
	for i in mini(x.size(), y.size()):
		diff |= x[i] ^ y[i]
	return diff == 0


## Plain text for chat: control characters removed, length capped, words of
## the block list masked.
static func clean_chat(text: String, max_len: int, blocked: Array) -> String:
	var out := ""
	for ch in text.substr(0, max_len):
		if ch.unicode_at(0) >= 32:
			out += ch
	out = out.strip_edges()
	var low := out.to_lower()
	for w in blocked:
		var i := low.find(str(w))
		while i >= 0:
			out = out.substr(0, i) + "*".repeat(str(w).length()) + out.substr(i + str(w).length())
			low = out.to_lower()
			i = low.find(str(w), i + 1)
	return out
