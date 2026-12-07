--!nonstrict

local stateUtil = require("./lib/state.luau")
local timeUtil = require("./lib/time.luau")

local PANEL_ID = "acutemeridian/solidtime:panel"

local cfg = {
	clickAction = "toggle_panel",
	showDescription = true,
	maxLabelLength = 24,
	hideWhenIdle = false,
}

local snapshot = stateUtil.readSnapshot()

local function readConfig()
	cfg.clickAction = noctalia.getConfig("click_action") or "toggle_panel"
	local showDesc = noctalia.getConfig("show_description")
	cfg.showDescription = (showDesc == nil) and true or (showDesc == true)
	local maxLen = tonumber(noctalia.getConfig("max_label_length")) or 24
	cfg.maxLabelLength = math.max(8, math.min(80, math.floor(maxLen)))
	cfg.hideWhenIdle = noctalia.getConfig("hide_when_idle") == true
end

local function buildHintText(): string
	if cfg.clickAction == "toggle_timer" then
		return "Left-click: Pause / Resume • Right-click: Open panel"
	end
	return "Left-click: Open panel • Right-click: Pause / Resume"
end

local function renderWidget()
	local vertical = barWidget.isVertical()
	local status = snapshot.status or "idle"
	local shouldHide = cfg.hideWhenIdle and status == "idle"
	barWidget.setVisible(not shouldHide)
	if shouldHide then
		return
	end

	if status == "setup" then
		barWidget.setGlyph("key")
		barWidget.setGlyphColor("primary")
		barWidget.setColor("on_surface_variant")
		barWidget.setText(vertical and "Key" or noctalia.tr("status.setup"))
		barWidget.setTooltip("Solidtime\n" .. noctalia.tr("panel.setup_hint") .. "\nClick to open settings.")
		return
	end

	if status == "error" then
		barWidget.setGlyph("alert-triangle")
		barWidget.setGlyphColor("error")
		barWidget.setColor("error")
		barWidget.setText(vertical and "Err" or noctalia.tr("status.error"))
		local errMsg = type(snapshot.error) == "string" and snapshot.error or "Unknown error"
		barWidget.setTooltip("Solidtime — Error\n" .. errMsg .. "\n" .. buildHintText())
		return
	end

	if status == "running" and type(snapshot.active) == "table" then
		local active = snapshot.active
		local elapsed = stateUtil.computeElapsed(active)
		local clockText = vertical and timeUtil.formatCompactDuration(elapsed) or timeUtil.formatDuration(elapsed)
		local label = stateUtil.formatEntryLabel(active, cfg.maxLabelLength)

		barWidget.setGlyph(snapshot.busy and "refresh" or "player-play")
		barWidget.setGlyphColor("primary")
		barWidget.setColor("on_surface")

		if not vertical and cfg.showDescription and label ~= "" then
			barWidget.setText(clockText .. "  " .. label)
		else
			barWidget.setText(clockText)
		end

		local desc = timeUtil.trim(active.description)
		local proj = timeUtil.trim(active.project_name)
		local lines = {
			"Solidtime — " .. noctalia.tr("status.running"),
			"Elapsed: " .. timeUtil.formatDuration(elapsed),
		}
		if proj ~= "" then
			table.insert(lines, "Project: " .. proj)
		end
		if desc ~= "" then
			table.insert(lines, "Task: " .. desc)
		end
		table.insert(lines, buildHintText())
		barWidget.setTooltip(table.concat(lines, "\n"))
		return
	end

	if status == "paused" and type(snapshot.paused) == "table" then
		local paused = snapshot.paused
		local label = stateUtil.formatEntryLabel(paused, cfg.maxLabelLength)

		barWidget.setGlyph(snapshot.busy and "refresh" or "player-pause")
		barWidget.setGlyphColor("on_surface_variant")
		barWidget.setColor("on_surface_variant")

		if vertical then
			barWidget.setText("Pause")
		elseif cfg.showDescription and label ~= "" then
			barWidget.setText(noctalia.tr("status.paused") .. " · " .. label)
		else
			barWidget.setText(noctalia.tr("status.paused"))
		end

		local desc = timeUtil.trim(paused.description)
		local proj = timeUtil.trim(paused.project_name)
		local lines = {
			"Solidtime — " .. noctalia.tr("status.paused"),
		}
		if proj ~= "" then
			table.insert(lines, "Project: " .. proj)
		end
		if desc ~= "" then
			table.insert(lines, "Last task: " .. desc)
		end
		table.insert(lines, buildHintText())
		barWidget.setTooltip(table.concat(lines, "\n"))
		return
	end

	-- Idle state
	barWidget.setGlyph("clock")
	barWidget.setGlyphColor("on_surface_variant")
	barWidget.setColor("on_surface_variant")
	barWidget.setText(vertical and "--:--" or noctalia.tr("status.idle"))
	barWidget.setTooltip("Solidtime — " .. noctalia.tr("status.idle") .. "\n" .. buildHintText())
end

local function triggerAction(isPrimaryClick: boolean)
	if snapshot.status == "setup" then
		noctalia.openSettings()
		return
	end

	local wantToggleTimer = (cfg.clickAction == "toggle_timer" and isPrimaryClick)
		or (cfg.clickAction ~= "toggle_timer" and not isPrimaryClick)

	if wantToggleTimer then
		stateUtil.sendCommand("toggle", nil)
	else
		noctalia.togglePanel(PANEL_ID)
	end
end

stateUtil.watchSnapshot(function(nextSnapshot)
	snapshot = nextSnapshot
	renderWidget()
end)

function onClick()
	triggerAction(true)
end

function onRightClick()
	triggerAction(false)
end

function onConfigChanged()
	readConfig()
	renderWidget()
end

function onIpc(event: string, payload: string?)
	if event == "panel" then
		noctalia.togglePanel(PANEL_ID)
		return
	end
	stateUtil.sendCommand(event, payload)
end

function update()
	local interval = (snapshot.status == "running") and 1000 or 5000
	noctalia.setUpdateInterval(interval)
	renderWidget()
end

readConfig()
renderWidget()
