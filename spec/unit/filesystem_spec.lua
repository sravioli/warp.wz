-- ---------------------------------------------------------------------------
-- Unit tests for warp.filesystem  (busted)
-- ---------------------------------------------------------------------------

-- ── Mock infrastructure ──────────────────────────────────────────────────

local fs_mocks = require "spec.mocks.filesystem"
local load_fs = fs_mocks.load_fs
local mock_pane = fs_mocks.mock_pane
local userdata_uri = fs_mocks.userdata_uri

-- ── Tests ────────────────────────────────────────────────────────────────

describe("warp.filesystem", function()
  -- ── platform ─────────────────────────────────────────────────────────

  describe("platform", function()
    it("detects Windows", function()
      local fs = load_fs { triple = "x86_64-pc-windows-msvc" }
      local p = fs.platform()
      assert.are.equal("windows", p.os)
      assert.is_true(p.is_win)
      assert.is_false(p.is_linux)
      assert.is_false(p.is_mac)
    end)

    it("detects Linux (including ARM)", function()
      local fs = load_fs { triple = "x86_64-unknown-linux-gnu" }
      local p = fs.platform()
      assert.are.equal("linux", p.os)
      assert.is_false(p.is_win)
      assert.is_true(p.is_linux)
      assert.is_false(p.is_mac)

      local fs2 = load_fs { triple = "aarch64-unknown-linux-musl" }
      local p2 = fs2.platform()
      assert.are.equal("linux", p2.os)
      assert.is_true(p2.is_linux)
    end)

    it("detects macOS", function()
      local fs = load_fs { triple = "aarch64-apple-darwin" }
      local p = fs.platform()
      assert.are.equal("mac", p.os)
      assert.is_false(p.is_win)
      assert.is_false(p.is_linux)
      assert.is_true(p.is_mac)
    end)

    it("returns unknown for unrecognised triple", function()
      local fs = load_fs { triple = "riscv64-unknown-freebsd" }
      local p = fs.platform()
      assert.are.equal("unknown", p.os)
      assert.is_false(p.is_win)
      assert.is_false(p.is_linux)
      assert.is_false(p.is_mac)
    end)

    it("detects Windows ARM", function()
      local fs = load_fs { triple = "aarch64-pc-windows-msvc" }
      local p = fs.platform()
      assert.are.equal("windows", p.os)
      assert.is_true(p.is_win)
    end)
  end)

  -- ── is_win (load-time value) ─────────────────────────────────────────

  describe("is_win", function()
    it("is true on Windows triple", function()
      local fs = load_fs { triple = "x86_64-pc-windows-msvc" }
      assert.is_true(fs.is_win)
    end)

    it("is false on Linux triple", function()
      local fs = load_fs { triple = "x86_64-unknown-linux-gnu" }
      assert.is_false(fs.is_win)
    end)
  end)

  -- ── target_triple ────────────────────────────────────────────────────

  describe("target_triple", function()
    it("reflects the wezterm triple", function()
      local fs = load_fs { triple = "aarch64-apple-darwin" }
      assert.are.equal("aarch64-apple-darwin", fs.target_triple)
    end)
  end)

  -- ── home ─────────────────────────────────────────────────────────────

  describe("home", function()
    it("uses USERPROFILE when set (Windows-style), normalizing backslashes", function()
      local fs = load_fs {
        triple = "x86_64-pc-windows-msvc",
        env = { USERPROFILE = "C:\\Users\\Test" },
      }
      assert.are.equal("C:/Users/Test", fs.home)
    end)

    it("uses HOME when USERPROFILE is absent", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/testuser" },
      }
      assert.are.equal("/home/testuser", fs.home)
    end)

    it("prefers USERPROFILE over HOME", function()
      local fs = load_fs {
        triple = "x86_64-pc-windows-msvc",
        env = { USERPROFILE = "C:\\Users\\Win", HOME = "/home/unix" },
      }
      assert.are.equal("C:/Users/Win", fs.home)
    end)

    it("falls back to wezterm home", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        home = "/wt/fallback",
        env = {},
      }
      assert.are.equal("/wt/fallback", fs.home)
    end)

    it("falls back to empty string when nothing is set", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        home = "",
        env = {},
      }
      assert.are.equal("", fs.home)
    end)
  end)

  -- ── basename ─────────────────────────────────────────────────────────

  describe("basename", function()
    local fs
    before_each(function()
      fs = load_fs { triple = "x86_64-unknown-linux-gnu" }
    end)

    it("returns last component of unix path", function()
      assert.are.equal("file.txt", fs.basename "/home/user/file.txt")
    end)

    it("returns last component of windows path", function()
      assert.are.equal("file.txt", fs.basename "C:\\Users\\test\\file.txt")
    end)

    it("strips trailing slashes", function()
      assert.are.equal("dir", fs.basename "/home/user/dir/")
      assert.are.equal("dir", fs.basename "C:\\Users\\dir\\")
      assert.are.equal("dir", fs.basename "/path/to/dir///")
    end)

    it("handles root path and only-slashes", function()
      assert.are.equal("/", fs.basename "/")
      assert.are.equal("/", fs.basename "///")
    end)

    it("returns filename when no directory part", function()
      assert.are.equal("file.txt", fs.basename "file.txt")
      assert.are.equal("a", fs.basename "a")
    end)

    it("handles dotfiles and filenames with multiple dots", function()
      assert.are.equal(".bashrc", fs.basename "/home/user/.bashrc")
      assert.are.equal("file.tar.gz", fs.basename "/path/to/file.tar.gz")
    end)

    it("handles path with spaces", function()
      assert.are.equal("my file.txt", fs.basename "/path/to/my file.txt")
    end)

    it("handles mixed separators", function()
      assert.are.equal("file", fs.basename "C:\\path/to\\file")
    end)

    it("handles empty string", function()
      assert.are.equal("", fs.basename "")
    end)

    it("handles double slash (UNC-like)", function()
      assert.are.equal("file", fs.basename "//server/share/file")
    end)
  end)

  -- ── find_git_dir ─────────────────────────────────────────────────────

  describe("find_git_dir", function()
    it("finds git root when .git/HEAD exists", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path, mode)
          if path == "/home/user/projects/repo/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      local root = fs.find_git_dir "/home/user/projects/repo/src/deep"
      assert.are.equal("~/projects/repo", root)
    end)

    it("returns nil when no git root found", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function()
          return nil
        end,
      }
      assert.is_nil(fs.find_git_dir "/home/user/no-git-here")
    end)

    it("expands tilde to home", function()
      local git_paths = {}
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path:find "%.git/HEAD$" then
            git_paths[#git_paths + 1] = path
          end
          if path == "/home/user/repo/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      fs.find_git_dir "~/repo"
      assert.are.equal("/home/user/repo/.git/HEAD", git_paths[1])
    end)

    it("finds git root at directory itself", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path == "/home/user/myrepo/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      assert.are.equal("~/myrepo", fs.find_git_dir "~/myrepo")
    end)

    it("finds worktree and submodule roots with a .git file", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path == "/home/user/repo/wt/.git" then
            return {
              read = function()
                return "gitdir: /home/user/repo/.git/worktrees/wt"
              end,
            }
          end
          if path == "/home/user/repo/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      assert.are.equal("~/repo/wt", fs.find_git_dir "~/repo/wt/src")
    end)

    it("stops at root /", function()
      local count = 0
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path:find "%.git/HEAD$" then
            count = count + 1
          end
          return nil
        end,
      }
      fs.find_git_dir "/a/b"
      assert.is_true(count <= 4)
    end)

    it("handles deeply nested directory", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path == "/home/user/a/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      assert.are.equal("~/a", fs.find_git_dir "/home/user/a/b/c/d/e")
    end)

    it("handles empty string directory", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function()
          return nil
        end,
      }
      assert.is_nil(fs.find_git_dir "")
    end)
  end)

  -- ── get_hostname ─────────────────────────────────────────────────────

  describe("get_hostname", function()
    local fs
    before_each(function()
      fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        hostname = "fallback-host",
      }
    end)

    it("extracts host from userdata URI", function()
      local pane = mock_pane(userdata_uri("/home/user", "mybox"))
      assert.are.equal("Mybox", fs.get_hostname(pane))
    end)

    it("falls back to wezterm.hostname() for userdata with no host", function()
      local pane = mock_pane(userdata_uri("/home/user", nil))
      assert.are.equal("Fallback-host", fs.get_hostname(pane))
    end)

    it("extracts host from string URI", function()
      local pane = mock_pane "file://myhost/home/user"
      assert.are.equal("Myhost", fs.get_hostname(pane))
    end)

    it("falls back to wezterm.hostname() for empty host in string URI", function()
      local pane = mock_pane "file:///home/user"
      assert.are.equal("Fallback-host", fs.get_hostname(pane))
    end)

    it("strips domain suffix", function()
      local pane = mock_pane "file://myhost.example.com/home/user"
      assert.are.equal("Myhost", fs.get_hostname(pane))
    end)

    it("title-cases the first character", function()
      local pane = mock_pane(userdata_uri("/home/user", "lowercase"))
      assert.are.equal("Lowercase", fs.get_hostname(pane))
    end)

    it("falls back to wezterm.hostname() when pane has no URI", function()
      local pane = mock_pane(nil)
      assert.are.equal("Fallback-host", fs.get_hostname(pane))
    end)

    it("keeps an IPv4 host whole", function()
      local pane = mock_pane "file://192.168.1.5/home/user"
      assert.are.equal("192.168.1.5", fs.get_hostname(pane))
    end)

    it("handles hostname with hyphens", function()
      local fs2 = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        hostname = "my-host",
      }
      local pane = mock_pane "file://my-host.domain.com/home"
      assert.are.equal("My-host", fs2.get_hostname(pane))
    end)

    it("preserves already-capitalized hostname", function()
      local fs2 = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        hostname = "HOST",
      }
      local pane = mock_pane(userdata_uri("/home", "HOST"))
      assert.are.equal("HOST", fs2.get_hostname(pane))
    end)

    it("keeps a numeric (IPv4) userdata host whole", function()
      local fs2 = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        hostname = "192.168.1.1",
      }
      local pane = mock_pane(userdata_uri("/home", "192.168.1.1"))
      assert.are.equal("192.168.1.1", fs2.get_hostname(pane))
    end)

    it("falls back when string URI has no slash after host", function()
      local pane = mock_pane "file://noslash"
      assert.are.equal("Fallback-host", fs.get_hostname(pane))
    end)
  end)

  -- ── get_cwd ──────────────────────────────────────────────────────────

  describe("get_cwd", function()
    it("extracts file_path from userdata URI on Linux", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane(userdata_uri "/home/user/projects")
      assert.are.equal("~/projects", fs.get_cwd(pane, false))
    end)

    it("extracts cwd from string URI on Linux", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane "file://host/home/user/code"
      assert.are.equal("~/code", fs.get_cwd(pane, false))
    end)

    it("decodes percent-encoded characters in string URI", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane "file://host/home/user/my%20dir"
      assert.are.equal("~/my dir", fs.get_cwd(pane, false))
    end)

    it("decodes special percent-encoded characters", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane "file://host/home/user/dir%23with%25hash"
      assert.are.equal("~/dir#with%hash", fs.get_cwd(pane, false))
    end)

    it("extracts cwd from string URI on Windows", function()
      local fs = load_fs {
        triple = "x86_64-pc-windows-msvc",
        env = { USERPROFILE = "C:\\Users\\Test" },
      }
      local pane = mock_pane "file://host/C:/Users/Test/Documents"
      assert.are.equal("~/Documents", fs.get_cwd(pane, false))
    end)

    it("extracts cwd from userdata URI on Windows", function()
      local fs = load_fs {
        triple = "x86_64-pc-windows-msvc",
        env = { USERPROFILE = "C:\\Users\\Test" },
      }
      local pane = mock_pane(userdata_uri "/C:/Users/Test/Documents")
      assert.are.equal("~/Documents", fs.get_cwd(pane, false))
    end)

    it("returns empty string when pane has no URI", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane(nil)
      assert.are.equal("", fs.get_cwd(pane, false))
    end)

    it("returns path as-is when not under home", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane(userdata_uri "/var/log")
      assert.are.equal("/var/log", fs.get_cwd(pane, false))
    end)

    it("replaces home with ~ when cwd exactly matches home", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane(userdata_uri "/home/user")
      assert.are.equal("~", fs.get_cwd(pane, false))
    end)

    it("collapses home only as a leading path prefix", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      assert.are.equal(
        "/var/home/user/data",
        fs.get_cwd(mock_pane(userdata_uri "/var/home/user/data"), false)
      )
      assert.are.equal(
        "/home/username/x",
        fs.get_cwd(mock_pane(userdata_uri "/home/username/x"), false)
      )
    end)

    it("collapses a home containing pattern characters", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/jean-luc" },
      }
      assert.are.equal("~/code", fs.get_cwd(mock_pane(userdata_uri "/home/jean-luc/code"), false))
    end)

    it("handles string URI with empty path after host", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
      }
      local pane = mock_pane "file://host/"
      assert.are.equal("/", fs.get_cwd(pane, false))
    end)

    it("delegates to find_git_dir when search_git_root_instead is true", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path == "/home/user/repo/.git/HEAD" then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      local pane = mock_pane(userdata_uri "/home/user/repo/src/deep")
      assert.are.equal("~/repo", fs.get_cwd(pane, true))
    end)

    it("keeps cwd when find_git_dir returns nil", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function()
          return nil
        end,
      }
      local pane = mock_pane(userdata_uri "/home/user/no-git")
      assert.are.equal("~/no-git", fs.get_cwd(pane, true))
    end)
  end)

  -- ── get_cwd_hostname (deprecated combo) ──────────────────────────────

  describe("get_cwd_hostname", function()
    it("returns both cwd and hostname", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        hostname = "mybox",
      }
      local pane = mock_pane(userdata_uri("/home/user/projects", "mybox"))
      local cwd, hostname = fs.get_cwd_hostname(pane, false)
      assert.are.equal("~/projects", cwd)
      assert.are.equal("Mybox", hostname)
    end)
  end)

  -- ── is_dir ───────────────────────────────────────────────────────────

  describe("is_dir", function()
    it("returns true for a known directory", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path)
          if path == "/some/dir/." then
            return {}
          end
          return nil
        end,
        io_close = function() end,
      }
      assert.is_true(fs.is_dir "/some/dir")
    end)

    it("returns false for non-existent path", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function()
          return nil
        end,
      }
      assert.is_false(fs.is_dir "/no/such/thing")
    end)
  end)

  -- ── read_file ────────────────────────────────────────────────────────

  describe("read_file", function()
    it("reads file contents", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function(path, mode)
          if path == "/some/file.txt" and mode == "r" then
            return {
              read = function(_, fmt)
                return "hello contents"
              end,
            }
          end
          return nil
        end,
        io_close = function() end,
      }
      assert.are.equal("hello contents", fs.read_file "/some/file.txt")
    end)

    it("returns nil when file cannot be opened", function()
      local fs = load_fs {
        triple = "x86_64-unknown-linux-gnu",
        env = { HOME = "/home/user" },
        io_open = function()
          return nil
        end,
      }
      assert.is_nil(fs.read_file "/no/such/file")
    end)
  end)
  -- ── write_file ───────────────────────────────────────────────────────

  describe("write_file", function()
    local fs, dir
    before_each(function()
      fs = load_fs { triple = "x86_64-unknown-linux-gnu", env = { HOME = "/home/user" } }
      dir = os.tmpname()
      os.remove(dir)
      assert(os.execute(("mkdir -p %q"):format(dir)))
    end)
    after_each(function()
      os.execute(("rm -rf %q"):format(dir))
    end)

    local function read(p)
      local f = assert(io.open(p, "rb"))
      local s = f:read "a"
      f:close()
      return s
    end

    local function leftovers()
      local p = io.popen(("ls -A %q"):format(dir))
      local names = p:read "a"
      p:close()
      return names
    end

    it("creates a new file", function()
      assert.is_true(fs.write_file(dir .. "/a.json", "one"))
      assert.are.equal("one", read(dir .. "/a.json"))
      assert.are.equal("a.json\n", leftovers())
    end)

    it("replaces an existing file and leaves no temporary files", function()
      fs.write_file(dir .. "/a.json", "one")
      assert.is_true(fs.write_file(dir .. "/a.json", "two\r\n"))
      assert.are.equal("two\r\n", read(dir .. "/a.json"))
      assert.are.equal("a.json\n", leftovers())
    end)

    it("fails without raising when the directory is missing", function()
      local ok, err = fs.write_file(dir .. "/missing/a.json", "x")
      assert.is_false(ok)
      assert.matches("unable to write", err)
    end)

    it("keeps the old file when the replacing rename fails (Windows path)", function()
      fs.write_file(dir .. "/a.json", "old")
      local real_rename = os.rename
      local calls = 0
      -- Like Windows: renaming onto an existing file fails; moving aside works.
      os.rename = function(from, to)
        calls = calls + 1
        if to == dir .. "/a.json" and from:find "%.tmp$" then
          return nil, "denied"
        end
        return real_rename(from, to)
      end
      local ok, err = fs.write_file(dir .. "/a.json", "new")
      os.rename = real_rename
      assert.is_false(ok)
      assert.matches("unable to replace", err)
      assert.are.equal("old", read(dir .. "/a.json"))
      assert.are.equal("a.json\n", leftovers())
      assert.is_true(calls >= 3)
    end)

    it("moves the old file aside when rename cannot overwrite", function()
      fs.write_file(dir .. "/a.json", "old")
      local real_rename = os.rename
      local first = true
      os.rename = function(from, to)
        if first and to == dir .. "/a.json" then
          first = false
          return nil, "exists"
        end
        return real_rename(from, to)
      end
      local ok = fs.write_file(dir .. "/a.json", "new")
      os.rename = real_rename
      assert.is_true(ok)
      assert.are.equal("new", read(dir .. "/a.json"))
      assert.are.equal("a.json\n", leftovers())
    end)

    it("replaces in one step with move /y on Windows, never moving aside", function()
      local win = load_fs { triple = "x86_64-pc-windows-msvc", env = { USERPROFILE = "C:/u" } }
      package.loaded["warp.process"] = nil
      win.write_file(dir .. "/a.json", "old")
      local real_rename = os.rename
      local argvs, asides = {}, 0
      -- Like Windows: renaming onto an existing file fails.
      os.rename = function(from, to)
        if to:find "%.old$" then
          asides = asides + 1
        end
        local f = io.open(to, "rb")
        if f then
          f:close()
          return nil, "exists"
        end
        return real_rename(from, to)
      end
      package.loaded["wezterm"].run_child_process = function(argv)
        argvs[#argvs + 1] = argv
        local from, to = argv[#argv - 1]:gsub("\\", "/"), argv[#argv]:gsub("\\", "/")
        os.remove(to)
        assert(real_rename(from, to))
        return true, "", ""
      end
      local ok = win.write_file(dir .. "/a.json", "new")
      os.rename = real_rename
      package.loaded["warp.process"] = nil
      assert.is_true(ok)
      assert.are.equal("new", read(dir .. "/a.json"))
      assert.are.equal("a.json\n", leftovers())
      assert.are.equal(0, asides)
      assert.are.same(
        { "/d", "/c", "move", "/y" },
        { argvs[1][2], argvs[1][3], argvs[1][4], argvs[1][5] }
      )
    end)

    it("rejects bad arguments", function()
      assert.is_false((fs.write_file("", "x")))
      assert.is_false((fs.write_file(dir .. "/a", nil)))
    end)
  end)

  -- ── state_dir / data_dir ─────────────────────────────────────────────

  describe("state_dir and data_dir", function()
    local linux, win = "x86_64-unknown-linux-gnu", "x86_64-pc-windows-msvc"

    ---Both directories, with `env` visible while they are computed.
    local function dirs(triple, env, home)
      local fs = load_fs { triple = triple, env = env, home = home }
      local real = os.getenv
      os.getenv = function(key)
        return env[key]
      end
      local state, data = fs.state_dir(), fs.data_dir()
      os.getenv = real
      return state, data
    end

    it("use XDG variables outside Windows", function()
      local state, data = dirs(linux, { HOME = "/h", XDG_STATE_HOME = "/s/", XDG_DATA_HOME = "/d" })
      assert.are.equal("/s/wezterm", state)
      assert.are.equal("/d/wezterm", data)
    end)

    it("fall back to ~/.local outside Windows, macOS included", function()
      for _, triple in ipairs { linux, "aarch64-apple-darwin" } do
        local state, data = dirs(triple, { HOME = "/h", XDG_STATE_HOME = "" })
        assert.are.equal("/h/.local/state/wezterm", state)
        assert.are.equal("/h/.local/share/wezterm", data)
      end
    end)

    it("use LOCALAPPDATA, then APPDATA, then the profile on Windows", function()
      local state, data = dirs(win, {
        USERPROFILE = "C:\\U",
        LOCALAPPDATA = "C:\\U\\AppData\\Local",
        XDG_DATA_HOME = "/x",
      })
      assert.are.equal("C:/U/AppData/Local/wezterm", state)
      assert.are.equal("C:/U/AppData/Local/wezterm", data)
      assert.are.equal("C:/R/wezterm", (dirs(win, { USERPROFILE = "C:\\U", APPDATA = "C:\\R" })))
      assert.are.equal("C:/U/AppData/Local/wezterm", (dirs(win, { USERPROFILE = "C:\\U" })))
    end)

    it("return nil when no home is known, never the config directory", function()
      local state, data = dirs(linux, {}, "")
      assert.is_nil(state)
      assert.is_nil(data)
    end)
  end)
end)
