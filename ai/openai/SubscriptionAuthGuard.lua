local class = require("class")
local coext = require("coext")
local table_util = require("table_util")

---@class openai.SubscriptionAuthGuard
---@operator call: openai.SubscriptionAuthGuard
---@field auth openai.ISubscriptionAuth
---@field scheduler web.CosocketScheduler
---@field busy boolean
local SubscriptionAuthGuard = class()

---@param auth openai.ISubscriptionAuth
---@param scheduler web.CosocketScheduler
function SubscriptionAuthGuard:new(auth, scheduler)
	self.auth = auth
	self.scheduler = scheduler
	self.busy = false
end

-- Cancellation can abandon the wait but must not interrupt an exchange or its save.
---@param operation fun(): ...any
---@param stop (fun(): string?)?
function SubscriptionAuthGuard:run(operation, stop)
	local function wait()
		local err = stop and stop()
		if err then return err end
		local _, wait_err = self.scheduler:sleep(0.01)
		return wait_err
	end
	while self.busy do
		local err = wait()
		if err then return nil, err end
	end
	local err = stop and stop()
	if err then return nil, err end
	self.busy = true
	local result
	local function run()
		result = table_util.pack(xpcall(operation, debug.traceback))
		self.busy = false
	end
	if coroutine.running() then
		local ok, start_err = coroutine.resume(coext.detach(coroutine.create(run)))
		if not ok then
			self.busy = false
			error(start_err, 0)
		end
	else
		run()
	end
	while not result do
		err = wait()
		if err then return nil, err end
	end
	err = stop and stop()
	if err then return nil, err end
	if not result[1] then error(result[2], 0) end
	return result
end

---@param rejected_revision integer?
---@param stop (fun(): string?)?
---@return string?
---@return string?
---@return string?
---@return integer?
function SubscriptionAuthGuard:getAccess(rejected_revision, stop)
	local result, err = self:run(function() return self.auth:getAccess(rejected_revision) end, stop)
	if not result then return nil, nil, err end
	return result[2], result[3], result[4], result[5]
end

return SubscriptionAuthGuard
