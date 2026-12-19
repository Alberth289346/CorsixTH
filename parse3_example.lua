-- Standard includes in CorsixTH code.
require "CorsixTH/Lua/strict"
require "CorsixTH/Lua/class"

-- File doing the checking.
require "parse3_type"

local function tryMatch(oracle, line)
  local match_data = oracle:matchParamOrReturnLine(line)
  print()
  print("========")
  print("Input text: " .. line)

  if not match_data then
    print("Result: Unrecognized")
    return
  end

  if match_data.error then
    print("Line has an error: " .. match_data.error)
  end

  print("Kind: " .. tostring(match_data.line_kind))

  if match_data.name_start and match_data.name_end then
    local s = line:sub(match_data.name_start, match_data.name_end - 1)
    print("Name: " .. s)
  end

  if match_data.type_start and match_data.type_end then
    local s = line:sub(match_data.type_start, match_data.type_end - 1)
    print("Type: " .. s)
  end

  if match_data.comment_start then
    local s = line:sub(match_data.comment_start)
    print("Comment: " .. s)
  end
end

local function checkingExample()
  local oracle = Oracle()

  tryMatch(oracle, 'some random text')
  tryMatch(oracle, '---@class Something')
  tryMatch(oracle, '---@param x integer An x number.')
  tryMatch(oracle, '---@param oracles (Oracle[])')
  tryMatch(oracle, '---@return Oracle the_oracle An oracle with much wisdom.')
  tryMatch(oracle, '---@return ABC # An Abstract Base Class')
  tryMatch(oracle, '---@return fun(x: integer, y:{["p"]: true, string: userdata}): string')
  tryMatch(oracle, '--- @param avail_rooms # Available rooms in the level.') -- Missing a type
end

checkingExample()
