local ffi = require("ffi")

ffi.cdef [[
	typedef uint32_t SDL_InitFlags;
	typedef uint32_t SDL_AudioDeviceID;
	typedef uint16_t SDL_AudioFormat;

	typedef struct SDL_AudioSpec {
		SDL_AudioFormat format;
		int channels;
		int freq;
	} SDL_AudioSpec;

	typedef struct SDL_AudioStream SDL_AudioStream;
	typedef void (*SDL_AudioStreamCallback)(void *userdata, SDL_AudioStream *stream, int additional_amount, int total_amount);

	void SDL_QuitSubSystem(SDL_InitFlags flags);
	bool SDL_ResetHint(const char *name);
	bool SDL_SetHint(const char *name, const char *value);
	bool SDL_InitSubSystem(SDL_InitFlags flags);
	SDL_InitFlags SDL_WasInit(SDL_InitFlags flags);
	const char *SDL_GetCurrentAudioDriver(void);
	SDL_AudioDeviceID *SDL_GetAudioPlaybackDevices(int *count);
	const char *SDL_GetAudioDeviceName(SDL_AudioDeviceID devid);
	bool SDL_GetAudioDeviceFormat(SDL_AudioDeviceID devid, SDL_AudioSpec *spec, int *sample_frames);
	SDL_AudioStream *SDL_OpenAudioDeviceStream(SDL_AudioDeviceID devid, const SDL_AudioSpec *spec, SDL_AudioStreamCallback callback, void *userdata);
	SDL_AudioDeviceID SDL_GetAudioStreamDevice(SDL_AudioStream *stream);
	int SDL_GetAudioStreamQueued(SDL_AudioStream *stream);
	bool SDL_PutAudioStreamData(SDL_AudioStream *stream, const void *buf, int len);
	bool SDL_ClearAudioStream(SDL_AudioStream *stream);
	bool SDL_PauseAudioStreamDevice(SDL_AudioStream *stream);
	bool SDL_ResumeAudioStreamDevice(SDL_AudioStream *stream);
	void SDL_DestroyAudioStream(SDL_AudioStream *stream);
	const char *SDL_GetError(void);
	void SDL_free(void *mem);
]]

---@class sdl3.audio.AudioSpec
---@field format integer
---@field channels integer
---@field freq integer

---@class sdl3.audio.DeviceIds: ffi.cdata*
---@field [integer] integer

---@class sdl3.audio
---@field SDL_QuitSubSystem fun(flags: integer)
---@field SDL_ResetHint fun(name: string): boolean
---@field SDL_SetHint fun(name: string, value: string): boolean
---@field SDL_InitSubSystem fun(flags: integer): boolean
---@field SDL_WasInit fun(flags: integer): integer
---@field SDL_GetCurrentAudioDriver fun(): ffi.cdata*?
---@field SDL_GetAudioPlaybackDevices fun(count: ffi.cdata*): sdl3.audio.DeviceIds?
---@field SDL_GetAudioDeviceName fun(device_id: integer): ffi.cdata*?
---@field SDL_GetAudioDeviceFormat fun(device_id: integer, spec: ffi.cdata*, sample_frames: ffi.cdata*): boolean
---@field SDL_OpenAudioDeviceStream fun(device_id: integer, spec: ffi.cdata*, callback: nil, userdata: nil): ffi.cdata*?
---@field SDL_GetAudioStreamDevice fun(stream: ffi.cdata*): integer
---@field SDL_GetAudioStreamQueued fun(stream: ffi.cdata*): integer
---@field SDL_PutAudioStreamData fun(stream: ffi.cdata*, data: ffi.cdata*, bytes: integer): boolean
---@field SDL_ClearAudioStream fun(stream: ffi.cdata*): boolean
---@field SDL_PauseAudioStreamDevice fun(stream: ffi.cdata*): boolean
---@field SDL_ResumeAudioStreamDevice fun(stream: ffi.cdata*): boolean
---@field SDL_DestroyAudioStream fun(stream: ffi.cdata*)
---@field SDL_GetError fun(): ffi.cdata*?
---@field SDL_free fun(memory: ffi.cdata*)
local audio = {
	SDL_INIT_AUDIO = 0x10,
	SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK = 0xFFFFFFFF,
	SDL_AUDIO_F32LE = 0x8120,
}

---@class sdl3.audio.Stream
---@field handle ffi.cdata*
---@field device audio.Device.Format

local configured_sample_frames = 0

---@return string error
function audio.getError()
	local ptr = audio.SDL_GetError()
	return ptr ~= nil and ffi.string(ptr) or "Unknown SDL error"
end

---@return audio.Device[]
function audio.getPlaybackDevices()
	---@type audio.Device[]
	local result = {}
	local counts = {} ---@type table<string, integer>
	---@type {[0]: integer}
	local count = ffi.new("int[1]")
	local devices = audio.SDL_GetAudioPlaybackDevices(count)
	if devices ~= nil then
		for i = 0, count[0] - 1 do
			local name = audio.SDL_GetAudioDeviceName(devices[i])
			if name ~= nil then
				local label = ffi.string(name)
				local n = (counts[label] or 0) + 1
				counts[label] = n
				-- SDL device IDs change between sessions.
				local name = n == 1 and label or ("%d. %s"):format(n, label)
				result[#result + 1] = {id = devices[i], name = name, key = name}
			end
		end
		audio.SDL_free(devices)
	end
	return result
end

---@param sample_frames integer
---@param driver_name string?
---@return audio.Device.Format? status
---@return string? error
function audio.init(sample_frames, driver_name)
	if driver_name == "pipewire" and jit.os ~= "Linux" then
		return nil, "SDL3 PipeWire is only available on Linux"
	end
	if driver_name == "wasapi" and jit.os ~= "Windows" then
		return nil, "SDL3 WASAPI is only available on Windows"
	end
	if audio.SDL_WasInit(audio.SDL_INIT_AUDIO) == 0 then
		if driver_name and not audio.SDL_SetHint("SDL_AUDIO_DRIVER", driver_name) then
			return nil, audio.getError()
		end
		if not audio.SDL_SetHint("SDL_AUDIO_DEVICE_SAMPLE_FRAMES", tostring(sample_frames)) then
			return nil, audio.getError()
		end
		if not audio.SDL_InitSubSystem(audio.SDL_INIT_AUDIO) then
			return nil, audio.getError()
		end
	end

	local driver_ptr = audio.SDL_GetCurrentAudioDriver()
	local driver = driver_ptr ~= nil and ffi.string(driver_ptr) or ""
	if driver_name and driver ~= driver_name then
		return nil, "SDL initialized the " .. driver .. " audio driver instead of " .. driver_name
	end

	local first = audio.getPlaybackDevices()[1]
	---@type {[0]: sdl3.audio.AudioSpec}
	local spec = ffi.new("SDL_AudioSpec[1]")
	---@type {[0]: integer}
	local actual_frames = ffi.new("int[1]")
	if not audio.SDL_GetAudioDeviceFormat(audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, spec, actual_frames) then
		return nil, audio.getError()
	end

	local device_sample_frames = actual_frames[0]
	if device_sample_frames <= 0 then
		device_sample_frames = sample_frames
	end
	configured_sample_frames = device_sample_frames
	return {
		id = first and first.id or audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
		name = first and first.name or "Default playback device",
		driver = driver,
		sample_rate = spec[0].freq,
		channels = spec[0].channels,
		sample_frames = device_sample_frames,
	}
end

---@param sample_rate integer
---@param channels integer
---@param id integer?
---@return sdl3.audio.Stream
function audio.open(sample_rate, channels, id)
	---@type {[0]: sdl3.audio.AudioSpec}
	local spec = ffi.new("SDL_AudioSpec[1]")
	spec[0].format = audio.SDL_AUDIO_F32LE
	spec[0].channels = channels
	spec[0].freq = sample_rate
	local handle = audio.SDL_OpenAudioDeviceStream(id or audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, spec, nil, nil)
	assert(handle ~= nil, audio.getError())

	---@type {[0]: sdl3.audio.AudioSpec}
	local device_spec = ffi.new("SDL_AudioSpec[1]")
	---@type {[0]: integer}
	local sample_frames = ffi.new("int[1]")
	local device_id = audio.SDL_GetAudioStreamDevice(handle)
	if not audio.SDL_GetAudioDeviceFormat(device_id, device_spec, sample_frames) then
		local message = audio.getError()
		audio.SDL_DestroyAudioStream(handle)
		error(message)
	end
	local name_ptr = audio.SDL_GetAudioDeviceName(device_id)
	local driver_ptr = audio.SDL_GetCurrentAudioDriver()
	local device_sample_frames = sample_frames[0]
	if device_sample_frames <= 0 then
		device_sample_frames = configured_sample_frames
	end
	return {
		handle = handle,
		device = {
			id = device_id,
			name = name_ptr ~= nil and ffi.string(name_ptr) or "Default playback device",
			driver = driver_ptr ~= nil and ffi.string(driver_ptr) or "",
			sample_rate = device_spec[0].freq,
			channels = device_spec[0].channels,
			sample_frames = device_sample_frames,
		},
	}
end

---@param stream sdl3.audio.Stream
---@return integer bytes
function audio.getQueued(stream)
	local bytes = audio.SDL_GetAudioStreamQueued(stream.handle)
	assert(bytes >= 0, audio.getError())
	return bytes
end

---@param stream sdl3.audio.Stream
---@param data ffi.cdata*
---@param bytes integer
function audio.put(stream, data, bytes)
	assert(audio.SDL_PutAudioStreamData(stream.handle, data, bytes), audio.getError())
end

---@param stream sdl3.audio.Stream
function audio.clear(stream)
	assert(audio.SDL_ClearAudioStream(stream.handle), audio.getError())
end

---@param stream sdl3.audio.Stream
function audio.play(stream)
	assert(audio.SDL_ResumeAudioStreamDevice(stream.handle), audio.getError())
end

---@param stream sdl3.audio.Stream
function audio.pause(stream)
	assert(audio.SDL_PauseAudioStreamDevice(stream.handle), audio.getError())
end

---@param stream sdl3.audio.Stream
function audio.close(stream)
	audio.SDL_DestroyAudioStream(stream.handle)
end

setmetatable(audio, {__index = jit.os == "Windows" and ffi.load("SDL3") or ffi.C})
return audio
