






local ANCHOR_BYTES = 48
local BOOKMARK_EXCERPT_CHARACTERS = 72
local BOOKMARK_TOOLTIP_CHARACTERS = 240
local BOOKMARK_LIMIT_PER_BOOK = 50
local SOFT_WRAP_MIN_CHARACTERS = 72
local L = ParchmentReader.L

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function RoundMetric(value)
    return math.floor((tonumber(value) or 0) * 100 + 0.5) / 100
end

local function ContentHash(text)
    local hash = 5381
    for index = 1, #text do
        hash = (hash * 33 + text:byte(index)) % 2147483647
    end
    return hash
end

local function SnapUTF8Offset(text, rawOffset)
    local offset = Clamp(math.floor(tonumber(rawOffset) or 0), 0, #text)




    while offset > 0 do
        local nextByte = text:byte(offset + 1)
        if not nextByte or nextByte < 128 or nextByte >= 192 then
            break
        end
        offset = offset - 1
    end

    return offset
end

local function CountUTF8Characters(text)
    local count = 0
    for index = 1, #text do
        local byte = text:byte(index)
        if byte < 128 or byte >= 192 then
            count = count + 1
        end
    end
    return count
end



local function FindHeadingTitle(text, lineStart, lineEnd)
    local separator = text:byte(lineStart + 2)
    if text:byte(lineStart) ~= 35 or text:byte(lineStart + 1) ~= 35
        or (separator ~= 32 and separator ~= 9)
    then
        return nil
    end
    local titleStart, titleEnd = lineStart + 3, lineEnd - 1
    while titleStart <= titleEnd do
        local byte = text:byte(titleStart)
        if byte ~= 32 and byte ~= 9 then break end
        titleStart = titleStart + 1
    end
    while titleEnd >= titleStart do
        local byte = text:byte(titleEnd)
        if byte ~= 32 and byte ~= 9 then break end
        titleEnd = titleEnd - 1
    end
    if titleStart <= titleEnd then return titleStart, titleEnd end
end



local function IsWordByte(byte)
    return byte and (byte >= 128 or byte >= 48 and byte <= 57
        or byte >= 65 and byte <= 90 or byte >= 97 and byte <= 122 or byte == 95)
end

local function IsSpaceByte(byte)
    return byte == 32 or byte == 9 or byte == 13
end

local UTF8_FORMAT_PUNCTUATION = {
    ["«"] = true, ["»"] = true, ["“"] = true, ["”"] = true,
    ["‘"] = true, ["’"] = true, ["—"] = true, ["–"] = true,
    ["…"] = true, ["。"] = true, ["，"] = true, ["："] = true,
    ["；"] = true, ["！"] = true, ["？"] = true, ["（"] = true,
    ["）"] = true, ["「"] = true, ["」"] = true,
}

local function IsWordBefore(text, index, first)
    if index < first then return false end
    local byte = text:byte(index)
    if not byte or byte < 128 then return IsWordByte(byte) end
    local start = index
    while start > first and text:byte(start) >= 128 and text:byte(start) < 192 do
        start = start - 1
    end
    return not UTF8_FORMAT_PUNCTUATION[text:sub(start, index)]
end

local function IsWordAfter(text, index, last)
    if index > last then return false end
    local byte = text:byte(index)
    if not byte or byte < 128 then return IsWordByte(byte) end
    local finish = index
    while finish < last and text:byte(finish + 1) >= 128 and text:byte(finish + 1) < 192 do
        finish = finish + 1
    end
    return not UTF8_FORMAT_PUNCTUATION[text:sub(index, finish)]
end

local function ParseLineSpans(text, first, last, targets)
    local line = text:sub(first, last)
    local hasStars = line:find("*", 1, true) ~= nil
    local hasLinks = line:find("[[", 1, true) ~= nil
    local hasMarkers = hasStars or hasLinks or line:find("]]", 1, true) ~= nil
    if not hasStars and not hasLinks then return {}, hasMarkers end
    local regions, linkStart, nested, depth = {}, nil, false, 0
    local index = first
    while hasLinks and index < last do
        local pair = text:sub(index, index + 1)
        if pair == "[[" then
            if linkStart then
                nested, depth = true, depth + 1
            else
                linkStart, nested, depth = index, false, 1
            end
            index = index + 2
        elseif pair == "]]" and linkStart then
            depth = depth - 1
            if depth == 0 then
                local target = not nested and text:byte(linkStart - 1) ~= 91
                    and text:byte(index + 2) ~= 93
                    and targets[text:sub(linkStart + 2, index - 1)]
                regions[#regions + 1] = {
                    kind = "link", startOffset = linkStart - 1, endOffset = index + 1,
                    displayStartOffset = linkStart + 1, displayEndOffset = index - 1,
                    targetIndex = target or nil,
                }
                linkStart = nil
            end
            index = index + 2
        else
            index = index + 1
        end
    end
    if linkStart then
        regions[#regions + 1] = {startOffset = linkStart - 1, endOffset = last}
    end

    local spans, pending, regionIndex = {}, nil, 1
    index = first
    while index <= last do
        local region = regions[regionIndex]
        if region and index == region.startOffset + 1 then
            if pending then
                pending.invalid = true
            elseif region.targetIndex then
                spans[#spans + 1] = region
            end
            index = region.endOffset + 1
            regionIndex = regionIndex + 1
        elseif text:byte(index) == 42 then
            local runStart = index
            repeat index = index + 1 until index > last or text:byte(index) ~= 42
            local length = index - runStart
            local before = runStart > first and text:byte(runStart - 1) or nil
            local after = index <= last and text:byte(index) or nil
            local canOpen = length <= 2 and after and not IsSpaceByte(after)
                and not IsWordBefore(text, runStart - 1, first) and before ~= 47 and before ~= 92
                and after ~= 46 and after ~= 47 and after ~= 92
            local canClose = length <= 2 and before and not IsSpaceByte(before)
                and not IsWordAfter(text, index, last) and after ~= 47 and after ~= 92
            if pending then
                if length == pending.length and canClose then
                    if not pending.invalid then
                        spans[#spans + 1] = {
                            kind = length == 2 and "bold" or "italic",
                            startOffset = pending.start - 1, endOffset = index - 1,
                            displayStartOffset = pending.start + length - 1,
                            displayEndOffset = runStart - 1,
                        }
                    end
                    pending = nil
                else
                    pending.invalid = true
                end
            elseif canOpen then
                pending = {start = runStart, length = length}
            end
        else
            index = index + 1
        end
    end
    return spans, hasMarkers
end

local function ParseFormatting(text)
    if not text:find("*", 1, true) and not text:find("[[", 1, true)
        and not text:find("]]", 1, true) and not text:find("##", 1, true)
        and not text:find("- ", 1, true) and not text:find("> ", 1, true)
    then
        return {}, {}, {}
    end
    local headings, targets = {}, {}
    local lineStart = 1
    while lineStart <= #text do
        local lineEnd = text:find("\n", lineStart, true) or (#text + 1)
        local titleStart, titleEnd = FindHeadingTitle(text, lineStart, lineEnd)
        if titleStart then
            local title = text:sub(titleStart, titleEnd)
            headings[#headings + 1] = {
                title = title, offset = lineStart - 1,
                titleOffset = titleStart - 1, titleEndOffset = titleEnd,
                endOffset = math.min(#text, lineEnd),
            }

            if targets[title] == nil then targets[title] = #headings else targets[title] = false end
        end
        lineStart = lineEnd + 1
    end

    local lines, protected, headingIndex = {}, {}, 1
    lineStart = 1
    while lineStart <= #text do
        local lineEnd = text:find("\n", lineStart, true) or (#text + 1)
        local first, last = lineStart, lineEnd - 1
        local marker = text:byte(first)
        local blockPrefix = (marker == 45 or marker == 62) and text:byte(first + 1) == 32


        if blockPrefix or marker == 35 and text:byte(first + 1) == 35
            and (text:byte(first + 2) == 32 or text:byte(first + 2) == 9)
        then protected[first] = true end
        local heading = headings[headingIndex]
        if heading and heading.offset == first - 1 then
            headingIndex = headingIndex + 1
            protected[first] = true
        else
            local displayFirst, kind = first, "prose"
            if blockPrefix and text:sub(first + 2, last):find("%S")
            then
                kind = marker == 45 and "list" or "quote"
                displayFirst = first + 2
            end
            local spans, hasMarkers = ParseLineSpans(text, displayFirst, last, targets)
            if hasMarkers or kind ~= "prose" then protected[first] = true end
            if kind ~= "prose" or #spans > 0 then
                lines[#lines + 1] = {
                    offset = first - 1, endOffset = math.min(#text, last + 1), kind = kind,
                    displayStartOffset = displayFirst - 1, displayEndOffset = last, spans = spans,
                }
            end
        end
        lineStart = lineEnd + 1
    end
    return lines, headings, protected
end


function ParchmentReader:ParseBookFormatting(text)
    return ParseFormatting(type(text) == "string" and text or "")
end

local function ReflowLongWrappedLines(text)
    local output = {}
    local _, _, protected = ParseFormatting(text)
    local lineStart = 1

    while true do
        local lineEnd = text:find("\n", lineStart, true)
        if not lineEnd then
            output[#output + 1] = text:sub(lineStart)
            break
        end

        local line = text:sub(lineStart, lineEnd - 1)
        local nextCharacter = text:sub(lineEnd + 1, lineEnd + 1)
        output[#output + 1] = line
        if nextCharacter ~= ""
            and nextCharacter ~= "\n"
            and CountUTF8Characters(line) >= SOFT_WRAP_MIN_CHARACTERS
            and not protected[lineStart]
            and not protected[lineEnd + 1]
        then

            output[#output + 1] = " "
        else
            output[#output + 1] = "\n"
        end
        lineStart = lineEnd + 1
    end

    return table.concat(output)
end


function ParchmentReader:NormalizeLineBreakMode(mode)
    return mode == "preserve" and "preserve" or "auto"
end

function ParchmentReader:GetBookLineBreakMode(bookKey)
    local savedBooks = ParchmentReaderDB and ParchmentReaderDB.customBooks
    local saved = bookKey and savedBooks and savedBooks[bookKey]
    return self:NormalizeLineBreakMode(type(saved) == "table" and saved.lineBreaks or nil)
end

function ParchmentReader:NormalizeLayoutText(content, lineBreakMode)
    local text = type(content) == "string" and content or ""
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    if lineBreakMode == "preserve" then return text end
    return ReflowLongWrappedLines(text)
end

function ParchmentReader:GetBookLayoutText(bookKey)
    local book = bookKey and self.books and self.books[bookKey]
    return self:NormalizeLayoutText(
        book and book.content,
        self:GetBookLineBreakMode(bookKey))
end




local function GetBookParsedFormatting(self, bookKey)
    local book = bookKey and self.books and self.books[bookKey]
    if not book then return {}, {} end
    local source = type(book.content) == "string" and book.content or ""
    if book._readingContentsSource ~= source or not book._readingFormatting then
        local text = self:NormalizeLayoutText(source, "preserve")
        book._readingFormatting, book._readingContents = ParseFormatting(text)
        book._readingContentsSource = source
    end
    return book._readingFormatting, book._readingContents
end

function ParchmentReader:GetBookContents(bookKey)
    local _, headings = GetBookParsedFormatting(self, bookKey)
    return headings
end

function ParchmentReader:GetBookFormatting(bookKey)
    return (GetBookParsedFormatting(self, bookKey))
end



function ParchmentReader:GetVisibleBookText(text)
    text = type(text) == "string" and text or ""
    local layout = self.readerLayoutMetrics
    if layout and layout.content == text and layout.visibleText then
        return layout.visibleText, layout.visibleSegments
    end
    local lines, headings = ParseFormatting(text)
    local output, segments, cursor, outputOffset = {}, {}, 0, 0
    local function Copy(first, last)
        if last <= first then return end
        output[#output + 1] = text:sub(first + 1, last)
        segments[#segments + 1] = {
            startOffset = first, endOffset = last,
            displayStartOffset = outputOffset, displayEndOffset = outputOffset + last - first,
        }
        outputOffset = outputOffset + last - first
    end
    local function Hide(first, last)
        Copy(cursor, first)
        cursor = last
    end
    local lineIndex, headingIndex = 1, 1
    while lineIndex <= #lines or headingIndex <= #headings do
        local line, heading = lines[lineIndex], headings[headingIndex]
        if heading and (not line or heading.offset < line.offset) then
            Hide(heading.offset, heading.titleOffset)

            Hide(heading.titleEndOffset, heading.endOffset -
                (text:byte(heading.endOffset) == 10 and 1 or 0))
            headingIndex = headingIndex + 1
        else
            Hide(line.offset, line.displayStartOffset)
            for _, span in ipairs(line.spans) do
                Hide(span.startOffset, span.displayStartOffset)
                Hide(span.displayEndOffset, span.endOffset)
            end
            lineIndex = lineIndex + 1
        end
    end
    Copy(cursor, #text)
    local visible = table.concat(output)
    if layout and layout.content == text then
        layout.visibleText, layout.visibleSegments = visible, segments
    end
    return visible, segments
end

function ParchmentReader:SnapReadingOffset(content, offset)
    return SnapUTF8Offset(content, offset)
end

function ParchmentReader:GetContentRevision(book)
    local source = type(book.content) == "string" and book.content or ""

    if book._readingRevisionSource ~= source then
        book._readingRevisionSource = source
        book._readingRevision = string.format("%d:%d", ContentHash(source), #source)
    end

    return book._readingRevision
end

function ParchmentReader:BuildLayoutDescriptor(frame, book)
    local measureText = frame.readerMeasureText

    return {
        bookKey = self.currentBook or "",
        contentRevision = self:GetContentRevision(book),
        lineBreaks = self:GetBookLineBreakMode(self.currentBook),
        width = RoundMetric(frame.readerTextWidth or measureText:GetWidth()),
        height = RoundMetric(frame.contentScroll:GetHeight()),
        font = ParchmentReaderDB.fontName or "QuestFont",
        fontSize = tonumber(ParchmentReaderDB.fontSize) or 14,
        spacing = RoundMetric(measureText:GetSpacing()),
        scale = RoundMetric(frame:GetEffectiveScale()),
    }
end

function ParchmentReader:BuildLayoutSignature(descriptor)
    return table.concat({
        descriptor.contentRevision,
        descriptor.lineBreaks or "auto",
        descriptor.width,
        descriptor.height,
        descriptor.font,
        descriptor.fontSize,
        descriptor.spacing,
        descriptor.scale,
    }, "|")
end

function ParchmentReader:BuildLayoutKey(descriptor)
    return descriptor.bookKey .. "|" .. self:BuildLayoutSignature(descriptor)
end

function ParchmentReader:DescribeLayoutChange(previous, current)
    if not previous then return "initial-layout" end
    if previous.bookKey ~= current.bookKey then return "book-changed" end
    if previous.contentRevision ~= current.contentRevision then return "content-changed" end
    if previous.lineBreaks ~= current.lineBreaks then return "line-breaks-changed" end
    if previous.width ~= current.width then return "width-changed" end
    if previous.height ~= current.height then return "height-changed" end
    if previous.font ~= current.font then return "font-changed" end
    if previous.fontSize ~= current.fontSize then return "font-size-changed" end
    if previous.spacing ~= current.spacing then return "spacing-changed" end
    if previous.scale ~= current.scale then return "scale-changed" end
    return "unchanged"
end

local function BuildAnchor(content, offset)
    local startOffset = SnapUTF8Offset(content, math.max(0, offset - ANCHOR_BYTES))
    local endOffset = SnapUTF8Offset(content, math.min(#content, offset + ANCHOR_BYTES))

    return content:sub(startOffset + 1, offset),
        content:sub(offset + 1, endOffset),
        startOffset
end

local function BuildAnchoredPosition(content, offset)
    local safeOffset = SnapUTF8Offset(content, offset)
    local before, after = BuildAnchor(content, safeOffset)
    return {
        version = 1,
        offset = safeOffset,
        progress = #content > 0 and safeOffset / #content or 0,
        contentLength = #content,
        before = before,
        after = after,
    }
end

function ParchmentReader:SaveReadingPosition(
    bookKey,
    content,
    offset,
    page,
    totalPages,
    layoutSignature)
    if not ParchmentReaderDB or not bookKey then return end

    local safeOffset = SnapUTF8Offset(content, offset)
    ParchmentReaderDB.bookPositions = ParchmentReaderDB.bookPositions or {}
    local position = ParchmentReaderDB.bookPositions[bookKey]
    if type(position) == "table"
        and position.version == 1
        and position.offset == safeOffset
        and position.contentLength == #content
        and position.page == page
        and position.totalPages == totalPages
        and position.layoutSignature == layoutSignature
    then
        position.updatedAt = time()
        return
    end

    local anchoredPosition = BuildAnchoredPosition(content, safeOffset)
    if type(position) ~= "table" then
        position = {}
        ParchmentReaderDB.bookPositions[bookKey] = position
    end

    position.version = anchoredPosition.version
    position.offset = anchoredPosition.offset
    position.progress = anchoredPosition.progress
    position.contentLength = anchoredPosition.contentLength
    position.before = anchoredPosition.before
    position.after = anchoredPosition.after
    position.page = page
    position.totalPages = totalPages
    position.layoutSignature = layoutSignature
    position.updatedAt = time()
end

function ParchmentReader:ResolveReadingPosition(content, position)
    if type(position) ~= "table" or position.version ~= 1 then
        return nil
    end

    local fallbackOffset
    if type(position.offset) == "number" then
        fallbackOffset = position.offset
    elseif type(position.progress) == "number" then
        fallbackOffset = #content * Clamp(position.progress, 0, 1)
    else
        return nil
    end
    fallbackOffset = SnapUTF8Offset(content, fallbackOffset)

    local before = type(position.before) == "string" and position.before or ""
    local after = type(position.after) == "string" and position.after or ""
    local anchor = before .. after
    if anchor == "" then
        return fallbackOffset
    end



    if #before <= fallbackOffset
        and content:sub(fallbackOffset - #before + 1, fallbackOffset) == before
        and content:sub(fallbackOffset + 1, fallbackOffset + #after) == after
    then
        return fallbackOffset
    end

    local bestOffset
    local bestDistance
    local searchAt = 1
    while true do
        local matchStart = content:find(anchor, searchAt, true)
        if not matchStart then break end

        local candidate = SnapUTF8Offset(content, matchStart - 1 + #before)
        local distance = math.abs(candidate - fallbackOffset)
        if not bestDistance or distance < bestDistance then
            bestOffset = candidate
            bestDistance = distance
        end
        searchAt = matchStart + 1
    end

    return bestOffset or fallbackOffset
end

function ParchmentReader:GetSavedReadingPosition(bookKey)
    local positions = ParchmentReaderDB and ParchmentReaderDB.bookPositions
    if not positions then return nil end
    return positions[bookKey]
end

function ParchmentReader:GetSavedReadingOffset(bookKey, content)
    return self:ResolveReadingPosition(
        content,
        self:GetSavedReadingPosition(bookKey))
end

local function GetBookmarkList(bookKey, create)
    if not ParchmentReaderDB or not bookKey then return nil end
    if create then
        ParchmentReaderDB.bookmarks = ParchmentReaderDB.bookmarks or {}
    end

    local bookmarks = ParchmentReaderDB.bookmarks
    if not bookmarks then return nil end
    if create and type(bookmarks[bookKey]) ~= "table" then
        bookmarks[bookKey] = {}
    end
    return bookmarks[bookKey]
end

local function NextBookmarkName(bookmarks)
    local highest = 0
    for _, bookmark in ipairs(bookmarks) do
        local number = type(bookmark) == "table"
            and (bookmark.autoNameIndex
                or type(bookmark.name) == "string"
                    and bookmark.name:match("^Bookmark (%d+)$"))
        highest = math.max(highest, tonumber(number) or 0)
    end
    local index = highest + 1
    return string.format(L["Bookmark %d"], index), index
end

local function NextBookmarkId(bookmarks)
    local base = tostring(time())
    local candidate = base
    local suffix = 1

    while true do
        local available = true
        for _, bookmark in ipairs(bookmarks) do
            if type(bookmark) == "table" and bookmark.id == candidate then
                available = false
                break
            end
        end
        if available then return candidate end
        suffix = suffix + 1
        candidate = base .. "-" .. suffix
    end
end

local function FindBookmark(bookmarks, selector)
    if selector == nil then return nil end
    for index, bookmark in ipairs(bookmarks or {}) do
        if type(bookmark) == "table" and (bookmark == selector
            or type(selector) ~= "table" and bookmark.id == selector)
        then
            return bookmark, index
        end
    end
end

function ParchmentReader:GetBookmarks(bookKey)
    return GetBookmarkList(bookKey, false) or {}
end

function ParchmentReader:GetBookmarkLimit()
    return BOOKMARK_LIMIT_PER_BOOK
end

function ParchmentReader:GetBookmarksByPosition(bookKey, content)
    local entries = {}
    for index, bookmark in ipairs(self:GetBookmarks(bookKey)) do
        entries[#entries + 1] = {
            bookmark = bookmark,
            index = index,
            offset = type(content) == "string"
                and self:ResolveBookmarkOffset(content, bookmark) or nil,
        }
    end
    table.sort(entries, function(left, right)
        if left.offset ~= right.offset then
            if left.offset == nil then return false end
            if right.offset == nil then return true end
            return left.offset < right.offset
        end
        return left.index < right.index
    end)
    local bookmarks = {}
    for index, entry in ipairs(entries) do bookmarks[index] = entry.bookmark end
    return bookmarks
end

function ParchmentReader:FindBookmarkAtOffset(bookKey, content, offset)
    if type(content) ~= "string" or content == "" then return nil end
    local safeOffset = SnapUTF8Offset(content, offset)
    for _, bookmark in ipairs(self:GetBookmarks(bookKey)) do
        if type(bookmark) == "table"
            and self:ResolveBookmarkOffset(content, bookmark) == safeOffset
        then
            local before = type(bookmark.before) == "string" and bookmark.before or ""
            local after = type(bookmark.after) == "string" and bookmark.after or ""
            if before .. after ~= "" then


                if #before <= safeOffset
                    and content:sub(safeOffset - #before + 1, safeOffset) == before
                    and content:sub(safeOffset + 1, safeOffset + #after) == after
                then
                    return bookmark
                end
            elseif bookmark.contentLength == #content
                and bookmark.offset == safeOffset
            then
                return bookmark
            end
        end
    end
end

function ParchmentReader:AddBookmark(bookKey, content, offset)
    if type(content) ~= "string" or content == "" then
        return nil, "empty"
    end

    local bookmarks = GetBookmarkList(bookKey, true)
    if not bookmarks then return nil, "unavailable" end
    local existing = self:FindBookmarkAtOffset(bookKey, content, offset)
    if existing then return existing, "existing" end
    if #bookmarks >= BOOKMARK_LIMIT_PER_BOOK then
        return nil, "limit"
    end

    local anchoredPosition = BuildAnchoredPosition(content, offset)
    anchoredPosition.id = NextBookmarkId(bookmarks)
    anchoredPosition.name, anchoredPosition.autoNameIndex =
        NextBookmarkName(bookmarks)
    anchoredPosition.createdAt = time()
    bookmarks[#bookmarks + 1] = anchoredPosition
    return anchoredPosition
end

function ParchmentReader:ResolveBookmarkOffset(content, bookmark)
    if type(bookmark) ~= "table" then return nil end

    if type(bookmark.progress) == "number"
        and type(bookmark.contentLength) == "number"
        and bookmark.contentLength ~= #content
    then
        return self:ResolveReadingPosition(content, {
            version = bookmark.version,
            progress = bookmark.progress,
            before = bookmark.before,
            after = bookmark.after,
        })
    end

    return self:ResolveReadingPosition(content, bookmark)
end

function ParchmentReader:RefreshBookmarkAnchor(content, bookmark, offset)
    if type(bookmark) ~= "table" then return end
    local anchoredPosition = BuildAnchoredPosition(content, offset)
    bookmark.version = anchoredPosition.version
    bookmark.offset = anchoredPosition.offset
    bookmark.progress = anchoredPosition.progress
    bookmark.contentLength = anchoredPosition.contentLength
    bookmark.before = anchoredPosition.before
    bookmark.after = anchoredPosition.after
    bookmark.updatedAt = time()
end



function ParchmentReader:ReanchorReadingState(bookKey, oldContent, newContent)
    if not ParchmentReaderDB or not bookKey
        or type(oldContent) ~= "string" or type(newContent) ~= "string"
    then
        return
    end

    local function Reanchor(record, offset)
        if offset == nil then return end
        local anchored = BuildAnchoredPosition(newContent, offset)
        record.offset = anchored.offset
        record.progress = anchored.progress
        record.contentLength = anchored.contentLength
        record.before = anchored.before
        record.after = anchored.after
    end

    local position = ParchmentReaderDB.bookPositions
        and ParchmentReaderDB.bookPositions[bookKey]
    if type(position) == "table" and position.version == 1 then
        Reanchor(position, self:ResolveReadingPosition(oldContent, position))
    end

    local bookmarks = GetBookmarkList(bookKey, false)
    if type(bookmarks) == "table" then
        for _, bookmark in ipairs(bookmarks) do
            if type(bookmark) == "table" and bookmark.version == 1 then
                Reanchor(bookmark, self:ResolveBookmarkOffset(oldContent, bookmark))
            end
        end
    end
end

function ParchmentReader:GetBookmarkExcerpt(content, bookmark, characterLimit, indicateContinuation)
    local offset = self:ResolveBookmarkOffset(content, bookmark)
    if offset == nil then return "" end



    local visible, segments = self:GetVisibleBookText(content)
    if visible ~= content then
        local low, high = 1, #segments + 1
        while low < high do
            local mid = math.floor((low + high) / 2)
            if segments[mid].endOffset <= offset then low = mid + 1 else high = mid end
        end
        local segment = segments[low]
        offset = segment and segment.displayStartOffset + math.max(0, offset - segment.startOffset)
            or #visible
        content = visible
    end


    local limit = Clamp(math.floor(tonumber(characterLimit)
        or BOOKMARK_EXCERPT_CHARACTERS), 1, BOOKMARK_TOOLTIP_CHARACTERS)
    local excerptStart = offset
    local excerptEnd = offset
    for _ = 1, limit do
        if excerptEnd >= #content then break end
        excerptEnd = excerptEnd + 1
        while excerptEnd < #content do
            local byte = content:byte(excerptEnd + 1)
            if byte < 128 or byte >= 192 then break end
            excerptEnd = excerptEnd + 1
        end
    end
    if excerptEnd <= excerptStart then
        for _ = 1, limit do
            if excerptStart <= 0 then break end
            excerptStart = SnapUTF8Offset(content, excerptStart - 1)
        end
    end

    local excerpt = content:sub(excerptStart + 1, excerptEnd)
    excerpt = strtrim(excerpt:gsub("%s+", " "))
    if excerpt == "" then return L["End of book"] end
    if indicateContinuation and content:find("%S", excerptEnd + 1) then
        if not content:sub(excerptEnd, excerptEnd):match("%s")
            and not content:sub(excerptEnd + 1, excerptEnd + 1):match("%s")
        then
            local wholeWords = excerpt:match("^(.*) %S+$")


            if wholeWords
                and CountUTF8Characters(wholeWords) >= CountUTF8Characters(excerpt) / 2
            then
                excerpt = wholeWords
            end
        end
        excerpt = excerpt .. "…"
    end
    return excerpt
end

function ParchmentReader:RenameBookmark(bookKey, selector, name)
    local bookmarks = GetBookmarkList(bookKey, false)
    local bookmark = FindBookmark(bookmarks, selector)
    local safeName = type(name) == "string" and strtrim(name) or ""
    if not bookmark or safeName == "" then return false end

    bookmark.name = safeName
    bookmark.updatedAt = time()
    return true
end

function ParchmentReader:DeleteBookmark(bookKey, selector)
    local bookmarks = GetBookmarkList(bookKey, false)
    local bookmark, index = FindBookmark(bookmarks, selector)
    if not bookmark then return nil end

    table.remove(bookmarks, index)
    if #bookmarks == 0 and ParchmentReaderDB.bookmarks then
        ParchmentReaderDB.bookmarks[bookKey] = nil
    end
    return bookmark, index
end

function ParchmentReader:RestoreBookmark(bookKey, bookmark, index)
    if type(bookmark) ~= "table" then return false end
    local bookmarks = GetBookmarkList(bookKey, true)
    if not bookmarks then return false end
    if #bookmarks >= BOOKMARK_LIMIT_PER_BOOK then return false end

    local insertAt = Clamp(math.floor(tonumber(index) or (#bookmarks + 1)), 1, #bookmarks + 1)
    table.insert(bookmarks, insertAt, bookmark)
    return true
end

function ParchmentReader:MoveReadingPosition(oldKey, newKey)
    local positions = ParchmentReaderDB and ParchmentReaderDB.bookPositions
    if oldKey == newKey then return end

    if self.InvalidateReaderLayoutCache then
        self:InvalidateReaderLayoutCache(oldKey)
        self:InvalidateReaderLayoutCache(newKey)
    end
    if positions then
        positions[newKey] = positions[oldKey]
        positions[oldKey] = nil
    end

    local bookmarks = ParchmentReaderDB and ParchmentReaderDB.bookmarks
    if bookmarks then
        bookmarks[newKey] = bookmarks[oldKey]
        bookmarks[oldKey] = nil
    end
end

function ParchmentReader:DeleteReadingPosition(bookKey)
    if self.InvalidateReaderLayoutCache then
        self:InvalidateReaderLayoutCache(bookKey)
    end

    local positions = ParchmentReaderDB and ParchmentReaderDB.bookPositions
    if positions then
        positions[bookKey] = nil
    end

    local bookmarks = ParchmentReaderDB and ParchmentReaderDB.bookmarks
    if bookmarks then
        bookmarks[bookKey] = nil
    end
end
