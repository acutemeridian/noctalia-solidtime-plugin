--!nonstrict

local M = {}

local function daysFromCivil(year: number, month: number, day: number): number
	local y = year
	if month <= 2 then
		y = y - 1
	end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local mAdj = month > 2 and (month - 3) or (month + 9)
	local doy = math.floor((153 * mAdj + 2) / 5) + day - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

function M.parseIsoUtc(iso: string?): number?
	if type(iso) ~= "string" or iso == "" then
		return nil
	end

	local yStr, mStr, dStr, hStr, minStr, sStr, rest =
		string.match(iso, "^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)(.*)$")
	if not yStr then
		return nil
	end

	local year = tonumber(yStr) :: number
	local month = tonumber(mStr) :: number
	local day = tonumber(dStr) :: number
	local hour = tonumber(hStr) :: number
	local min = tonumber(minStr) :: number
	local sec = tonumber(sStr) :: number

	local days = daysFromCivil(year, month, day)
	local epoch = days * 86400 + hour * 3600 + min * 60 + sec

	-- Strip optional fractional seconds (e.g. .000000) before timezone suffix
	local tz = string.gsub(rest or "", "^%.%d+", "")
	if tz ~= "" and tz ~= "Z" and tz ~= "z" then
		local sign, offH, offM = string.match(tz, "^([+-])(%d%d):?(%d%d)$")
		if sign then
			local offsetSec = ((tonumber(offH) :: number) * 3600) + ((tonumber(offM) :: number) * 60)
			if sign == "+" then
				epoch = epoch - offsetSec
			else
				epoch = epoch + offsetSec
			end
		end
	end

	return epoch
end

function M.nowUtcIso(): string
	local t = os.date("!*t") :: { [string]: number }
	return string.format(
		"%04d-%02d-%02dT%02d:%02d:%02dZ",
		t.year,
		t.month,
		t.day,
		t.hour,
		t.min,
		t.sec
	)
end

function M.formatDuration(seconds: number?): string
	local total = math.max(0, math.floor(seconds or 0))
	local hours = math.floor(total / 3600)
	local mins = math.floor((total % 3600) / 60)
	local secs = total % 60
	return string.format("%02d:%02d:%02d", hours, mins, secs)
end

function M.formatCompactDuration(seconds: number?): string
	local total = math.max(0, math.floor(seconds or 0))
	local hours = math.floor(total / 3600)
	local mins = math.floor((total % 3600) / 60)
	local secs = total % 60
	if hours > 0 then
		return string.format("%dh%02d", hours, mins)
	end
	return string.format("%02d:%02d", mins, secs)
end

function M.trim(str: string?): string
	if type(str) ~= "string" then
		return ""
	end
	return (string.gsub(str, "^%s*(.-)%s*$", "%1"))
end

function M.truncate(str: string?, maxLen: number): string
	local clean = M.trim(str)
	if clean == "" or maxLen <= 0 then
		return ""
	end
	if #clean <= maxLen then
		return clean
	end
	if maxLen <= 1 then
		return string.sub(clean, 1, maxLen)
	end
	return string.sub(clean, 1, maxLen - 1) .. "…"
end

return M
