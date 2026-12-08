extends RefCounted
## Native 80582C2 loads WAV through SDL_LoadWAV_RW. Decode complete IMA
## blocks: the fact count does not trim native playback.
const IMA_INDEX := [-1, -1, -1, -1, 2, 4, 6, 8]
const IMA_STEP := [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
	34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173,
	190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
	876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749,
	3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
	10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086,
	29794, 32767]

## Both retail builds tag compressed slots 0x21: Linux uses Vorbis,
## Windows uses MP3 and can pad the start of a slot with zero bytes.
static func decode_compressed(bytes: PackedByteArray) -> Dictionary:
	var stream: AudioStream
	var mono := false
	if bytes.size() >= 27 and bytes.decode_u32(0) == 0x5367674f:
		stream = AudioStreamOggVorbis.load_from_buffer(bytes)
		var identification := 27 + int(bytes[26])
		mono = identification + 11 < bytes.size() and bytes[identification] == 1 \
			and bytes[identification + 11] == 1
	else:
		var start := 0
		while start < bytes.size() and bytes[start] == 0:
			start += 1
		if start + 4 > bytes.size() or bytes[start] != 0xff or (bytes[start + 1] & 0xe6) != 0xe2:
			return {"error": "compressed sound slot has neither Vorbis nor MP3 frames"}
		var mp3 := AudioStreamMP3.new()
		mp3.data = bytes if start == 0 else bytes.slice(start)
		stream = mp3
		mono = bytes[start + 3] >> 6 == 3
	if stream == null or stream.get_length() <= 0.0:
		return {"error": "cannot decode compressed sound slot"}
	return {"stream": stream, "mono": mono}

static func decode_wave(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 12 or bytes.decode_u32(0) != 0x46464952 or bytes.decode_u32(8) != 0x45564157:
		return {"error": "sound slot has no RIFF/WAVE header"}
	var limit := 8 + bytes.decode_u32(4)
	if limit < 12 or limit > bytes.size():
		return {"error": "RIFF size exceeds the owned sound slot"}
	var format_at := -1
	var format_size := 0
	var data_at := -1
	var data_size := 0
	var cursor := 12
	while cursor + 8 <= limit:
		var length := bytes.decode_u32(cursor + 4)
		var start := cursor + 8
		if length > limit - start:
			return {"error": "WAV chunk exceeds its owned sound payload"}
		var tag := bytes.decode_u32(cursor)
		if tag == 0x20746d66 and format_at < 0:
			format_at = start
			format_size = length
		elif tag == 0x61746164 and data_at < 0:
			data_at = start
			data_size = length
		cursor = start + length + (length & 1)
	if format_at < 0 or format_size < 16 or data_at < 0 or data_size <= 0:
		return {"error": "WAV lacks complete fmt/data chunks"}
	var codec := bytes.decode_u16(format_at)
	if codec in [1, 3]:
		var decoded := AudioStreamWAV.load_from_buffer(bytes)
		if decoded == null:
			return {"error": "Godot cannot decode declared PCM/IEEE WAV"}
		decoded.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return {"ok": true, "stream": decoded}
	if codec != 17:
		return {"error": "unsupported WAV codec %d" % codec}
	var channels := bytes.decode_u16(format_at + 2)
	if format_size < 20 or bytes.decode_u16(format_at + 16) < 2 or channels not in [1, 2] \
			or bytes.decode_u16(format_at + 14) != 4:
		return {"error": "IMA WAV needs a mono or stereo 4-bit extended fmt"}
	var rate := bytes.decode_u32(format_at + 4)
	var block_size := bytes.decode_u16(format_at + 12)
	var frames := bytes.decode_u16(format_at + 18)
	var header := channels * 4
	var payload := block_size - header
	if rate <= 0 or payload <= 0 or data_size % block_size != 0 \
			or (channels == 2 and payload % 8 != 0) or frames != 1 + int(payload * 2 / float(channels)):
		return {"error": "invalid IMA WAV block/sample geometry"}
	@warning_ignore("integer_division")
	var blocks := data_size / block_size
	var pcm := PackedByteArray()
	pcm.resize(blocks * frames * channels * 2)
	for block in blocks:
		var start := data_at + block * block_size
		var frame_base := block * frames * channels
		for channel in channels:
			var predictor := bytes.decode_s16(start + 4 * channel)
			var index := clampi(bytes.decode_s8(start + 4 * channel + 2), 0, 88)
			var output := (frame_base + channel) * 2
			pcm.encode_s16(output, predictor)
			for group in range(0, payload, 4 * channels):
				var lane := start + header + group + 4 * channel
				for offset in range(lane, mini(lane + 4, start + block_size)):
					var packed := int(bytes[offset])
					for half in 2:
						var nibble := (packed >> (half * 4)) & 15
						var step: int = IMA_STEP[index]
						var delta := step >> 3
						if nibble & 4: delta += step
						if nibble & 2: delta += step >> 1
						if nibble & 1: delta += step >> 2
						predictor = clampi(predictor + (-delta if nibble & 8 else delta), -32768, 32767)
						index = clampi(index + IMA_INDEX[nibble & 7], 0, 88)
						output += channels * 2
						pcm.encode_s16(output, predictor)
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.stereo = channels == 2
	wave.data = pcm
	return {"ok": true, "stream": wave}
