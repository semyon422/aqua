local bit = require("bit")
local ffi = require("ffi")
require("bass")

ffi.cdef [[
	typedef struct {
		const char *name, *id;
		DWORD type, flags;
		float minperiod, defperiod;
		DWORD mixfreq, mixchans;
	} BASS_WASAPI_DEVICEINFO;
	typedef struct {
		DWORD initflags, freq, chans, format, buflen;
		float volmax, volmin, volstep;
	} BASS_WASAPI_INFO;
	BOOL BASS_WASAPI_GetDeviceInfo(DWORD device, BASS_WASAPI_DEVICEINFO *info);
	DWORD BASS_WASAPI_CheckFormat(DWORD device, DWORD freq, DWORD chans, DWORD flags);
	BOOL BASS_WASAPI_Init(int device, DWORD freq, DWORD chans, DWORD flags, float buffer, float period, void *proc, void *user);
	BOOL BASS_WASAPI_GetInfo(BASS_WASAPI_INFO *info);
	BOOL BASS_WASAPI_Start(void);
	BOOL BASS_WASAPI_Stop(BOOL reset);
	BOOL BASS_WASAPI_Free(void);
	BOOL BASS_WASAPI_IsStarted(void);
	DWORD BASS_WASAPI_GetData(void *buffer, DWORD length);
]]

---@class bass.wasapi.DeviceInfo: ffi.cdata*
---@field name ffi.cdata*
---@field id ffi.cdata*?
---@field flags integer
---@field mixfreq integer
---@field mixchans integer
---@field minperiod number

---@class bass.wasapi.Info: ffi.cdata*
---@field buflen integer

---@class bass.wasapi.Api
---@field BASS_WASAPI_GetDeviceInfo fun(id: integer, device: bass.wasapi.DeviceInfo): integer
---@field BASS_WASAPI_CheckFormat fun(id: integer, rate: integer, channels: integer, flags: integer): integer
---@field BASS_WASAPI_Init fun(id: integer, rate: integer, channels: integer, flags: integer, buffer: number, period: number, proc: ffi.cdata*, user: ffi.cdata*): integer
---@field BASS_WASAPI_GetInfo fun(info: bass.wasapi.Info): integer
---@field BASS_WASAPI_Start fun(): integer
---@field BASS_WASAPI_Stop fun(reset: integer): integer
---@field BASS_WASAPI_Free fun(): integer
---@field BASS_WASAPI_IsStarted fun(): integer
---@field BASS_WASAPI_GetData fun(buffer: nil, length: integer): integer

local wasapi = {
	BASS_WASAPI_EXCLUSIVE = 1,
	BASS_WASAPI_EVENT = 16,
	BASS_DEVICE_ENABLED = 1,
	BASS_DEVICE_DEFAULT = 2,
	BASS_DEVICE_INPUT = 16,
	BASS_ERROR_BUSY = 46,
	BASS_ERROR_WASAPI_DENIED = 5003,
	WASAPIPROC_BASS = ffi.cast("void *", -1),
}

---@return bass.wasapi.Api
function wasapi.load()
	return ffi.load("basswasapi") --[[@as bass.wasapi.Api]]
end

---@class bass.wasapi.PlaybackDevice: audio.Device
---@field default boolean
---@field mixfreq integer
---@field mixchans integer
---@field minperiod number

---@param api bass.wasapi.Api?
---@return bass.wasapi.PlaybackDevice[]
function wasapi.getPlaybackDevices(api)
	api = api or wasapi.load()
	---@type bass.wasapi.PlaybackDevice[]
	local devices = {}
	local info = ffi.new("BASS_WASAPI_DEVICEINFO") --[[@as bass.wasapi.DeviceInfo]]
	local id = 0
	while api.BASS_WASAPI_GetDeviceInfo(id, info) ~= 0 do
		if bit.band(info.flags, wasapi.BASS_DEVICE_ENABLED + wasapi.BASS_DEVICE_INPUT) == wasapi.BASS_DEVICE_ENABLED then
			local name = ffi.string(info.name)
			devices[#devices + 1] = {
				id = id, name = name, key = info.id ~= nil and ffi.string(info.id) or name,
				default = bit.band(info.flags, wasapi.BASS_DEVICE_DEFAULT) ~= 0,
				mixfreq = info.mixfreq, mixchans = info.mixchans, minperiod = info.minperiod,
			}
		end
		id = id + 1
	end
	return devices
end

return wasapi
