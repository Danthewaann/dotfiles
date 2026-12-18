local module = {}

-- From: https://github.com/nvim-telescope/telescope.nvim/issues/1923#issuecomment-1122642431
module.get_visual_selection = function()
  vim.cmd('noau normal! "vy"')
  local text = vim.fn.getreg("v")
  vim.fn.setreg("v", {})

  text = string.gsub(text, "\n", "")
  if #text > 0 then
    return text
  else
    return ""
  end
end

-- From: https://github.com/neovim/nvim-lspconfig/issues/500#issuecomment-851247107
module.get_venv_executable_path = function(exe, workspace)
  workspace = workspace or "."

  -- Check if the executable exists in the .venv/bin directory
  -- (as this is much quicker than running the poetry command)
  local venv_exe = table.concat({ workspace, ".venv", "bin", exe }, "/")
  if module.file_exists(venv_exe) then
    return venv_exe
  end

  -- Use activated virtualenv.
  if vim.env.VIRTUAL_ENV then
    return table.concat({ vim.env.VIRTUAL_ENV, "bin", exe }, "/")
  end

  -- Fallback to the provided exe
  return exe
end

module.file_exists = function(filename)
  return vim.uv.fs_stat(filename)
end

module.print = function(msg, opts)
  opts = opts or { title = "INFO" }
  vim.notify(msg, vim.log.levels.INFO, opts)
end

module.print_warn = function(msg, opts)
  opts = opts or { title = "WARN" }
  vim.notify(msg, vim.log.levels.WARN, opts)
end

module.print_err = function(err, opts)
  opts = opts or { title = "ERROR" }
  vim.notify(err, vim.log.levels.ERROR, opts)
end

module.get_terminal_buffer = function()
  local terminal_buf = nil

  -- Iterate through all buffers
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    -- Check if the buffer is a terminal and has the variable `_test_vim_neovim_sticky`
    if vim.bo[buf].buftype == "terminal" and vim.b[buf]._test_vim_neovim_sticky ~= nil then
      terminal_buf = buf
      break
    end
  end

  return terminal_buf
end

module.handle_system_err = function(title, cmd, obj)
  local stdout = vim.fn.trim(obj.stdout)
  local stderr = vim.fn.trim(obj.stderr)
  local msg = title .. " failed\n\nCOMMAND:\n" .. table.concat(cmd, " ")
  if stdout ~= "" then
    msg = msg .. "\n\nSTDOUT:\n" .. stdout
  end
  if stderr ~= "" then
    msg = msg .. "\n\nSTDERR:\n" .. stderr
  end

  module.print_err(msg)
end


module.generate_mypy_options = function()
  local options = { "--no-warn-unused-configs" }
  if module.file_exists("mypy.toml") then
    table.insert(options, "--config-file=mypy.toml")
  end
  return options
end

module.generate_pytest_options = function(mode, include_json_report)
  mode = mode or "vim-test"
  include_json_report = include_json_report == nil or include_json_report == true
  local options = {}
  -- If pytest-xdist is installed in the current python project, use it when running the suite strategy,
  -- and disable it when running the nearest or file test strategies
  local xdist_installed = vim.system({ "grep", "pytest-xdist", "pyproject.toml" }, { text = true }):wait()
  local json_report_installed = vim.system({ "grep", "pytest-json-report", "pyproject.toml" }, { text = true }):wait()
  local benchmark_installed = vim.system({ "grep", "pytest-benchmark", "pyproject.toml" }, { text = true }):wait()
  if mode == "vim-test" then
    options = {
      nearest = "-vv",
      class = "-vv --force-short-summary",
      file = "-vv --force-short-summary",
      suite = "--force-short-summary",
    }
    if xdist_installed.code == 0 then
      options.nearest = options.nearest .. " -n 0"
      options.class = options.class .. " -n 0"
      options.file = options.file .. " -n 0"
    end
    if include_json_report and json_report_installed.code == 0 then
      local json_report_args = " --json-report --json-report-file=.pytest_results.json"
      options.nearest = options.nearest .. json_report_args
      options.file = options.file .. json_report_args
      options.suite = options.suite .. json_report_args
    end
    if benchmark_installed.code == 0 then
      local benchmark_args = " --benchmark-disable"
      options.nearest = options.nearest .. benchmark_args
      options.file = options.file .. benchmark_args
      options.suite = options.suite .. benchmark_args
    end
  elseif mode == "dap" then
    if xdist_installed.code == 0 then
      options = {
        config = function(conf)
          table.insert(conf.args, "-n")
          table.insert(conf.args, "0")
          return conf
        end
      }
    else
      options = { nearest = "-vv" }
    end
  end

  return options
end

-- Whether the current line spans more than one screen row
module.is_line_wrapped = function()
  if not vim.wo.wrap then
    return false
  end

  local win = vim.api.nvim_get_current_win()
  local text_width = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff

  return vim.fn.virtcol("$") - 1 > text_width
end

module.cabbrev = function(lhs, rhs)
  vim.cmd(string.format("cnoreabbrev <expr> %s getcmdtype() == ':' ? '%s' : '%s'", lhs, rhs, lhs))
end

module.load_pytest_results = function(results_file)
  results_file = results_file or ".pytest_results.json"

  local f = io.open(results_file, "r")
  if not f then
    module.print_err(("Could not open: %s"):format(results_file))
    return
  end

  local content = f:read("*a")
  f:close()

  return vim.fn.json_decode(content)
end

function module.load_pytest_failures(results_file)
  results_file = results_file or ".pytest_results.json"

  local ok, data = pcall(module.load_pytest_results, results_file)
  if not ok or type(data) ~= "table" then
    module.print_err(("Failed to parse JSON from: %s"):format(results_file))
    return
  end

  local qf_items = {}
  local tests = data.tests or {}
  local collectors = data.collectors or {}
  local failed_collectors = {}

  for _, collector in ipairs(collectors) do
    if collector.outcome == "failed" then
      failed_collectors[collector.nodeid] = collector
    end
  end
  for _, collector in pairs(failed_collectors) do
    local filename = collector.nodeid
    local lnum = 1
    local text = collector.longrepr
    local item_module = ""

    table.insert(qf_items, {
      filename = filename,
      lnum = lnum,
      col = 1,
      text = text,
      type = "E",
      valid = 1,
      module = item_module,
    })
  end

  for _, test in ipairs(tests) do
    if test.outcome == "error" then
      if test.setup and test.setup.outcome == "failed" then
        local crash = test.setup.crash
        local longrepr = test.setup.longrepr
        local filename = test.nodeid:match("^[^::]*")
        local lnum = (test.lineno + 1) or 1
        local text = (crash.message or "") .. ("\n\n" .. (longrepr or ""))
        local item_module = test.nodeid or ""
        table.insert(qf_items, {
          filename = filename,
          lnum = lnum,
          col = 1,
          text = text,
          type = "E",
          valid = 1,
          module = item_module,
        })
      end

      if test.teardown and test.teardown.outcome == "failed" then
        local crash = test.teardown.crash
        local filename = test.nodeid:match("^[^::]*")
        local lnum = (test.lineno + 1) or 1
        local text = crash.message or "Failed"
        local item_module = test.nodeid or ""
        table.insert(qf_items, {
          filename = filename,
          lnum = lnum,
          col = 1,
          text = text,
          type = "E",
          valid = 1,
          module = item_module,
        })
      end
    else
      if test.outcome == "failed" then
        local filename = ""
        local lnum = 1
        local text = test.nodeid
        local item_module = ""

        if test.call and test.call.crash then
          local crash = test.call.crash
          filename = test.nodeid:match("^[^::]*")
          lnum = (test.lineno + 1) or 1
          text = crash.message or "Failed"
          item_module = test.nodeid or ""
        end

        table.insert(qf_items, {
          filename = filename,
          lnum = lnum,
          col = 1,
          text = text,
          type = "E",
          valid = 1,
          module = item_module,
        })
      end
    end
  end

  if #qf_items == 0 then
    module.print("No test failures found")
    return
  end

  vim.fn.setqflist({}, "r", {
    title = ("Pytest Failures [%s]"):format(results_file),
    items = qf_items,
  })

  module.print(("%d pytest error(s) loaded into quickfix"):format(#qf_items))
end

---@class jump_to_file_opts
---@field file? string|nil file to open if provided
---@field tab? boolean open file in new tab

---@param opts jump_to_file_opts?
module.jump_to_file = function(opts)
  opts = opts or {}

  local selection = opts.file
  if selection == nil then
    -- Get the current sequence of non-blank characters
    if vim.fn.mode() == "n" then
      vim.cmd(":normal viW")
    end

    selection = module.get_visual_selection()
  end

  local filetype = vim.bo.filetype
  if vim.tbl_contains({ "git", "diff" }, filetype) then
    -- Allow jumping to files in git diffs
    local patterns = { "a/", "b/", "c/", "w/" }
    for _, pattern in ipairs(patterns) do
      local index = string.find(selection, pattern)
      if index == 1 then
        selection = string.sub(selection, 3)
      end
    end
  elseif string.find(selection, "::") then
    -- Handle pytest test nodes
    local cmd = { "pytest-qf", selection }
    local obj = vim.system(cmd):wait()
    if obj.code ~= 0 then
      module.handle_system_err("pytest-qf", cmd, obj)
      return
    end

    selection = vim.fn.trim(obj.stdout)
  elseif opts.file == nil then
    -- If a file wasn't manually provided and this is a normal path
    -- then just use normal `gf` functionality.
    if opts.tab then
      vim.cmd(":wincmd normal! gF")
    else
      vim.cmd(":normal! gF")
    end
    return
  end

  -- Separate the path from the line number
  -- e.g. some/path/to/file:42:
  --      ^ path            ^ line number
  local parts = {}
  for str in string.gmatch(selection, "([^:]*)") do
    if str ~= "" then
      parts[#parts + 1] = str
    end
  end

  local file = parts[1]
  local lnum = tonumber(parts[2] or 1)
  if opts.tab then
    vim.cmd((":tabnew +%d %s"):format(lnum, file))
  else
    vim.cmd(":wincmd k")
    vim.cmd((":e +%d %s"):format(lnum, file))
  end
end

---@param cmd table
module.stream_command = function(cmd)
  -- Chunks from stdout/stderr can contain partial or multiple lines, so buffer them
  -- and only print once a complete line has been received.
  local buffer = ""
  local function on_output(_, data)
    if not data then
      -- EOF: flush any trailing line without a newline
      if buffer ~= "" then print(buffer) end
      buffer = ""
      return
    end
    buffer = buffer .. data
    while true do
      local newline = buffer:find("\n", 1, true)
      if not newline then break end
      print(buffer:sub(1, newline - 1))
      buffer = buffer:sub(newline + 1)
    end
  end

  vim.system(cmd, { stdout = on_output, stderr = on_output, text = true })
end

---@param input string
module.copy_to_clipboard = function(input)
  local cb_opts = vim.opt.clipboard:get()
  if vim.tbl_contains(cb_opts, "unnamed") then vim.fn.setreg("*", input) end
  if vim.tbl_contains(cb_opts, "unnamedplus") then
    vim.fn.setreg("+", input)
  end
  vim.fn.setreg("", input)
end

---@param cmd string
---@param action string|fun(args: vim.api.keyset.create_user_command.command_args)
---@param opts vim.api.keyset.user_command?
---@param abbrev string | false | nil
module.create_command = function(cmd, action, opts, abbrev)
  opts = opts or {}
  if opts.desc == nil then
    module.print_warn("Command '%s' has no description")
  else
    -- Add `CUSTOM:` here so I can filter for my custom commands in snacks
    opts.desc = "CUSTOM: " .. opts.desc
  end
  vim.api.nvim_create_user_command(cmd, action, opts)
  if abbrev == false then
    return
  end
  abbrev = abbrev or cmd:lower()
  module.cabbrev(abbrev, cmd)
end

return module
