--!nonstrict

local timeUtil = require("./time.luau")

local M = {}

local commandSeq = 0

function M.decodeSnapshot(raw: any): { [string]: any }
	if type(raw) == "string" and raw ~= "" then
		local decoded = noctalia.json.decode(raw)
		if type(decoded) == "table" then
			return decoded
		end
	end
	return {
		status = "idle",
		busy = false,
		projects = {},
		recent = {},
	}
end

function M.readSnapshot(): { [string]: any }
	return M.decodeSnapshot(noctalia.state.get("snapshot_json"))
end

function M.watchSnapshot(cb: (snapshot: { [string]: any }) -> ())
	noctalia.state.watch("snapshot_json", function(raw)
		cb(M.decodeSnapshot(raw))
	end)
end

function M.sendCommand(action: string, payload: any)
	commandSeq = commandSeq + 1
	local cmd = {
		id = tostring(noctalia.nowMs()) .. "-" .. tostring(commandSeq),
		action = action,
		payload = payload,
	}
	local encoded = noctalia.json.encode(cmd)
	if encoded then
		noctalia.state.set("command_json", encoded)
	end
end

function M.computeElapsed(entry: { [string]: any }?): number
	if type(entry) ~= "table" then
		return 0
	end
	local startEpoch = tonumber(entry.start_epoch) or timeUtil.parseIsoUtc(entry.start)
	if not startEpoch then
		return 0
	end
	return math.max(0, os.time() - startEpoch)
end

function M.formatEntryLabel(entry: { [string]: any }?, maxLen: number?): string
	if type(entry) ~= "table" then
		return ""
	end
	local desc = timeUtil.trim(entry.description)
	local project = timeUtil.trim(entry.project_name)
	local raw = ""
	if desc ~= "" then
		raw = desc
	elseif project ~= "" then
		raw = project
	end
	if raw == "" then
		return ""
	end
	if maxLen and maxLen > 0 then
		return timeUtil.truncate(raw, maxLen)
	end
	return raw
end

return M
