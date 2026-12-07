--!nonstrict

local solidtime = require("./lib/solidtime.luau")
local timeUtil = require("./lib/time.luau")

local LAST_ENTRY_FILE = "last_entry.json"
local METADATA_REFRESH_MS = 60000

local cfg = {
	apiUrl = "https://app.solidtime.io",
	apiToken = "",
	organizationId = "",
	pollIntervalSec = 15,
}

local membership = {
	orgId = nil :: string?,
	memberId = nil :: string?,
}

local projectsList: { { [string]: any } } = {}
local projectsById: { [string]: { [string]: any } } = {}
local recentEntries: { { [string]: any } } = {}

local activeEntry: { [string]: any }? = nil
local pausedEntry: { [string]: any }? = nil
local lastError: string? = nil

local isPolling = false
local isMutating = false
local lastPollMs = 0
local lastMetadataMs = 0
local lastCommandId = ""

local function getDataPath(filename: string): string
	return noctalia.pluginDataDir() .. "/" .. filename
end

local function saveLastEntry(entry: { [string]: any }?)
	local path = getDataPath(LAST_ENTRY_FILE)
	if not entry then
		noctalia.writeFile(path, "")
		return
	end
	local encoded = noctalia.json.encode(entry)
	if encoded then
		noctalia.writeFile(path, encoded)
	end
end

local function loadLastEntry(): { [string]: any }?
	local raw = noctalia.readFile(getDataPath(LAST_ENTRY_FILE))
	if type(raw) ~= "string" or timeUtil.trim(raw) == "" then
		return nil
	end
	local decoded = noctalia.json.decode(raw)
	if type(decoded) == "table" and type(decoded.member_id) == "string" then
		return decoded
	end
	return nil
end

local function summarizeEntry(entry: { [string]: any }): { [string]: any }
	local projectId = type(entry.project_id) == "string" and entry.project_id or ""
	local project = projectId ~= "" and projectsById[projectId] or nil
	local startEpoch = timeUtil.parseIsoUtc(entry.start)
	local endEpoch = timeUtil.parseIsoUtc(entry["end"])
	local durationSec = entry.duration
	if type(durationSec) ~= "number" and startEpoch and endEpoch then
		durationSec = math.max(0, endEpoch - startEpoch)
	end

	local tags = {}
	if type(entry.tags) == "table" then
		for _, tag in ipairs(entry.tags) do
			if type(tag) == "string" then
				table.insert(tags, tag)
			elseif type(tag) == "table" and type(tag.id) == "string" then
				table.insert(tags, tag.id)
			end
		end
	end

	return {
		id = entry.id,
		description = type(entry.description) == "string" and entry.description or "",
		project_id = projectId,
		project_name = project and project.name or (entry.project_name or ""),
		project_color = project and project.color or (entry.project_color or ""),
		task_id = type(entry.task_id) == "string" and entry.task_id or "",
		billable = entry.billable == true,
		tags = tags,
		member_id = entry.member_id or membership.memberId or "",
		organization_id = entry.organization_id or membership.orgId or "",
		start = entry.start or "",
		["end"] = entry["end"],
		start_epoch = startEpoch,
		duration = durationSec,
	}
end

local function publishState()
	local status = "idle"
	if timeUtil.trim(cfg.apiToken) == "" then
		status = "setup"
	elseif lastError ~= nil then
		status = "error"
	elseif activeEntry ~= nil then
		status = "running"
	elseif pausedEntry ~= nil then
		status = "paused"
	end

	local snapshot = {
		status = status,
		busy = isMutating,
		error = lastError,
		orgId = membership.orgId,
		memberId = membership.memberId,
		active = activeEntry and summarizeEntry(activeEntry) or nil,
		paused = pausedEntry and summarizeEntry(pausedEntry) or nil,
		projects = projectsList,
		recent = recentEntries,
		updatedAtMs = noctalia.nowMs(),
	}

	local encoded = noctalia.json.encode(snapshot)
	if encoded then
		noctalia.state.set("snapshot_json", encoded)
	end
end

local function readConfig(): boolean
	local newUrl = noctalia.getConfig("api_url") or "https://app.solidtime.io"
	local newToken = noctalia.getConfig("api_token") or ""
	local newOrg = timeUtil.trim(noctalia.getConfig("organization_id") or "")
	local newPoll = tonumber(noctalia.getConfig("poll_interval")) or 15
	newPoll = math.max(5, math.min(300, math.floor(newPoll)))

	local authChanged = (newUrl ~= cfg.apiUrl) or (newToken ~= cfg.apiToken) or (newOrg ~= cfg.organizationId)
	cfg.apiUrl = newUrl
	cfg.apiToken = newToken
	cfg.organizationId = newOrg
	cfg.pollIntervalSec = newPoll

	if authChanged then
		membership.orgId = nil
		membership.memberId = nil
		projectsList = {}
		projectsById = {}
		recentEntries = {}
		activeEntry = nil
		lastError = nil
	end

	return authChanged
end

local function ensureMembership(cb: (err: string?) -> ())
	if membership.orgId and membership.memberId then
		cb(nil)
		return
	end

	solidtime.getMemberships(cfg, function(err, list)
		if err then
			cb(err)
			return
		end
		if type(list) ~= "table" or #list == 0 then
			cb("No Solidtime organization memberships found")
			return
		end

		local chosen = nil
		if cfg.organizationId ~= "" then
			for _, item in ipairs(list) do
				local itemOrgId = (type(item.organization) == "table" and item.organization.id) or item.organization_id
				if itemOrgId == cfg.organizationId then
					chosen = item
					break
				end
			end
			if not chosen then
				cb("Configured organization ID not found in your memberships")
				return
			end
		else
			chosen = list[1]
		end

		local orgId = (type(chosen.organization) == "table" and chosen.organization.id) or chosen.organization_id
		local memberId = chosen.id
		if type(orgId) ~= "string" or orgId == "" or type(memberId) ~= "string" or memberId == "" then
			cb("Invalid membership response from Solidtime")
			return
		end

		membership.orgId = orgId
		membership.memberId = memberId
		cb(nil)
	end)
end

local function refreshProjects(cb: (() -> ())?)
	if not membership.orgId then
		if cb then cb() end
		return
	end
	solidtime.getProjects(cfg, membership.orgId, function(err, list)
		if not err and type(list) == "table" then
			local nextList = {}
			local nextMap = {}
			for _, p in ipairs(list) do
				if type(p) == "table" and type(p.id) == "string" and p.is_archived ~= true then
					local item = {
						id = p.id,
						name = p.name or "Unnamed",
						color = p.color or "",
						is_billable = p.is_billable == true,
					}
					table.insert(nextList, item)
					nextMap[p.id] = item
				end
			end
			table.sort(nextList, function(a, b)
				return string.lower(a.name) < string.lower(b.name)
			end)
			projectsList = nextList
			projectsById = nextMap
		end
		if cb then cb() end
	end)
end

local function refreshRecent(cb: (() -> ())?)
	if not membership.orgId or not membership.memberId then
		if cb then cb() end
		return
	end
	solidtime.getRecentEntries(cfg, membership.orgId, membership.memberId, function(err, list)
		if not err and type(list) == "table" then
			local deduped = {}
			local seen = {}
			for _, rawEntry in ipairs(list) do
				if type(rawEntry) == "table" and rawEntry["end"] ~= nil then
					local summary = summarizeEntry(rawEntry)
					local key = summary.project_id .. "|" .. summary.task_id .. "|" .. summary.description
					if not seen[key] then
						seen[key] = true
						table.insert(deduped, summary)
						if #deduped >= 6 then
							break
						end
					end
				end
			end
			recentEntries = deduped
		end
		if cb then cb() end
	end)
end

local function syncNow(forceMetadata: boolean?)
	if timeUtil.trim(cfg.apiToken) == "" then
		lastError = nil
		activeEntry = nil
		publishState()
		return
	end

	if isPolling or isMutating then
		return
	end

	isPolling = true
	lastPollMs = noctalia.nowMs()

	ensureMembership(function(memberErr)
		if memberErr then
			isPolling = false
			lastError = memberErr
			publishState()
			return
		end

		local nowMs = noctalia.nowMs()
		local needMeta = forceMetadata == true or #projectsList == 0 or (nowMs - lastMetadataMs >= METADATA_REFRESH_MS)
		if needMeta then
			lastMetadataMs = nowMs
			refreshProjects(function()
				refreshRecent(function()
					publishState()
				end)
			end)
		end

		solidtime.getActiveEntry(cfg, function(activeErr, entry)
			isPolling = false
			if activeErr then
				lastError = activeErr
				publishState()
				return
			end

			lastError = nil
			if entry ~= nil then
				activeEntry = summarizeEntry(entry)
				pausedEntry = activeEntry
				saveLastEntry(pausedEntry)
			else
				if activeEntry ~= nil then
					-- Running entry was stopped externally; preserve it as resumable.
					pausedEntry = activeEntry
					saveLastEntry(pausedEntry)
				end
				activeEntry = nil
			end

			publishState()
		end)
	end)
end

local function performPause()
	if isMutating or activeEntry == nil then
		return
	end
	local current = activeEntry
	local orgId = (type(current.organization_id) == "string" and current.organization_id ~= "")
		and current.organization_id
		or membership.orgId
	if not orgId then
		return
	end

	isMutating = true
	publishState()

	solidtime.stopEntry(cfg, orgId, current, timeUtil.nowUtcIso(), function(err)
		isMutating = false
		if err then
			lastError = err
			noctalia.notify("Solidtime", err)
			publishState()
			return
		end

		lastError = nil
		pausedEntry = current
		activeEntry = nil
		saveLastEntry(pausedEntry)
		publishState()
		refreshRecent(function()
			publishState()
		end)
	end)
end

local function startNewEntry(template: { [string]: any })
	if isMutating then
		return
	end

	isMutating = true
	publishState()

	ensureMembership(function(memberErr)
		if memberErr or not membership.orgId or not membership.memberId then
			isMutating = false
			lastError = memberErr or "Missing organization membership"
			noctalia.notify("Solidtime", lastError)
			publishState()
			return
		end

		local orgId = membership.orgId :: string
		local memberId = membership.memberId :: string

		local function createEntry()
			local projectId = type(template.project_id) == "string" and template.project_id or ""
			local billable = template.billable
			if billable == nil and projectId ~= "" and projectsById[projectId] then
				billable = projectsById[projectId].is_billable == true
			end

			local params = {
				member_id = memberId,
				start = timeUtil.nowUtcIso(),
				billable = billable == true,
				project_id = projectId,
				task_id = type(template.task_id) == "string" and template.task_id or "",
				description = type(template.description) == "string" and template.description or "",
				tags = type(template.tags) == "table" and template.tags or {},
			}

			solidtime.startEntry(cfg, orgId, params, function(startErr, created)
				isMutating = false
				if startErr or not created then
					lastError = startErr or "Failed to start timer"
					noctalia.notify("Solidtime", lastError)
					publishState()
					return
				end

				lastError = nil
				activeEntry = summarizeEntry(created)
				pausedEntry = activeEntry
				saveLastEntry(pausedEntry)
				publishState()
				refreshRecent(function()
					publishState()
				end)
			end)
		end

		if activeEntry ~= nil then
			local stopOrg = (type(activeEntry.organization_id) == "string" and activeEntry.organization_id ~= "")
				and activeEntry.organization_id
				or orgId
			solidtime.stopEntry(cfg, stopOrg, activeEntry, timeUtil.nowUtcIso(), function(stopErr)
				if stopErr then
					isMutating = false
					lastError = stopErr
					noctalia.notify("Solidtime", stopErr)
					publishState()
					return
				end
				createEntry()
			end)
		else
			createEntry()
		end
	end)
end

local function performResume()
	local target = pausedEntry or recentEntries[1]
	if not target then
		noctalia.notify("Solidtime", "No paused or recent timer to resume")
		return
	end
	startNewEntry(target)
end

local function handleCommand(action: string, payload: any)
	if timeUtil.trim(cfg.apiToken) == "" then
		noctalia.notify("Solidtime", "Please configure your Solidtime API token in plugin settings.")
		return
	end

	if action == "refresh" then
		syncNow(true)
	elseif action == "pause" then
		performPause()
	elseif action == "resume" then
		performResume()
	elseif action == "toggle" then
		if activeEntry ~= nil then
			performPause()
		else
			performResume()
		end
	elseif action == "clear_paused" then
		pausedEntry = nil
		saveLastEntry(nil)
		publishState()
	elseif action == "start" then
		if type(payload) == "table" then
			startNewEntry(payload)
		elseif type(payload) == "string" then
			local decoded = noctalia.json.decode(payload)
			if type(decoded) == "table" then
				startNewEntry(decoded)
			else
				startNewEntry({ description = payload })
			end
		else
			startNewEntry({})
		end
	elseif action == "start_recent" then
		local targetId = type(payload) == "table" and payload.id or payload
		for _, item in ipairs(recentEntries) do
			if tostring(item.id) == tostring(targetId) then
				startNewEntry(item)
				return
			end
		end
	end
end

noctalia.state.watch("command_json", function(raw)
	if type(raw) ~= "string" or raw == "" then
		return
	end
	local cmd = noctalia.json.decode(raw)
	if type(cmd) ~= "table" or type(cmd.action) ~= "string" then
		return
	end
	local cmdId = tostring(cmd.id or "")
	if cmdId ~= "" and cmdId == lastCommandId then
		return
	end
	lastCommandId = cmdId
	handleCommand(cmd.action, cmd.payload)
end)

function onIpc(event: string, payload: string?)
	handleCommand(event, payload)
end

function onConfigChanged()
	readConfig()
	publishState()
	syncNow(true)
end

function update()
	noctalia.setUpdateInterval(1000)
	local nowMs = noctalia.nowMs()
	if lastPollMs == 0 or (nowMs - lastPollMs >= cfg.pollIntervalSec * 1000) then
		syncNow(false)
	end
end

-- Initialize state on service startup
pausedEntry = loadLastEntry()
readConfig()
publishState()
syncNow(true)
