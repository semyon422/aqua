local ffi = require("ffi")

ffi.cdef [[
	typedef int8_t BYTE;
	typedef int16_t WORD;
	typedef int32_t DWORD;
	typedef int64_t QWORD;
	typedef int BOOL;
	typedef DWORD HMUSIC;
	typedef DWORD HSAMPLE;
	typedef DWORD HCHANNEL;
	typedef DWORD HSTREAM;
	typedef DWORD HRECORD;
	typedef DWORD HSYNC;
	typedef DWORD HDSP;
	typedef DWORD HFX;
	typedef DWORD HPLUGIN;

	typedef struct {
		DWORD freq;
		DWORD chans;
		DWORD flags;
		DWORD ctype;
		DWORD origres;
		HPLUGIN plugin;
		HSAMPLE sample;
		const char *filename;
	} BASS_CHANNELINFO;

	typedef struct {
		DWORD freq;
		float volume;
		float pan;
		DWORD flags;
		DWORD length;
		DWORD max;
		DWORD origres;
		DWORD chans;
		DWORD mingap;
		DWORD mode3d;
		float mindist;
		float maxdist;
		DWORD iangle;
		DWORD oangle;
		float outvol;
		DWORD vam;
		DWORD priority;
	} BASS_SAMPLE;

	typedef struct {
		DWORD flags;
		DWORD hwsize;
		DWORD hwfree;
		DWORD freesam;
		DWORD free3d;
		DWORD minrate;
		DWORD maxrate;
		BOOL eax;
		DWORD minbuf;
		DWORD dsver;
		DWORD latency;
		DWORD initflags;
		DWORD speakers;
		DWORD freq;
	} BASS_INFO;

	typedef struct {
		char *name;
		char *driver;
		DWORD flags;
	} BASS_DEVICEINFO;

	typedef DWORD (STREAMPROC)(HSTREAM handle, void *buffer, DWORD length, void *user);

	BOOL BASS_Init(int device, DWORD freq, DWORD flags, void *win, void *dsguid);
	BOOL BASS_Free();
	BOOL BASS_Start();
	HSAMPLE BASS_SampleCreate(DWORD length, DWORD freq, DWORD chans, DWORD max, DWORD flags);
	BOOL BASS_SampleGetInfo(HSAMPLE handle, BASS_SAMPLE *info);
	BOOL BASS_SampleGetData(HSAMPLE handle, void *buffer);
	BOOL BASS_SampleSetData(HSAMPLE handle, const void *buffer);
	QWORD BASS_ChannelSeconds2Bytes(DWORD handle, double pos);
	QWORD BASS_ChannelGetPosition(DWORD handle, DWORD mode);
	BOOL BASS_ChannelGetInfo(DWORD handle, BASS_CHANNELINFO *info);
	QWORD BASS_ChannelGetLength(DWORD handle, DWORD mode);
	DWORD BASS_ChannelGetData(DWORD handle, const void *buffer, DWORD length);
	HSAMPLE BASS_SampleLoad(BOOL mem, const void *file, QWORD offset, DWORD length, DWORD max, DWORD flags);
	BOOL BASS_SampleFree(HSAMPLE handle);
	BOOL BASS_ChannelFree(DWORD handle);
	BOOL BASS_StreamFree(HSTREAM handle);
	BOOL BASS_ChannelSetAttribute(DWORD handle, DWORD attrib, float value);
	HSTREAM BASS_StreamCreate(DWORD freq, DWORD chans, DWORD flags, STREAMPROC *proc, void *user);
	HSTREAM BASS_StreamCreateFile(BOOL mem, const void *file, QWORD offset, QWORD length, DWORD flags);
	DWORD BASS_SampleGetChannel(HSAMPLE handle, DWORD flags);
	BOOL BASS_ChannelPlay(DWORD handle, BOOL restart);
	BOOL BASS_ChannelStop(DWORD handle);
	BOOL BASS_ChannelPause(DWORD handle);
	DWORD BASS_ChannelIsActive(DWORD handle);
	double BASS_ChannelBytes2Seconds(DWORD handle, QWORD pos);
	BOOL BASS_ChannelSetPosition(DWORD handle, QWORD pos, DWORD mode);
	HPLUGIN BASS_PluginLoad(const char *file, DWORD flags);
	BOOL BASS_PluginFree(HPLUGIN handle);
	DWORD BASS_SampleGetChannels(HSAMPLE handle, HCHANNEL *channels);
	int BASS_ErrorGetCode();
	BOOL BASS_GetInfo(BASS_INFO *info);
	BOOL BASS_SetConfig(DWORD option, DWORD value);
	DWORD BASS_GetConfig(DWORD option);
	DWORD BASS_GetDevice();
	BOOL BASS_SetDevice(DWORD device);
	BOOL BASS_GetDeviceInfo(DWORD device, BASS_DEVICEINFO *info);
	DWORD BASS_StreamPutData(HSTREAM handle, void *buffer, DWORD length);
	DWORD BASS_StreamPutFileData(HSTREAM handle, void *buffer, DWORD length);
]]

---@class bass.DeviceInfoNative
---@field name ffi.cdata*?
---@field driver ffi.cdata*?
---@field flags integer

---@class bass.Device
---@field id integer
---@field enabled boolean
---@field default boolean
---@field init boolean
---@field name string?
---@field driver string?

---@class ffi.namespace*
---@field BASS_Init fun(device: integer, freq: integer, flags: integer, win: ffi.cdata*?, dsguid: ffi.cdata*?): integer
---@field BASS_Free fun(): integer
---@field BASS_SampleCreate fun(length: integer, freq: integer, chans: integer, max: integer, flags: integer): integer
---@field BASS_SampleGetInfo fun(handle: integer, info: ffi.cdata*): integer
---@field BASS_SampleGetData fun(handle: integer, buffer: ffi.cdata*): integer
---@field BASS_SampleSetData fun(handle: integer, buffer: ffi.cdata*): integer
---@field BASS_Start fun(): integer
---@field BASS_ChannelSeconds2Bytes fun(handle: integer, pos: number): integer
---@field BASS_ChannelGetPosition fun(handle: integer, mode: integer): integer
---@field BASS_ChannelGetInfo fun(handle: integer, info: ffi.cdata*): integer
---@field BASS_ChannelGetLength fun(handle: integer, mode: integer): integer
---@field BASS_ChannelGetData fun(handle: integer, buffer: ffi.cdata*, length: integer): integer
---@field BASS_SampleLoad fun(mem: integer, file: ffi.cdata*, offset: integer, length: integer, max: integer, flags: integer): integer
---@field BASS_SampleFree fun(handle: integer): integer
---@field BASS_ChannelFree fun(handle: integer): integer
---@field BASS_StreamFree fun(handle: integer): integer
---@field BASS_ChannelSetAttribute fun(handle: integer, attrib: integer, value: number): integer
---@field BASS_StreamCreate fun(freq: integer, chans: integer, flags: integer, proc: ffi.cdata*, user: ffi.cdata*): integer
---@field BASS_StreamCreateFile fun(mem: integer, file: ffi.cdata*, offset: integer, length: integer, flags: integer): integer
---@field BASS_SampleGetChannel fun(handle: integer, flags: integer): integer
---@field BASS_ChannelPlay fun(handle: integer, restart: integer): integer
---@field BASS_ChannelStop fun(handle: integer): integer
---@field BASS_ChannelPause fun(handle: integer): integer
---@field BASS_ChannelIsActive fun(handle: integer): integer
---@field BASS_ChannelBytes2Seconds fun(handle: integer, pos: integer): number
---@field BASS_ChannelSetPosition fun(handle: integer, pos: integer, mode: integer): integer
---@field BASS_PluginLoad fun(file: string, flags: integer): integer
---@field BASS_PluginFree fun(handle: integer): integer
---@field BASS_SampleGetChannels fun(handle: integer, channels: ffi.cdata*): integer
---@field BASS_ErrorGetCode fun(): integer
---@field BASS_GetInfo fun(info: ffi.cdata*): integer
---@field BASS_SetConfig fun(option: integer, value: integer): integer
---@field BASS_GetConfig fun(option: integer): integer
---@field BASS_GetDevice fun(): integer
---@field BASS_SetDevice fun(device: integer): integer
---@field BASS_GetDeviceInfo fun(device: integer, info: ffi.cdata*): integer
---@field BASS_StreamPutData fun(handle: integer, buffer: ffi.cdata*, length: integer): integer
---@field BASS_StreamPutFileData fun(handle: integer, buffer: ffi.cdata*, length: integer): integer

local bass_config = require("bass.config")
local bass_device_info = require("bass.device_info")

local bass = ffi.load("bass", true)
local _bass = newproxy(true)
local __bass = {}

local mt = getmetatable(_bass)
mt.__index = bass

setmetatable(__bass, {__index = _bass})

local Plugins = {
	Windows = {"bass_ffmpeg.dll"},
	Linux = {"libbass_ffmpeg.so"},
	OSX = {"libbass_ffmpeg.dylib"},
}

local plugins_loaded = false

local function load_plugins()
	if plugins_loaded then
		return
	end

	local plugins = Plugins[jit.os]
	if not plugins then
		plugins_loaded = true
		return
	end

	for _, file in ipairs(plugins) do
		bass.BASS_PluginLoad(file, 0)
	end
	plugins_loaded = true
end

---@param device number?
function __bass.init(device)
	local bass_error_code = require("bass.error_code")
	local bass_assert = require("bass.assert")

	if bass.BASS_Init(device or -1, 44100, 0, nil, nil) == 0 then
		print("BASS_Init failed")
		print(bass_error_code())
		return
	end

	mt.__gc = function()
		bass_assert(bass.BASS_Free() ~= 0)
		bass_assert(bass.BASS_PluginFree(0) ~= 0)
	end

	load_plugins()
end

---@return boolean
function __bass.initNoSound()
	-- BASS_GetDevice() returns -1 when uninitialized, non-negative when initialized.
	-- BASS state is thread-local, so every worker needs its own no-sound device.
	local device = tonumber(bass.BASS_GetDevice())
	if device >= 0 then
		-- Plugins belong to the process-wide BASS instance. Loading them again
		-- returns BASS_ERROR_ALREADY.
		return true
	end
	if bass.BASS_Init(0, 44100, 0, nil, nil) == 0 then
		return false
	end
	load_plugins()
	return true
end

function __bass.reinit()
	local device = bass.BASS_GetDevice()
	local flags = 128 -- BASS_DEVICE_REINIT
	if device == -1 then -- BASS_ERROR_INIT
		device = 1
		flags = 0
	end
	local bass_assert = require("bass.assert")
	bass_assert(bass.BASS_Init(device, 44100, flags, nil, nil) ~= 0)
end

local info = ffi.new("BASS_INFO[1]")

---@return ffi.cdata*
function __bass.getInfo()
	bass.BASS_GetInfo(info)
	return info[0]
end

local device_info = ffi.new("BASS_DEVICEINFO[1]")

---@return bass.Device[]
function __bass.getDevices()
	---@type bass.Device[]
	local devices = {}

	---@type bass.DeviceInfoNative
	local info = device_info[0]
	local device = 0
	while bass.BASS_GetDeviceInfo(device, device_info) ~= 0 do
		---@type bass.Device
		local d = {
			id = device,
			enabled = bit.band(info.flags, bass_device_info.BASS_DEVICE_ENABLED) ~= 0,
			default = bit.band(info.flags, bass_device_info.BASS_DEVICE_DEFAULT) ~= 0,
			init = bit.band(info.flags, bass_device_info.BASS_DEVICE_INIT) ~= 0,
		}
		if info.name ~= nil then -- not NULL
			d.name = ffi.string(info.name)
		end
		if info.driver ~= nil then -- not NULL
			d.driver = ffi.string(info.driver)
		end
		table.insert(devices, d)
		device = device + 1
	end

	return devices
end

---@return audio.Device[]
function __bass.getPlaybackDevices()
	---@type audio.Device[]
	local devices = {}
	for _, d in ipairs(__bass.getDevices()) do
		local name = d.name
		if d.enabled and d.id > 0 and name then
			devices[#devices + 1] = {id = d.id, name = name, key = d.driver or name}
		end
	end
	return devices
end

__bass.default_dev_period = bass.BASS_GetConfig(bass_config.BASS_CONFIG_DEV_PERIOD)
__bass.default_dev_buffer = bass.BASS_GetConfig(bass_config.BASS_CONFIG_DEV_BUFFER)

---@param period number
function __bass.setDevicePeriod(period)
	bass.BASS_SetConfig(bass_config.BASS_CONFIG_DEV_PERIOD, period)
end

---@param buffer number
function __bass.setDeviceBuffer(buffer)
	bass.BASS_SetConfig(bass_config.BASS_CONFIG_DEV_BUFFER, buffer)
end

return __bass
