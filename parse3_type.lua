
class "Oracle"

---@class Oracle
---@field line string? Text to process.
---@overload fun(string): Oracle
local Oracle = _G["Oracle"] ---@type Oracle

class "DocLineParser"

---@class DocLineParser
local DocLineParser = _G["DocLineParser"] ---@type DocLineParser

---Constructor.
function Oracle:Oracle()
  self.line = nil
end

---@class MatchData
---@field error string? Reason for failing. This should be checked first.
---@field line_kind "param" | "return" | nil What was found at the line.
---@field name_start integer? Start offset of the parameter name text.
---@field name_end integer? End offset of the parameter name text.
---@field type_start integer? Start offset of the type text.
---@field type_end integer? Start offset of the type text.
---@field comment_start integer? Start offset of the comment text.

---Try to match a `@param` or `@return` line.
---@param line string Line of text to check.
---@return MatchData
function Oracle:matchParamOrReturnLine(line)
  self.line = line
  local return_data = DocLineParser.parseLine(self)
  self.line = nil
  return return_data
end

---Try to match the pattern at the line and the given offset.
---@param offset integer Offset to use for the match.
---@param pattern string Regular expression to match.
---@return integer? # Position after the match if a match is found.
---@private
function Oracle:_doMatch(offset, pattern)
  local start, last = self.line:find(pattern, offset)
  return (start and start == offset) and last + 1
end

---Try to match the pattern at the line and the given offset.
---The pattern should have one pair of brackets to capture desired text.
---@param offset integer Offset to use for the match.
---@param pattern string Regular expression to match.
---@return integer? # Position after the match if a matched is found.
---@return string? # Captured text.
function Oracle:doMatchGet(offset, pattern)
  local start, last, text = self.line:find(pattern, offset)
  return (start and start == offset) and last + 1, text
end

---Starting from `offset`, skip optional spaces then try to match an identifier.
---@param offset integer Offset to start the search.
---@return integer? # Position in the line after the identifier, or `nil` if the pattern was not found.
---@return string? # The text of the found identifier.
function Oracle:matchGetIdentifier(offset)
  return self:doMatchGet(offset, "%s*([A-Za-z0-9_]+)")
end

---Skip optional spaces directly after `offset` and return the resulting offset.
---@param offset integer Offset to start the search.
---@return integer # Position in the line after the whitespace.
function Oracle:getStart(offset)
  local skipped = self:_doMatch(offset, "%s*")
  return skipped or offset
end

---Check if the next text after whitespace from `offset` at the line is `@param`.
---@param offset integer Offset to start the search.
---@return boolean whether a match was found.
function Oracle:atParamIsNext(offset)
  return not not self:_doMatch(offset, "%s*@param")
end

---Check if the next text after whitespace from `offset` at the line is `@return`.
---@param offset integer Offset to start the search.
---@return boolean whether a match was found.
function Oracle:atReturnIsNext(offset)
  return not not self:_doMatch(offset, "%s*@return")
end

---Make sure to find the given text after whitespace from `offset` at the line.
---@param offset integer Offset to start the search.
---@param text string Text to find after whitespace from `offset`.
---@return integer # Offset after the text.
function Oracle:ensureText(offset, text)
  offset = self:getStart(offset)
  assert(string.sub(self.line, offset, offset + #text - 1) == text)
  return offset + #text
end

---Return whether the end of the line text has been reached.
---@param offset integer Offset to start the search.
---@return boolean # Whether there is no more non-space text at the line after `offset`.
function Oracle:eolIsNext(offset)
  offset = self:getStart(offset)
  return offset == #self.line + 1
end

---Return whether the given text has been reached.
---@param offset integer Offset to start the search.
---@return boolean # Whether the next text starts with the text literal.
function Oracle:textLiteralIsNext(offset, text)
  offset = self:getStart(offset)
  return string.sub(self.line, offset, offset + #text - 1) == text
end

---Starting from `offset`, skip optional spaces then try to match the given text.
---@param offset integer Offset to start the search.
---@param text string Text to match.
---@return integer? # Whether the given text was found.
function Oracle:matchTextLiteral(offset, text)
  offset = self:getStart(offset)
  if string.sub(self.line, offset, offset + #text - 1) == text then
    return offset + #text
  end
  return nil
end

---Starting from `offset`, skip optional spaces then try to match a literal integer number.
---@param offset integer Offset to start the search.
---@return integer? # Whether the integer literal was found.
function Oracle:matchIntegerLiteral(offset)
  return self:_doMatch(offset, "%s*-?[0-9]+")
end

---Starting from `offset`, skip optional spaces then try to match a literal string.
---@param offset integer Offset to start the search.
---@return integer? # Whether the string literal was found.
function Oracle:matchStringLiteral(offset)
  offset = self:getStart(offset)
  local sep = self.line:sub(offset, offset)
  if sep ~= '"' and sep ~= "'" then return nil end

  offset = offset + 1
  while offset <= #self.line do
    local c = self.line:sub(offset, offset)
    if c == sep then return offset + 1 end --- Found the end of the string.
    offset = offset + (c == '\\' and 2 or 1)
  end
  return nil
end


-- =====================================================================

--- Match a `@parameter` text line, or a `@return` text line.
---@param oracle Oracle Source or truth about the text line.
---@return MatchData
---@private
function DocLineParser.parseLine(oracle)
  local optOffset = oracle:matchTextLiteral(1, "---")
  if not optOffset then return {} end

  -- Try to find an @param or @return prefix, but return an error if the word
  -- is not exactly that.
  local offset, text = oracle:doMatchGet(optOffset, "%s*(@[A-Za-z0-9]+)")
  if offset then
    if text:sub(1, 6) == '@param' then
      if text ~= '@param' then return {error='Bad @param name'} end
      return DocLineParser.parseParamLine(oracle, optOffset)
    elseif text:sub(1, 7) == '@return' then
      if text ~= '@return' then return {error='Bad @return name'} end
      return DocLineParser.parseReturnLine(oracle, optOffset)
    end
  end
  return {} -- triple-dash <something else>
end

---Try to match the `@param IDENTIFIER Type [COMMENT]` text at the line.
---The `@param` has already been found.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line before the `@param` text.
---@return MatchData
---@private
function DocLineParser.parseParamLine(oracle, offset)
  --[[
  ParamLine ::= "---" "@param" IDENTIFIER Type ARBITRARY_TEXT
              | "---" "@param" IDENTIFIER Type
              | "---" "@param" IDENTIFIER "?" Type ARBITRARY_TEXT
              | "---" "@param" IDENTIFIER "?" Type
  ]]
  local return_data = { line_kind = "param" }

  offset = oracle:ensureText(offset, "@param")

  -- Match the parameter name.
  local name_start = oracle:getStart(offset)
  local iden_end, _ = oracle:matchGetIdentifier(name_start)
  if not iden_end then
    return_data.error = "Bad name"
    return return_data
  end

  -- Match optional ?
  local name_end = oracle:matchTextLiteral(iden_end, '?')
  if not name_end then name_end = iden_end end

  -- Match the type.
  local type_start = oracle:getStart(name_end)
  local type_end = DocLineParser.parseType(oracle, type_start)
  if not type_end then
    return_data.error = "Bad type"
    return return_data
  end

  -- Match the comment at the line.
  local comment_start = nil
  if not oracle:eolIsNext(type_end) then
    comment_start = oracle:getStart(type_end)
  end

  return_data.name_start = name_start
  return_data.name_end = name_end
  return_data.type_start = type_start
  return_data.type_end = type_end
  return_data.comment_start = comment_start
  return return_data
end

---Try to match the `@return Type [IDENTIFIER] [COMMENT]` text at the line.
---The `@return` has already been found.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line before the `@return` text.
---@return MatchData
---@private
function DocLineParser.parseReturnLine(oracle, offset)
  --[[
  ReturnLine ::= "---" "@return" Type IDENTIFIER ARBITRARY_TEXT
               | "---" "@return" Type "#" ARBITRARY_TEXT
               | "---" "@return" Type
  ]]
  local return_data = { line_kind = "return" }

  offset = oracle:ensureText(offset, "@return")
  local type_start = oracle:getStart(offset)
  local type_end = DocLineParser.parseType(oracle, type_start)
  if not type_end then
    return_data.error = "Bad type"
    return return_data
  end

  return_data.type_start = type_start
  return_data.type_end = type_end
  offset = oracle:getStart(type_end) -- Advance to the name (perhaps)

  -- If at the end of the line, it's done.
  if oracle:eolIsNext(offset) then
    return return_data
  end

  -- Something is there. It's either '#' or a name.
  local name_start, name_end
  local comment_start
  local is_hash = oracle:matchTextLiteral(offset, '#')
  if is_hash then
    name_start = nil
    name_end = nil
    if oracle:eolIsNext(is_hash) then
      comment_start = nil
    else
      comment_start = oracle:getStart(is_hash)
    end
  else
    name_start = offset
    local _
    name_end, _ = oracle:matchGetIdentifier(offset)
    if not name_end then return return_data end

    if oracle:eolIsNext(name_end) then
      comment_start = nil
    else
      comment_start = oracle:getStart(name_end)
    end
  end

  return_data.name_start = name_start
  return_data.name_end = name_end
  return_data.comment_start = comment_start
  return return_data
end

---Starting from `offset`, match a sequence of at least two `Type` separated by commas.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseTypeSequence(oracle, offset)
  --[[
  TypeSequence ::= Type
                 | TypeSequnce "," Type
  ]]
  local optOffset = DocLineParser.parseType(oracle, offset)
  if not optOffset then return nil end
  local count = 1
  while true do
    local comma = oracle:matchTextLiteral(optOffset, ",")
    if not comma then break end
    optOffset = DocLineParser.parseType(oracle, comma)
    if not optOffset then return nil end
    count = count + 1
  end
  if count < 2 then return nil end
  return optOffset
end


---Starting from `offset`, match a one or more alternative types.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseType(oracle, offset)
  --[[
  Type ::= ArrayType
         | Type "|" ArrayType
  ]]
  local optOffset = DocLineParser.parseArrayType(oracle, offset)
  if not optOffset then return nil end
  while true do
    local pipe = oracle:matchTextLiteral(optOffset, "|")
    if not pipe then return optOffset end
    optOffset = DocLineParser.parseArrayType(oracle, pipe)
    if not optOffset then return nil end
  end
end

---Starting from `offset`, match an OptionalType followed by zero or more `[]` pairs.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseArrayType(oracle, offset)
  --[[
  ArrayType ::= OptionalType
              | ArrayType "[" "]"
              | ArrayType "?"  -- At the end only.
  ]]
  -- Get the basic type
  local optOffset = DocLineParser.parseOptionalType(oracle, offset)
  if not optOffset then return nil end
  -- Append zero or more [] after the type.
  while true do
    local sq_bracket = oracle:matchTextLiteral(optOffset, "[")
    if not sq_bracket then break end
    optOffset = oracle:matchTextLiteral(sq_bracket, "]")
    if not optOffset then return nil end
  end
  -- Possibly append a ?.
  local q_mark = oracle:matchTextLiteral(optOffset, "?")
  return q_mark and q_mark or optOffset
end

--Starting from `offset`, match an ElementaryType that may be repeated as a list.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseOptionalType(oracle, offset)
  --[[
  OptionalType ::= ElementaryType
                 | "..." ElementaryType
  ]]
  local triple_dot = oracle:matchTextLiteral(offset, "...")
  if triple_dot then
    return DocLineParser.parseElementaryType(oracle, triple_dot)
  end
  return DocLineParser.parseElementaryType(oracle, offset)
end

---Starting from `offset`, match a key/value pair, where both key and type can be either a type or a literal value.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parsePair(oracle, offset)
  --[[
  Pair ::= Key ":" Type
         | Type ":" Type
  ]]
  -- As concrete values are easier to detect, prefer matching those first.
  local optOffset = DocLineParser.parseKey(oracle, offset)
  if not optOffset then
    optOffset = DocLineParser.parseType(oracle, offset)
    if not optOffset then return nil end
  end

  local commaOffset = oracle:matchTextLiteral(optOffset, ":")
  if not commaOffset then return nil end

  return DocLineParser.parseType(oracle, commaOffset)
end

---Starting from `offset`, match one or more comma-separated key/value pairs.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parsePairSequence(oracle, offset)
  --[[
  Pairs ::= Pair
          | Pairs "," Pair
  ]]
  local optOffset = DocLineParser.parsePair(oracle, offset)
  if not optOffset then return nil end

  while true do
    local comma = oracle:matchTextLiteral(optOffset, ",")
    if not comma then return optOffset end

    optOffset = DocLineParser.parsePair(oracle, comma)
    if not optOffset then return nil end
  end
end

---Starting from `offset`, match a key value or a key type.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseKey(oracle, offset)
  --[[
  Key ::= "[" STRING_LITERAL "]"
  ]]
  local bracket = oracle:matchTextLiteral(offset, '[')
  if bracket then
    local optOffset = oracle:matchStringLiteral(bracket)
    if not optOffset then return nil end
    local close = oracle:matchTextLiteral(optOffset, ']')
    return close
  end

  return nil
end

---Starting from `offset`, match "Identifier : Type".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseParam(oracle, offset)
  --[[
  Param ::= IDENTIFIER ":" Type
  ]]
  local optOffset, _ = oracle:matchGetIdentifier(offset)
  if optOffset then
    optOffset = oracle:matchTextLiteral(optOffset, ":")
  end
  if optOffset then
    return DocLineParser.parseType(oracle, optOffset)
  end
  return nil
end

---Starting from `offset`, match a list function parameters.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseParamSequence(oracle, offset)
  --[[
  Params ::= Param
           | Params "," Param
  ]]
  local optOffset = DocLineParser.parseParam(oracle, offset)
  if not optOffset then return nil end
  while true do
    local comma = oracle:matchTextLiteral(optOffset, ",")
    if not comma then return optOffset end
    optOffset = DocLineParser.parseParam(oracle, comma)
    if not optOffset then return nil end
  end
end

---Starting from `offset`, match an elementary type.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseElementaryType(oracle, offset)
  --[[
  ElementaryType ::= "nil"
                   | "any"
                   | "boolean"
                   | "string"
                   | "number"
                   | "integer"
                   | "function"
                   | "table"
                   | "thread"
                   | "userdata"
                   | "lightuserdata"
                   | IDENTIFIER                    -- User-defined types
                   | "[" TupleType "]"
                   | "{" Pairs "}"
                   | "table" "<" Type "," Type ">"
                   | "fun" "(" Params ")" ":" Type -- Function definition
                   | "fun" "(" Params ")"          -- Function definition
                   | "(" Type ")"
                   | "true"                        -- Matched as a type name
                   | "false"                       -- Matched as a type name
                   | INTEGER_LITERAL
                   | STRING_LITERAL
  ]]
  -- Start with matching an identifier, since that is common and also dispatches
  -- to several other type functions from here.
  local nextOffset, iden_text = oracle:matchGetIdentifier(offset)
  if nextOffset then
    if iden_text == "table" then
      -- "table" | "table" "<" KEY_TYPE "," VAL_TYPE ">"
      return DocLineParser.parseTypedTable(oracle, offset)
    elseif iden_text == "fun" then
      -- Check for "fun" to dispatch to "fun(..): TYPE"
      return DocLineParser.parseTypedFunc(oracle, offset)
    else
      -- Any name is good (always assumed to be name of as type).
      -- Covers all Lua types and user-defined types.
      -- 'true' and 'false' are recognized too.
      return nextOffset
    end
  end

  -- Try to match integer number.
  local optOffset = oracle:matchIntegerLiteral(offset)
  if optOffset then return optOffset end

  -- Try to match string literal.
  optOffset = oracle:matchStringLiteral(offset)
  if optOffset then return optOffset end

  -- Check for "[" to dispatch to a typed array.
  if oracle:textLiteralIsNext(offset, '[') then
    return DocLineParser.parseTupleType(oracle, offset)
  end

  -- Check for "{" to dispatch to a table with literals.
  if oracle:textLiteralIsNext(offset, '{') then
    return DocLineParser.parseTableDescription(oracle, offset)
  end

  -- Last option, check for "(Type)".
  optOffset = oracle:matchTextLiteral(offset, '(')
  if optOffset then
    local typeOffset = DocLineParser.parseType(oracle, optOffset)
    if typeOffset then return oracle:matchTextLiteral(typeOffset, ')') end
  end

  return nil
end

---Starting from `offset`, match "table<KEY_TYPE, VAL_TYPE>".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseTypedTable(oracle, offset)
  --[[
  "table" | "table" "<" Type "," Type ">"
  ]]
  local tableOffset = oracle:matchTextLiteral(offset, "table")
  assert(tableOffset)

  local optOffset = oracle:matchTextLiteral(tableOffset, "<")
  if optOffset then optOffset = DocLineParser.parseType(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, ",") end
  if optOffset then optOffset = DocLineParser.parseType(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, ">") end
  return optOffset or tableOffset
end

---Starting from `offset`, match "[ TypeSequence ]".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseTupleType(oracle, offset)
  --[[
  "[" TupleType "]"

  TupleType ::= Type "," Type
              | TupleType "," Type
  ]]
  local optOffset = oracle:matchTextLiteral(offset, "[")
  assert(optOffset)
  if optOffset then optOffset = DocLineParser.parseTypeSequence(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, "]") end
  return optOffset
end

---Starting from `offset`, match "{ PairSequence }".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseTableDescription(oracle, offset)
  --[[
  "{" Pairs "}"
  ]]
  local optOffset = oracle:matchTextLiteral(offset, "{")
  assert(optOffset)
  if optOffset then
    optOffset = DocLineParser.parsePairSequence(oracle, optOffset)
  end
  if optOffset then
    optOffset = oracle:matchTextLiteral(optOffset, "}")
  end
  return optOffset
end

---Starting from `offset`, match "fun(PARAMS): TYPE".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseTypedFunc(oracle, offset)
  --[[
      "fun" "(" Params ")" ":" Type    -- Function definition
    | "fun" "(" Params ")"             -- Function definition
  ]]
  local optOffset = oracle:matchTextLiteral(offset, "fun")
  assert(optOffset)

  local matchedBracket = oracle:matchTextLiteral(optOffset, "(")
  if matchedBracket then
    matchedBracket = DocLineParser.parseParamSequence(oracle, matchedBracket)
  end
  if matchedBracket then
    matchedBracket = oracle:matchTextLiteral(matchedBracket, ")")
  end
  if not matchedBracket then return nil end

  local colon = oracle:matchTextLiteral(matchedBracket, ":")
  if colon then colon = DocLineParser.parseType(oracle, colon) end
  return colon
end
