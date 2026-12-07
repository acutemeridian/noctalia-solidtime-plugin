--!nonstrict

local timeUtil = require("./time.luau")

local M = {}

function M.normalizeApiBase(rawUrl: string?): string
	local url = timeUtil.trim(rawUrl)
	if url == "" then
		url = "https://app.solidtime.io"
	end
	url = string.gsub(url, "/+$", "")
	url = string.gsub(url, "/api/v1$", "")
	url = string.gsub(url, "/api$", "")
	return url .. "/api/v1"
end

local function extractError(status: number, body: string?, parsed: any, transportOk: boolean): string
	if not transportOk then
		return "Network error connecting to Solidtime"
	end
	if type(parsed) == "table" and type(parsed.message) == "string" and parsed.message ~= "" then
		return parsed.message
	end
	if status == 401 then
		return "Unauthorized: check your Solidtime API token"
	end
	if status == 403 then
		return "Forbidden: token lacks permission for this organization"
	end
	if status == 404 then
		return "Resource not found (404)"
	end
	if status == 422 and type(parsed) == "table" and type(parsed.errors) == "table" then
		for _, errs in pairs(parsed.errors) do
			if type(errs) == "table" and type(errs[1]) == "string" then
				return errs[1]
			end
		end
	end
	if status > 0 then
		return "Solidtime HTTP error " .. tostring(status)
	end
	if type(body) == "string" and body ~= "" then
		return timeUtil.truncate(body, 120)
	end
	return "Unknown Solidtime API error"
end

function M.request(cfg: { apiUrl: string, apiToken: string }, method: string, path: string, bodyTable: any, cb: (err: string?, data: any, status: number) -> ())
	local token = timeUtil.trim(cfg.apiToken)
	if token == "" then
		cb("Missing Solidtime API token", nil, 0)
		return
	end

	local url = M.normalizeApiBase(cfg.apiUrl) .. path
	local headers = {
		"Accept: application/json",
		"Authorization: Bearer " .. token,
	}

	local bodyStr = nil
	if bodyTable ~= nil then
		table.insert(headers, "Content-Type: application/json")
		local encoded, encodeErr = noctalia.json.encode(bodyTable)
		if not encoded then
			cb("Failed to encode request JSON: " .. tostring(encodeErr), nil, 0)
			return
		end
		bodyStr = encoded
	end

	noctalia.http({
		url = url,
		method = method,
		headers = headers,
		body = bodyStr,
	}, function(res)
		local status = tonumber(res and res.status) or 0
		local ok = res ~= nil and res.ok == true
		local parsed = nil
		if type(res and res.body) == "string" and res.body ~= "" then
			local decoded = noctalia.json.decode(res.body)
			if decoded ~= nil then
				parsed = decoded
			end
		end

		if not ok or status < 200 or status >= 300 then
			cb(extractError(status, res and res.body, parsed, ok), parsed, status)
			return
		end

		cb(nil, parsed, status)
	end)
end

function M.getMemberships(cfg, cb)
	M.request(cfg, "GET", "/users/me/memberships", nil, function(err, parsed, status)
		if err then
			cb(err, nil, status)
			return
		end
		local list = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or {}
		cb(nil, list, status)
	end)
end

function M.getActiveEntry(cfg, cb)
	M.request(cfg, "GET", "/users/me/time-entries/active", nil, function(err, parsed, status)
		-- Solidtime returns 404 when no time entry is currently running.
		if status == 404 then
			cb(nil, nil, status)
			return
		end
		if err then
			cb(err, nil, status)
			return
		end
		local entry = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or nil
		cb(nil, entry, status)
	end)
end

function M.getProjects(cfg, orgId: string, cb)
	M.request(cfg, "GET", "/organizations/" .. orgId .. "/projects", nil, function(err, parsed, status)
		if err then
			cb(err, nil, status)
			return
		end
		local list = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or {}
		cb(nil, list, status)
	end)
end

function M.getRecentEntries(cfg, orgId: string, memberId: string, cb)
	local path = "/organizations/" .. orgId .. "/time-entries?member_id=" .. memberId .. "&limit=10"
	M.request(cfg, "GET", path, nil, function(err, parsed, status)
		if err then
			cb(err, nil, status)
			return
		end
		local list = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or {}
		cb(nil, list, status)
	end)
end

function M.stopEntry(cfg, orgId: string, entry: { [string]: any }, endIso: string, cb)
	local payload: { [string]: any } = {
		member_id = entry.member_id,
		start = entry.start,
		["end"] = endIso,
		billable = entry.billable == true,
	}
	if type(entry.project_id) == "string" and entry.project_id ~= "" then
		payload.project_id = entry.project_id
	end
	if type(entry.task_id) == "string" and entry.task_id ~= "" then
		payload.task_id = entry.task_id
	end
	if type(entry.description) == "string" and entry.description ~= "" then
		payload.description = entry.description
	end
	if type(entry.tags) == "table" and #entry.tags > 0 then
		payload.tags = entry.tags
	end

	local path = "/organizations/" .. orgId .. "/time-entries/" .. tostring(entry.id)
	M.request(cfg, "PUT", path, payload, function(err, parsed, status)
		if err then
			cb(err, nil, status)
			return
		end
		local updated = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or nil
		cb(nil, updated, status)
	end)
end

function M.startEntry(cfg, orgId: string, params: { [string]: any }, cb)
	local payload: { [string]: any } = {
		member_id = params.member_id,
		start = params.start,
		billable = params.billable == true,
	}
	if type(params.project_id) == "string" and params.project_id ~= "" then
		payload.project_id = params.project_id
	end
	if type(params.task_id) == "string" and params.task_id ~= "" then
		payload.task_id = params.task_id
	end
	if type(params.description) == "string" and params.description ~= "" then
		payload.description = params.description
	end
	if type(params.tags) == "table" and #params.tags > 0 then
		payload.tags = params.tags
	end

	local path = "/organizations/" .. orgId .. "/time-entries"
	M.request(cfg, "POST", path, payload, function(err, parsed, status)
		if err then
			cb(err, nil, status)
			return
		end
		local created = (type(parsed) == "table" and type(parsed.data) == "table") and parsed.data or nil
		cb(nil, created, status)
	end)
end

return M
