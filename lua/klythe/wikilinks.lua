-- Neovim Plugin for Typst wikilinks [[id]].

local M = {}

M.messages = {
  no_wikilink = "Cursor is not on a wikilink [[id]].",
  no_file = "Not exist %s.typ. file",
  no_path_file = "Save the note before compiling.",
  no_typst = "Typst compiler not found.",
  compiled = "%s compiled.",
  compile_error = "Can't compile: %s",
  temporal_error = "Can't create the temporal note.",
  completed = "Id: %s",
  no_id = "No .typ ids in this folder.",
}

local function id_valid(id)
  if type(id) ~= "string" then
    return false
  end
  if id == "historial" then
    return false
  end
  return id:match("^[A-Za-z0-9][A-Za-z0-9._-]*$") ~= nil and #id <= 128
end

local function escape_typst_chain(text)
  return (text:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

local function escape_typst_content(text)
  return (text:gsub("\\", "\\\\"):gsub("%]", "\\]"):gsub("%[", "\\["):gsub("#", "\\#"))
end

local function message(text, level)
  vim.notify(text, level or vim.log.levels.INFO)
end

function M.detect(text)
  local links = {}
  if type(text) ~= "string" or text == "" then
    return links
  end
  local start = 1
  while true do
    local a, b, id, tag = text:find("%[%[([^%]|#]+)|([^%]]*)%]%]", start)
    local a2, b2, id2 = text:find("%[%[([^%]|#]+)%]%]", start)
    local use_tag = false
    if a and (not a2 or a <= a2) then
      use_tag = true
    elseif a2 then
      a, b, id, tag = a2, b2, id2, nil
    else
      break
    end
    id = vim.trim(id or "")
    if id_valid(id) then
      local checked = tag
      if use_tag then
        checked = vim.trim(tag or "")
        if checked == "" then
          checked = id
        end
      else
        checked = id
      end
      table.insert(links, {
        id = id,
        tag = checked,
        start = a,
        fin = b,
        text = text:sub(a, b),
      })
    end
    start = b + 1
  end
  return links
end

function M.detect_lines(lines)
  local all = {}
  for number, line in ipairs(lines) do
    for _, link in ipairs(M.detect(line)) do
      link.line = number
      table.insert(all, link)
    end
  end
  return all
end

local function link_in_position(line, column_byte)
  -- column_byte is 1-based
  for _, link in ipairs(M.detect(line)) do
    if column_byte >= link.start and column_byte <= link.fin then
      return link
    end
  end
  return nil
end

function M.wikilink_under_cursor(bufnr)
  bufnr = bufnr or 0
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  local line = vim.api.nvim_buf_get_lines(bufnr, cursor[1] - 1, cursor[1], false)[1] or ""
  return link_in_position(line, cursor[2] + 1)
end

function M.library_directory(bufnr)
  bufnr = bufnr or 0
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name ~= "" then
    return vim.fn.fnamemodify(name, ":p:h")
  end
  return vim.fn.getcwd()
end

function M.library_root()
  local configured = vim.g.km_library
  if type(configured) == "string" and configured ~= "" and vim.fn.isdirectory(configured) == 1 then
    return vim.fn.fnamemodify(configured, ":p"):gsub("/+$", "")
  end
  return vim.fn.fnamemodify(vim.fn.getcwd(), ":p"):gsub("/+$", "")
end

local function notes_in_library()
  local root = M.library_root()
  local paths = vim.fn.glob(root .. "/**/*.typ", false, true)
  local on_root = vim.fn.glob(root .. "/*.typ", false, true)
  for _, path in ipairs(on_root) do
    table.insert(paths, path)
  end
  return paths
end

function M.ids(directory)
  local ids = {}
  local checked = {}
  local paths
  if directory then
    paths = vim.fn.glob(directory .. "/*.typ", false, true)
  else
    paths = notes_in_library()
  end
  for _, path in ipairs(paths) do
    local name = vim.fn.fnamemodify(path, ":t")
    if name:sub(1, 1) ~= "." and not path:find("/%.km%-wikilinks%-") then
      local id = vim.fn.fnamemodify(path, ":t:r")
      if id_valid(id) and not checked[id] then
        checked[id] = true
        table.insert(ids, id)
      end
    end
  end
  table.sort(ids)
  return ids
end

function M.output_path(id, directory)
  directory = directory or M.library_directory()
  local local_path = directory .. "/" .. id .. ".typ"
  if vim.fn.filereadable(local_path) == 1 then
    return local_path
  end
  local candidates = {}
  for _, path in ipairs(notes_in_library()) do
    if vim.fn.fnamemodify(path, ":t") == id .. ".typ" then
      table.insert(candidates, path)
    end
  end
  table.sort(candidates)
  return candidates[1] or local_path
end

function M.open()
  local link = M.wikilink_under_cursor(0)
  if not link then
    message(M.messages.no_wikilink, vim.log.levels.WARN)
    return false
  end
  local target = M.output_path(link.id)
  if vim.fn.filereadable(target) == 0 then
    message(string.format(M.messages.no_file, link.id), vim.log.levels.ERROR)
    return false
  end
  vim.cmd.edit(vim.fn.fnameescape(target))
  return true
end

local function next_comment_or_raw(text, i)
  local n = #text
  if text:sub(i, i + 1) == "//" then
    local fin = text:find("\n", i, true) or (n + 1)
    return fin
  end
  if text:sub(i, i + 1) == "/*" then
    local fin = text:find("*/", i + 2, true)
    if fin then
      return fin + 2
    end
    return n + 1
  end
  if text:sub(i, i) == "`" then
    local ticks = 1
    while text:sub(i + ticks, i + ticks) == "`" do
      ticks = ticks + 1
    end
    local exit = string.rep("`", ticks)
    local fin = text:find(exit, i + ticks, true)
    if fin then
      return fin + ticks
    end
    return n + 1
  end
  return nil
end

function M.prepare(text)
  if type(text) ~= "string" then
    return ""
  end
  local parts = {}
  local i = 1
  local n = #text
  while i <= n do
    local jump = next_comment_or_raw(text, i)
    if jump then
      table.insert(parts, text:sub(i, jump - 1))
      i = jump
    else
      local links = M.detect(text:sub(i))
      local first = links[1]
      if first and first.start == 1 then
        local target = escape_typst_chain(first.id)
        local checked = escape_typst_content(first.tag)
        table.insert(parts, string.format('#link("%s")[%s]', target, checked))
        i = i + first.fin
      else
        table.insert(parts, text:sub(i, i))
        i = i + 1
      end
    end
  end
  return table.concat(parts)
end

function M.binary_typst()
  local configured = vim.g.km_wikilinks_typst
  if type(configured) == "string" and configured ~= "" and vim.fn.executable(configured) == 1 then
    return configured
  end
  if vim.fn.executable("typst") == 1 then
    return "typst"
  end
  return nil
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

function M.compile(options)
  options = options or {}
  local bufnr = options.bufnr or 0
  local origin = vim.api.nvim_buf_get_name(bufnr)
  if origin == "" then
    message(M.messages.no_path_file, vim.log.levels.ERROR)
    return false
  end
  origin = vim.fn.fnamemodify(origin, ":p")
  local typst = M.binary_typst()
  if not typst then
    message(M.messages.no_typst, vim.log.levels.ERROR)
    return false
  end

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local text = table.concat(lines, "\n")
  if vim.api.nvim_get_option_value(text) then
    text = text .. "\n"
  end
  local prepared = M.prepare(text)

  local directory = vim.fn.fnamemodify(origin, ":p:h")
  local stem = vim.fn.fnamemodify(origin, ":t:r")
  local temporal = string.format("%s/.%s.km-wikilinks-%d.typ", directory, stem, vim.fn.getpid())
  if not write_file(temporal, prepared) then
    message(M.messages.temporal_error, vim.log.levels.ERROR)
    return false
  end

  local format = options.format or "pdf"
  local output = options.output or (directory .. "/" .. stem .. "." .. format)
  local command = { typst, "compile" }
  if format ~= "pdf" then
    table.insert(command, "--format")
    table.insert(command, format)
  end
  local root = M.library_root()
  if origin:sub(1, #root + 1) ~= root .. "/" and origin ~= root then
    root = directory
  end
  table.insert(command, "--root")
  table.insert(command, root)
  table.insert(command, temporal)
  table.insert(command, output)

  local result = vim.fn.system(command)
  local code = vim.v.shell_error
  vim.fn.delete(temporal)

  if code ~= 0 then
    local detail = vim.trim(result or "")
    if detail == "" then
      detail = tostring(code)
    end
    message(string.format(M.messages.compile_error, detail), vim.log.levels.ERROR)
    return false, detail
  end

  message(string.format(M.messages.compiled, output), vim.log.levels.INFO)
  return true, output
end

function M.prefix_completed()
  local line = vim.api.nvim_get_current_line()
  local col = vim.fn.col(".")
  local before = line:sub(1, col - 1)
  local prefix = before:match("%[%[([^%]]*)$")
  if prefix == nil then
    return nil
  end
  if prefix:find("[|%]#]") then
    return nil
  end
  return prefix, #before - #prefix
end

function M.candidates(prefix)
  prefix = prefix or ""
  local prefix_min = prefix:lower()
  local list = {}
  for _, id in ipairs(M.ids()) do
    if prefix == "" or id:lower():sub(1, #prefix_min) == prefix_min then
      table.insert(list, {
        word = id .. "]]",
        abbr = id,
        menu = "wikilink",
      })
    end
  end
  return list
end

local function escape_automatic_close()
  -- mini.pairs
  local line = vim.api.nvim_get_current_line()
  local col = vim.fn.col(".")
  if line:sub(col, col + 1) == "]]" then
    vim.api.nvim_set_current_line(line:sub(1, col - 1) .. line:sub(col + 2))
  end
end

function M.complete()
  local prefix, start = M.prefix_completed()
  if prefix == nil then
    return false
  end
  escape_automatic_close()
  local list = M.candidates(prefix)
  if #list == 0 then
    message(M.messages.no_id, vim.log.levels.INFO)
    return false
  end
  -- complete() use column 1-based
  vim.fn.complete(start + 1, list)
  return true
end

function M.completefunc(find_start, base)
  if find_start == 1 then
    local prefix, start = M.prefix_completed()
    if prefix == nil then
      return -3
    end
    return start
  end
  local words = {}
  for _, item in ipairs(M.candidates(base or "")) do
    table.insert(words, item.word)
  end
  return words
end

local group = vim.api.nvim_create_augroup("KmWikilinks", { clear = true })
local buffers_ready = {}

local function its_typ_note(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  return name:sub(-4) == ".typ"
end

function M.add_buffer(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) or not its_typ_note(bufnr) then
    return
  end
  if vim.bo[bufnr].filetype == "" then
    vim.bo[bufnr].filetype = "typst"
  end

  vim.bo[bufnr].completefunc = "v:lua.require'km-wikilinks'.completefunc"
  vim.keymap.set("n", "gf", function()
    if M.wikilink_under_cursor(bufnr) then
      M.open()
    else
      vim.cmd("normal! gf")
    end
  end, { buffer = bufnr, silent = true, desc = "Open wikilink [[id]]" })
  vim.keymap.set("i", "<C-x><C-w>", function()
    M.complete()
  end, { buffer = bufnr, silent = true, desc = "Complete wikilink id" })

  if not buffers_ready[bufnr] then
    buffers_ready[bufnr] = true
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd([=[
        syntax match KmWikilink /\[\[[A-Za-z0-9][A-Za-z0-9._-]*\%(|[^]]*\)\?\]\]/
        highlight default link KmWikilink Underlined
      ]=])
    end)
  end
end

function M.setup(options)
  options = options or {}
  if type(options.typst) == "string" then
    vim.g.km_wikilinks_typst = options.typst
  end

  vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile", "BufEnter" }, {
    group = group,
    pattern = "*.typ",
    callback = function(args)
      M.add_buffer(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("TextChangedI", {
    group = group,
    pattern = "*.typ",
    callback = function()
      local line = vim.api.nvim_get_current_line()
      local col = vim.fn.col(".")
      local before = line:sub(1, col - 1)
      if before:sub(-2) == "[[" then
        vim.schedule(function()
          if vim.fn.pumvisible() == 0 then
            M.complete()
          end
        end)
      end
    end,
  })

  vim.api.nvim_create_user_command("WikilinkOpen", function()
    M.open()
  end, { desc = "Open wikilink file under the cursor" })

  vim.api.nvim_create_user_command("WikilinkCompile", function(args)
    local format = "pdf"
    local output = nil
    if args.args and args.args ~= "" then
      output = args.args
      local ext = vim.fn.fnamemodify(output, ":e")
      if ext ~= "" then
        format = ext
      end
    end
    M.compile({ format = format, output = output })
  end, { nargs = "?", complete = "file", desc = "Compile Typst note with wikilinks as links" })

  vim.api.nvim_create_user_command("WikilinkComplete", function()
    M.complete()
  end, { desc = "Complete wikilink id" })

  vim.api.nvim_create_user_command("WikilinkPrepare", function()
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local prepared = M.prepare(table.concat(lines, "\n"))
    vim.api.nvim_echo({ { prepared, "None" } }, true, {})
  end, { desc = "Show procesed copy without changing the note" })

  vim.api.nvim_create_autocmd({ "BufWritePost", "TextChanged", "TextChangedI" }, {
    group = group,
    pattern = "*.typ",
    callback = function(args)
      M.refresh_shadow(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("VimEnter", {
    group = group,
    callback = function()
      M.link_preview()
    end,
  })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "typst",
    callback = function()
      M.link_preview()
    end,
  })
  -- :q, :wqa e :qa go through VimLeavePre.
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      M.delete_all_preview_copies()
    end,
  })
  M.link_preview()

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      M.add_buffer(bufnr)
    end
  end
end

local copies_preview = {}

local function path_shadow(path)
  local directory = vim.fn.fnamemodify(path, ":p:h")
  local stem = vim.fn.fnamemodify(path, ":t:r")
  return directory .. "/." .. stem .. ".km-preview.typ"
end

local function its_copy_preview(path)
  if type(path) ~= "string" or path == "" then
    return false
  end
  local name = vim.fn.fnamemodify(path, ":t")
  return name:match("^%..+%.km%-preview%.typ$") ~= nil
end

local function copy_path(path)
  path = vim.fn.fnamemodify(path, ":p")
  if not its_copy_preview(path) then
    return path
  end
  local directory = vim.fn.fnamemodify(path, ":p:h")
  local name = vim.fn.fnamemodify(path, ":t")
  local stem = name:match("^%.(.+)%.km%-preview%.typ$")
  if not stem then
    return nil
  end
  return directory .. "/" .. stem .. ".typ"
end

local function text_buffer_or_file(bufnr, path)
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) and vim.api.nvim_buf_is_loaded(bufnr) then
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local text = table.concat(lines, "\n")
    if vim.bo[bufnr].eol then
      text = text .. "\n"
    end
    return text
  end
  local file = io.open(path, "r")
  if not file then
    return ""
  end
  local text = file:read("*a") or ""
  file:close()
  return text
end

function M.refresh_shadow(bufnr, path, create)
  if not path or path == "" then
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    path = vim.api.nvim_buf_get_name(bufnr)
  end
  if path == "" or path:sub(-4) ~= ".typ" then
    return nil
  end
  path = vim.fn.fnamemodify(path, ":p")
  if its_copy_preview(path) then
    return nil
  end
  local text = text_buffer_or_file(bufnr, path)
  local shadow = path_shadow(path)
  local exist = vim.fn.filereadable(shadow) == 1

  if not create and not exist then
    return nil
  end
  if #M.detect(text) == 0 and not exist then
    return nil
  end
  if not write_file(shadow, M.prepare(text)) then
    return nil
  end
  copies_preview[shadow] = true
  return shadow
end

function M.delete_copy_preview(path)
  if type(path) ~= "string" or path == "" then
    return false
  end
  path = vim.fn.fnamemodify(path, ":p")
  local copy
  if its_copy_preview(path) then
    copy = path
  elseif path:sub(-4) == ".typ" then
    copy = path_shadow(path)
  else
    return false
  end
  if not its_copy_preview(copy) then
    return false
  end
  copies_preview[copy] = nil
  if vim.fn.filereadable(copy) == 1 then
    vim.fn.delete(copy)
  end
  return vim.fn.filereadable(copy) == 0
end

local function add_glob(list, patron)
  local found = vim.fn.glob(patron, true, true)
  if type(found) ~= "table" then
    return
  end
  for _, path in ipairs(found) do
    table.insert(list, path)
  end
end

function M.delete_all_preview_copies()
  local candidates = {}
  for copy, _ in pairs(copies_preview) do
    table.insert(candidates, copy)
  end
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(bufnr)
    if name ~= "" and name:sub(-4) == ".typ" and not its_copy_preview(name) then
      table.insert(candidates, path_shadow(vim.fn.fnamemodify(name, ":p")))
    end
  end
  local checked_dir = {}
  local dirs = { M.library_root(), vim.fn.fnamemodify(vim.fn.getcwd(), ":p"):gsub("/+$", "") }
  for _, dir in ipairs(dirs) do
    if dir and dir ~= "" and not checked_dir[dir] then
      checked_dir[dir] = true
      add_glob(candidates, dir .. "/.*.km-preview.typ")
      add_glob(candidates, dir .. "/**/.*.km-preview.typ")
    end
  end
  local checked = {}
  for _, copy in ipairs(candidates) do
    if type(copy) == "string" and copy ~= "" then
      copy = vim.fn.fnamemodify(copy, ":p")
      if not checked[copy] then
        checked[copy] = true
        M.delete_copy_preview(copy)
      end
    end
  end
  copies_preview = {}
end

function M.file_preview(path)
  if type(path) ~= "string" or path == "" then
    return path
  end
  path = vim.fn.fnamemodify(path, ":p")
  if path:sub(-4) ~= ".typ" then
    return path
  end
  local bufnr = nil
  for _, candidate in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(candidate) then
      local name = vim.api.nvim_buf_get_name(candidate)
      if name ~= "" and vim.fn.fnamemodify(name, ":p") == path then
        bufnr = candidate
        break
      end
    end
  end
  return M.refresh_shadow(bufnr, path, true) or path
end

local function add_exit_preview()
  local ok, servers = pcall(require, "typst-preview.servers")
  if not ok or type(servers) ~= "table" then
    return false
  end
  if servers._km_wikilinks_exit then
    return true
  end
  local remove = servers.remove
  if type(remove) == "function" then
    servers.remove = function(path)
      local result = remove(path)
      M.delete_copy_preview(path)
      local note = copy_path(path or "")
      if note and note ~= path then
        M.delete_copy_preview(note)
      end
      return result
    end
  end
  local remove_all = servers.remove_all
  if type(remove_all) == "function" then
    servers.remove_all = function(...)
      local result = remove_all(...)
      M.delete_all_preview_copies()
      return result
    end
  end
  servers._km_wikilinks_exit = true
  return true
end

function M.link_preview()
  local ok, config = pcall(require, "typst-preview.config")
  if not ok or type(config) ~= "table" or type(config.opts) ~= "table" then
    add_exit_preview()
    return false
  end
  if not config.opts._km_wikilinks then
    local anterior = config.opts.get_main_file
    config.opts.get_main_file = function(path)
      local main = path
      if type(anterior) == "function" then
        main = anterior(path) or path
      end
      return M.file_preview(main)
    end
    config.opts._km_wikilinks = true
  end
  add_exit_preview()
  return true
end

function M.preview()
  M.link_preview()
  if vim.fn.exists(":TypstPreview") == 2 then
    vim.cmd("TypstPreview")
    return true
  end
  return M.compile()
end

return M
