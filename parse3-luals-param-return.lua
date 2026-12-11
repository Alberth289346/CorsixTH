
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

---Try to match a `@param` or `@return` line.
---@param line string Line of text to check.
---@return "param" | "return" | nil # What was found at the line.
---@return integer? # Start offset of the parameter name text if a line was found.
---@return integer? # End offset of the parameter name text if a line was found.
---@return integer? # Start offset of the type text if a line was found.
---@return integer? # Start offset of the type text if a line was found.
---@return integer? # Start offset of the comment text if aline was found.
function Oracle:matchParamOrReturnLine(line)
  self.line = line
  local value = DocLineParser.parseLine(self)
  self.line = nil
  return value
end

---Try to match the pattern at the line and the given offset.
---@param offset integer Offset to use forthe match.
---@param pattern string Regular expression to match.
---@return integer? is_match
---@private
function Oracle:_doMatch(offset, pattern)
  local matched = string.match(self.line, pattern, offset)
  return matched and (offset + #matched) or nil
end

---Skip optional spaces directly after `offset` and return the resulting offset.
---@param offset integer Offset to start the search.
---@return integer # Position in the line after the whitespace.
function Oracle:getStart(offset)
  return self:_doMatch(offset, "%s*") or offset -- 'or' to make the type checker happy.
end

---Check if the next text after whitespace from `offset` at the line is `@param`.
---@param offset integer Offset to start the search.
---@return boolean whether a match was found.
function Oracle:atParamIsNext(offset)
  return not not string.match(self.line, "%s*@param", offset)
end

---Check if the next text after whitespace from `offset` at the line is `@return`.
---@param offset integer Offset to start the search.
---@return boolean whether a match was found.
function Oracle:atReturnIsNext(offset)
  return not not string.match(self.line, "%s*@return", offset)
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

---Starting from `offset`, skip optional spaces then try to match an identifier.
---@param offset integer Offset to start the search.
---@return integer? # Position in the line after the identifier, or `nil` if the pattern was not found.
function Oracle:matchIdentifier(offset)
  return self:_doMatch(offset, "%s*%a%w*")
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
---@return integer? # Whether the given character was found.
function Oracle:matchTextLiteral(offset, text)
  offset = self:getStart(offset)
  if string.sub(self.line, offset, offset + #text - 1) == text then return offset + #text end
  return nil
end

---Starting from `offset`, skip optional spaces then try to match a literal integer number.
---@param offset integer Offset to start the search.
---@return integer? # Whether the integer literal was found.
function Oracle:matchIntegerLiteral(offset)
  return self:_doMatch(offset, "(%s*(0|[1-9][0-9]*))")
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

class "DocLineParser"

---@class DocLineParser
local DocLineParser = _G["DocLineParser"] ---@type DocLineParser

--- Match a `@parameter` text line, or a `@return` text line.
---@param oracle Oracle Source or truth about the text line.
---@return "param" | "return" | nil # What was found at the line, where `nil` is an unrecognized line.
---@return integer? # Start offset of the parameter name text if an `@...` line was found.
---@return integer? # End offset of the parameter name text if an `@...` line was found.
---@return integer? # Start offset of the type text if an `@...` line was found.
---@return integer? # Start offset of the type text if an `@...` line was found.
---@return integer? # Start offset of the comment text if an `@...` line was found.
function DocLineParser.parseLine(oracle)
  local optOffset = oracle:matchTextLiteral(1, "---")
  if not optOffset then return nil end

  if oracle:atParamIsNext(optOffset) then
    return DocLineParser.parseParamLine(oracle, optOffset)
  elseif oracle:atReturnIsNext(optOffset) then
    return DocLineParser.parseReturnLine(oracle, optOffset)
  end
  return nil -- triple-dash <something else>
end

---Try to match the `@param IDENTIFIER Type [COMMENT]` text at the line.
---The `@param` has already been found.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line before the `@param` text.
---@return "param" | nil # What was found at the line, where `nil` is not an `@param` line.
---@return integer? # Start offset of the parameter name text if an `@param` line was found.
---@return integer? # End offset of the parameter name text if an `@param` line was found.
---@return integer? # Start offset of the type text if an `@param` line was found.
---@return integer? # Start offset of the type text if an `@param` line was found.
---@return integer? # Start offset of the comment text if an `@param` line was found.
---@private
 function DocLineParser.parseParamLine(oracle, offset)
  --[[
  ParamLine ::= "---" "@param" IDENTIFIER Type ARBITRARY_TEXT
              | "---" "@param" IDENTIFIER Type
  ]]
  offset = oracle:ensureText(offset, "@param")
  local name_start = oracle:getStart(offset)
  local name_end = oracle:matchIdentifier(name_start)
  if not name_end then return nil end
  local type_start = oracle:getStart(name_end)
  local type_end = DocLineParser.parseType(oracle, type_start)
  if not type_end then return nil end
  local comment_start = oracle:getStart(type_end)

  return "param", name_start, name_end, type_start, type_end, comment_start
end

---Try to match the `@return Type [IDENTIFIER] [COMMENT]` text at the line.
---The `@return` has already been found.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line before the `@return` text.
---@return "return" | nil # What was found at the line, where `nil` is not an `@return` line.
---@return integer? # Start offset of the parameter name text if an `@return` line was found.
---@return integer? # End offset of the parameter name text if an `@return` line was found.
---@return integer? # Start offset of the type text if an `@return` line was found.
---@return integer? # Start offset of the type text if an `@return` line was found.
---@return integer? # Start offset of the comment text if an `@return` line was found.
---@private
function DocLineParser.parseReturnLine(oracle, offset)
  --[[
  ReturnLine ::= "---" "@return" Type IDENTIFIER ARBITRARY_TEXT
               | "---" "@return" Type "#" ARBITRARY_TEXT
               | "---" "@return" Type
  ]]
  offset = oracle:ensureText(offset, "@return")
  local type_start = oracle:getStart(offset)
  local type_end = DocLineParser.parseType(oracle, type_start)
  if not type_end then return nil end

  offset = oracle:getStart(type_end) -- Advance to the name (perhaps)

  -- If at the end of the line, it's done.
  if oracle:eolIsNext(offset) then
    return "return", nil, nil, type_start, type_end, nil
  end

  -- Something is there. It's either '#' or a name.
  local name_start, name_end
  local comment_start
  local is_hash = oracle:matchTextLiteral(offset, '#')
  if is_hash then
    name_start = nil
    name_end = nil
    comment_start = oracle:getStart(is_hash)
  else
    name_start = offset
    name_end = oracle:matchIdentifier(offset)
    if not name_end then return nil end
    name_end = offset
    comment_start = oracle:getStart(name_end)
  end
  return "return", name_start, name_end, type_start, comment_start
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
  ]]
  local optOffset = DocLineParser.parseOptionalType(oracle, offset)
  if not optOffset then return nil end
  while true do
    local sq_bracket = oracle:matchTextLiteral(optOffset, "[")
    if not sq_bracket then return optOffset end
    optOffset = oracle:matchTextLiteral(sq_bracket, "]")
    if not optOffset then return nil end
  end
end

--Starting from `offset`, match an ElementaryType that may be optional or occur several times.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseOptionalType(oracle, offset)
  --[[
  OptionalType ::= ElementaryType
                 | ElementaryType "?"
                 | "..." ElementaryType
  ]]
  local triple_dot = oracle:matchTextLiteral(offset, "...")
  if triple_dot then return DocLineParser.parseElementaryType(oracle, triple_dot) end

  local optOffset = DocLineParser.parseElementaryType(oracle, offset)
  if not optOffset then return nil end
  local q_mark = oracle:matchTextLiteral(optOffset, "?")
  return q_mark and q_mark or optOffset
end

---Starting from `offset`, match a key/value pair, where both key and type can be either a type or a literal value.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? A new offset if the matching succeeded, else `nil`.
function DocLineParser.parsePair(oracle, offset)
  --[[
  Pair ::= Key ":" Type
         | Key ":" Value
         | Type ":" Type
         | Type ":" Value
  ]]
  -- As concrete values are easier to detect, prefer matching those first.
  local optOffset = DocLineParser.parseKey(oracle, offset)
  if not optOffset then
    optOffset = DocLineParser.parseType(oracle, offset)
    if not optOffset then return nil end
  end

  local commaOffset = oracle:matchTextLiteral(optOffset, ":")
  if not commaOffset then return nil end

  optOffset = DocLineParser.parseValue(oracle, commaOffset)
  if optOffset then return optOffset end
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
        | "true"
        | "false"
        | SINGLE_WORD
        | INTEGER_LITERAL
  ]]
  local bracket = oracle:matchTextLiteral(offset, "[")
  if bracket then
    local optOffset = oracle:matchStringLiteral(bracket)
    if not optOffset then return nil end
    return oracle:matchTextLiteral(optOffset, "]")
  end

  -- "true" / "false" / SINGLE_WORD can be handled all at the same time.
  local name = oracle:matchIdentifier(offset)
  if name then return name end
  return oracle:matchIntegerLiteral(offset)
end

---Starting from `offset`, match a value type.
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseValue(oracle, offset)
  --[[
  Value ::= "true"
          | "false"
          | INTEGER_NUMBER
          | STRING_LITERAL
  ]]
  local value = oracle:matchTextLiteral(offset, "true")
  if not value then value = oracle:matchTextLiteral(offset, "false") end
  if not value then value = oracle:matchIntegerLiteral(offset) end
  if not value then value = oracle:matchStringLiteral(offset) end
  return value
end

---Starting from `offset`, match "Identifier : Type".
---@param oracle Oracle Source or truth about the text line.
---@param offset integer Offset in the line to start matching.
---@return integer? # A new offset if the matching succeeded, else `nil`.
function DocLineParser.parseParam(oracle, offset)
  --[[
  Param ::= IDENTIFIER ":" Type
  ]]
  local optOffset = oracle:matchIdentifier(offset)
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
    if not comma then return offset end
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
                   | "fun" "(" Params ")" ":" Type    -- Function definition
                   | "fun" "(" Params ")"             -- Function definition
                   | "(" Type ")"
  ]]
  -- Check for "table" to displatch to "table<KEY_TYPE, VAL_TYPE>".
  if oracle:textLiteralIsNext(offset, "table") then
    return DocLineParser.parseTypedTable(oracle, offset)
  end
  -- Check for "fun" to dispatch to "fun(..): TYPE"
  if oracle:textLiteralIsNext(offset, "fun") then
    return DocLineParser.parseTypedFunc(oracle, offset)
  end

  -- Any name is good (always assumed to be name of as type).
  -- mCovers all Lua types and user-defined types.
  local optOffset = oracle:matchIdentifier(offset)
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
  "table" "<" Type "," Type ">"
  ]]
  local optOffset = oracle:matchTextLiteral(offset, "table")
  assert(optOffset)
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, "<") end
  if optOffset then optOffset = DocLineParser.parseType(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, ",") end
  if optOffset then optOffset = DocLineParser.parseType(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, ">") end
  return offset
end

---Starting from `offset`, match "[ TypeSeuqence ]".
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
  if optOffset then optOffset = DocLineParser.parsePairSequence(oracle, optOffset) end
  if optOffset then optOffset = oracle:matchTextLiteral(optOffset, "}") end
  return offset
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
  if matchedBracket then matchedBracket = DocLineParser.parseParamSequence(oracle, matchedBracket) end
  if matchedBracket then matchedBracket = oracle:matchTextLiteral(matchedBracket, ")") end
  if not matchedBracket then return nil end

  local colon = oracle:matchTextLiteral(matchedBracket, ":")
  if colon then colon = DocLineParser.parseType(oracle, colon) end
  return colon
end
