extends Resource
## Released CAD triangles, 60 Hz outer track and a static world-density shelf.

@export var recipe: String
@export var raw_size: int
@export var raw_sha256: String
@export var chunks: PackedStringArray


func bytes() -> PackedByteArray:
	var raw := Marshalls.base64_to_raw("".join(chunks)).decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != raw_size or raw_size == 0:
		push_error("s19 eclipse data length is invalid")
		return PackedByteArray()
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(raw)
	if h.finish().hex_encode() != raw_sha256:
		push_error("s19 eclipse data failed its SHA-256 check")
		return PackedByteArray()
	return raw
