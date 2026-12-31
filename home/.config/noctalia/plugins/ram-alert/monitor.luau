-- Notify once when RAM usage crosses the threshold; re-arm after it drops back below
-- (threshold - rearm_margin) so a value hovering at the limit doesn't spam.
local threshold = noctalia.getConfig("threshold") or 85
local margin = noctalia.getConfig("rearm_margin") or 5
local armed = true

noctalia.setUpdateInterval((noctalia.getConfig("poll_seconds") or 5) * 1000)

-- Shared system monitor sample (MemTotal - MemAvailable); nil while [system.monitor] is
-- disabled or before the first memory sample.
local function readRam()
  local stats = noctalia.systemStats()
  if stats == nil or stats.ram.totalMb == 0 then
    return nil
  end
  return stats.ram
end

function update()
  local ram = readRam()
  if ram == nil then
    return
  end
  local pct = ram.usagePercent

  if armed and pct >= threshold then
    armed = false
    noctalia.notifyError(
      "High memory usage",
      string.format("RAM at %.0f%% (%.1f / %.1f GiB used)", pct, ram.usedMb / 1024, ram.totalMb / 1024)
    )
  elseif not armed and pct < threshold - margin then
    armed = true
  end
end
