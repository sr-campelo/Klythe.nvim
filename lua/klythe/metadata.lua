-- Neovim Plugin to add metadata in files and folders.

local M = {}

M.HEADER = "// km-metadata"
M.FOLDER_FILE = ".km-metadata.json"

M.messages = {
  no_path = "No metadata folder.",
  empty_key = "No metadata key.",
  inserted = "Metadata %s save in %s.",
  eliminated = "Metadata %s eliminated of %s.",
  no_metadata = "No metadata %s in %s.",
  write_error = "Couldn't save the metadata.",
  open_panel = "Metadata panel open.",
  empty_value = "No metadata value.",
  no_fzf = "fzf-lua needed to search metadata.",
  no_results = "No folders or files with %s = %s.",
  search_canceled = "Metadata search canceled.",
}

local panel = {
  win = nil,
  buf = nil,
  path = nil,
  type = nil,
}

local function message(text, level)
  vim.notify(text, level or vim.log.levels.INFO)
end

local function normalize(path)
  if not path or path == "" then
    return nil
  end
  return vim.fn.fnamemodify(path, ":p"):gsub("/+$", "")
end

function M.root()
  local configured = vim.g.km_library
  if type(configured) == "string" and configured ~= "" and vim.fn.isdirectory(configured) == 1 then
    return normalize(configured)
  end
  return normalize(vim.fn.getcwd())
end

local function in_root(path, root)
  path = normalize(path)
  root = normalize(root)
  if not path or not root then
    return false
  end
  return path == root or path:sub(1, #root + 1) == root .. "/"
end

local function read_file(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()
  return content
end

local function write_file(path, content)
  local file = io.open(path, "w")
  if not file then
    return false
  end
  file:write(content)
  file:close()
  return true
end

local function empty_map(value)
  local meta = {}
  if type(value) ~= "table" then
    return meta
  end
  for key, data in pairs(value) do
    if type(key) == "string" and key ~= "" and data ~= nil then
      meta[key] = tostring(data)
    end
  end
  return meta
end

local function ordered_keys(meta)
  local keys = {}
  for key, _ in pairs(meta or {}) do
    table.insert(keys, key)
  end
  table.sort(keys)
  return keys
end

function M.its_note(path)
  return type(path) == "string" and path:sub(-4) == ".typ"
end

function M.its_folder(path)
  return type(path) == "string" and vim.fn.isdirectory(path) == 1
end

function M.file_metadata(path)
  path = normalize(path)
  if not path then
    return nil
  end
  if M.its_folder(path) then
    return path .. "/" .. M.FOLDER_FILE
  end
  if M.its_note(path) then
    return path
  end
  return path .. ".km.json"
end

local function break_lines(text)
  text = tostring(text or ""):gsub("\r\n", "\n")
  local lines = {}
  if text == "" then
    return lines
  end
  for line in (text .. "\n"):gmatch("(.-)\n") do
    table.insert(lines, line)
  end
  if text:sub(-1) == "\n" and lines[#lines] == "" then
    table.remove(lines)
  end
  return lines
end

function M.read_note(text)
  text = tostring(text or "")
  local lines = break_lines(text)
  local meta = {}
  if lines[1] ~= M.HEADER then
    return meta, text
  end
  local i = 2
  while i <= #lines do
    local line = lines[i]
    if line == "" then
      i = i + 1
      break
    end
    local key, value = line:match("^//%s*([^:]+):%s*(.*)$")
    if not key then
      break
    end
    meta[vim.trim(key)] = value
    i = i + 1
  end
  if i > #lines then
    return meta, ""
  end
  local body = table.concat(lines, "\n", i)
  if text:sub(-1) == "\n" then
    body = body .. "\n"
  end
  return meta, body
end

function M.write_note(text, meta)
  local _, body = M.read_note(text or "")
  meta = empty_map(meta)
  local keys = ordered_keys(meta)
  if #keys == 0 then
    return body
  end
  local lines = { M.HEADER }
  for _, key in ipairs(keys) do
    table.insert(lines, string.format("// %s: %s", key, meta[key]))
  end
  table.insert(lines, "")
  local head = table.concat(lines, "\n") .. "\n"
  if body == "" then
    return head
  end
  if body:sub(1, 1) == "\n" then
    return head .. body:sub(2)
  end
  return head .. body
end

local function path_buffer(path)
  path = normalize(path)
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= "" and normalize(name) == path then
        return bufnr
      end
    end
  end
  return nil
end

local function note_text(path)
  local bufnr = path_buffer(path)
  if bufnr then
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local text = table.concat(lines, "\n")
    if vim.bo[bufnr].eol then
      text = text .. "\n"
    end
    return text, bufnr
  end
  return read_file(path) or "", nil
end

function M.read_own(path)
  path = normalize(path)
  if not path then
    return {}
  end
  if M.its_folder(path) then
    local raw = read_file(path .. "/" .. M.FOLDER_FILE)
    if not raw or vim.trim(raw) == "" then
      return {}
    end
    local ok, data = pcall(vim.json.decode, raw)
    if not ok then
      return {}
    end
    return empty_map(data)
  end
  if M.its_note(path) then
    local meta = M.read_note(note_text(path))
    return meta
  end
  local raw = read_file(path .. ".km.json")
  if not raw or vim.trim(raw) == "" then
    return {}
  end
  local ok, data = pcall(vim.json.decode, raw)
  if not ok then
    return {}
  end
  return empty_map(data)
end

local function json_pretty(meta)
  local keys = ordered_keys(meta)
  if #keys == 0 then
    return "{}\n"
  end
  local lines = { "{" }
  for i, key in ipairs(keys) do
    local comma = i < #keys and "," or ""
    table.insert(lines, string.format("  %s: %s%s", vim.json.encode(key), vim.json.encode(meta[key]), comma))
  end
  table.insert(lines, "}")
  return table.concat(lines, "\n") .. "\n"
end

function M.save_own(path, meta)
  path = normalize(path)
  meta = empty_map(meta)
  if not path then
    return false
  end
  if M.its_folder(path) then
    local destination = path .. "/" .. M.FOLDER_FILE
    if next(meta) == nil then
      vim.fn.delete(destination)
      return true
    end
    return write_file(destination, json_pretty(meta))
  end
  if M.its_note(path) then
    local text, bufnr = note_text(path)
    local new = M.write_note(text, meta)
    if bufnr then
      local lines = break_lines(new)
      vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
      local ok = pcall(vim.api.nvim_buf_call, bufnr, function()
        vim.cmd("silent write")
      end)
      return ok
    end
    return write_file(path, new)
  end
  local destination = path .. ".km.json"
  if next(meta) == nil then
    vim.fn.delete(destination)
    return true
  end
  return write_file(destination, json_pretty(meta))
end

function M.folder_parent(path)
  path = normalize(path)
  if not path then
    return nil
  end
  if M.its_folder(path) then
    local parent = vim.fn.fnamemodify(path, ":h")
    if parent == path then
      return nil
    end
    return parent
  end
  return vim.fn.fnamemodify(path, ":h")
end

function M.folder_chain(path)
  local root = M.root()
  local folders = {}
  local current
  if M.its_folder(path) then
    current = M.folder_parent(path)
  else
    current = M.folder_parent(path)
  end
  while current and in_root(current, root) do
    table.insert(folders, 1, current)
    if current == root then
      break
    end
    local parent = M.folder_parent(current)
    if not parent or parent == current then
      break
    end
    current = parent
  end
  return folders
end

function M.inherit(path)
  local merged = {}
  local origin = {}
  for _, folder in ipairs(M.folder_chain(path)) do
    local meta = M.read_own(folder)
    for key, value in pairs(meta) do
      merged[key] = value
      origin[key] = folder
    end
  end
  return merged, origin
end

function M.cascade(path)
  local inherit = M.inherit(path)
  local own = M.read_own(path)
  local merged = {}
  for key, value in pairs(inherit) do
    merged[key] = value
  end
  for key, value in pairs(own) do
    merged[key] = value
  end
  return merged
end

local function its_file_aux(name)
  if name == M.FOLDER_FILE then
    return true
  end
  if name:sub(-8) == ".km.json" then
    return true
  end
  return false
end

local function relative(path, root)
  path = normalize(path)
  root = normalize(root)
  if not path or not root then
    return path
  end
  if path == root then
    return "."
  end
  if path:sub(1, #root + 1) == root .. "/" then
    return path:sub(#root + 2)
  end
  return path
end

function M.relative(path)
  return relative(path, M.root())
end

local function go_through(folder, output)
  local ok, iter, dir = pcall(vim.fs.dir, folder)
  if not ok or not iter then
    return
  end
  for name, type in iter, dir do
    if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "." then
      local path = folder .. "/" .. name
      if type == "directory" then
        table.insert(output, path)
        go_through(path, output)
      elseif type == "file" or type == "link" or type == nil then
        if not its_file_aux(name) and vim.fn.fireadeadable(path) == 1 then
          table.insert(output, path)
        elseif type == nil and vim.fn.isdirectory(path) == 1 then
          table.insert(output, path)
          go_through(path, output)
        end
      end
    end
  end
end

function M.list()
  local root = M.root()
  local paths = {}
  if root then
    go_through(root, paths)
  end
  table.sort(paths)
  return paths
end

function M.origin_key(path, key)
  path = normalize(path)
  key = vim.trim(key or "")
  if not path or key == "" then
    return nil
  end
  local own = M.read_own(path)
  if own[key] ~= nil then
    return "own"
  end
  local _, origin = M.inherit(path)
  if origin[key] then
    return "inherit"
  end
  return nil
end

function M.search(key, value)
  key = vim.trim(key or "")
  if value == nil then
    value = ""
  else
    value = tostring(value)
  end
  local results = {}
  if key == "" then
    return results
  end
  for _, path in ipairs(M.list()) do
    local cascade = M.cascade(path)
    if cascade[key] ~= nil and cascade[key] == value then
      table.insert(results, {
        path = path,
        relative = M.relative(path),
        type = M.its_folder(path) and "folder" or "file",
        origin = M.origin_key(path, key) or "own",
        value = cascade[key],
      })
    end
  end
  return results
end

function M.path_current()
  if M.opened_panel() and panel.path then
    return panel.path, panel.type
  end
  local name = vim.api.nvim_buf_get_name(0)
  if name ~= "" then
    local path = normalize(name)
    if path and M.its_folder(name) then
      return path, "folder"
    end
    return path or name, "file"
  end
  local cwd = M.root()
  return cwd, "folder"
end

function M.insert(key, value, path)
  key = vim.trim(key or "")
  if key == "" then
    message(M.messages.empty_key, vim.log.levels.ERROR)
    return false
  end
  path = normalize(path or select(1, M.path_current()))
  if not path then
    message(M.messages.no_path, vim.log.levels.ERROR)
    return false
  end
  local meta = M.read_own(path)
  meta[key] = value or ""
  if not M.save_own(path, meta) then
    message(M.messages.write_error, vim.log.levels.ERROR)
    return false
  end
  message(string.format(M.messages.inserted, key, vim.fn.fnamemodify(path, ":t")), vim.log.levels.INFO)
  M.refresh_panel()
  return true
end

function M.delete(key, path)
  key = vim.trim(key or "")
  path = normalize(path or select(1, M.path_current()))
  if key == "" or not path then
    message(M.messages.empty_key, vim.log.levels.ERROR)
    return false
  end
  local meta = M.read_own(path)
  if meta[key] == nil then
    message(string.format(M.messages.no_metadata, key, vim.fn.fnamemodify(path, ":t")), vim.log.levels.WARN)
    return false
  end
  meta[key] = nil
  if not M.save_own(path, meta) then
    message(M.messages.write_error, vim.log.levels.ERROR)
    return false
  end
  message(string.format(M.messages.eliminated, key, vim.fn.fnamemodify(path, ":t")), vim.log.levels.INFO)
  M.refresh_panel()
  return true
end

local function panel_lines(path, type)
  local name = vim.fn.fnamemodify(path, ":t")
  if type == "folder" or M.its_folder(path) then
    name = name .. "/"
  end
  local own = M.read_own(path)
  local inherit, origin = M.inherit(path)
  local cascade = M.cascade(path)
  local lines = {
    "Metadata · " .. name,
    "",
    "Own",
  }
  local own_keys = ordered_keys(own)
  if #own_keys == 0 then
    table.insert(lines, "  (none)")
  else
    for _, key in ipairs(own_keys) do
      table.insert(lines, string.format("  %s: %s", key, own[key]))
    end
  end
  table.insert(lines, "")
  table.insert(lines, "Inherited")
  local inherited_keys = ordered_keys(inherit)
  if #inherited_keys == 0 then
    table.insert(lines, "  (none)")
  else
    for _, key in ipairs(inherited_keys) do
      local de = origin[key] and vim.fn.fnamemodify(origin[key], ":t") or ""
      table.insert(lines, string.format("  %s: %s    ← %s", key, inherit[key], de))
    end
  end
  table.insert(lines, "")
  table.insert(lines, "Cascade")
  local keys_cascade = ordered_keys(cascade)
  if #keys_cascade == 0 then
    table.insert(lines, "  (none)")
  else
    for _, key in ipairs(keys_cascade) do
      table.insert(lines, string.format("  %s: %s", key, cascade[key]))
    end
  end
  table.insert(lines, "")
  table.insert(lines, "Write your own.")
  table.insert(lines, ":MetadataInsert key value")
  table.insert(lines, ":MetadataFolder  ·  :MetadataFile")
  return lines
end

local function close_panel()
  if panel.win and vim.api.nvim_win_is_valid(panel.win) then
    vim.api.nvim_win_close(panel.win, true)
  end
  panel.win = nil
end

function M.opened_panel()
  return panel.win ~= nil and vim.api.nvim_win_is_valid(panel.win)
end

function M.refresh_panel()
  if not M.opened_panel() or not panel.path then
    return
  end
  local buf = panel.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local lines = panel_lines(panel.path, panel.type)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local function safe_buffer()
  if panel.buf and vim.api.nvim_buf_is_valid(panel.buf) then
    return panel.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "km-metadata"
  pcall(vim.api.nvim_buf_set_name, buf, "km-metadata")
  panel.buf = buf
  return buf
end

function M.open_panel(path, type)
  path = normalize(path or select(1, M.path_current()))
  type = type or (M.its_folder(path) and "folder" or "file")
  if not path then
    message(M.messages.no_path, vim.log.levels.ERROR)
    return false
  end
  panel.path = path
  panel.type = type
  local buf = safe_buffer()
  if not M.opened_panel() then
    vim.cmd("botright vsplit")
    panel.win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(panel.win, buf)
    vim.api.nvim_win_resize(panel.win, 42, -1)
    vim.wo[panel.win].wrap = true
    vim.wo[panel.win].number = false
    vim.wo[panel.win].relativenumber = false
    vim.wo[panel.win].signcolumn = "no"
    vim.wo[panel.win].winfixwidth = true
    vim.wo[panel.win].cursorline = true
  end
  M.refresh_panel()
  return true
end

function M.close_panel()
  close_panel()
end

function M.alternate_panel()
  if M.opened_panel() then
    M.close_panel()
    return
  end
  M.open_panel()
end

function M.show_folder()
  local path = select(1, M.path_current())
  if not path then
    message(M.messages.no_path, vim.log.levels.ERROR)
    return false
  end
  local folder = M.its_folder(path) and path or M.folder_parent(path)
  return M.open_panel(folder, "folder")
end

function M.show_file()
  local name = vim.api.nvim_buf_get_name(0)
  if panel.win and vim.api.nvim_get_current_win() == panel.win then
    name = panel.path
  end
  if name ~= "" and not M.its_folder(normalize(name)) and vim.bo.filetype ~= "km-metadata" then
    return M.open_panel(normalize(name), "file")
  end
  -- find a non-panel window
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype ~= "km-metadata" then
      local path = vim.api.nvim_buf_get_name(buf)
      if path ~= "" and not M.its_folder(normalize(path)) then
        return M.open_panel(normalize(path), "file")
      end
    end
  end
  return M.show_folder()
end

local function follow_context()
  if not M.opened_panel() then
    return
  end
  if vim.bo.filetype == "km-metadata" then
    return
  end
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" then
    return
  end
  local paths = normalize(name)
  if paths and M.its_folder(name) then
    panel.path = name
    panel.type = "folder"
  else
    panel.path = name
    panel.type = "file"
  end
  M.refresh_panel()
end

function M.setup()
  local group = vim.api.nvim_create_augroup("KmMetadata", { clear = true })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
    group = group,
    callback = function()
      follow_context()
    end,
  })

  vim.api.nvim_create_user_command("MetadataPanel", function()
    M.alternate_panel()
  end, { desc = "Open or close metadata panel" })

  vim.api.nvim_create_user_command("MetadataFolder", function()
    M.show_folder()
  end, { desc = "Show current folder metadata" })

  vim.api.nvim_create_user_command("MetadataFile", function()
    M.show_file()
  end, { desc = "Show current file metadata" })

  vim.api.nvim_create_user_command("MetadataInsert", function(args)
    local key, value = args.args:match("^(%S+)%s*(.*)$")
    M.insert(key, value)
  end, { nargs = "+", desc = "Insert metadata in currente file or folder" })

  vim.api.nvim_create_user_command("MetadataDelete", function(args)
    M.delete(args.args)
  end, { nargs = 1, desc = "Delete your own metadata" })

  vim.api.nvim_create_user_command("MetadataSearch", function(args)
    require("klythe.fzf-metadata").commando(args.args)
  end, {
    nargs = "*",
    desc = "Search metadata keys and values",
  })

  vim.keymap.set("n", "<leader>mp", function()
    M.alternate_panel()
  end, { silent = true, desc = "metadata panel" })
  vim.keymap.set("n", "<leader>mc", function()
    M.show_folder()
  end, { silent = true, desc = "Folder metadata" })
  vim.keymap.set("n", "<leader>mf", function()
    M.show_file()
  end, { silent = true, desc = "File metadata" })
  vim.keymap.set("n", "<leader>mb", function()
    require("klythe.fzf-metadata").ask()
  end, { silent = true, desc = "Search metadata with fzf-lua" })
end

return M
