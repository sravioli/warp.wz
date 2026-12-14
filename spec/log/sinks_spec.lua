require "spec.mocks.recording_wezterm"
local wezterm_mock = require "wezterm"

-- ═══════════════════════════════════════════════════════════
-- MEMORY SINK
-- ═══════════════════════════════════════════════════════════
describe("warp.log.sinks.memory", function()
  local memory

  before_each(function()
    -- Force a fresh require each time
    package.loaded["warp.log.sinks.memory"] = nil
    memory = require "warp.log.sinks.memory"
  end)

  local function make_event(overrides)
    local e = {
      timestamp = os.time(),
      datetime = "2025-01-01 00:00:00.000",
      level = 2,
      level_name = "WARN",
      tag = "Test",
      message = "[Test] hello",
      raw_message = "hello",
    }
    if overrides then
      for k, v in pairs(overrides) do
        e[k] = v
      end
    end
    return e
  end

  describe("constructor", function()
    it("creates a sink with default max_entries", function()
      local sink = memory()
      assert.are.equal(10000, sink.max_entries)
      assert.are.equal(0, #sink.entries)
    end)

    it("accepts custom max_entries", function()
      local sink = memory { max_entries = 5 }
      assert.are.equal(5, sink.max_entries)
    end)

    it("accepts max_entries = 0 for unlimited", function()
      local sink = memory { max_entries = 0 }
      assert.are.equal(0, sink.max_entries)
    end)
  end)

  describe("write()", function()
    it("stores an event", function()
      local sink = memory()
      sink:write(make_event())
      assert.are.equal(1, sink:count())
    end)

    it("evicts oldest entry when max_entries reached", function()
      local sink = memory { max_entries = 2 }
      sink:write(make_event { message = "first" })
      sink:write(make_event { message = "second" })
      sink:write(make_event { message = "third" })
      assert.are.equal(2, sink:count())
      assert.are.equal("second", sink.entries[1].message)
      assert.are.equal("third", sink.entries[2].message)
    end)

    it("does not evict when max_entries is 0", function()
      local sink = memory { max_entries = 0 }
      for i = 1, 100 do
        sink:write(make_event { message = tostring(i) })
      end
      assert.are.equal(100, sink:count())
    end)
  end)

  describe("__call()", function()
    it("is callable as a function (sink interface)", function()
      local sink = memory()
      sink(make_event())
      assert.are.equal(1, sink:count())
    end)
  end)

  describe("clear()", function()
    it("removes all entries", function()
      local sink = memory()
      sink:write(make_event())
      sink:write(make_event())
      sink:clear()
      assert.are.equal(0, sink:count())
    end)
  end)

  describe("ring buffer", function()
    it("keeps the newest entries in order after wrapping many times", function()
      local sink = require "warp.log.sinks.memory" { max_entries = 3 }
      for i = 1, 10 do
        sink:write { message = tostring(i), level_name = "INFO" }
      end
      assert.are.equal(3, sink:count())
      assert.are.equal("[INFO] 8\n[INFO] 9\n[INFO] 10", sink:to_string())
    end)
  end)

  describe("get_entries()", function()
    it("returns a shallow copy", function()
      local sink = memory()
      sink:write(make_event { message = "a" })
      local entries = sink:get_entries()
      assert.are.equal(1, #entries)
      -- Mutating the copy does not affect the sink.
      entries[1] = nil
      assert.are.equal(1, sink:count())
    end)

    it("returns empty table for empty sink", function()
      local sink = memory()
      local entries = sink:get_entries()
      assert.is_table(entries)
      assert.are.equal(0, #entries)
    end)

    it("preserves event content in copy", function()
      local sink = memory()
      sink:write(make_event { message = "preserve me", level_name = "ERROR" })
      local entries = sink:get_entries()
      assert.are.equal("preserve me", entries[1].message)
      assert.are.equal("ERROR", entries[1].level_name)
    end)
  end)

  describe("count()", function()
    it("returns 0 for empty sink", function()
      local sink = memory()
      assert.are.equal(0, sink:count())
    end)

    it("returns correct count after writes", function()
      local sink = memory()
      sink:write(make_event())
      sink:write(make_event())
      assert.are.equal(2, sink:count())
    end)

    it("returns 0 after clear", function()
      local sink = memory()
      sink:write(make_event())
      sink:clear()
      assert.are.equal(0, sink:count())
    end)
  end)

  describe("to_string()", function()
    it("returns empty string for empty sink", function()
      local sink = memory()
      assert.are.equal("", sink:to_string())
    end)

    it("formats entries as [LEVEL] message lines", function()
      local sink = memory()
      sink:write(make_event { level_name = "ERROR", message = "[T] boom" })
      sink:write(make_event { level_name = "WARN", message = "[T] caution" })
      local str = sink:to_string()
      assert.truthy(str:find "%[ERROR%] %[T%] boom")
      assert.truthy(str:find "%[WARN%] %[T%] caution")
      -- lines separated by newline
      assert.truthy(str:find "\n")
    end)

    it("returns single line without trailing newline for one entry", function()
      local sink = memory()
      sink:write(make_event { level_name = "INFO", message = "only" })
      local str = sink:to_string()
      assert.are.equal("[INFO] only", str)
      assert.is_nil(str:find "\n")
    end)
  end)

  describe("negative max_entries", function()
    it("drops a negative max_entries and keeps the default", function()
      wezterm_mock._reset()
      local sink = memory { max_entries = -1 }
      assert.are.equal(10000, sink.max_entries)
      assert.is_true(#wezterm_mock._calls > 0)
    end)
  end)
end)

-- ═══════════════════════════════════════════════════════════
-- JSON SINK
-- ═══════════════════════════════════════════════════════════
describe("warp.log.sinks.json", function()
  local json

  before_each(function()
    wezterm_mock._reset()
    package.loaded["warp.log.sinks.json"] = nil
    json = require "warp.log.sinks.json"
  end)

  local function make_event()
    return {
      timestamp = 1000,
      datetime = "2025-01-01 00:00:00.000",
      level = 2,
      level_name = "WARN",
      tag = "Test",
      message = "[Test] hello",
      raw_message = "hello",
    }
  end

  describe("encode()", function()
    it("returns a JSON string", function()
      local result = json.encode { key = "value" }
      assert.is_string(result)
      assert.truthy(result:find "key")
      assert.truthy(result:find "value")
    end)

    it("encodes numbers", function()
      local result = json.encode { count = 42 }
      assert.truthy(result:find "42")
    end)

    it("encodes booleans", function()
      local result = json.encode { flag = true }
      assert.truthy(result:find "true")
    end)

    it("encodes nested tables", function()
      local result = json.encode { a = { b = "deep" } }
      assert.is_string(result)
      assert.truthy(result:find "deep")
    end)

    it("errors when serde is unavailable", function()
      local saved = wezterm_mock.serde
      wezterm_mock.serde = nil
      package.loaded["warp.log.sinks.json"] = nil
      local j = require "warp.log.sinks.json"
      assert.has_error(function()
        j.encode "test"
      end)
      wezterm_mock.serde = saved
    end)

    it("errors when serde.json_encode is nil", function()
      local saved_encode = wezterm_mock.serde.json_encode
      wezterm_mock.serde.json_encode = nil
      package.loaded["warp.log.sinks.json"] = nil
      local j = require "warp.log.sinks.json"
      assert.has_error(function()
        j.encode "test"
      end)
      wezterm_mock.serde.json_encode = saved_encode
    end)
  end)

  describe("decode()", function()
    it("returns a table", function()
      local result = json.decode "{}"
      assert.is_table(result)
    end)

    it("errors when serde is unavailable", function()
      local saved = wezterm_mock.serde
      wezterm_mock.serde = nil
      package.loaded["warp.log.sinks.json"] = nil
      local j = require "warp.log.sinks.json"
      assert.has_error(function()
        j.decode "{}"
      end)
      wezterm_mock.serde = saved
    end)

    it("errors when serde.json_decode is nil", function()
      local saved_decode = wezterm_mock.serde.json_decode
      wezterm_mock.serde.json_decode = nil
      package.loaded["warp.log.sinks.json"] = nil
      local j = require "warp.log.sinks.json"
      assert.has_error(function()
        j.decode "{}"
      end)
      wezterm_mock.serde.json_decode = saved_decode
    end)
  end)

  describe("write()", function()
    it("logs encoded JSON via wezterm.log_info", function()
      json.write(make_event())
      local found = false
      for _, call in ipairs(wezterm_mock._calls) do
        if call.fn == "log_info" then
          found = true
          -- verify the payload contains event data
          assert.truthy(tostring(call.args[1]):find "WARN")
        end
      end
      assert.is_true(found)
    end)

    it("logs error when encoding fails", function()
      -- Force encode to fail by breaking serde temporarily
      local saved_encode = wezterm_mock.serde.json_encode
      wezterm_mock.serde.json_encode = function()
        error "encode failure"
      end
      package.loaded["warp.log.sinks.json"] = nil
      local j = require "warp.log.sinks.json"
      j.write(make_event())
      local found = false
      for _, call in ipairs(wezterm_mock._calls) do
        if call.fn == "log_error" and tostring(call.args[1]):find "Failed to encode" then
          found = true
        end
      end
      assert.is_true(found)
      wezterm_mock.serde.json_encode = saved_encode
    end)
  end)

  describe("__call()", function()
    it("is callable as a sink function", function()
      json(make_event())
      local found = false
      for _, call in ipairs(wezterm_mock._calls) do
        if call.fn == "log_info" then
          found = true
        end
      end
      assert.is_true(found)
    end)
  end)
end)

-- ═══════════════════════════════════════════════════════════
-- WZ SINK (default WezTerm sink)
-- ═══════════════════════════════════════════════════════════
describe("warp.log.sinks.wz", function()
  local wz_sink

  before_each(function()
    wezterm_mock._reset()
    package.loaded["warp.log.sinks.wz"] = nil
    wz_sink = require "warp.log.sinks.wz"
  end)

  it("calls log_info for DEBUG level", function()
    wz_sink { level = 0, message = "debug msg" }
    assert.are.equal("log_info", wezterm_mock._calls[1].fn)
    assert.are.equal("debug msg", wezterm_mock._calls[1].args[1])
  end)

  it("calls log_info for INFO level", function()
    wz_sink { level = 1, message = "info msg" }
    assert.are.equal("log_info", wezterm_mock._calls[1].fn)
    assert.are.equal("info msg", wezterm_mock._calls[1].args[1])
  end)

  it("calls log_warn for WARN level", function()
    wz_sink { level = 2, message = "warn msg" }
    assert.are.equal("log_warn", wezterm_mock._calls[1].fn)
    assert.are.equal("warn msg", wezterm_mock._calls[1].args[1])
  end)

  it("calls log_error for ERROR level", function()
    wz_sink { level = 3, message = "error msg" }
    assert.are.equal("log_error", wezterm_mock._calls[1].fn)
    assert.are.equal("error msg", wezterm_mock._calls[1].args[1])
  end)

  it("does nothing for unknown level", function()
    wz_sink { level = 99, message = "unknown" }
    assert.are.equal(0, #wezterm_mock._calls)
  end)

  it("does nothing for negative level", function()
    wz_sink { level = -1, message = "negative" }
    assert.are.equal(0, #wezterm_mock._calls)
  end)
end)

-- ═══════════════════════════════════════════════════════════
-- FILE SINK
-- ═══════════════════════════════════════════════════════════
describe("warp.log.sinks.file", function()
  local file_sink_mod
  local tmpdir = os.getenv "TEMP" or os.getenv "TMPDIR" or "/tmp"

  before_each(function()
    wezterm_mock._reset()
    package.loaded["warp.log.sinks.file"] = nil
    package.loaded["warp.log.sinks.json"] = nil
    file_sink_mod = require "warp.log.sinks.file"
  end)

  it("logs and drops an invalid format, keeping the json default", function()
    local sink = file_sink_mod { path = tmpdir .. "/warp_log_validate.log", format = "xml" }
    assert.are.equal("json", sink.format)
    assert.is_true(#wezterm_mock._calls > 0)
  end)

  local function make_event(overrides)
    local e = {
      timestamp = 1000,
      datetime = "2025-01-01 00:00:00.000",
      level = 2,
      level_name = "WARN",
      tag = "Test",
      message = "[Test] hello",
      raw_message = "hello",
    }
    if overrides then
      for k, v in pairs(overrides) do
        e[k] = v
      end
    end
    return e
  end

  local function tmp_file(name)
    return tmpdir .. package.config:sub(1, 1) .. name
  end

  local function cleanup(path)
    os.remove(path)
  end

  describe("constructor", function()
    it("creates a sink with default format=json", function()
      local sink = file_sink_mod { path = tmp_file "test_file_sink_default.log" }
      assert.are.equal("json", sink.format)
      cleanup(sink.path)
    end)

    it("accepts text format", function()
      local sink = file_sink_mod { path = tmp_file "test_file_sink_text.log", format = "text" }
      assert.are.equal("text", sink.format)
      cleanup(sink.path)
    end)

    it("accepts custom formatter", function()
      local fmt = function(event)
        return "custom:" .. event.message
      end
      local sink = file_sink_mod {
        path = tmp_file "test_file_sink_custom.log",
        formatter = fmt,
      }
      assert.are.equal(fmt, sink.formatter)
      cleanup(sink.path)
    end)

    it("resolves default path when none given", function()
      local sink = file_sink_mod()
      assert.is_string(sink.path)
      assert.truthy(#sink.path > 0)
    end)
  end)

  describe("serialize()", function()
    it("serializes text format", function()
      local sink = file_sink_mod { path = tmp_file "ser_text.log", format = "text" }
      local ok, payload = sink:serialize(make_event())
      assert.is_true(ok)
      assert.truthy(payload:find "WARN")
      assert.truthy(payload:find "%[Test%] hello")
      cleanup(sink.path)
    end)

    it("serializes json format", function()
      local sink = file_sink_mod { path = tmp_file "ser_json.log", format = "json" }
      local ok, payload = sink:serialize(make_event())
      assert.is_true(ok)
      assert.is_string(payload)
      cleanup(sink.path)
    end)

    it("uses custom formatter when provided", function()
      local fmt = function(e)
        return "CUSTOM:" .. e.tag
      end
      local sink = file_sink_mod {
        path = tmp_file "ser_custom.log",
        formatter = fmt,
      }
      local ok, payload = sink:serialize(make_event())
      assert.is_true(ok)
      assert.are.equal("CUSTOM:Test", payload)
      cleanup(sink.path)
    end)

    it("returns error when custom formatter throws", function()
      local fmt = function()
        error "bad"
      end
      local sink = file_sink_mod {
        path = tmp_file "ser_err.log",
        formatter = fmt,
      }
      local ok, err = sink:serialize(make_event())
      assert.is_false(ok)
      assert.truthy(err:find "bad")
      cleanup(sink.path)
    end)

    it("returns error when custom formatter returns non-string", function()
      local fmt = function()
        return 42
      end
      local sink = file_sink_mod {
        path = tmp_file "ser_nonstr.log",
        formatter = fmt,
      }
      local ok, err = sink:serialize(make_event())
      assert.is_false(ok)
      assert.truthy(err:find "must return a string")
      cleanup(sink.path)
    end)
  end)

  describe("append()", function()
    it("writes payload to file", function()
      local path = tmp_file "append_test.log"
      cleanup(path)
      local sink = file_sink_mod { path = path, format = "text" }
      local ok = sink:append "line one"
      assert.is_true(ok)
      local f = io.open(path, "r")
      local content = f:read "*a"
      f:close()
      assert.truthy(content:find "line one")
      cleanup(path)
    end)

    it("rotates to <path>.1 once the file reaches max_bytes", function()
      local path = tmp_file "rotate_test.log"
      cleanup(path)
      cleanup(path .. ".1")
      local sink = file_sink_mod { path = path, max_bytes = 5 }
      assert.is_true(sink:append "first line")
      assert.is_true(sink:append "second")
      local old = assert(io.open(path .. ".1", "r"))
      local rotated = old:read "*a"
      old:close()
      local cur = assert(io.open(path, "r"))
      local current = cur:read "*a"
      cur:close()
      assert.are.equal("first line\n", rotated)
      assert.are.equal("second\n", current)
      cleanup(path)
      cleanup(path .. ".1")
    end)

    it("expands a leading ~ in the path", function()
      local fs = require "warp.filesystem"
      local saved = fs.home
      fs.home = tmpdir
      local sink = file_sink_mod { path = "~/tilde_test.log" }
      fs.home = saved
      assert.are.equal(tmpdir .. "/tilde_test.log", sink.path)
    end)

    it("creates a missing parent directory once, via argv", function()
      if package.config:sub(1, 1) ~= "/" then
        return
      end
      local dir = tmp_file "log wz o'brien"
      local path = dir .. "/nested/app.log"
      local calls = {}
      wezterm_mock.run_child_process = function(argv)
        calls[#calls + 1] = argv
        local p = io.popen("mkdir -p -- '" .. argv[4]:gsub("'", "'\\''") .. "' && echo ok")
        local ok = p:read "*a"
        p:close()
        return ok:find "ok" ~= nil, "", ""
      end
      local sink = file_sink_mod { path = path, format = "text" }
      assert.is_true(sink:append "line 1")
      assert.is_true(sink:append "line 2")
      assert.are.equal(1, #calls)
      assert.matches("mkdir$", calls[1][1]) -- warp resolves it to an absolute path
      assert.are.same({ "-p", "--", dir .. "/nested" }, { calls[1][2], calls[1][3], calls[1][4] })
      local f = assert(io.open(path, "r"))
      local content = f:read "*a"
      f:close()
      assert.truthy(content:find "line 2")
      os.remove(path)
      os.remove(dir .. "/nested")
      os.remove(dir)
      wezterm_mock.run_child_process = nil
    end)

    it("appends multiple payloads", function()
      local path = tmp_file "append_multi.log"
      cleanup(path)
      local sink = file_sink_mod { path = path, format = "text" }
      sink:append "line 1"
      sink:append "line 2"
      local f = io.open(path, "r")
      local content = f:read "*a"
      f:close()
      assert.truthy(content:find "line 1")
      assert.truthy(content:find "line 2")
      cleanup(path)
    end)
  end)

  describe("write() and __call()", function()
    it("writes a complete event to file", function()
      local path = tmp_file "write_test.log"
      cleanup(path)
      local sink = file_sink_mod { path = path, format = "text" }
      sink:write(make_event())
      local f = io.open(path, "r")
      local content = f:read "*a"
      f:close()
      assert.truthy(content:find "WARN")
      cleanup(path)
    end)

    it("is callable as a sink function (__call)", function()
      local path = tmp_file "call_test.log"
      cleanup(path)
      local sink = file_sink_mod { path = path, format = "text" }
      sink(make_event())
      local f = io.open(path, "r")
      local content = f:read "*a"
      f:close()
      assert.truthy(content:find "WARN")
      cleanup(path)
    end)

    it("logs error via wezterm when serialization fails", function()
      wezterm_mock._reset()
      local sink = file_sink_mod {
        path = tmp_file "write_err.log",
        formatter = function()
          error "ser fail"
        end,
      }
      sink:write(make_event())
      local found = false
      for _, call in ipairs(wezterm_mock._calls) do
        if call.fn == "log_error" and tostring(call.args[1]):find "Failed to serialize" then
          found = true
        end
      end
      assert.is_true(found)
    end)
  end)

  describe("append() write/close failures", function()
    it("returns error when handle:write fails", function()
      local sink = file_sink_mod { path = tmp_file "write_fail.log", format = "text" }
      local real_open = io.open
      finally(function()
        io.open = real_open
      end)
      io.open = function(_, _) -- luacheck: ignore
        return {
          write = function()
            return nil, "disk full"
          end,
          close = function()
            return true
          end,
        }
      end
      local ok, err = sink:append "test"
      assert.is_false(ok)
      assert.are.equal("disk full", err)
      io.open = real_open
      cleanup(tmp_file "write_fail.log")
    end)

    it("returns error when handle:close fails", function()
      local sink = file_sink_mod { path = tmp_file "close_fail.log", format = "text" }
      local real_open = io.open
      finally(function()
        io.open = real_open
      end)
      io.open = function(_, _) -- luacheck: ignore
        return {
          write = function()
            return true
          end,
          close = function()
            return nil, "close failed"
          end,
        }
      end
      local ok, err = sink:append "test"
      assert.is_false(ok)
      assert.are.equal("close failed", err)
      io.open = real_open
      cleanup(tmp_file "close_fail.log")
    end)
  end)

  describe("config_dir relocation", function()
    it("relocates path inside config_dir", function()
      local saved_dir = wezterm_mock.config_dir
      wezterm_mock.config_dir = tmpdir .. package.config:sub(1, 1) .. "fake_config"
      package.loaded["warp.log.sinks.file"] = nil
      local fsm = require "warp.log.sinks.file"
      local inside_path = wezterm_mock.config_dir .. package.config:sub(1, 1) .. "my.log"
      local sink = fsm { path = inside_path }
      -- The resolved path must no longer be inside config_dir.
      local norm_cfg = wezterm_mock.config_dir:gsub("\\", "/"):lower()
      if norm_cfg:sub(-1) ~= "/" then
        norm_cfg = norm_cfg .. "/"
      end
      local norm_sink = sink.path:gsub("\\", "/"):lower()
      assert.is_false(norm_sink:sub(1, #norm_cfg) == norm_cfg)
      wezterm_mock.config_dir = saved_dir
    end)

    it("returns false from is_inside_config_dir when config_dir is nil", function()
      local saved_dir = wezterm_mock.config_dir
      wezterm_mock.config_dir = nil
      package.loaded["warp.log.sinks.file"] = nil
      local fsm = require "warp.log.sinks.file"
      local path = tmp_file "noconfig.log"
      local sink = fsm { path = path }
      -- The path stays unchanged because config_dir is nil.
      assert.are.equal(path, sink.path)
      wezterm_mock.config_dir = saved_dir
      cleanup(path)
    end)
  end)

  describe("json serialization errors in file sink", function()
    it("returns error when json module fails to load", function()
      -- Poison the json module so get_json_module returns nil
      local saved_json = package.loaded["warp.log.sinks.json"]
      local saved_preload = package.preload["warp.log.sinks.json"]
      package.loaded["warp.log.sinks.json"] = nil
      package.preload["warp.log.sinks.json"] = function()
        error "no json"
      end
      package.loaded["warp.log.sinks.file"] = nil
      local fsm = require "warp.log.sinks.file"
      local sink = fsm { path = tmp_file "json_fail.log", format = "json" }
      local ok, err = sink:serialize(make_event())
      assert.is_false(ok)
      assert.truthy(err:find "unable to load json sink")
      -- Restore
      package.preload["warp.log.sinks.json"] = saved_preload
      package.loaded["warp.log.sinks.json"] = saved_json
      cleanup(sink.path)
    end)

    it("returns error when json.encode fails", function()
      -- Use a json module that has encode throw
      package.loaded["warp.log.sinks.json"] = nil
      package.loaded["warp.log.sinks.file"] = nil
      local real_encode = wezterm_mock.serde.json_encode
      wezterm_mock.serde.json_encode = function()
        error "encode boom"
      end
      local fsm = require "warp.log.sinks.file"
      local sink = fsm { path = tmp_file "encode_fail.log", format = "json" }
      local ok, err = sink:serialize(make_event())
      assert.is_false(ok)
      assert.truthy(err:find "encode boom")
      wezterm_mock.serde.json_encode = real_encode
      cleanup(sink.path)
    end)
  end)

  describe("file sink get_json_module cache hit", function()
    it("returns cached json module on second call", function()
      package.loaded["warp.log.sinks.file"] = nil
      package.loaded["warp.log.sinks.json"] = nil
      local fsm = require "warp.log.sinks.file"
      local sink = fsm { path = tmp_file "cache_json.log", format = "json" }
      -- First serialize loads json module
      local ok1, _ = sink:serialize(make_event())
      assert.is_true(ok1)
      -- The second serialize call hits the cache.
      local ok2, _ = sink:serialize(make_event())
      assert.is_true(ok2)
      cleanup(sink.path)
    end)
  end)

  describe("write() error on append failure", function()
    it("logs error via wezterm when append fails", function()
      wezterm_mock._reset()
      package.loaded["warp.log.sinks.file"] = nil
      local fsm = require "warp.log.sinks.file"
      -- Use a path pointing into a nonexistent directory to force io.open failure
      local bad_path = tmp_file(
        "nonexistent_dir_xyz"
          .. package.config:sub(1, 1)
          .. "sub"
          .. package.config:sub(1, 1)
          .. "fail.log"
      )
      local sink = fsm { path = bad_path, format = "text" }
      sink:write(make_event())
      local found = false
      for _, call in ipairs(wezterm_mock._calls) do
        if call.fn == "log_error" and tostring(call.args[1]):find "Failed to append" then
          found = true
        end
      end
      assert.is_true(found)
    end)
  end)
end)

-- ═══════════════════════════════════════════════════════════
-- SINKS INIT (lazy-loader / fallbacks)
-- ═══════════════════════════════════════════════════════════
describe("warp.log.sinks (init)", function()
  before_each(function()
    wezterm_mock._reset()
    -- Clear cached sinks so lazy-loading re-triggers
    package.loaded["warp.log.sinks"] = nil
    package.loaded["warp.log.sinks.wz"] = nil
    package.loaded["warp.log.sinks.json"] = nil
    package.loaded["warp.log.sinks.memory"] = nil
    package.loaded["warp.log.sinks.file"] = nil
  end)

  it("lazy-loads wz sink", function()
    local sinks = require "warp.log.sinks"
    assert.is_function(sinks.wz)
  end)

  it("lazy-loads json sink", function()
    local sinks = require "warp.log.sinks"
    assert.is_table(sinks.json)
    assert.is_function(sinks.json.encode)
  end)

  it("lazy-loads memory sink (callable constructor)", function()
    local sinks = require "warp.log.sinks"
    local mem = sinks.memory()
    assert.is_table(mem)
    assert.are.equal(0, mem:count())
  end)

  it("lazy-loads file sink (callable constructor)", function()
    local sinks = require "warp.log.sinks"
    local f = sinks.file()
    assert.is_table(f)
    assert.is_string(f.path)
  end)

  it("raises for an unknown sink, so a typo is not a silent no-op", function()
    local sinks = require "warp.log.sinks"
    assert.has_error(function()
      return sinks.nonexistent
    end)
  end)

  it("caches modules after first lazy-load", function()
    local sinks = require "warp.log.sinks"
    local first = sinks.json
    local second = sinks.json
    assert.are.equal(first, second)
  end)

  it("raises when a sink module fails to load", function()
    package.preload["warp.log.sinks.badmod"] = function()
      error "oops"
    end
    local sinks = require "warp.log.sinks"
    assert.has_error(function()
      return sinks.badmod
    end)
    package.preload["warp.log.sinks.badmod"] = nil
  end)
end)
