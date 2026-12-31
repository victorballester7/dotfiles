-- Shared helpers for the VPN widgets: query and switch systemd units.
local M = {}

-- `units` are switched in order; `status` decides whether the VPN counts as up.
-- zsaservice watches zstunnel and restarts it within a second, so it must go down first.
-- ZSTray (a --user unit) holds the login session: without it zstunnel only half connects
-- until the app is opened by hand, so it is started alongside the system units.
M.TAILSCALE = { name = "Tailscale", status = "tailscaled.service", units = { "tailscaled.service" } }
M.ZSCALER = {
  name = "Zscaler",
  status = "zstunnel.service",
  units = { "zsaservice.service", "zstunnel.service", { unit = "ZSTray.service", user = true } },
}

function M.isActive(vpn, cb)
  noctalia.runAsync({ "systemctl", "is-active", "--quiet", vpn.status }, function(result)
    cb(result.exitCode == 0)
  end)
end

-- runAsync kills commands after 5s by default; tailscaled alone takes ~5s to stop and
-- zstunnel allows itself 10s (TimeoutStopSec), so give systemctl room to finish.
local SYSTEMCTL_TIMEOUT_MS = 30000

-- --no-ask-password: fail instead of popping a polkit prompt if the rule is missing.
-- After a kernel upgrade without a reboot, pacman has already removed the running
-- kernel's modules, so `tun` can't load and tailscaled/zstunnel crash-loop.
local function kernelHint(cb)
  noctalia.runAsync({ "sh", "-c", 'test -d "/lib/modules/$(uname -r)"' }, function(result)
    if result.exitCode ~= 0 then
      cb("\nThe kernel was upgraded and its modules are gone: reboot to fix.")
    else
      cb("")
    end
  end)
end

local function setUnits(vpn, start, index, cb)
  local entry = vpn.units[index]
  if entry == nil then
    cb()
    return
  end
  local unit = if type(entry) == "table" then entry.unit else entry
  local verb = start and "start" or "stop"
  local cmd = { "systemctl", "--no-ask-password", verb, unit }
  if type(entry) == "table" and entry.user then
    cmd = { "systemctl", "--user", verb, unit }
  end
  noctalia.runAsync(cmd, function(result)
    if result.exitCode ~= 0 then
      local reason = result.stderr
      if result.timedOut then
        reason = `{unit} did not {verb} within {SYSTEMCTL_TIMEOUT_MS // 1000}s`
      elseif reason == "" then
        reason = `systemctl {verb} {unit} exited with code {result.exitCode}`
      end
      kernelHint(function(hint)
        noctalia.notifyError(`Could not {verb} {vpn.name}`, reason .. hint)
        cb()
      end)
      return
    end
    setUnits(vpn, start, index + 1, cb)
  end, SYSTEMCTL_TIMEOUT_MS)
end

-- Toggle `vpn`, refusing to start it while `other` is up.
function M.toggle(vpn, other, active, cb)
  if active then
    setUnits(vpn, false, 1, cb)
    return
  end
  M.isActive(other, function(otherActive)
    if otherActive then
      noctalia.notify(`{other.name} is connected`, `Manually disable {other.name} to enable {vpn.name}.`)
      cb()
    else
      setUnits(vpn, true, 1, cb)
    end
  end)
end

-- Same colouring as the built-in caffeine toggle: primary when on, the normal icon colour when off.
function M.applyState(active, onGlyph, offGlyph, tooltip)
  barWidget.setGlyph(active and onGlyph or offGlyph)
  barWidget.setGlyphColor(active and "primary" or "on_surface")
  barWidget.setTooltip(tooltip)
end

function M.pollMs()
  return (noctalia.getConfig("poll_seconds") or 3) * 1000
end

return M
