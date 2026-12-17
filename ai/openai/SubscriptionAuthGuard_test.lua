local SubscriptionAuthGuard = require("ai.openai.SubscriptionAuthGuard")
local SubscriptionAuth = require("ai.openai.SubscriptionAuth")
local Scheduler = require("web.luasocket.CosocketScheduler")
local json = require("web.json")
local mime = require("mime")

local test = {}

---@param t testing.T
function test.releases_guard_after_authentication_exception(t)
	local calls = 0
	local auth = {
		getAccess = function()
			calls = calls + 1
			if calls == 1 then error("refresh failed") end
			return "access", "account"
		end,
	}
	local scheduler = {sleep = function() error("guard remained locked") end}
	local guard = SubscriptionAuthGuard(auth --[[@as openai.ISubscriptionAuth]], scheduler --[[@as web.CosocketScheduler]])

	local ok, err = pcall(guard.getAccess, guard)
	t:eq(ok, false)
	t:assert(tostring(err):find("refresh failed", 1, true))
	t:eq(guard.busy, false)
	t:tdeq({guard:getAccess()}, {"access", "account"})
end

---@param t testing.T
function test.concurrent_rejections_share_rotation_even_if_first_waiter_is_canceled(t)
	local now, requests, saves = 0, 0, 0
	local scheduler = Scheduler(nil, function() return now end)
	local claims = {["https://api.openai.com/auth"] = {chatgpt_account_id = "account"}}
	local token = "header." .. mime.b64(json.encode(claims)) .. ".signature"
	local auth = SubscriptionAuth({scheduler = scheduler,
		credentials = {access_token = "old", refresh_token = "old-refresh", expires_at = 3600, account_id = "account"},
		open_url = function() return true end, get_time = function() return 0 end,
		request = function()
			requests = requests + 1
			assert(scheduler:sleep(1))
			return {status = 200, body = json.encode({access_token = token, refresh_token = "rotated", expires_in = 3600})}
		end,
		save_credentials = function() saves = saves + 1 end,
	})
	local guard = SubscriptionAuthGuard(auth, scheduler)
	local _, _, _, revision = guard:getAccess()
	local err, new_token
	local first = coroutine.create(function()
		local _, _, access_err = guard:getAccess(revision)
		err = access_err
	end)
	local second = coroutine.create(function()
		new_token = guard:getAccess(revision)
	end)
	scheduler:resume(first)
	scheduler:resume(second)
	t:eq(requests, 1)
	t:eq(saves, 0)
	scheduler:cancel(first)
	t:eq(err, "canceled")
	now = 1
	scheduler:updateTimers()
	t:eq(new_token, token)
	t:eq(requests, 1)
	t:eq(saves, 1)
	t:eq(guard.busy, false)
end

return test
