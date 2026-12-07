--!nonstrict

local stateUtil = require("./lib/state.luau")
local timeUtil = require("./lib/time.luau")

local snapshot = stateUtil.readSnapshot()
local draftDescription = ""
local inputRevision = 1
local selectedProjectIndex = 0 -- 0 = No project (zero-based for ui.select)
local selectedBillable = false

local function getProjectOptions(): ({ string }, { string }, { boolean })
	local names = { noctalia.tr("panel.no_project") }
	local ids = { "" }
	local billables = { false }

	if type(snapshot.projects) == "table" then
		for _, proj in ipairs(snapshot.projects) do
			if type(proj) == "table" and type(proj.id) == "string" then
				table.insert(names, proj.name or "Unnamed")
				table.insert(ids, proj.id)
				table.insert(billables, proj.is_billable == true)
			end
		end
	end

	return names, ids, billables
end

local function startFromDraft()
	local _, ids, billables = getProjectOptions()
	local idx = selectedProjectIndex + 1
	local projectId = ids[idx] or ""
	local billable = selectedBillable
	if projectId ~= "" and billables[idx] ~= nil then
		billable = billables[idx]
	end

	stateUtil.sendCommand("start", {
		description = timeUtil.trim(draftDescription),
		project_id = projectId,
		billable = billable,
	})

	draftDescription = ""
	inputRevision = inputRevision + 1
end

local function buildHeader()
	local status = snapshot.status or "idle"
	local badgeText = noctalia.tr("status.idle")
	local badgeColor = "on_surface_variant"
	if status == "running" then
		badgeText = noctalia.tr("status.running")
		badgeColor = "primary"
	elseif status == "paused" then
		badgeText = noctalia.tr("status.paused")
		badgeColor = "tertiary"
	elseif status == "setup" then
		badgeText = noctalia.tr("status.setup")
		badgeColor = "primary"
	elseif status == "error" then
		badgeText = noctalia.tr("status.error")
		badgeColor = "error"
	end

	return ui.row({ gap = 8, align = "center" }, {
		ui.glyph({ name = "clock", size = 18, color = "primary" }),
		ui.label({
			text = noctalia.tr("panel.title"),
			fontSize = 16,
			fontWeight = "bold",
			color = "on_surface",
		}),
		ui.label({
			text = "• " .. badgeText,
			fontSize = 12,
			fontWeight = "medium",
			color = badgeColor,
		}),
		ui.spacer({}),
		ui.button({
			glyph = "refresh",
			variant = "ghost",
			tooltip = noctalia.tr("panel.refresh"),
			enabled = not snapshot.busy,
			onClick = function()
				stateUtil.sendCommand("refresh", nil)
			end,
		}),
		ui.button({
			glyph = "settings",
			variant = "ghost",
			tooltip = noctalia.tr("panel.settings"),
			onClick = function()
				noctalia.openSettings()
			end,
		}),
	})
end

local function buildSetupOrErrorCard()
	if snapshot.status == "setup" then
		return ui.column({
			gap = 10,
			padding = 12,
			fill = "surface_variant/0.6",
			radius = 12,
		}, {
			ui.label({
				text = noctalia.tr("panel.setup_hint"),
				fontSize = 13,
				color = "on_surface",
				maxLines = 4,
			}),
			ui.button({
				text = noctalia.tr("panel.open_settings"),
				glyph = "settings",
				variant = "primary",
				onClick = function()
					noctalia.openSettings()
				end,
			}),
		})
	end

	if snapshot.status == "error" then
		local errMsg = type(snapshot.error) == "string" and snapshot.error or "Unknown error"
		return ui.column({
			gap = 8,
			padding = 10,
			fill = "error_container/0.5",
			radius = 10,
		}, {
			ui.label({
				text = errMsg,
				fontSize = 12,
				color = "error",
				maxLines = 3,
			}),
		})
	end

	return nil
end

local function buildCurrentTimerCard()
	local status = snapshot.status or "idle"
	local isRunning = status == "running" and type(snapshot.active) == "table"
	local isPaused = status == "paused" and type(snapshot.paused) == "table"
	local entry = isRunning and snapshot.active or (isPaused and snapshot.paused or nil)

	if not entry then
		return ui.column({
			gap = 6,
			padding = 12,
			fill = "surface_variant/0.4",
			radius = 12,
		}, {
			ui.label({
				text = noctalia.tr("panel.no_active"),
				fontSize = 14,
				fontWeight = "medium",
				color = "on_surface_variant",
			}),
		})
	end

	local elapsedText = isRunning and timeUtil.formatDuration(stateUtil.computeElapsed(entry)) or noctalia.tr("status.paused")
	local desc = timeUtil.trim(entry.description)
	local proj = timeUtil.trim(entry.project_name)
	local titleText = desc ~= "" and desc or noctalia.tr("panel.no_description")
	local subText = proj ~= "" and proj or noctalia.tr("panel.no_project")
	if entry.billable == true then
		subText = subText .. " · " .. noctalia.tr("panel.billable")
	end

	local actions = {}
	if isRunning then
		table.insert(actions, ui.button({
			text = noctalia.tr("panel.pause"),
			glyph = "player-pause",
			variant = "primary",
			flexGrow = 1,
			enabled = not snapshot.busy,
			onClick = function()
				stateUtil.sendCommand("pause", nil)
			end,
		}))
	else
		table.insert(actions, ui.button({
			text = noctalia.tr("panel.resume"),
			glyph = "player-play",
			variant = "primary",
			flexGrow = 1,
			enabled = not snapshot.busy,
			onClick = function()
				stateUtil.sendCommand("resume", nil)
			end,
		}))
		table.insert(actions, ui.button({
			text = noctalia.tr("panel.clear"),
			glyph = "x",
			variant = "ghost",
			enabled = not snapshot.busy,
			onClick = function()
				stateUtil.sendCommand("clear_paused", nil)
			end,
		}))
	end

	return ui.column({
		gap = 8,
		padding = 12,
		fill = isRunning and "primary_container/0.35" or "surface_variant/0.5",
		radius = 12,
	}, {
		ui.row({ gap = 8, align = "center" }, {
			ui.label({
				text = elapsedText,
				fontSize = 24,
				fontWeight = "bold",
				color = isRunning and "primary" or "on_surface",
			}),
			ui.spacer({}),
		}),
		ui.label({
			text = titleText,
			fontSize = 14,
			fontWeight = "medium",
			color = "on_surface",
			maxLines = 2,
		}),
		ui.label({
			text = subText,
			fontSize = 12,
			color = "on_surface_variant",
			maxLines = 1,
		}),
		ui.row({ gap = 8 }, actions),
	})
end

local function buildQuickStartSection()
	local projectNames, _, billables = getProjectOptions()
	if selectedProjectIndex >= #projectNames then
		selectedProjectIndex = 0
	end

	return ui.column({ gap = 8 }, {
		ui.label({
			text = noctalia.tr("panel.quick_start"),
			fontSize = 12,
			fontWeight = "bold",
			color = "on_surface_variant",
		}),
		ui.input({
			key = "desc-" .. tostring(inputRevision),
			value = draftDescription,
			placeholder = noctalia.tr("panel.description_placeholder"),
			submitOnEnter = true,
			onChange = function(text)
				draftDescription = text or ""
			end,
			onSubmit = function(text)
				draftDescription = text or ""
				startFromDraft()
			end,
		}),
		ui.row({ gap = 8, align = "center" }, {
			ui.select({
				options = projectNames,
				selectedIndex = selectedProjectIndex,
				flexGrow = 1,
				onChange = function(idx)
					selectedProjectIndex = idx or 0
					local b = billables[selectedProjectIndex + 1]
					selectedBillable = (b == true)
				end,
			}),
			ui.button({
				text = noctalia.tr("panel.start"),
				glyph = "player-play",
				variant = "secondary",
				enabled = not snapshot.busy and snapshot.status ~= "setup",
				onClick = function()
					startFromDraft()
				end,
			}),
		}),
	})
end

local function buildRecentSection()
	local rows = {}
	local recent = type(snapshot.recent) == "table" and snapshot.recent or {}

	if #recent == 0 then
		table.insert(rows, ui.label({
			text = noctalia.tr("panel.no_recent"),
			fontSize = 12,
			color = "on_surface_variant",
		}))
	else
		for _, item in ipairs(recent) do
			local desc = timeUtil.trim(item.description)
			local proj = timeUtil.trim(item.project_name)
			local title = desc ~= "" and desc or (proj ~= "" and proj or noctalia.tr("panel.no_description"))
			local metaParts = {}
			if desc ~= "" and proj ~= "" then
				table.insert(metaParts, proj)
			end
			if type(item.duration) == "number" and item.duration > 0 then
				table.insert(metaParts, timeUtil.formatDuration(item.duration))
			end
			local metaText = table.concat(metaParts, " · ")

			local textChildren = {
				ui.label({
					text = title,
					fontSize = 13,
					fontWeight = "medium",
					color = "on_surface",
					maxLines = 1,
				}),
			}
			if metaText ~= "" then
				table.insert(textChildren, ui.label({
					text = metaText,
					fontSize = 11,
					color = "on_surface_variant",
					maxLines = 1,
				}))
			end

			table.insert(rows, ui.row({
				gap = 8,
				padding = 8,
				align = "center",
				fill = "surface_variant/0.35",
				radius = 8,
			}, {
				ui.column({ gap = 2, flexGrow = 1 }, textChildren),
				ui.button({
					glyph = "player-play",
					variant = "ghost",
					tooltip = noctalia.tr("panel.start"),
					enabled = not snapshot.busy,
					onClick = function()
						stateUtil.sendCommand("start_recent", { id = item.id })
					end,
				}),
			}))
		end
	end

	return ui.column({ gap = 6, flexGrow = 1 }, {
		ui.label({
			text = noctalia.tr("panel.recent_entries"),
			fontSize = 12,
			fontWeight = "bold",
			color = "on_surface_variant",
		}),
		ui.scroll({ gap = 6, flexGrow = 1 }, rows),
	})
end

local function renderPanel()
	local children = {
		buildHeader(),
	}

	local banner = buildSetupOrErrorCard()
	if banner then
		table.insert(children, banner)
	end

	if snapshot.status ~= "setup" then
		table.insert(children, buildCurrentTimerCard())
		table.insert(children, ui.separator({}))
		table.insert(children, buildQuickStartSection())
		table.insert(children, ui.separator({}))
		table.insert(children, buildRecentSection())
	end

	panel.render(ui.column({
		gap = 12,
		padding = 16,
	}, children))
end

stateUtil.watchSnapshot(function(nextSnapshot)
	snapshot = nextSnapshot
	renderPanel()
end)

function onOpen()
	snapshot = stateUtil.readSnapshot()
	panel.setWantsSecondTicks(true)
	renderPanel()
	if snapshot.status ~= "setup" then
		stateUtil.sendCommand("refresh", nil)
	end
end

function onClose()
	panel.setWantsSecondTicks(false)
end

function update()
	if snapshot.status == "running" then
		renderPanel()
	end
end
