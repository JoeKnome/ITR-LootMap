--[[
  Minimal, forgiving INI reader for config.ini. Pure Lua, unit tested by
  scripts/Test-Config.ps1.

  Accepts what Notepad and players tend to produce:
    - UTF-8 byte order mark, CRLF or LF line endings
    - comment lines starting with ; or #, and inline comments after whitespace
    - [section] headers (ignored: the file is flat)
    - keys in any letter case, spaces around =, values in "double quotes"
  A line it can't read is reported as a problem and skipped, so one bad line
  never affects the others.
]]

local Ini = {}

--- @class IniEntry
--- @field key string key as written in the file
--- @field value string trimmed value, quotes and inline comment removed
--- @field line integer 1-based line number

--- Trim leading and trailing whitespace.
--- @param s string
--- @return string
local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Remove an inline comment: ; or # that follows whitespace.
--- @param value string raw text after =
--- @return string value without the comment
local function stripInlineComment(value)
    local cut = value:find("%s[;#]")
    if cut then
        return value:sub(1, cut - 1)
    end
    return value
end

--- Remove one pair of matching surrounding double quotes.
--- @param value string trimmed value
--- @return string
local function unquote(value)
    if #value >= 2 and value:sub(1, 1) == '"' and value:sub(-1) == '"' then
        return value:sub(2, -2)
    end
    return value
end

--- Parse INI text.
--- @param text string file contents
--- @return table<string, IniEntry> entries keyed by lowercased key (last one wins)
--- @return string[] problems human-readable notes about skipped or repeated lines
function Ini.parse(text)
    local entries = {}
    local problems = {}
    text = (text or ""):gsub("^\239\187\191", "")
    local lineNo = 0
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        lineNo = lineNo + 1
        local line = trim(raw)
        local first = line:sub(1, 1)
        if line == "" or first == ";" or first == "#" or line:match("^%[.*%]$") then
            -- blank, comment or section header
        else
            local key, value = line:match("^([^=]*)=(.*)$")
            if key == nil then
                table.insert(problems, string.format("line %d: expected setting = value, got %q", lineNo, line))
            else
                key = trim(key)
                if key == "" then
                    table.insert(problems, string.format("line %d: missing a setting name before =", lineNo))
                else
                    local lower = key:lower()
                    if entries[lower] then
                        table.insert(problems, string.format(
                            "line %d: %s is set again (line %d); using line %d",
                            lineNo, key, entries[lower].line, lineNo))
                    end
                    entries[lower] = {
                        key = key,
                        value = unquote(trim(stripInlineComment(value))),
                        line = lineNo,
                    }
                end
            end
        end
    end
    return entries, problems
end

return Ini
