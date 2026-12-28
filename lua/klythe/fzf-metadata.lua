-- fzf-lua extension to search metadata

local metadata = require 'klythe.metadata'
local F = {}

local function message(text, level)
  vim.notify(text, level or vim.log.levels.INFO)
end

local function no_quote(text)
  text = vim.trim(text or "")
  local double = text:match('^"(.*)"$')
  if double then
    return double
  end
  local simple = text:match("^'(.*)'$")
  if simple then
    return simple
  end
  return text
end

function F.break_args(args)
  args = vim.trim(args or "")
  if args == "" then
    return nil, nil
  end
  local key, value = args:match('^(%S+)%s+"(.*)"%s*$')
  if key then
    return key, value
  end
  key, value = args:match("^(%S+)%s+'(.*)'%s*$")
  if key then
    return key, value
  end
  key, value = args:match("^(%S+)%s+(.*)$")
  if key then
    return key, no_quote(value)
  end
  return args, nil
end

function F.load()
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok or type(fzf) ~= "table" or type(fzf.fzf_exec) ~= "function" then
    return nil
  end
  return fzf
end

function F.line(item)
  local name = item.relative
  if item.tipe == "folder" then
    name = name .. "/"
  end
  return string.format("%s\t%s", name, item.origin)
end

function F.results(key, value)
  return metadata.search(key, value)
end

local function open_path(path)
  if not path then
    return
  end
  if metadata.its_folder(path) then
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    metadata.abrir_panel(path, "folder")
    return
  end
  vim.cmd("edit " .. vim.fn.fnameescape(path))
end

function F.search(key, value, opts)
  opts = opts or {}
  key = vim.trim(key or "")
  if key == "" then
    message(metadata.messages.key_empty, vim.log.levels.ERROR)
    return false
  end
  if value == nil then
    message(metadata.messages.value_empty, vim.log.levels.ERROR)
    return false
  end
  value = tostring(value)

  local fzf = F.load()
  if not fzf then
    message(metadata.messages.no_fzf, vim.log.levels.ERROR)
    return false
  end

  local results = F.results(key, value)
  if #results == 0 then
    message(string.format(metadata.messages.sen_results, key, value), vim.log.levels.INFO)
    return false
  end

  local for_line = {}
  local lines = {}
  for _, item in ipairs(results) do
    local line = F.line(item)
    for_line[line] = item.path
    for_line[item.relative] = item.path
    table.insert(lines, line)
  end

  local root = metadata.root()
  fzf.fzf_exec(lines, {
    prompt = string.format("Metadatos · %s = %s> ", key, value),
    cwd = root,
    fzf_opts = {
      ["--delimiter"] = "\t",
      ["--with-nth"] = "1,2",
    },
    winopts = {
      title = string.format(" Busca · %s = %s ", key, value),
      title_pos = "center",
    },
    actions = {
      ["default"] = function(selected)
        local select = selected and selected[1]
        if not select then
          return
        end
        local path = for_line[select]
        if not path then
          local name = select:match("^(.-)\t") or select
          name = name:gsub("/$", "")
          path = for_line[name] or (root .. "/" .. name)
        end
        open_path(path)
      end,
    },
  })
  return true, results
end

function F.ask(key_initial)
  vim.ui.input({
    prompt = "Insert metadata: ",
    default = key_initial or "",
  }, function(key)
    if key == nil then
      message(metadata.messages.search_canceled, vim.log.levels.INFO)
      return
    end
    key = vim.trim(key)
    if key == "" then
      message(metadata.messages.key_empty, vim.log.levels.ERROR)
      return
    end
    vim.ui.input({ prompt = "Value of " .. key .. ": " }, function(value)
      if value == nil then
        message(metadata.messages.search_canceled, vim.log.levels.INFO)
        return
      end
      F.search(key, value)
    end)
  end)
end

function F.command(args)
  local key, value = F.break_args(args)
  if key and value ~= nil then
    return F.search(key, value)
  end
  F.ask(key)
  return true
end

function F.setup()
  return F
end

return F
