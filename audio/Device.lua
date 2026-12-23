---@class audio.Device.Format
---@field id integer
---@field name string
---@field driver string
---@field sample_rate integer
---@field channels integer
---@field sample_frames integer

---@class audio.Device
---@field id integer
---@field name string
---@field key string

local Device = {}

---@param devices audio.Device[]
---@param key string
---@return integer?
function Device.lookup(devices, key)
	for _, device in ipairs(devices) do
		if device.key == key then return device.id end
	end
end

return Device
