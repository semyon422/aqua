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

setmetatable(audio, {__index = jit.os == "Windows" and ffi.load("SDL3") or ffi.C})
return audio
