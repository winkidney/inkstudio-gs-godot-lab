extends Resource
## Packed XYZ positions and lifetimes, not screen frames. Baked from R01-A01 CAD at 60 Hz.

@export var geometry_sha256: String
@export var raw_sha256: String
@export var raw_size: int
@export var chunks: PackedStringArray


func unpack() -> PackedFloat32Array:
	var compressed := Marshalls.base64_to_raw("".join(chunks))
	var raw := compressed.decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
	var ctx := HashingContext.new()
	if raw.size() != raw_size or raw_size < 8:
		push_error("S18 season wind trajectory asset has an invalid length")
		return PackedFloat32Array()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(raw)
	if ctx.finish().hex_encode() != raw_sha256:
		push_error("S18 season wind trajectory asset failed its SHA-256 check")
		return PackedFloat32Array()
	return raw.to_float32_array()
