---@module "warp.validate"

---Option validation through warden, shared by the modules that take config
---(`warp.log`, `warp.ribbon`). warden loads on first use, so a caller that
---skips validation never downloads it.

local tbl = require "warp.table"
local wezterm = require "wezterm"

local M = {}

local warden
local schemas = {}

---warden, or nil when it cannot be loaded (e.g. offline before its first
---clone). The miss is logged once and remembered for this config evaluation.
---@private
---@return Warden|nil
function M.warden()
  if warden == nil then
    local ok, mod = pcall(require, "warden.api")
    if not ok then
      ok, mod = pcall(wezterm.plugin.require, "https://github.com/sravioli/warden.wz")
      if not ok then
        wezterm.log_warn("[warp] warden unavailable, options are not validated: " .. tostring(mod))
      end
    end
    warden = ok and mod or false
  end
  return warden or nil
end

---Check `opts` against the schema that `build` returns; `build` runs once.
---Invalid fields are logged and dropped, so one typo never discards the rest.
---Without warden the options pass through unchecked.
---@private
---@param build fun(w: Warden): table Schema builder.
---@param opts table Options to check. Not modified.
---@return table opts The options without the invalid fields.
function M.sanitize(build, opts)
  local work = tbl.deepcopy(opts)
  local schema = schemas[build]
  if not schema then
    local w = M.warden()
    if not w then
      return work
    end
    schema = build(w)
    schemas[build] = schema
  end
  local result = schema:safe_parse(work, { drop_invalid = true })
  if #(result.dropped or {}) > 0 or #result.issues > 0 or #result.warnings > 0 then
    result:log()
  end
  -- An older warden without drop_invalid returns no `input`.
  return result.input or work
end

return M
