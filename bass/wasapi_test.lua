local ffi = require("ffi")
local wasapi = require("bass.wasapi")
local Device = require("audio.Device")

local test = {}

---@param t testing.T
function test.playback_devices(t)
	---@type ffi.cdata*
	local name = ffi.new("char[16]", "Speakers")
	---@type ffi.cdata*
	local endpoint = ffi.new("char[16]", "endpoint")
	local api = {
		---@param id integer
		---@param info bass.wasapi.DeviceInfo
		BASS_WASAPI_GetDeviceInfo = function(id, info)
			if id > 3 then return 0 end
			info.name = name
			info.flags = ({17, 0, 3, 1})[id + 1] -- Input, disabled, default, secondary.
			info.id = id == 2 and endpoint or nil
			return 1
		end,
	}
	local devices = wasapi.getPlaybackDevices(api --[[@as bass.wasapi.Api]])
	t:eq(#devices, 2)
	t:eq(devices[1].name, "Speakers")
	t:eq(devices[1].default, true)
	t:eq(Device.lookup(devices, "endpoint"), 2)
	t:eq(Device.lookup(devices, "Speakers"), 3)
	t:eq(Device.lookup(devices, "missing"), nil)
end

return test
