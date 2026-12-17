local class = require("class")
local digest = require("digest")
---@type {b64: fun(value: string): string, unb64: fun(value: string): string?}
local mime = require("mime")
local Observable = require("Observable")
local random = require("web.random")
local HttpServer = require("web.http.Server")
---@type {escape: fun(value: string): string, unescape: fun(value: string): string}
local socket_url = require("socket.url")
local json = require("web.json")

---@alias openai.SubscriptionAuthStatus
---| "unauthenticated"
---| "logging_in"
---| "authenticated"
---| "error"

---@class openai.SubscriptionCredentials
---@field access_token string
---@field refresh_token string
---@field expires_at integer
---@field account_id string

---@alias openai.SaveSubscriptionCredentials fun(credentials: openai.SubscriptionCredentials): boolean?, string?
---@alias openai.ExchangeSubscriptionCode fun(code: string, verifier: string, redirect_uri: string): boolean?, string?

---@class openai.SubscriptionAuthOptions
---@field scheduler web.CosocketScheduler
---@field credentials openai.SubscriptionCredentials
---@field save_credentials openai.SaveSubscriptionCredentials
---@field open_url fun(url: string): boolean
---@field request openai.RequestFunc
---@field server_factory (fun(handler: fun(req: web.Request, res: web.Response)): web.HttpServer)?
---@field get_time (fun(): integer)?
---@field sleep (fun(seconds: number))?

---@class openai.TokenClaims
---@field exp any?
---@field ["https://api.openai.com/auth"] any?

---@class openai.TokenResponse
---@field access_token any?
---@field refresh_token any?
---@field expires_in any?
---@field error_description any?
---@field error any?

---@class openai.DeviceCodeResponse
---@field interval any?
---@field user_code any?
---@field usercode any?
---@field device_auth_id any?
---@field authorization_code any?
---@field code_verifier any?

---@class openai.DeviceCode
---@field verification_url string
---@field user_code string
---@field device_auth_id string
---@field interval number

---@class openai.SubscriptionAuth
---@operator call: openai.SubscriptionAuth
---@field request openai.RequestFunc
---@field credentials openai.SubscriptionCredentials
---@field save_credentials openai.SaveSubscriptionCredentials
---@field revision integer
---@field rejected_revision integer?
---@field pending_credentials openai.SubscriptionCredentials?
---@field owner_changed boolean?
---@field open_url fun(url: string): boolean
---@field server_factory fun(handler: fun(req: web.Request, res: web.Response)): web.HttpServer
---@field get_time fun(): integer
---@field sleep fun(seconds: number)
---@field observable util.Observable
---@field status openai.SubscriptionAuthStatus
---@field auth_url string?
---@field error string?
---@field verifier string?
---@field state string?
---@field server web.HttpServer?
local SubscriptionAuth = class()

SubscriptionAuth.client_id = "app_EMoamEEZ73f0CkXaXp7hrann"
SubscriptionAuth.authorize_url = "https://auth.openai.com/oauth/authorize"
SubscriptionAuth.token_url = "https://auth.openai.com/oauth/token"
SubscriptionAuth.device_code_url = "https://auth.openai.com/api/accounts/deviceauth/usercode"
SubscriptionAuth.device_token_url = "https://auth.openai.com/api/accounts/deviceauth/token"
SubscriptionAuth.device_verification_url = "https://auth.openai.com/codex/device"
SubscriptionAuth.device_redirect_uri = "https://auth.openai.com/deviceauth/callback"
SubscriptionAuth.redirect_uri = "http://localhost:1455/auth/callback"
SubscriptionAuth.scope = "openid profile email offline_access"
SubscriptionAuth.callback_port = 1455
SubscriptionAuth.device_login_timeout = 15 * 60

---@param value string
---@return string
local function base64Url(value)
	return (mime.b64(value):gsub("%s", ""):gsub("+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

---@param value string
---@return string
local function formEscape(value)
	return (socket_url.escape(value):gsub("%%20", "+"))
end

---@param params {[string]: string}
---@return string
local function encodeForm(params)
	---@type string[]
	local keys = {}
	for key in pairs(params) do table.insert(keys, key) end
	table.sort(keys)
	---@type string[]
	local output = {}
	for _, key in ipairs(keys) do
		table.insert(output, formEscape(key) .. "=" .. formEscape(params[key]))
	end
	return table.concat(output, "&")
end

---@param value string
---@return string
local function htmlEscape(value)
	return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

---@param token string
---@return table?
local function getTokenClaims(token)
	local payload = token:match("^[^.]+%.([^.]+)%.")
	if not payload then return end
	payload = string.gsub(payload, "-", "+")
	payload = string.gsub(payload, "_", "/")
	payload = payload .. string.rep("=", (4 - #payload % 4) % 4)
	---@type string?
	local decoded = mime.unb64(payload)
	---@type openai.TokenClaims?
	local claims = decoded and json.decode_safe(decoded) or nil
	if type(claims) == "table" then return claims end
end

---@param token string
---@return string?
local function getAccountId(token)
	local claims = getTokenClaims(token)
	local auth = type(claims) == "table" and claims["https://api.openai.com/auth"] or nil
	local account_id = type(auth) == "table" and auth.chatgpt_account_id or nil
	if type(account_id) == "string" and account_id ~= "" then return account_id end
end

---@param token string
---@return integer?
local function getTokenExpiration(token)
	local claims = getTokenClaims(token)
	local expires_at = type(claims) == "table" and claims.exp or nil
	if type(expires_at) == "number" and expires_at >= 0 and expires_at % 1 == 0 then return expires_at end
end

---@param options openai.SubscriptionAuthOptions
function SubscriptionAuth:new(options)
	self.request = assert(options.request, "request is required")
	self.credentials = assert(options.credentials, "credentials are required")
	self.save_credentials = assert(options.save_credentials, "save_credentials is required")
	self.revision = 0
	self.open_url = assert(options.open_url, "open_url is required")
	self.server_factory = options.server_factory or function(handler)
		return HttpServer(options.scheduler, handler, {client_timeout = 30})
	end
	self.get_time = options.get_time or os.time
	self.sleep = options.sleep or function(seconds) options.scheduler:sleep(seconds) end
	self.observable = Observable()
	self.status = self:isAuthenticated() and "authenticated" or "unauthenticated"
end

---@return boolean
function SubscriptionAuth:isAuthenticated()
	return self.credentials.access_token ~= "" or self.credentials.refresh_token ~= ""
end

---@param observer function|table
function SubscriptionAuth:onChanged(observer)
	self.observable:add(observer)
end

---@param observer function|table
function SubscriptionAuth:offChanged(observer)
	self.observable:remove(observer)
end

function SubscriptionAuth:emitChanged()
	self.observable:send({type = "ai_auth_changed"})
end

---@param status openai.SubscriptionAuthStatus
---@param err string?
function SubscriptionAuth:setStatus(status, err)
	self.status = status
	self.error = err
	self:emitChanged()
end

---@return string
function SubscriptionAuth:createAuthorizationUrl()
	self.verifier = base64Url(random.bytes(32))
	self.state = random.hex(32)
	local challenge = base64Url(digest.hash("sha256", self.verifier))
	local query = encodeForm({
		response_type = "code",
		client_id = self.client_id,
		redirect_uri = self.redirect_uri,
		scope = self.scope,
		code_challenge = challenge,
		code_challenge_method = "S256",
		state = self.state,
		id_token_add_organizations = "true",
		codex_cli_simplified_flow = "true",
		originator = "openai-proxy",
	})
	return self.authorize_url .. "?" .. query
end

---@param uri string
---@return {[string]: string}
local function parseQuery(uri)
	local query = uri:match("%?(.*)$") or ""
	---@type {[string]: string}
	local params = {}
	-- LuaLS 3.19 does not infer gmatch captures in generic-for loops.
	---@diagnostic disable-next-line: no-unknown
	for pair in query:gmatch("[^&]+") do
		---@type string?, string?
		local key, value = pair:match("^([^=]+)=?(.*)$")
		if key then
			params[socket_url.unescape((key:gsub("%+", " ")))] = socket_url.unescape((value:gsub("%+", " ")))
		end
	end
	return params
end

---@param res web.Response
---@param status integer
---@param title string
---@param message string
local function sendHtml(res, status, title, message)
	local body = ("<!doctype html><meta charset=utf-8><title>%s</title><h1>%s</h1><p>%s</p>")
		:format(htmlEscape(title), htmlEscape(title), htmlEscape(message))
	res.status = status
	res.headers:set("Content-Type", "text/html; charset=utf-8")
	res:set_length(#body)
	res:send(body)
end

---@param params {[string]: string}
---@return table?
---@return string?
function SubscriptionAuth:requestToken(params)
	local res = self.request(self.token_url, encodeForm(params), {
		method = "POST",
		timeout = 15,
		headers = {['Content-Type'] = "application/x-www-form-urlencoded"},
	})
	if not res then return nil, "OpenAI token request failed" end
	local decoded = json.decode_safe(res.body)
	---@cast decoded openai.TokenResponse?
	if res.status < 200 or res.status >= 300 then
		local code = type(decoded) == "table" and decoded.error
		return nil, ("OpenAI token request returned HTTP %d%s"):format(res.status,
			code == "invalid_grant" and " (invalid_grant)" or "")
	elseif type(decoded) ~= "table" then
		return nil, "Invalid OpenAI token response"
	end
	return decoded
end

---@param tokens openai.TokenResponse
---@return boolean
---@return string?
function SubscriptionAuth:storeTokens(tokens)
	if type(tokens.access_token) ~= "string" or tokens.access_token == "" then
		return false, "OpenAI token response is missing access_token"
	end
	local refresh_token = tokens.refresh_token
	if type(refresh_token) ~= "string" or refresh_token == "" then
		return false, "OpenAI token response is missing refresh_token"
	end
	local account_id = getAccountId(tokens.access_token)
	if not account_id then return false, "OpenAI access token has no ChatGPT account ID" end
	---@type integer?
	local expires_at
	if type(tokens.expires_in) == "number" and tokens.expires_in >= 0 then
		expires_at = self.get_time() + math.floor(tokens.expires_in)
	else
		expires_at = getTokenExpiration(tokens.access_token)
	end
	if not expires_at then return false, "OpenAI token response has no expiration" end
	self.pending_credentials = {access_token = tokens.access_token, refresh_token = refresh_token,
		expires_at = expires_at, account_id = account_id}
	return self:persistPendingCredentials()
end

-- Retry persisting the issued pair, not exchanging the spent token on disk.
---@return boolean
---@return string?
function SubscriptionAuth:persistPendingCredentials()
	if self.owner_changed then return false, "OpenAI credential owner has changed" end
	local pending = assert(self.pending_credentials)
	local ok, saved, code = pcall(self.save_credentials, pending)
	if ok and saved == false and code == "owner_changed" then
		self.owner_changed = true
		self.pending_credentials = nil
		return false, "OpenAI credential owner has changed"
	end
	if not ok or saved == false then return false, "OpenAI credential write failed" end
	self.credentials.access_token = pending.access_token
	self.credentials.refresh_token = pending.refresh_token
	self.credentials.expires_at = pending.expires_at
	self.credentials.account_id = pending.account_id
	self.pending_credentials = nil
	self.revision = self.revision + 1
	self.rejected_revision = nil
	self:setStatus(self:isAuthenticated() and "authenticated" or "unauthenticated")
	return true
end

---@param code string
---@param verifier string?
---@param redirect_uri string?
---@return boolean
---@return string?
function SubscriptionAuth:exchangeAuthorizationCode(code, verifier, redirect_uri)
	if self.owner_changed then return false, "OpenAI credential owner has changed" end
	local tokens, err = self:requestToken({
		grant_type = "authorization_code",
		client_id = self.client_id,
		code = code,
		code_verifier = verifier or assert(self.verifier),
		redirect_uri = redirect_uri or self.redirect_uri,
	})
	if not tokens then return false, err end
	return self:storeTokens(tokens)
end

---@return openai.DeviceCode?
---@return string?
function SubscriptionAuth:requestDeviceCode()
	local res, err = self.request(self.device_code_url, json.encode({client_id = self.client_id}), {
		method = "POST",
		headers = {["Content-Type"] = "application/json"},
	})
	if not res then return nil, err or "device code request failed" end
	if res.status == 404 then return nil, "OpenAI device login is unavailable; use browser login" end
	if res.status < 200 or res.status >= 300 then
		return nil, ("OpenAI device code request returned HTTP %d"):format(res.status)
	end
	local decoded, decode_err = json.decode_safe(res.body)
	---@cast decoded openai.DeviceCodeResponse?
	if type(decoded) ~= "table" then return nil, "invalid OpenAI device code response: " .. tostring(decode_err) end
	local interval = tonumber(decoded.interval)
	local user_code = decoded.user_code or decoded.usercode
	if type(decoded.device_auth_id) ~= "string" or decoded.device_auth_id == ""
		or type(user_code) ~= "string" or user_code == ""
		or not interval or interval < 0 or interval % 1 ~= 0
	then
		return nil, "OpenAI device code response is missing required fields"
	end
	return {
		verification_url = self.device_verification_url,
		user_code = user_code,
		device_auth_id = decoded.device_auth_id,
		interval = math.max(1, interval),
	}
end

---@param device_code openai.DeviceCode
---@param exchange openai.ExchangeSubscriptionCode?
---@return boolean
---@return string?
function SubscriptionAuth:completeDeviceLogin(device_code, exchange)
	local deadline = self.get_time() + self.device_login_timeout
	while self.get_time() < deadline do
		local res, err = self.request(self.device_token_url, json.encode({
			device_auth_id = device_code.device_auth_id,
			user_code = device_code.user_code,
		}), {
			method = "POST",
			headers = {["Content-Type"] = "application/json"},
		})
		if not res then return false, err or "OpenAI device login polling failed" end
		if res.status >= 200 and res.status < 300 then
			local decoded, decode_err = json.decode_safe(res.body)
			---@cast decoded openai.DeviceCodeResponse?
			if type(decoded) ~= "table" then
				return false, "invalid OpenAI device login response: " .. tostring(decode_err)
			end
			if type(decoded.authorization_code) ~= "string" or decoded.authorization_code == ""
				or type(decoded.code_verifier) ~= "string" or decoded.code_verifier == ""
			then
				return false, "OpenAI device login response is missing authorization data"
			end
			if exchange then
				local ok, err = exchange(decoded.authorization_code, decoded.code_verifier, self.device_redirect_uri)
				return not not ok, err
			end
			return self:exchangeAuthorizationCode(
				decoded.authorization_code,
				decoded.code_verifier,
				self.device_redirect_uri
			)
		elseif res.status ~= 403 and res.status ~= 404 then
			return false, ("OpenAI device login returned HTTP %d"):format(res.status)
		end
		self.sleep(math.min(device_code.interval, math.max(0, deadline - self.get_time())))
	end
	return false, "OpenAI device login timed out after 15 minutes"
end

---@param on_code fun(device_code: openai.DeviceCode)
---@param exchange openai.ExchangeSubscriptionCode?
---@return boolean
---@return string?
function SubscriptionAuth:loginWithDeviceCode(on_code, exchange)
	self:setStatus("logging_in")
	local device_code, err = self:requestDeviceCode()
	if not device_code then
		self:setStatus("error", err)
		return false, err
	end
	on_code(device_code)
	local ok
	ok, err = self:completeDeviceLogin(device_code, exchange)
	if not ok then
		self:setStatus("error", err)
		return false, err
	end
	return true
end

---@return boolean
---@return string?
function SubscriptionAuth:refresh()
	if self.owner_changed then return false, "OpenAI credential owner has changed" end
	if self.pending_credentials then return self:persistPendingCredentials() end
	if self.credentials.refresh_token == "" then return false, "OpenAI login is required" end
	local tokens, err = self:requestToken({
		grant_type = "refresh_token",
		refresh_token = self.credentials.refresh_token,
		client_id = self.client_id,
	})
	if not tokens then return false, err end
	return self:storeTokens(tokens)
end

---@param rejected_revision integer?
---@return string?
---@return string?
---@return string?
---@return integer? revision
function SubscriptionAuth:getAccess(rejected_revision)
	if self.owner_changed then return nil, nil, "OpenAI credential owner has changed" end
	if rejected_revision == self.revision then self.rejected_revision = rejected_revision end
	if self.pending_credentials or self.rejected_revision == self.revision
		or self.credentials.access_token == "" or self.credentials.expires_at <= self.get_time() + 60
	then
		local ok, err = self:refresh()
		if not ok then
			self:setStatus("error", err)
			return nil, nil, err
		end
	end
	local credentials = self.credentials
	if credentials.access_token == "" then return nil, nil, "OpenAI login is required" end
	return credentials.access_token, credentials.account_id, nil, self.revision
end

---@param req web.Request
---@param res web.Response
function SubscriptionAuth:handleCallback(req, res)
	local path = req.uri:match("^[^?]+")
	if req.method ~= "GET" or path ~= "/auth/callback" then
		sendHtml(res, 404, "OpenAI login", "Callback route not found.")
		return
	end
	local params = parseQuery(req.uri)
	if params.state ~= self.state then
		self:setStatus("error", "OpenAI login state mismatch")
		sendHtml(res, 400, "OpenAI login failed", "State mismatch.")
		return
	elseif not params.code or params.code == "" then
		local err = params.error_description or params.error or "Missing authorization code"
		self:setStatus("error", err)
		sendHtml(res, 400, "OpenAI login failed", err)
		return
	end
	local ok, err = self:exchangeAuthorizationCode(params.code)
	if not ok then
		self:setStatus("error", err)
		sendHtml(res, 500, "OpenAI login failed", assert(err))
		return
	end
	sendHtml(res, 200, "OpenAI login complete", "You can close this window and return to the game.")
	self.verifier = nil
	self.state = nil
	if self.server then
		self.server:stop()
		self.server = nil
	end
end

---@return boolean
---@return string?
function SubscriptionAuth:startLogin()
	if self.server then self.server:stop() end
	self.auth_url = self:createAuthorizationUrl()
	self.server = self.server_factory(function(req, res) self:handleCallback(req, res) end)
	local ok, err = self.server:start("127.0.0.1", self.callback_port)
	if not ok then
		self.server = nil
		self:setStatus("error", "failed to start OpenAI login callback: " .. tostring(err))
		return false, self.error
	end
	self:setStatus("logging_in")
	if not self.open_url(self.auth_url) then
		self.server:stop()
		self.server = nil
		self:setStatus("error", "failed to open the OpenAI login URL")
		return false, self.error
	end
	return true
end

---@return boolean
---@return string?
function SubscriptionAuth:logout()
	self.pending_credentials = {access_token = "", refresh_token = "", expires_at = 0, account_id = ""}
	return self:persistPendingCredentials()
end

function SubscriptionAuth:unload()
	if self.server then
		self.server:stop()
		self.server = nil
	end
end

return SubscriptionAuth
