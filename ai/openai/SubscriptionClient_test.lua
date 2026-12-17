local json = require("web.json")
local OpenAiSubscriptionClient = require("ai.openai.SubscriptionClient")
local Headers = require("web.http.Headers")

local test = {}

---@class openai.FakeHttpStream
---@field res {status: integer, headers: web.Headers?}
---@field response_body string?
---@field timeouts number[]
---@field timeout number?
---@field sent_body string?
---@field cancel_error string?
---@field closed boolean?

---@param chunks string[]
---@return openai.FakeHttpStream
local function makeStream(chunks)
	---@type openai.FakeHttpStream
	local stream = {
		res = {status = 200},
		sendBody = function(self, body)
			self.sent_body = body
			return #body
		end,
		receiveHeaders = function() return true end,
		setTimeout = function(self, timeout)
			self.timeout = timeout
			table.insert(self.timeouts, timeout)
		end,
		timeouts = {},
		receiveAvailableChunk = function() return table.remove(chunks, 1) end,
		receiveChunk = function(self)
			---@cast self openai.FakeHttpStream
			if self.response_body == nil then return nil, "closed" end
			local body = self.response_body
			self.response_body = nil
			return body
		end,
		close = function(self)
			self.closed = true
			return true
		end,
		cancel = function(self, err)
			self.cancel_error = err
			return true
		end,
	}
	return stream
end

---@param open_stream openai.OpenStreamFunc
---@param max_response_size integer?
---@param request_options table?
---@return openai.SubscriptionClient
local function makeClient(open_stream, max_response_size, request_options)
	---@type openai.SubscriptionClientOptions
	local options = {
		get_time = function() return 0 end,
		auth = {getAccess = function() return "access", "account" end},
		model = "gpt-test",
		reasoning_effort = "medium",
		timeout = 45,
		max_response_size = max_response_size,
		open_stream = open_stream,
	}
	if request_options then
		-- LuaLS 3.19 does not propagate dynamic fixture keys through pairs().
		---@diagnostic disable-next-line: no-unknown
		for key, value in pairs(request_options) do
			---@cast key string
			options[key] = value
		end
	end
	return OpenAiSubscriptionClient(options)
end

---@param t testing.T
function test.encodes_responses_request_and_preserves_output_items(t)
	local stream = makeStream({
		[[data: {"type":"response.output_item.added","output_index":0,"item":{"type":"reasoning","summary":[]}}]] .. "\n\n",
		[[data: {"type":"response.reasoning_summary_text.delta","output_index":0,"summary_index":0,"delta":"Thought"}]] .. "\n\n",
		[[data: {"type":"response.output_item.done","output_index":0,"item":{"type":"reasoning","encrypted_content":"opaque","summary":[{"type":"summary_text","text":"Thought"}]}}]] .. "\n\n",
		[[data: {"type":"response.output_item.added","output_index":1,"item":{"type":"message","role":"assistant","content":[]}}]] .. "\n\n",
		[[data: {"type":"response.content_part.added","output_index":1,"content_index":0,"part":{"type":"output_text","text":"","annotations":[]}}]] .. "\n\n",
		[[data: {"type":"response.output_text.delta","output_index":1,"content_index":0,"delta":"Hi"}]] .. "\n\n",
		[[data: {"type":"response.completed","response":{"output":[],"usage":{"input_tokens":120,"output_tokens":30,"total_tokens":150,"input_tokens_details":{"cached_tokens":80},"output_tokens_details":{"reasoning_tokens":20}}}}]] .. "\n\n",
	})
	local called = {}
	local client = makeClient(function(url, options)
		called.url = url
		called.options = options
		return stream
	end, nil, {
		prompt_cache_key = "thread-1",
		prompt_cache_options = {mode = "explicit", ttl = "30m"},
		session_id = "session-1",
		tool_choice = {type = "function", name = "inspect"},
		verbosity = "high",
		text_format = {type = "json_object"},
	})
	local deltas = {}
	local reasoning_deltas = {}
	local message = assert(client:completeStream(
		{
			{role = "system", content = "instructions"},
			{role = "user", content = "hello"},
		},
		{{
			type = "function",
			["function"] = {name = "inspect", description = "Inspect", parameters = {type = "object"}, strict = true},
		}},
		function(delta) table.insert(deltas, delta) end,
		function(delta) table.insert(reasoning_deltas, delta) end
	))

	local body = json.decode(stream.sent_body)
	t:eq(called.url, OpenAiSubscriptionClient.responses_url)
	t:eq(called.options.headers.Authorization, "Bearer access")
	t:eq(called.options.headers["ChatGPT-Account-Id"], "account")
	t:eq(called.options.headers.session_id, "session-1")
	t:ne(called.options.headers["x-client-request-id"], "session-1")
	t:eq(client:createHeaders("request-2").session_id, "session-1")
	local fallback_client = makeClient(function() error("not used") end)
	fallback_client.access_token = "access"
	fallback_client.account_id = "account"
	t:eq(fallback_client:createHeaders("request-3").session_id, "request-3")
	t:assert(called.options.timeout <= 45)
	t:assert(called.options.timeout > 44)
	t:eq(body.instructions, "instructions")
	t:eq(body.input[1].content[1].text, "hello")
	t:eq(body.tools[1].name, "inspect")
	t:eq(body.reasoning.effort, "medium")
	t:eq(body.prompt_cache_key, "thread-1")
	t:eq(body.prompt_cache_options.mode, "explicit")
	t:eq(body.prompt_cache_options.ttl, "30m")
	t:eq(body.tool_choice.name, "inspect")
	t:eq(body.text.verbosity, "high")
	t:eq(body.text.format.type, "json_object")
	t:eq(table.concat(deltas), "Hi")
	t:eq(table.concat(reasoning_deltas), "Thought")
	t:eq(message.content, "Hi")
	t:eq(message.finish_reason, "stop")
	t:eq(message.reasoning_content, "Thought")
	t:eq(message.response_items[1].encrypted_content, "opaque")
	t:eq(message.usage.input_tokens, 120)
	t:eq(message.usage.output_tokens, 30)
	t:eq(message.usage.total_tokens, 150)
	t:eq(message.usage.input_tokens_details.cached_tokens, 80)
	t:eq(message.usage.output_tokens_details.reasoning_tokens, 20)

	local next_body = client:createBody({
		{role = "system", content = "instructions"},
		message,
	}, nil)
	t:eq(next_body.input[1], message.response_items[1])
	t:eq(next_body.input[2], message.response_items[2])
end

---@param t testing.T
function test.proxies_native_responses_events_and_terminal_response(t)
	local stream = makeStream({
		[[data: {"type":"response.created","response":{"id":"resp_1","status":"in_progress","output":[]}}]] .. "\n\n",
		[[data: {"type":"response.output_text.delta","item_id":"msg_1","output_index":0,"content_index":0,"delta":"Hi"}]] .. "\n\n",
		[[data: {"type":"response.output_item.done","output_index":0,"item":{"type":"message","id":"msg_1","role":"assistant","content":[{"type":"output_text","text":"Hi","annotations":[]}]}}]] .. "\n\n",
		[[data: {"type":"response.completed","response":{"id":"resp_1","object":"response","status":"completed","model":"gpt-test","output":[],"usage":{"input_tokens":10,"output_tokens":2,"total_tokens":12}}}]] .. "\n\n",
	})
	local client = makeClient(function() return stream end, nil, {verbosity = "low"})
	local events = {}
	local response = assert(client:createResponse({
		model = "client-model",
		input = "hello",
		stream = false,
		store = false,
		include = json.array({"message.output_text.logprobs"}),
		reasoning = json.object({effort = "high", summary = "detailed"}),
		max_output_tokens = 4096,
		text = json.object({verbosity = "high", format = json.object({type = "json_object"})}),
	}, function(event)
		table.insert(events, event.type)
		return true
	end))

	local body = json.decode(stream.sent_body)
	t:eq(body.model, "gpt-test")
	t:eq(body.input[1].role, "user")
	t:eq(body.input[1].content[1].type, "input_text")
	t:eq(body.input[1].content[1].text, "hello")
	t:eq(body.stream, true)
	t:eq(body.store, false)
	t:eq(body.reasoning.effort, "high")
	t:eq(body.reasoning.summary, "detailed")
	t:eq(body.max_output_tokens, nil)
	t:eq(body.text.verbosity, "high")
	t:eq(body.text.format.type, "json_object")
	t:eq(body.include[1], "message.output_text.logprobs")
	t:eq(body.include[2], "reasoning.encrypted_content")
	t:eq(events[1], "response.created")
	t:eq(events[2], "response.output_text.delta")
	t:eq(events[3], "response.output_item.done")
	t:eq(events[4], "response.completed")
	t:eq(response.id, "resp_1")
	t:eq(response.status, "completed")
	t:eq(response.output[1].content[1].text, "Hi")

	stream = makeStream({
		[[data: {"type":"response.failed","response":{"id":"resp_2","object":"response","status":"failed","error":{"code":"server_error","message":"failed"},"output":[]}}]] .. "\n\n",
	})
	client = makeClient(function() return stream end)
	response = assert(client:createResponse({model = "gpt-test", input = "hello"}))
	t:eq(response.status, "failed")
	t:eq(response.error.code, "server_error")

	stream = makeStream({
		[[data: {"type":"response.created","response":{"id":"resp_3","status":"in_progress","output":[]}}]] .. "\n\n",
	})
	client = makeClient(function() return stream end)
	local err
	response, err = client:createResponse({model = "gpt-test", input = "hello"}, function() return false end)
	t:eq(response, nil)
	t:eq(err, "downstream response stream closed")
	t:eq(stream.cancel_error, "downstream response stream closed")
end

---@param t testing.T
function test.preserves_incomplete_output_limit_responses(t)
	local stream = makeStream({
		[[data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"Partial"}]] .. "\n\n",
		[[data: {"type":"response.incomplete","response":{"output":[],"incomplete_details":{"reason":"max_output_tokens"},"usage":{"input_tokens":20,"output_tokens":10,"total_tokens":30}}}]] .. "\n\n",
	})
	local client = makeClient(function() return stream end)
	local message = assert(client:completeStream({{role = "user", content = "hello"}}))
	t:eq(message.content, "Partial")
	t:eq(message.finish_reason, "length")
	t:eq(message.usage.total_tokens, 30)

	stream = makeStream({
		[[data: {"type":"response.output_item.done","output_index":0,"item":{"type":"reasoning","summary":[]}}]] .. "\n\n",
		[[data: {"type":"response.incomplete","response":{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}}]] .. "\n\n",
	})
	client = makeClient(function() return stream end)
	message = assert(client:completeStream({{role = "user", content = "hello"}}))
	t:eq(message.content, "")
	t:eq(message.finish_reason, "length")

	stream = makeStream({
		[[data: {"type":"response.incomplete","response":{"output":[],"incomplete_details":{"reason":"content_filter"}}}]] .. "\n\n",
	})
	client = makeClient(function() return stream end)
	message = assert(client:completeStream({{role = "user", content = "hello"}}))
	t:eq(message.content, "")
	t:eq(message.finish_reason, "content_filter")
end

---@param t testing.T
function test.preserves_multimodal_responses_input_parts(t)
	local client = makeClient(function() error("not used") end, nil, {
		prompt_cache_options = {mode = "implicit", ttl = "30m"},
	})
	local content = {
		{type = "input_text", text = "inspect"},
		{type = "input_image", image_url = "data:image/png;base64,aGVsbG8=", detail = "high",
			prompt_cache_breakpoint = {mode = "explicit"}},
		{type = "input_audio", input_audio = {data = "aGVsbG8=", format = "wav"}},
		{type = "input_file", file_data = "data:text/plain;base64,aGVsbG8=", filename = "hello.txt"},
	}
	local body = client:createBody({
		{role = "developer", content = "developer instructions"},
		{role = "system", content = {{type = "input_text", text = "system instructions",
			prompt_cache_breakpoint = {mode = "explicit"}}}},
		{role = "user", content = content},
	}, nil)
	t:eq(body.instructions, "developer instructions")
	t:eq(body.input[1].role, "system")
	t:eq(body.input[1].content[1].prompt_cache_breakpoint.mode, "explicit")
	t:eq(body.input[2].content, content)
	t:eq(body.prompt_cache_key, nil)
	t:eq(body.prompt_cache_options.mode, "implicit")
end

---@param t testing.T
function test.converts_function_calls_and_tool_results(t)
	local stream = makeStream({
		[[data: {"type":"response.output_item.added","output_index":0,"item":{"type":"function_call","call_id":"call_1","name":"inspect","arguments":""}}]] .. "\n\n",
		[[data: {"type":"response.function_call_arguments.delta","output_index":0,"delta":"{\"path\":"}]] .. "\n\n",
		[[data: {"type":"response.function_call_arguments.done","output_index":0,"arguments":"{\"path\":\"game\"}"}]] .. "\n\n",
		[[data: {"type":"response.output_item.added","output_index":1,"item":{"type":"function_call","call_id":"call_2","name":"inspect","arguments":""}}]] .. "\n\n",
		[[data: {"type":"response.function_call_arguments.delta","output_index":1,"delta":"{\"path\":\"aqua\"}"}]] .. "\n\n",
		[[data: {"type":"response.completed","response":{"output":[]}}]] .. "\n\n",
	})
	local client = makeClient(function() return stream end, nil, {parallel_tool_calls = true})
	local tools = {{type = "function", ["function"] = {name = "inspect", parameters = {type = "object"}}}}
	local tool_call_deltas = {}
	local message = assert(client:completeStream({{role = "user", content = "inspect"}}, tools, nil, nil,
		function(delta) table.insert(tool_call_deltas, delta) end))
	t:eq(message.content, "")
	t:eq(message.tool_calls[1].id, "call_1")
	t:eq(message.tool_calls[1]["function"].name, "inspect")
	t:eq(message.tool_calls[2].id, "call_2")
	t:eq(message.tool_calls[2]["function"].arguments, [[{"path":"aqua"}]])
	t:eq(tool_call_deltas[1].index, 0)
	t:eq(tool_call_deltas[1].id, "call_1")
	t:eq(tool_call_deltas[2].arguments, [[{"path":]])
	t:eq(tool_call_deltas[3].index, 1)
	t:eq(tool_call_deltas[3].id, "call_2")
	t:eq(tool_call_deltas[4].arguments, [[{"path":"aqua"}]])

	local body = client:createBody({
		{role = "user", content = "inspect"},
		message,
		{role = "tool", tool_call_id = "call_1", content = "result"},
		{role = "tool", tool_call_id = "call_2", content = "result 2"},
	}, tools)
	t:eq(body.parallel_tool_calls, true)
	t:eq(body.input[2].type, "function_call")
	t:eq(body.input[3].type, "function_call")
	t:eq(body.input[4].type, "function_call_output")
	t:eq(body.input[4].output, "result")
	t:eq(body.input[5].type, "function_call_output")
	t:eq(body.input[5].output, "result 2")
end

---@param t testing.T
function test.cancels_chat_stream_when_downstream_closes(t)
	local stream = makeStream({
		[[data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"Hi"}]] .. "\n\n",
		[[data: {"type":"response.completed","response":{"output":[]}}]] .. "\n\n",
	})
	local client = makeClient(function() return stream end)
	local message, err = client:completeStream({{role = "user", content = "hello"}}, nil, function()
		return false
	end)
	t:eq(message, nil)
	t:eq(err, "downstream response stream closed")
	t:eq(stream.cancel_error, "downstream response stream closed")
end

---@param t testing.T
function test.enforces_global_request_deadline_across_chunks(t)
	local now = 0
	local stream = makeStream({
		[[data: {"type":"response.created"}]] .. "\n\n",
		[[data: {"type":"response.output_item.added","output_index":0,"item":{"type":"reasoning","summary":[]}}]] .. "\n\n",
		[[data: {"type":"response.completed","response":{"output":[]}}]] .. "\n\n",
	})
	local receive_available_chunk = stream.receiveAvailableChunk
	stream.receiveAvailableChunk = function(self)
		now = now + 6
		return receive_available_chunk(self)
	end
	local client = makeClient(function(_, options)
		t:eq(options.timeout, 10)
		return stream
	end, nil, {
		timeout = 10,
		get_time = function() return now end,
	})
	local message, err = client:completeStream({{role = "user", content = "hello"}})
	t:eq(message, nil)
	t:eq(err, "OpenAI subscription request deadline exceeded")
	t:eq(stream.cancel_error, err)
	t:eq(stream.timeouts[#stream.timeouts], 4)
end

---@param t testing.T
function test.reports_auth_and_stream_errors(t)
	local client = OpenAiSubscriptionClient({
		get_time = function() return 0 end,
		auth = {getAccess = function() return nil, nil, "login required" end},
		model = "gpt-test",
		reasoning_effort = "medium",
		open_stream = function() error("not used") end,
	})
	local message, err = client:completeStream({})
	t:eq(message, nil)
	t:eq(err, "login required")

	local stream = makeStream({[[data: {"type":"error","message":"broken"}]] .. "\n\n"})
	client = makeClient(function() return stream end)
	message, err = client:completeStream({})
	t:eq(message, nil)
	t:eq(err, "broken")

	stream = makeStream({})
	stream.res.status = 429
	stream.res.headers = Headers():set("x-request-id", "req_123")
	stream.response_body = [[{"error":{"message":"rate\nlimited","type":"rate_limit_error","code":"rate_limit_exceeded"}}]]
	client = makeClient(function() return stream end)
	local provider_error
	message, err, provider_error = client:completeStream({})
	t:eq(message, nil)
	t:eq(err, "OpenAI subscription returned HTTP 429: rate limited")
	t:eq(provider_error.status, 429)
	t:eq(provider_error.message, "rate limited")
	t:eq(provider_error.type, "rate_limit_error")
	t:eq(provider_error.code, "rate_limit_exceeded")
	t:eq(provider_error.request_id, "req_123")

	stream = makeStream({})
	stream.res.status = 400
	stream.res.headers = Headers()
	stream.response_body = [[{"detail":"Input must be a list"}]]
	client = makeClient(function() return stream end)
	message, err, provider_error = client:createResponse({model = "gpt-test", input = "hello"})
	t:eq(message, nil)
	t:eq(err, "OpenAI subscription returned HTTP 400: Input must be a list")
	t:eq(provider_error.status, 400)
	t:eq(provider_error.message, "Input must be a list")

	stream = makeStream({[[data: {"type":"response.output_text.delta","delta":"too large"}]] .. "\n\n"})
	client = makeClient(function() return stream end, 8)
	message, err = client:completeStream({})
	t:eq(message, nil)
	t:eq(err, "OpenAI subscription response is too large")
	t:assert(stream.closed)

	stream = makeStream({
		[[data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"unexpected_reason"}}}]] .. "\n\n",
	})
	client = makeClient(function() return stream end)
	message, err, provider_error = client:completeStream({})
	t:eq(message, nil)
	t:eq(err, "OpenAI response incomplete: unexpected_reason")
	t:eq(provider_error.type, "upstream_incomplete")
	t:eq(provider_error.code, "unexpected_reason")
end

---@param t testing.T
function test.chat_stream_exceptions_close_resources(t)
	for _, failure in ipairs({"sendBody", "receiveHeaders", "receiveAvailableChunk", "callback"}) do
		local stream = makeStream({[[data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"Hi"}]] .. "\n\n"})
		if failure ~= "callback" then stream[failure] = function() error("SECRET-EXCEPTION") end end
		local client = makeClient(function() return stream end)
		local message, err = client:completeStream({{role = "user", content = "hi"}}, nil,
			function() error("SECRET-CALLBACK") end)
		t:eq(message, nil)
		t:eq(err, "upstream stream failed")
		t:eq(stream.closed, true)
		t:eq(client.active_stream, nil)
	end
end

---@param t testing.T
function test.chat_stream_ignores_coalesced_events_after_terminal_or_cancel(t)
	local delta = [[data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"Hi"}]] .. "\n\n"
	local completed = [[data: {"type":"response.completed","response":{"output":[]}}]] .. "\n\n"
	for _, cancel in ipairs({false, true}) do
		local stream = makeStream({delta .. completed .. delta})
		local client = makeClient(function() return stream end)
		local callbacks = 0
		local message, err = client:completeStream({{role = "user", content = "hi"}}, nil, function()
			callbacks = callbacks + 1
			return not cancel
		end)
		t:eq(callbacks, 1)
		if cancel then
			t:eq(message, nil)
			t:eq(err, "downstream response stream closed")
			t:eq(stream.cancel_error, err)
		else
			t:eq(message.content, "Hi")
			t:eq(stream.closed, true)
		end
		t:eq(client.active_stream, nil)
	end
end

---@param t testing.T
function test.native_response_exceptions_and_terminal_events_close_resources(t)
	for _, stage in ipairs({"sendBody", "receiveHeaders", "receiveAvailableChunk", "callback"}) do
		local stream = makeStream({[[data: {"type":"response.created","response":{"id":"r1"}}]] .. "\n\n"})
		if stage ~= "callback" then stream[stage] = function() error("SECRET") end end
		local client = makeClient(function() return stream end)
		local response, err = client:createResponse({input = "hi"}, function() error("SECRET") end)
		t:eq(response, nil)
		t:eq(err, "OpenAI subscription request failed")
		t:eq(stream.closed, true)
		t:eq(client.active_stream, nil)
	end
	local stream = makeStream({[[data: {"type":"response.completed","response":{"id":"r1","output":[]}}]]
		.. "\n\n" .. [[data: {"type":"error","message":"must be ignored"}]] .. "\n\n"})
	local client = makeClient(function() return stream end)
	local events = 0
	local response, err = client:createResponse({input = "hi"}, function() events = events + 1 end)
	t:eq(response.id, "r1")
	t:eq(err, nil)
	t:eq(events, 1)
	t:eq(stream.closed, true)
end

---@param t testing.T
function test.replays_a_pre_stream_401_once_with_fresh_credentials(t)
	local rejected = makeStream({})
	rejected.res.status = 401
	local accepted = makeStream({
		[[data: {"type":"response.completed","response":{"id":"retried","status":"completed","output":[]}}]] .. "\n\n",
	})
	local attempts, events, now = 0, 0, 0
	local client = makeClient(function(_, options)
		attempts = attempts + 1
		if attempts == 1 then
			t:eq(options.headers.Authorization, "Bearer old")
			return rejected
		end
		t:eq(options.headers.Authorization, "Bearer new")
		t:eq(options.headers["ChatGPT-Account-Id"], "new-account")
		t:eq(options.timeout, 40)
		return accepted
	end, nil, {get_time = function() return now end, auth = {getAccess = function(_, revision)
		if revision == nil then return "old", "old-account", nil, 0 end
		t:eq(revision, 0)
		t:eq(rejected.closed, true)
		now = 5
		return "new", "new-account", nil, 1
	end}})
	local response = assert(client:createResponse({input = "hi"}, function() events = events + 1 end))
	t:eq(response.id, "retried")
	t:eq(events, 1)
	t:eq(attempts, 2)
	t:eq(rejected.sent_body, accepted.sent_body)
end

---@param t testing.T
function test.does_not_replay_twice_or_retry_other_http_statuses(t)
	for _, status in ipairs({401, 403, 429, 500}) do
		local attempts, refreshes = 0, 0
		local client = makeClient(function()
			attempts = attempts + 1
			local stream = makeStream({})
			stream.res.status = status
			stream.response_body = [[{"error":{"code":"denied","message":"Denied"}}]]
			return stream
		end, nil, {auth = {getAccess = function(_, revision)
			if revision ~= nil then refreshes = refreshes + 1 end
			return "access", "account", nil, refreshes
		end}})
		local response, _, provider_error = client:completeStream({{role = "user", content = "hi"}})
		t:eq(response, nil)
		t:eq(provider_error.status, status)
		t:eq(provider_error.code, "denied")
		t:eq(refreshes, status == 401 and 1 or 0)
		t:eq(attempts, status == 401 and 2 or 1)
	end
end

---@param t testing.T
function test.cancellation_or_deadline_during_reauthorization_prevents_replay(t)
	for _, reason in ipairs({"canceled", "OpenAI subscription request deadline exceeded"}) do
		local attempts, now = 0, 0
		local client
		client = makeClient(function()
			attempts = attempts + 1
			local stream = makeStream({})
			stream.res.status = 401
			return stream
		end, nil, {get_time = function() return now end, auth = {getAccess = function(_, revision)
			if revision == nil then return "old", "account", nil, 0 end
			if reason == "canceled" then client:cancel() else now = 45 end
			return "new", "account", nil, 1
		end}})
		local response, err = client:createResponse({input = "hi"})
		t:eq(response, nil)
		t:eq(err, reason)
		t:eq(attempts, 1)
	end
end

return test
