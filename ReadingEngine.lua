


local CHUNK_TARGET_BYTES = 1800
local CHUNK_MIN_BYTES = 900
local TEXT_POOL_SIZE = 32


local CONTENT_PADDING_TOP = ParchmentReader.Theme.metrics.contentInsetY + 4
local CONTENT_PADDING_BOTTOM = ParchmentReader.Theme.metrics.contentInsetY + 8
    - ParchmentReader.Theme.metrics.contentFooterGap
local VIRTUAL_BUFFER_VIEWPORTS = 0.25
local RESIZE_DEBOUNCE_SECONDS = 0.12
local SMOOTH_SCROLL_SPEED = 14
local WHEEL_LINE_COUNT = 4
local LAYOUT_CACHE_LIMIT = 2
local SEARCH_MATCH_COLOR_END = "|r"
local RETURN_TO_BEGINNING_POPUP = "PARCHMENTREADER_RETURN_TO_BEGINNING"
local GO_TO_END_POPUP = "PARCHMENTREADER_GO_TO_END"
local L = ParchmentReader.L

local readerFontObjects = {}

StaticPopupDialogs[RETURN_TO_BEGINNING_POPUP] = {
    text = L["Go to the beginning?\n\nYour saved reading position will move to the start."],
    button1 = L["Go to Beginning"],
    button2 = L["Cancel"],
    OnAccept = function(dialog, data)
        if ParchmentReader.returnToBeginningPopup == dialog then
            ParchmentReader.returnToBeginningPopup = nil
        end

        local frame = ParchmentReaderFrame
        local layout = ParchmentReader.readerLayoutMetrics
        if type(data) ~= "table"
            or not frame
            or not frame:IsShown()
            or ParchmentReader.currentBook ~= data.bookKey
            or not ParchmentReader.books[data.bookKey]
            or not layout
            or layout.bookKey ~= data.bookKey
        then
            return
        end

        ParchmentReader:ScrollReaderToStart()
    end,
    OnCancel = function(dialog)
        if ParchmentReader.returnToBeginningPopup == dialog then
            ParchmentReader.returnToBeginningPopup = nil
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

StaticPopupDialogs[GO_TO_END_POPUP] = {
    text = L["Go to the end?\n\nYour saved reading position will move to the end."],
    button1 = L["Go to End"],
    button2 = L["Cancel"],
    OnAccept = function(dialog, data)
        if ParchmentReader.goToEndPopup == dialog then
            ParchmentReader.goToEndPopup = nil
        end

        local frame = ParchmentReaderFrame
        local layout = ParchmentReader.readerLayoutMetrics
        if type(data) ~= "table"
            or not frame
            or not frame:IsShown()
            or ParchmentReader.currentBook ~= data.bookKey
            or not ParchmentReader.books[data.bookKey]
            or not layout
            or layout.bookKey ~= data.bookKey
        then
            return
        end

        ParchmentReader:ScrollReaderToEnd()
    end,
    OnCancel = function(dialog)
        if ParchmentReader.goToEndPopup == dialog then
            ParchmentReader.goToEndPopup = nil
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function RefreshJumpPopupLocalization()
    local beginningPopup = StaticPopupDialogs[RETURN_TO_BEGINNING_POPUP]
    beginningPopup.text =
        L["Go to the beginning?\n\nYour saved reading position will move to the start."]
    beginningPopup.button1 = L["Go to Beginning"]
    beginningPopup.button2 = L["Cancel"]

    local endPopup = StaticPopupDialogs[GO_TO_END_POPUP]
    endPopup.text =
        L["Go to the end?\n\nYour saved reading position will move to the end."]
    endPopup.button1 = L["Go to End"]
    endPopup.button2 = L["Cancel"]
end

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function RemoveCachedLayoutKey(order, layoutKey)
    for index = #order, 1, -1 do
        if order[index] == layoutKey then
            table.remove(order, index)
            return
        end
    end
end

function ParchmentReader:CacheCurrentReaderLayout()
    local layout = self.readerLayoutMetrics
    if not layout or not layout.layoutKey then return end

    self.readerLayoutCache = self.readerLayoutCache or {}
    self.readerLayoutCacheOrder = self.readerLayoutCacheOrder or {}
    RemoveCachedLayoutKey(self.readerLayoutCacheOrder, layout.layoutKey)
    layout.visibleChunkStart = nil
    layout.visibleChunkEnd = nil
    self.readerLayoutCache[layout.layoutKey] = layout
    self.readerLayoutCacheOrder[#self.readerLayoutCacheOrder + 1] = layout.layoutKey

    while #self.readerLayoutCacheOrder > LAYOUT_CACHE_LIMIT do
        local oldestKey = table.remove(self.readerLayoutCacheOrder, 1)
        self.readerLayoutCache[oldestKey] = nil
    end
end

function ParchmentReader:TakeCachedReaderLayout(layoutKey, content)
    local cache = self.readerLayoutCache
    local order = self.readerLayoutCacheOrder
    local layout = cache and cache[layoutKey]
    if layout and layout.content ~= content then
        cache[layoutKey] = nil
        RemoveCachedLayoutKey(order, layoutKey)
        layout = nil
    end
    if not layout then
        self.readerLayoutCacheMisses = (self.readerLayoutCacheMisses or 0) + 1
        return nil
    end

    cache[layoutKey] = nil
    RemoveCachedLayoutKey(order, layoutKey)
    layout.visibleChunkStart = nil
    layout.visibleChunkEnd = nil
    layout.lastCommittedScroll = nil
    layout.layoutCacheReused = true
    self.readerLayoutCacheHits = (self.readerLayoutCacheHits or 0) + 1
    return layout
end

function ParchmentReader:InvalidateReaderLayoutCache(bookKey)
    local cache = self.readerLayoutCache
    local order = self.readerLayoutCacheOrder
    if not cache or not order then return end

    for index = #order, 1, -1 do
        local layoutKey = order[index]
        local layout = cache[layoutKey]
        if layout and layout.bookKey == bookKey then
            cache[layoutKey] = nil
            table.remove(order, index)
        end
    end
end

function ParchmentReader:GetReaderLayoutCacheDiagnostics()
    local order = self.readerLayoutCacheOrder or {}
    return #order,
        LAYOUT_CACHE_LIMIT,
        self.readerLayoutCacheHits or 0,
        self.readerLayoutCacheMisses or 0
end

local function NextUTF8Offset(text, offset)
    if offset >= #text then return #text end

    local leadByte = text:byte(offset + 1)
    local length = 1
    if leadByte and leadByte >= 240 then
        length = 4
    elseif leadByte and leadByte >= 224 then
        length = 3
    elseif leadByte and leadByte >= 192 then
        length = 2
    end

    return math.min(#text, offset + length)
end

local function FindLastSeparator(content, searchStart, searchEnd, separator)
    local lastEnd
    local searchAt = searchStart

    while searchAt <= searchEnd do
        local matchStart = content:find(separator, searchAt, true)
        if not matchStart then break end

        local matchEnd = matchStart + #separator - 1
        if matchEnd > searchEnd then break end

        lastEnd = matchEnd
        searchAt = matchStart + 1
    end

    return lastEnd
end

local function FindChunkEnd(content, startOffset, limit)
    limit = limit or #content
    local maximum = math.min(limit, startOffset + CHUNK_TARGET_BYTES)
    maximum = ParchmentReader:SnapReadingOffset(content, maximum)
    if maximum >= limit then return limit end

    local minimum = math.min(maximum, startOffset + CHUNK_MIN_BYTES)
    local searchStart = minimum + 1
    local chunkEnd = FindLastSeparator(content, searchStart, maximum, "\n\n")
        or FindLastSeparator(content, searchStart, maximum, "\n")

    if not chunkEnd then
        for byteIndex = maximum, searchStart, -1 do
            local byte = content:byte(byteIndex)
            if byte == 32 or byte == 9 then
                chunkEnd = byteIndex
                break
            end
        end
    end

    chunkEnd = chunkEnd or maximum
    if chunkEnd <= startOffset then
        chunkEnd = NextUTF8Offset(content, startOffset)
    end

    return chunkEnd
end

local function SplitIntoChunks(content, headings, lines, frame, descriptor)
    local chunks = {}
    local startOffset = 0
    local function AppendBody(endOffset, beforeHeading)
        local displayEnd = endOffset
        if beforeHeading then
            while displayEnd > startOffset and content:byte(displayEnd) == 10 do
                displayEnd = displayEnd - 1
            end
        end
        local trailingBreaks = endOffset - displayEnd
        while startOffset < endOffset do
            local chunkEnd = startOffset < displayEnd
                and FindChunkEnd(content, startOffset, displayEnd) or displayEnd
            if chunkEnd == displayEnd then chunkEnd = endOffset end
            local chunk = {
                startOffset = startOffset,
                endOffset = chunkEnd,
                text = content:sub(startOffset + 1, chunkEnd),
            }



            if trailingBreaks > 0 and chunkEnd == endOffset then
                chunk.displayEndOffset = displayEnd
                chunk.blankRowsBeforeHeading = trailingBreaks
                    - (displayEnd > startOffset and 1 or 0)
            end
            chunks[#chunks + 1] = chunk
            startOffset = chunkEnd
        end
    end

    local measure, formattedLineHeight
    if #lines > 0 then
        measure, formattedLineHeight = ParchmentReader.FormattedText:Measurer(frame, descriptor)
    end
    local lineIndex = 1
    local function AppendFormattedBefore(limit)
        while lines[lineIndex] and lines[lineIndex].offset < limit do
            local line = lines[lineIndex]
            AppendBody(line.offset, true)
            ParchmentReader.FormattedText:AppendRows(chunks, content, line, descriptor, measure)
            startOffset = line.endOffset
            lineIndex = lineIndex + 1
        end
    end
    for _, heading in ipairs(headings) do
        AppendFormattedBefore(heading.offset)
        AppendBody(heading.offset, true)
        while startOffset < heading.endOffset do
            local displayStart = math.max(startOffset, heading.titleOffset)
            local chunkEnd = FindChunkEnd(content, displayStart, heading.titleEndOffset)
            if chunkEnd == heading.titleEndOffset then chunkEnd = heading.endOffset end
            chunks[#chunks + 1] = {
                startOffset = startOffset,
                endOffset = chunkEnd,
                text = content:sub(startOffset + 1, chunkEnd),
                isHeading = true,
                headingOffset = heading.offset,
                headingTitleOffset = heading.titleOffset,
                displayStartOffset = displayStart,
                displayEndOffset = math.min(chunkEnd, heading.titleEndOffset),
            }
            startOffset = chunkEnd
        end
    end
    AppendFormattedBefore(#content)
    AppendBody(#content, false)

    return chunks, formattedLineHeight
end

local function GetChunkDisplayText(chunk, localOffset)
    local displayStart = chunk.displayStartOffset or chunk.startOffset
    local displayEnd = chunk.displayEndOffset or chunk.endOffset
    if localOffset then displayEnd = math.min(displayEnd, chunk.startOffset + localOffset) end
    return chunk.text:sub(displayStart - chunk.startOffset + 1, displayEnd - chunk.startOffset)
end

local function ConfigureReaderText(fontString)
    fontString:SetJustifyH("LEFT")
    fontString:SetJustifyV("TOP")
    fontString:SetNonSpaceWrap(true)
    local color = ParchmentReader.Theme:Get("text", "primary")
    ParchmentReader.Theme:BindColor(fontString, "SetTextColor", color)
end

local function HideTextPool(frame)
    if frame.formatPool then ParchmentReader.FormattedText:Reset(frame) end
    for _, fontString in ipairs(frame.readerTextPool) do
        fontString:Hide()
        fontString:SetText("")
        fontString.chunkIndex = nil
        if fontString.headingWeight then
            fontString.headingWeight:Hide()
            fontString.headingWeight:SetText("")
        end
    end
end

local function GetReaderFontObject(fontName, fontSize)
    local cacheKey = fontName:gsub("[^%w]", "_")
    local fontObject = readerFontObjects[fontName]

    if not fontObject then
        fontObject = CreateFont("ParchmentReaderContinuousFont_" .. cacheKey)
        readerFontObjects[fontName] = fontObject
    end

    if fontName:match("%.TTF$") then
        fontObject:SetFont("Fonts\\" .. fontName, fontSize, "")
    else
        local sourceFont = _G[fontName] or _G.ChatFontNormal
        fontObject:CopyFontObject(sourceFont)
        fontObject:SetFontHeight(fontSize)
    end

    return fontObject
end

function ParchmentReader:ApplyFontTo(fontString)
    local fontName = ParchmentReaderDB.fontName or "ChatFontNormal"
    local fontSize = tonumber(ParchmentReaderDB.fontSize) or 14
    local fontObject = GetReaderFontObject(fontName, fontSize)
    fontString:SetFontObject(fontObject)

    fontString:SetSpacing(self:NormalizeReaderLineSpacing(ParchmentReaderDB.readerLineSpacing))
    ParchmentReader.Theme:ApplyTextShadow(fontString, fontObject)
    if fontString.headingWeight then self:ApplyFontTo(fontString.headingWeight) end
end

local function CreateReaderPoolText(frame, width)
    local fontString = frame.contentChild:CreateFontString(nil, "OVERLAY")
    fontString:SetWidth(width)
    ConfigureReaderText(fontString)
    ParchmentReader:ApplyFontTo(fontString)
    fontString:Hide()
    return fontString
end

function ParchmentReader:InitializeReaderTextObjects(frame)
    local contentChild = frame.contentChild
    local initialWidth = math.max(1, contentChild:GetWidth() - 16)
    frame.readerTextWidth = initialWidth
    frame.readerTextPool = {}

    local measureText = contentChild:CreateFontString(nil, "OVERLAY")
    measureText:SetPoint("TOPLEFT", contentChild, "TOPLEFT", 8, -CONTENT_PADDING_TOP)
    measureText:SetWidth(initialWidth)
    measureText:SetAlpha(0)
    ConfigureReaderText(measureText)
    self:ApplyFontTo(measureText)
    frame.readerMeasureText = measureText

    local message = contentChild:CreateFontString(nil, "OVERLAY")
    message:SetPoint("TOPLEFT", contentChild, "TOPLEFT", 8, -CONTENT_PADDING_TOP)
    message:SetWidth(initialWidth)
    ConfigureReaderText(message)
    self:ApplyFontTo(message)
    frame.readerMessage = message

    for index = 1, TEXT_POOL_SIZE do
        frame.readerTextPool[index] = CreateReaderPoolText(frame, initialWidth)
    end
end

local function MeasureTextHeight(frame, text)
    local measureText = frame.readerMeasureText
    measureText:SetText(text)
    local height = measureText:GetStringHeight() or 0
    measureText:SetText("")
    return height
end

local function ValidateChunks(content, chunks)
    local expectedStart = 0
    for _, chunk in ipairs(chunks) do
        if chunk.startOffset ~= expectedStart
            or chunk.endOffset <= chunk.startOffset
            or chunk.endOffset ~= ParchmentReader:SnapReadingOffset(
                content,
                chunk.endOffset)
            or chunk.text ~= content:sub(chunk.startOffset + 1, chunk.endOffset)
        then
            return false
        end
        expectedStart = chunk.endOffset
    end
    return expectedStart == #content
end

local function CanReuseChunkMeasurements(previousLayout, content, descriptor)
    if not previousLayout or previousLayout.content ~= content then return false end
    local previous = previousLayout.descriptor
    return previous.contentRevision == descriptor.contentRevision
        and previous.width == descriptor.width
        and previous.font == descriptor.font
        and previous.fontSize == descriptor.fontSize
        and previous.spacing == descriptor.spacing
        and previous.scale == descriptor.scale
end

local function BuildChunkLayout(
    frame,
    content,
    descriptor,
    layoutKey,
    layoutSignature,
    previousLayout)
    if CanReuseChunkMeasurements(previousLayout, content, descriptor) then
        return {
            bookKey = ParchmentReader.currentBook,
            content = content,
            descriptor = descriptor,
            layoutKey = layoutKey,
            layoutSignature = layoutSignature,
            chunks = previousLayout.chunks,
            chunkCount = previousLayout.chunkCount,
            lineHeight = previousLayout.lineHeight,
            totalHeight = previousLayout.totalHeight,
            poolSize = TEXT_POOL_SIZE,
            heightCacheReused = true,
            chunkIntegrity = previousLayout.chunkIntegrity,
        }
    end

    local headings = ParchmentReader:GetBookContents(ParchmentReader.currentBook)
    local lines = ParchmentReader:GetBookFormatting(ParchmentReader.currentBook)
    local chunks, formattedLineHeight = SplitIntoChunks(content, headings, lines, frame, descriptor)
    local lineHeight = math.max(1, MeasureTextHeight(frame, "Ag"))


    local spacing = math.max(0, tonumber(descriptor.spacing) or 0)
    local top = 0
    local hasTextRows = false

    for index, chunk in ipairs(chunks) do
        local displayText = not chunk.parts and GetChunkDisplayText(chunk)
        if chunk.quote and chunks[index + 1] and chunks[index + 1].quote then
            chunk.quoteGap = spacing
        end
        local blankGapOnly = chunk.blankRowsBeforeHeading and displayText == ""
        if hasTextRows and not blankGapOnly then top = top + spacing end
        chunk.top = top
        chunk.height = chunk.parts and math.max(lineHeight, formattedLineHeight or 0) or blankGapOnly and 0
            or math.max(lineHeight, MeasureTextHeight(frame, displayText))
        chunk.bottom = chunk.top + chunk.height
        top = chunk.bottom + (chunk.blankRowsBeforeHeading or 0) * (lineHeight + spacing)
        if not blankGapOnly then hasTextRows = true end
    end

    return {
        bookKey = ParchmentReader.currentBook,
        content = content,
        descriptor = descriptor,
        layoutKey = layoutKey,
        layoutSignature = layoutSignature,
        chunks = chunks,
        chunkCount = #chunks,
        lineHeight = lineHeight,
        totalHeight = top,
        poolSize = TEXT_POOL_SIZE,
        chunkIntegrity = ValidateChunks(content, chunks),
    }
end

local function FindChunkForY(layout, contentY)
    local chunks = layout.chunks
    if #chunks == 0 then return nil end

    local low = 1
    local high = #chunks
    while low < high do
        local middle = math.floor((low + high) / 2)
        if contentY < chunks[middle].bottom then
            high = middle
        else
            low = middle + 1
        end
    end

    return low
end

local function FindChunkForOffset(layout, offset)
    local chunks = layout.chunks
    if #chunks == 0 then return nil end

    local safeOffset = ParchmentReader:SnapReadingOffset(layout.content, offset)
    local low = 1
    local high = #chunks
    while low < high do
        local middle = math.floor((low + high) / 2)
        if safeOffset < chunks[middle].endOffset then
            high = middle
        else
            low = middle + 1
        end
    end

    return low
end

local function GetMaximumScroll(frame, layout)
    if not layout then return 0 end
    local childHeight = layout.totalHeight + CONTENT_PADDING_TOP + CONTENT_PADDING_BOTTOM
    return math.max(0, childHeight - frame.contentScroll:GetHeight())
end

local function MeasurePrefixHeight(frame, chunk, localOffset)
    if localOffset <= 0 then return 0 end
    return MeasureTextHeight(frame, GetChunkDisplayText(chunk, localOffset))
end

local function ScrollForRow(layout, chunkIndex, rowTop)
    if rowTop == 0 then return 0 end
    local chunk = layout.chunks[chunkIndex]
    local previous = layout.chunks[chunkIndex - 1]


    if previous and previous.blankRowsBeforeHeading and chunk.isHeading and rowTop == chunk.top then
        local gap = previous.blankRowsBeforeHeading * (layout.lineHeight + layout.descriptor.spacing)
        return CONTENT_PADDING_TOP + rowTop - math.min(gap, CONTENT_PADDING_TOP)
    end
    return CONTENT_PADDING_TOP + rowTop
end

local function OffsetToScroll(frame, layout, offset)
    local chunkIndex = FindChunkForOffset(layout, offset)
    if not chunkIndex then return 0 end

    local chunk = layout.chunks[chunkIndex]
    local safeOffset = ParchmentReader:SnapReadingOffset(layout.content, offset)
    local localOffset = Clamp(safeOffset - chunk.startOffset, 0, #chunk.text)
    if chunk.parts then return ScrollForRow(layout, chunkIndex, chunk.top) end
    local prefixHeight = MeasurePrefixHeight(frame, chunk, localOffset)
    local lineTop = math.max(0, prefixHeight - layout.lineHeight)
    return ScrollForRow(layout, chunkIndex, chunk.top + lineTop)
end

local function ScrollToOffset(frame, layout, scrollOffset)
    if #layout.chunks == 0 then return 0 end
    if scrollOffset <= 0.5 then return 0 end

    local contentY = math.max(0, scrollOffset - CONTENT_PADDING_TOP)
    local chunkIndex = FindChunkForY(layout, contentY)
    local chunk = layout.chunks[chunkIndex]
    local localY = Clamp(contentY - chunk.top, 0, chunk.height)
    if chunk.parts or (chunk.isHeading and localY < layout.lineHeight) then


        return chunk.displayStartOffset
    end
    local targetHeight = localY + layout.lineHeight + 0.5
    local low = (chunk.displayStartOffset or chunk.startOffset) - chunk.startOffset


    local high = (chunk.displayEndOffset or chunk.endOffset) - chunk.startOffset
    if chunk.isHeading and high == #chunk.text then
        high = ParchmentReader:SnapReadingOffset(chunk.text, math.max(low, high - 1))
    end

    while high - low > 4 do
        local middle = ParchmentReader:SnapReadingOffset(
            chunk.text,
            math.floor((low + high) / 2))
        if middle <= low then
            middle = NextUTF8Offset(chunk.text, low)
        end
        if middle >= high then break end

        if MeasurePrefixHeight(frame, chunk, middle) <= targetHeight then
            low = middle
        else
            high = middle
        end
    end

    local candidate = low
    local nextOffset = NextUTF8Offset(chunk.text, candidate)
    while nextOffset > candidate and nextOffset <= high do
        if MeasurePrefixHeight(frame, chunk, nextOffset) > targetHeight then
            break
        end
        candidate = nextOffset
        nextOffset = NextUTF8Offset(chunk.text, candidate)
    end

    return chunk.startOffset + candidate
end

local function ActiveSearchMatch(layout)
    local navigation = ParchmentReader.readerSearchNavigation
    if not navigation
        or navigation.bookKey ~= layout.bookKey
        or navigation.content ~= layout.content
    then
        return nil
    end
    return navigation.matches[navigation.activeIndex]
end

local function HighlightActiveSearchMatch(chunk, match)
    local text = GetChunkDisplayText(chunk)
    local displayStart = chunk.displayStartOffset or chunk.startOffset
    local displayEnd = chunk.displayEndOffset or chunk.endOffset
    if match and chunk.isHeading
        and match.startOffset >= chunk.headingOffset
        and match.startOffset < chunk.headingTitleOffset
        and match.endOffset <= chunk.headingTitleOffset
    then


        return ParchmentReader.Theme:SearchMatchColor() .. text .. SEARCH_MATCH_COLOR_END
    end
    if not match
        or match.endOffset <= displayStart
        or match.startOffset >= displayEnd
    then
        return text
    end

    local highlightStart = math.max(match.startOffset, displayStart)
    local highlightEnd = math.min(match.endOffset, displayEnd)
    local localStart = highlightStart - displayStart
    local localEnd = highlightEnd - displayStart
    return table.concat({
        string.sub(text, 1, localStart),
        ParchmentReader.Theme:SearchMatchColor(),
        string.sub(text, localStart + 1, localEnd),
        SEARCH_MATCH_COLOR_END,
        string.sub(text, localEnd + 1),
    })
end

local function RenderHeadingWeight(frame, fontString, chunk, text)
    local weight = fontString.headingWeight
    if not chunk.isHeading then
        if weight then weight:Hide(); weight:SetText("") end
        return
    end
    if not weight then
        weight = CreateReaderPoolText(frame, frame.readerTextWidth or frame.readerMeasureText:GetWidth())
        fontString.headingWeight = weight
    end



    weight:SetWidth(frame.readerTextWidth or frame.readerMeasureText:GetWidth())
    weight:ClearAllPoints()
    weight:SetPoint("TOPLEFT", fontString, "TOPLEFT", 0.5, 0)
    weight:SetText(text)
    weight:Show()
end

function ParchmentReader:RenderVisibleReaderChunks(scrollOffset)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout or layout.bookKey ~= self.currentBook then return end

    if #layout.chunks == 0 then
        HideTextPool(frame)
        return
    end

    local viewportHeight = math.max(1, frame.contentScroll:GetHeight())
    local buffer = viewportHeight * VIRTUAL_BUFFER_VIEWPORTS
    local visibleTop = math.max(0, scrollOffset - CONTENT_PADDING_TOP - buffer)
    local visibleBottom = scrollOffset - CONTENT_PADDING_TOP + viewportHeight + buffer
    local firstChunkIndex = FindChunkForY(layout, visibleTop)
    local lastChunkIndex = firstChunkIndex - 1

    while lastChunkIndex < #layout.chunks do
        local chunk = layout.chunks[lastChunkIndex + 1]
        if chunk.top > visibleBottom then break end
        lastChunkIndex = lastChunkIndex + 1
    end



    for index = #frame.readerTextPool + 1, lastChunkIndex - firstChunkIndex + 1 do
        frame.readerTextPool[index] = CreateReaderPoolText(
            frame, frame.readerTextWidth or frame.readerMeasureText:GetWidth())
    end
    layout.poolSize = #frame.readerTextPool

    if layout.visibleChunkStart == firstChunkIndex
        and layout.visibleChunkEnd == lastChunkIndex
    then
        return
    end

    if frame.formatPool then self.FormattedText:Reset(frame) end
    local match = ActiveSearchMatch(layout)
    local poolIndex = 1
    for chunkIndex = firstChunkIndex, lastChunkIndex do
        local chunk = layout.chunks[chunkIndex]
        local fontString = frame.readerTextPool[poolIndex]
        local y = CONTENT_PADDING_TOP + chunk.top
        if chunk.parts then
            self.FormattedText:Render(frame, layout, chunk, 8, y, match)
        else
            fontString:ClearAllPoints()
            fontString:SetPoint("TOPLEFT", frame.contentChild, "TOPLEFT", 8, -y)
            local text = HighlightActiveSearchMatch(chunk, match)
            fontString:SetText(text)
            RenderHeadingWeight(frame, fontString, chunk, text)
            fontString.chunkIndex = chunkIndex
            fontString:Show()
            poolIndex = poolIndex + 1
        end
    end

    for index = poolIndex, #frame.readerTextPool do
        local fontString = frame.readerTextPool[index]
        fontString:Hide()
        fontString:SetText("")
        fontString.chunkIndex = nil
        if fontString.headingWeight then
            fontString.headingWeight:Hide()
            fontString.headingWeight:SetText("")
        end
    end

    layout.visibleChunkStart = firstChunkIndex
    layout.visibleChunkEnd = lastChunkIndex
end

local function GetLegacyPageMetrics(frame, layout, scrollOffset)
    local viewportHeight = math.max(1, frame.contentScroll:GetHeight())
    local totalPages = math.max(1, math.ceil(
        (layout.totalHeight + CONTENT_PADDING_TOP + CONTENT_PADDING_BOTTOM)
            / viewportHeight))
    local currentPage = math.floor(scrollOffset / viewportHeight) + 1
    local maximumScroll = GetMaximumScroll(frame, layout)
    if maximumScroll - scrollOffset < 0.5 then
        currentPage = totalPages
    end
    return Clamp(currentPage, 1, totalPages), totalPages
end

function ParchmentReader:UpdateReaderProgress(scrollOffset)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout then return end

    local maximumScroll = GetMaximumScroll(frame, layout)
    local progress
    if maximumScroll <= 0 then
        progress = #layout.content > 0 and 100 or 0
    else
        progress = Clamp(scrollOffset / maximumScroll, 0, 1) * 100
    end
    frame.pageText:SetText(string.format("%d%%", math.floor(progress + 0.5)))
    if frame.progressBar then
        frame.progressBar:SetValue(progress)
    end

    if scrollOffset > 0.5 then
        frame.prevButton:Enable()
    else
        frame.prevButton:Disable()
    end

    if maximumScroll - scrollOffset > 0.5 then
        frame.nextButton:Enable()
    else
        frame.nextButton:Disable()
    end
end

function ParchmentReader:GetCurrentReaderViewportOffset()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not frame.contentScroll
        or not layout or layout.bookKey ~= self.currentBook
    then
        return nil
    end



    local scrollOffset = Clamp(
        frame.contentScroll:GetVerticalScroll() or 0,
        0,
        GetMaximumScroll(frame, layout))
    return ScrollToOffset(frame, layout, scrollOffset)
end

local function FindFirstPrefixAtHeight(frame, chunk, minimumHeight)
    if MeasurePrefixHeight(frame, chunk, #chunk.text) < minimumHeight then return nil end
    local low, high = 0, #chunk.text
    while high - low > 4 do
        local middle = ParchmentReader:SnapReadingOffset(
            chunk.text, math.floor((low + high) / 2))
        if middle <= low then middle = NextUTF8Offset(chunk.text, low) end
        if middle >= high then break end
        if MeasurePrefixHeight(frame, chunk, middle) >= minimumHeight then
            high = middle
        else
            low = middle
        end
    end
    local candidate = NextUTF8Offset(chunk.text, low)
    while candidate > low and candidate <= high do
        if MeasurePrefixHeight(frame, chunk, candidate) >= minimumHeight then
            return candidate
        end
        low = candidate
        candidate = NextUTF8Offset(chunk.text, low)
    end
    return nil
end

local function MeasureBookmarkCharacterRow(frame, layout, chunk, characterStart)
    local characterEnd = NextUTF8Offset(chunk.text, characterStart - 1)
    local wordStart = characterStart
    while wordStart > 1 and not chunk.text:sub(wordStart - 1, wordStart - 1):match("%s") do
        wordStart = wordStart - 1
    end
    local wordEnd = (chunk.text:find("%s", characterStart) or (#chunk.text + 1)) - 1
    local prefixHeight = MeasurePrefixHeight(frame, chunk, characterEnd)


    if MeasureTextHeight(frame, chunk.text:sub(wordStart, wordEnd)) <= layout.lineHeight + 0.05 then
        characterStart = wordStart
        prefixHeight = MeasurePrefixHeight(frame, chunk, wordEnd)
    end
    return characterStart - 1, prefixHeight, wordEnd
end

function ParchmentReader:GetReaderBookmarkAnchor()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not frame.contentScroll or not layout
        or layout.bookKey ~= self.currentBook or layout.content == ""
    then
        return nil
    end

    local scrollOffset = Clamp(
        frame.contentScroll:GetVerticalScroll() or 0,
        0,
        GetMaximumScroll(frame, layout))
    local viewportHeight = frame.contentScroll:GetHeight()
    local firstChunk = FindChunkForY(layout, math.max(0, scrollOffset - CONTENT_PADDING_TOP))
    if not firstChunk then return nil end
    for chunkIndex = firstChunk, #layout.chunks do
        local chunk = layout.chunks[chunkIndex]
        local chunkTop = CONTENT_PADDING_TOP + chunk.top - scrollOffset
        if chunkTop >= viewportHeight then break end
        if chunk.parts and chunkTop >= -0.05 then
            if chunkTop + chunk.height > viewportHeight + 0.05 then return nil end
            return chunk.displayStartOffset, math.max(0, chunkTop), chunk.height
        end



        local prefixEnd = not chunk.parts and FindFirstPrefixAtHeight(
            frame, chunk, math.max(0, -chunkTop) + layout.lineHeight)
        local searchAt = prefixEnd
            and self:SnapReadingOffset(chunk.text, prefixEnd - 1) + 1
        local displayStart = (chunk.displayStartOffset or chunk.startOffset) - chunk.startOffset
        local displayEnd = (chunk.displayEndOffset or chunk.endOffset) - chunk.startOffset
        if searchAt then searchAt = math.max(searchAt, displayStart + 1) end
        while searchAt and searchAt <= displayEnd do
            local characterStart = chunk.text:find("%S", searchAt)
            if not characterStart or characterStart > displayEnd then break end
            local offset, prefixHeight, wordEnd = MeasureBookmarkCharacterRow(
                frame, layout, chunk, characterStart)
            local top = chunkTop + prefixHeight - layout.lineHeight
            if top >= -0.05 then
                if top + layout.lineHeight > viewportHeight + 0.05 then return nil end
                return chunk.startOffset + offset, math.max(0, top), layout.lineHeight
            end
            searchAt = wordEnd + 1
        end
    end
    return nil
end

function ParchmentReader:GetReaderBookmarkPreviewBounds()
    local _, top, height = self:GetReaderBookmarkAnchor()
    return top, height
end

function ParchmentReader:ScrollReaderToBookmarkOffset(offset)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout or layout.bookKey ~= self.currentBook then return false end
    local safeOffset = self:SnapReadingOffset(layout.content, offset)
    local chunkIndex = FindChunkForOffset(layout, safeOffset)
    if not chunkIndex then return false end
    self:EndContentsNavigation(true)
    local chunk = layout.chunks[chunkIndex]
    local displayStart = (chunk.displayStartOffset or chunk.startOffset) - chunk.startOffset
    local characterStart = chunk.text:find("%S",
        math.max(displayStart, safeOffset - chunk.startOffset) + 1)
    local targetScroll = OffsetToScroll(frame, layout, safeOffset)
    if characterStart and not chunk.parts then
        local _, prefixHeight = MeasureBookmarkCharacterRow(frame, layout, chunk, characterStart)
        local rowTop = chunk.top + math.max(0, prefixHeight - layout.lineHeight)
        targetScroll = ScrollForRow(layout, chunkIndex, rowTop)
    end
    self:ScrollReaderTo(targetScroll, true)
    return true
end

function ParchmentReader:CommitReadingPosition(scrollOffset)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout or layout.bookKey ~= self.currentBook then return end

    local maximumScroll = GetMaximumScroll(frame, layout)
    local clampedScroll = Clamp(scrollOffset or 0, 0, maximumScroll)
    if layout.lastCommittedScroll
        and math.abs(layout.lastCommittedScroll - clampedScroll) < 0.05
    then
        return
    end

    local offset = ScrollToOffset(frame, layout, clampedScroll)
    local currentPage, totalPages = GetLegacyPageMetrics(frame, layout, clampedScroll)

    self.currentReadingOffset = offset
    self.currentPage = currentPage
    local book = self.books[self.currentBook]
    if book then
        book.totalPages = totalPages
    end

    local searchNavigation = self.readerSearchNavigation
    if searchNavigation
        and searchNavigation.bookKey == self.currentBook
        and searchNavigation.content == layout.content
    then
        searchNavigation.transientOffset = offset
        layout.lastCommittedScroll = clampedScroll
        return
    end

    local contentsNavigation = self.readerContentsNavigation
    if contentsNavigation
        and contentsNavigation.bookKey == self.currentBook
        and contentsNavigation.content == layout.content
    then
        contentsNavigation.transientOffset = offset
        layout.lastCommittedScroll = clampedScroll
        return
    end

    ParchmentReaderDB.bookPages = ParchmentReaderDB.bookPages or {}
    ParchmentReaderDB.bookPages[self.currentBook] = currentPage
    self:SaveReadingPosition(
        self.currentBook,
        layout.content,
        offset,
        currentPage,
        totalPages,
        layout.layoutSignature)
    layout.lastCommittedScroll = clampedScroll
end

function ParchmentReader:HandleReaderScroll(scrollOffset)
    local layout = self.readerLayoutMetrics
    if not layout then return end

    local frame = ParchmentReaderFrame
    local clampedScroll = Clamp(scrollOffset or 0, 0, GetMaximumScroll(frame, layout))
    self:RenderVisibleReaderChunks(clampedScroll)
    self:UpdateReaderProgress(clampedScroll)
    if frame.bookmarkPopover and frame.bookmarkPopover:IsShown()
        and self.RefreshBookmarkAddControl
    then
        self:RefreshBookmarkAddControl(frame.bookmarkPopover)
    end
    if frame.bookmarkPreview and frame.bookmarkPreview.previewRequested
        and self.RefreshBookmarkPreview
    then
        self:RefreshBookmarkPreview()
    end
end

function ParchmentReader:StopReaderScrollAnimation()
    local frame = ParchmentReaderFrame
    if not frame or not frame.contentScroll then return end
    frame.readerScrollTarget = nil
    frame.contentScroll:SetScript("OnUpdate", nil)
end

local function AdvanceSmoothScroll(self, frame, elapsed)
    local target = frame.readerScrollTarget
    if target == nil then
        frame.contentScroll:SetScript("OnUpdate", nil)
        return
    end

    local current = frame.contentScroll:GetVerticalScroll() or 0
    local distance = target - current
    if math.abs(distance) < 0.5 then
        frame.contentScroll:SetVerticalScroll(target)
        self:HandleReaderScroll(target)
        self:StopReaderScrollAnimation()
        return
    end

    local factor = math.min(1, elapsed * SMOOTH_SCROLL_SPEED)
    local nextScroll = current + distance * factor
    frame.contentScroll:SetVerticalScroll(nextScroll)
    self:HandleReaderScroll(nextScroll)
end

function ParchmentReader:ScrollReaderTo(scrollOffset, immediate)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout then return end

    local target = Clamp(scrollOffset or 0, 0, GetMaximumScroll(frame, layout))
    self:CommitReadingPosition(target)

    if immediate then
        self:StopReaderScrollAnimation()
        frame.contentScroll:SetVerticalScroll(target)
        self:HandleReaderScroll(target)
        return
    end

    frame.readerScrollTarget = target
    frame.contentScroll:SetScript("OnUpdate", function(_, elapsed)
        AdvanceSmoothScroll(self, frame, elapsed)
    end)
end

function ParchmentReader:CanSeekReader()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    return frame ~= nil
        and layout ~= nil
        and layout.bookKey == self.currentBook
        and GetMaximumScroll(frame, layout) > 0
end

function ParchmentReader:SeekReaderToProgress(progress, commit)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame
        or not layout
        or layout.bookKey ~= self.currentBook
    then
        return false
    end

    local maximumScroll = GetMaximumScroll(frame, layout)
    if maximumScroll <= 0 then return false end

    local target = maximumScroll * Clamp(tonumber(progress) or 0, 0, 1)
    self:CancelReaderJumpRequests()
    self:StopReaderScrollAnimation()
    frame.contentScroll:SetVerticalScroll(target)
    self:HandleReaderScroll(target)
    if commit then
        self:CommitReadingPosition(target)
    end
    return true
end

function ParchmentReader:ScrollReaderByPixels(delta)
    local frame = ParchmentReaderFrame
    if not frame or not self.readerLayoutMetrics then return end
    local base = frame.readerScrollTarget
        or frame.contentScroll:GetVerticalScroll()
        or 0
    self:ScrollReaderTo(base + delta, false)
end

function ParchmentReader:ScrollReaderByLines(lineCount)
    local layout = self.readerLayoutMetrics
    if not layout then return end
    local spacing = layout.descriptor.spacing or 0
    self:ScrollReaderByPixels(lineCount * (layout.lineHeight + spacing))
end

function ParchmentReader:ScrollReaderByViewport(factor)
    local frame = ParchmentReaderFrame
    if not frame then return end
    self:ScrollReaderByPixels(frame.contentScroll:GetHeight() * factor)
end

function ParchmentReader:ScrollReaderToStart()
    self:EndContentsNavigation(true)
    self:ScrollReaderTo(0, false)
end

function ParchmentReader:CancelReaderJumpRequests()
    local beginningPopup = self.returnToBeginningPopup
    local endPopup = self.goToEndPopup
    self.returnToBeginningPopup = nil
    self.goToEndPopup = nil
    if beginningPopup and beginningPopup:IsShown() then
        StaticPopup_Hide(RETURN_TO_BEGINNING_POPUP)
    end
    if endPopup and endPopup:IsShown() then
        StaticPopup_Hide(GO_TO_END_POPUP)
    end
end

function ParchmentReader:RequestReturnToBeginning()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    local bookKey = self.currentBook
    if not frame
        or not frame:IsShown()
        or not bookKey
        or not layout
        or layout.bookKey ~= bookKey
    then
        return false
    end

    local currentScroll = frame.readerScrollTarget
        or frame.contentScroll:GetVerticalScroll()
        or 0
    if currentScroll <= 0 then return true end

    local popup = self.returnToBeginningPopup
    if popup and popup:IsShown() then return true end
    popup = self.goToEndPopup
    if popup and popup:IsShown() then return true end

    RefreshJumpPopupLocalization()
    self.returnToBeginningPopup = StaticPopup_Show(
        RETURN_TO_BEGINNING_POPUP, nil, nil, {bookKey = bookKey})
    return self.returnToBeginningPopup ~= nil
end

function ParchmentReader:ScrollReaderToEnd()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout then return end
    self:EndContentsNavigation(true)
    self:ScrollReaderTo(GetMaximumScroll(frame, layout), false)
end

function ParchmentReader:RequestGoToEnd()
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    local bookKey = self.currentBook
    if not frame
        or not frame:IsShown()
        or not bookKey
        or not layout
        or layout.bookKey ~= bookKey
    then
        return false
    end

    local currentScroll = frame.readerScrollTarget
        or frame.contentScroll:GetVerticalScroll()
        or 0
    if GetMaximumScroll(frame, layout) - currentScroll <= 0.5 then
        return true
    end

    local popup = self.goToEndPopup
    if popup and popup:IsShown() then return true end
    popup = self.returnToBeginningPopup
    if popup and popup:IsShown() then return true end

    RefreshJumpPopupLocalization()
    self.goToEndPopup = StaticPopup_Show(
        GO_TO_END_POPUP, nil, nil, {bookKey = bookKey})
    return self.goToEndPopup ~= nil
end

function ParchmentReader:ScrollReaderToReadingOffset(offset, immediate)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout or layout.bookKey ~= self.currentBook then
        return false
    end

    local safeOffset = self:SnapReadingOffset(layout.content, offset)
    local targetScroll = OffsetToScroll(frame, layout, safeOffset)
    self.currentReadingOffset = safeOffset
    self:ScrollReaderTo(targetScroll, immediate == true)
    return true
end

local function RefreshContentSearchNavigationControls(self)
    if self.RefreshContentSearchNavigationControls then
        self:RefreshContentSearchNavigationControls()
    end
end

local function RefreshContentsNavigationControls(self)
    if self.RefreshContentsControls then
        self:RefreshContentsControls()
    end
end

local function InvalidateSearchHighlight(layout)
    if not layout then return end
    layout.visibleChunkStart = nil
    layout.visibleChunkEnd = nil
end

local function SetReaderScrollWithoutPersistence(self, readingOffset, context, exactScroll)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout or layout.bookKey ~= self.currentBook then
        return false
    end

    local safeOffset = self:SnapReadingOffset(layout.content, readingOffset)
    local targetScroll = exactScroll or OffsetToScroll(frame, layout, safeOffset)
    if context then
        targetScroll = targetScroll - frame.contentScroll:GetHeight() * context
    end
    targetScroll = Clamp(targetScroll, 0, GetMaximumScroll(frame, layout))

    self:StopReaderScrollAnimation()
    self.currentReadingOffset = safeOffset
    self.currentPage = select(1, GetLegacyPageMetrics(frame, layout, targetScroll))
    frame.contentScroll:SetVerticalScroll(targetScroll)
    InvalidateSearchHighlight(layout)
    self:HandleReaderScroll(targetScroll)
    layout.lastCommittedScroll = targetScroll
    return true
end

function ParchmentReader:GetContentsNavigationState()
    local navigation = self.readerContentsNavigation
    local layout = self.readerLayoutMetrics
    if not navigation
        or not layout
        or navigation.bookKey ~= self.currentBook
        or navigation.content ~= layout.content
    then
        return nil
    end
    return navigation.activeIndex, #navigation.entries, navigation.bookKey
end

function ParchmentReader:EndContentsNavigation(restorePosition)
    local navigation = self.readerContentsNavigation
    if not navigation then return false end

    self.readerContentsNavigation = nil
    local layout = self.readerLayoutMetrics
    if restorePosition == true
        and layout
        and navigation.bookKey == self.currentBook
        and navigation.content == layout.content
    then

        local exactScroll = navigation.returnLayoutSignature ~= nil
            and navigation.returnLayoutSignature == layout.layoutSignature
            and navigation.returnScroll or nil
        SetReaderScrollWithoutPersistence(self, navigation.returnOffset, nil, exactScroll)
    end

    RefreshContentsNavigationControls(self)
    return true
end

function ParchmentReader:StartContentsNavigation(bookKey, entryIndex)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    if not frame or not layout
        or bookKey ~= self.currentBook or layout.bookKey ~= bookKey
    then
        return false
    end

    local entries = self:GetBookContents(bookKey)
    local index = math.floor(tonumber(entryIndex) or 1)
    if not entries[index] then return false end

    self:EndContentSearchNavigation(true)
    local navigation = self.readerContentsNavigation
    if navigation
        and (navigation.bookKey ~= bookKey or navigation.content ~= layout.content)
    then
        self:EndContentsNavigation(false)
        navigation = nil
    end
    if not navigation then
        local returnOffset = self:GetCurrentReaderViewportOffset() or 0
        navigation = {
            bookKey = bookKey,
            content = layout.content,
            entries = entries,
            returnOffset = returnOffset,
            returnScroll = Clamp(frame.contentScroll:GetVerticalScroll() or 0,
                0, GetMaximumScroll(frame, layout)),
            returnLayoutSignature = layout.layoutSignature,
        }
        self.readerContentsNavigation = navigation
    end
    navigation.activeIndex = index
    if not SetReaderScrollWithoutPersistence(self, entries[index].offset) then
        return false
    end

    RefreshContentsNavigationControls(self)
    return true
end

function ParchmentReader:KeepContentsPosition()
    if not self:GetContentsNavigationState() then return false end

    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    local scrollOffset = frame.contentScroll:GetVerticalScroll() or 0
    self:StopReaderScrollAnimation()
    self:EndContentsNavigation(false)

    layout.lastCommittedScroll = nil
    self:CommitReadingPosition(scrollOffset)
    return true
end

function ParchmentReader:GetContentSearchNavigationState()
    local navigation = self.readerSearchNavigation
    local layout = self.readerLayoutMetrics
    if not navigation
        or not layout
        or navigation.bookKey ~= self.currentBook
        or navigation.content ~= layout.content
    then
        return nil
    end
    return navigation.activeIndex, #navigation.matches, navigation.bookKey
end

function ParchmentReader:EndContentSearchNavigation(restorePosition)
    local navigation = self.readerSearchNavigation
    if not navigation then
        RefreshContentSearchNavigationControls(self)
        return false
    end

    self.readerSearchNavigation = nil
    local layout = self.readerLayoutMetrics
    if restorePosition == true
        and layout
        and navigation.bookKey == self.currentBook
        and navigation.content == layout.content
    then
        local savedOffset = self:GetSavedReadingOffset(
            navigation.bookKey, layout.content)
        SetReaderScrollWithoutPersistence(
            self,
            savedOffset or navigation.returnOffset or 0)
    elseif layout then
        InvalidateSearchHighlight(layout)
        local frame = ParchmentReaderFrame
        if frame then
            self:RenderVisibleReaderChunks(
                frame.contentScroll:GetVerticalScroll() or 0)
        end
    end

    RefreshContentSearchNavigationControls(self)
    return true
end

function ParchmentReader:JumpToContentSearchMatch(matchIndex)
    local navigation = self.readerSearchNavigation
    local count = navigation and #navigation.matches or 0
    if count == 0 then return false end

    local index = math.floor(tonumber(matchIndex) or 1)
    navigation.activeIndex = ((index - 1) % count) + 1
    local match = navigation.matches[navigation.activeIndex]
    if not SetReaderScrollWithoutPersistence(self, match.startOffset, 0.18) then
        return false
    end

    RefreshContentSearchNavigationControls(self)
    return true
end

function ParchmentReader:StartContentSearchNavigation(bookKey, phrase, source)
    local frame = ParchmentReaderFrame
    local layout = self.readerLayoutMetrics
    local normalizedPhrase = self:GetSearchPhrase(phrase)
    if not frame
        or not layout
        or bookKey ~= self.currentBook
        or layout.bookKey ~= bookKey
        or normalizedPhrase == ""
    then
        return false
    end

    self:EndContentsNavigation(true)

    source = source == "book" and "book" or "library"
    local matches = self:GetContentPhraseMatches(layout.content, normalizedPhrase)
    if #matches == 0 then
        self:EndContentSearchNavigation(true)
        return false
    end

    self:EndContentSearchNavigation(false)
    self.readerSearchNavigation = {
        bookKey = bookKey,
        content = layout.content,
        phrase = normalizedPhrase,
        source = source,
        matches = matches,
        activeIndex = 1,
        returnOffset = self:GetSavedReadingOffset(bookKey, layout.content) or 0,
    }
    return self:JumpToContentSearchMatch(1)
end

function ParchmentReader:PreviousContentSearchMatch()
    local navigation = self.readerSearchNavigation
    if not navigation then return false end
    return self:JumpToContentSearchMatch(navigation.activeIndex - 1)
end

function ParchmentReader:NextContentSearchMatch()
    local navigation = self.readerSearchNavigation
    if not navigation then return false end
    return self:JumpToContentSearchMatch(navigation.activeIndex + 1)
end

function ParchmentReader:SyncContentSearchNavigationContext(
    includeContent, phrase)
    local navigation = self.readerSearchNavigation
    if not navigation then return false end


    if navigation.source == "book" then return false end

    local normalizedPhrase = includeContent == true
        and self:GetSearchPhrase(phrase)
        or ""
    if normalizedPhrase ~= navigation.phrase then
        return self:EndContentSearchNavigation(true)
    end
    return false
end

function ParchmentReader:HandleReaderMouseWheel(delta)
    self:ScrollReaderByLines(-delta * WHEEL_LINE_COUNT)
end

function ParchmentReader:HandleReaderKey(key)
    if not self.readerLayoutMetrics then return false end

    if key == "UP" then
        self:ScrollReaderByLines(-3)
    elseif key == "DOWN" then
        self:ScrollReaderByLines(3)
    elseif key == "PAGEUP" then
        self:ScrollReaderByViewport(-0.9)
    elseif key == "PAGEDOWN" then
        self:ScrollReaderByViewport(0.9)
    elseif key == "HOME" then
        self:EndContentSearchNavigation(true)
        self:EndContentsNavigation(true)
        self:RequestReturnToBeginning()
    elseif key == "END" then
        self:EndContentSearchNavigation(true)
        self:EndContentsNavigation(true)
        self:RequestGoToEnd()
    else
        return false
    end

    return true
end

function ParchmentReader:SyncReadingPosition()
    local frame = ParchmentReaderFrame
    if not frame or not self.readerLayoutMetrics then return end
    local scrollOffset = frame.readerScrollTarget
        or frame.contentScroll:GetVerticalScroll()
        or 0
    self:CommitReadingPosition(scrollOffset)
end

function ParchmentReader:ScheduleReaderLayout(reason)
    local frame = ParchmentReaderFrame
    if not frame then return end

    frame.readerLayoutGeneration = (frame.readerLayoutGeneration or 0) + 1
    frame.readerScheduledReason = reason or frame.readerScheduledReason
    if frame.readerResizeActive then return end
    local generation = frame.readerLayoutGeneration

    C_Timer.After(RESIZE_DEBOUNCE_SECONDS, function()
        if not ParchmentReaderFrame
            or ParchmentReaderFrame.readerLayoutGeneration ~= generation
        then
            return
        end

        local scheduledReason = ParchmentReaderFrame.readerScheduledReason
        ParchmentReaderFrame.readerScheduledReason = nil
        ParchmentReader:UpdateReader(scheduledReason)
    end)
end

function ParchmentReader:UpdateReader(requestedReason)
    local frame = ParchmentReaderFrame
    if not frame or not frame.readerMeasureText then return end

    if self.RefreshBookFindControls then self:RefreshBookFindControls() end

    local book = self.currentBook and self.books[self.currentBook]
    if not book then
        self:EndContentSearchNavigation(false)
        self:EndContentsNavigation(false)
        self:StopReaderScrollAnimation()
        self.readerLayoutMetrics = nil
        HideTextPool(frame)
        frame.readerMessage:SetText(L["Select a book from the library."])
        frame.readerMessage:Show()
        frame.contentChild:SetHeight(math.max(1, frame.contentScroll:GetHeight()))
        frame.contentScroll:SetVerticalScroll(0)
        frame.pageText:SetText("")
        if frame.progressBar then
            frame.progressBar:SetValue(0)
        end
        frame.prevButton:Disable()
        frame.nextButton:Disable()
        if self.RefreshBookmarkControls then
            self:RefreshBookmarkControls()
        end
        RefreshContentsNavigationControls(self)
        return
    end

    local content = self:NormalizeLayoutText(
        book.content, self:GetBookLineBreakMode(self.currentBook))
    if frame.bookFindBar and frame.bookFindBar.findOpen
        and frame.bookFindBar.content ~= content
    then
        self:CloseBookFind(false)
    end
    local searchNavigation = self.readerSearchNavigation
    if searchNavigation
        and (searchNavigation.bookKey ~= self.currentBook
            or searchNavigation.content ~= content)
    then
        self:EndContentSearchNavigation(false)
    end
    local contentsNavigation = self.readerContentsNavigation
    if contentsNavigation
        and (contentsNavigation.bookKey ~= self.currentBook
            or contentsNavigation.content ~= content)
    then
        self:EndContentsNavigation(false)
    end
    local descriptor = self:BuildLayoutDescriptor(frame, book)
    local layoutSignature = self:BuildLayoutSignature(descriptor)
    local layoutKey = self:BuildLayoutKey(descriptor)
    local previousLayout = self.readerLayoutMetrics

    if previousLayout
        and previousLayout.bookKey == self.currentBook
        and previousLayout.layoutKey == layoutKey
    then
        frame.readerMessage:Hide()
        local currentScroll = frame.contentScroll:GetVerticalScroll() or 0
        self:HandleReaderScroll(currentScroll)
        if self.RefreshBookmarkControls then
            self:RefreshBookmarkControls()
        end
        RefreshContentsNavigationControls(self)
        return
    end

    local reflowReason = self:DescribeLayoutChange(
        previousLayout and previousLayout.descriptor,
        descriptor)
    if reflowReason == "initial-layout" then
        reflowReason = requestedReason or self.lastReflowReason or reflowReason
    end

    if previousLayout
        and previousLayout.bookKey == self.currentBook
        and reflowReason == "content-changed"
    then
        local savedPosition = self:GetSavedReadingPosition(self.currentBook)
        self.currentReadingOffset = self:ResolveReadingPosition(content, savedPosition)
            or self.currentReadingOffset
    end

    local restoreLegacyPage = not previousLayout
        and self.pendingReadingRestore ~= true
        and self.lastReflowReason == "legacy-page"
        and self.currentPage > 1

    self:StopReaderScrollAnimation()
    local layout = not previousLayout
        and self:TakeCachedReaderLayout(layoutKey, content)
    if not layout then
        layout = BuildChunkLayout(
            frame,
            content,
            descriptor,
            layoutKey,
            layoutSignature,
            previousLayout)
        layout.layoutCacheReused = false
    end
    self.readerLayoutMetrics = layout
    self.lastReflowReason = reflowReason
    frame.contentChild:SetHeight(math.max(
        1,
        layout.totalHeight + CONTENT_PADDING_TOP + CONTENT_PADDING_BOTTOM))

    if #content == 0 then
        HideTextPool(frame)
        frame.readerMessage:SetText(L["This book is empty."])
        frame.readerMessage:Show()
    else
        frame.readerMessage:Hide()
    end

    local targetScroll
    if restoreLegacyPage then
        targetScroll = (self.currentPage - 1) * frame.contentScroll:GetHeight()
    else
        targetScroll = OffsetToScroll(frame, layout, self.currentReadingOffset or 0)
    end
    targetScroll = Clamp(targetScroll, 0, GetMaximumScroll(frame, layout))

    frame.contentScroll:SetVerticalScroll(targetScroll)
    self:HandleReaderScroll(targetScroll)
    self:CommitReadingPosition(targetScroll)
    self.pendingReadingRestore = false
    self.pendingReadingPosition = nil
    if self.RefreshBookmarkControls then
        self:RefreshBookmarkControls()
    end
    RefreshContentsNavigationControls(self)
end

function ParchmentReader:GetReaderPoolDiagnostics()
    local layout = self.readerLayoutMetrics
    if not layout then return 0, TEXT_POOL_SIZE, nil, nil, false, true end
    return layout.chunkCount,
        layout.poolSize,
        layout.visibleChunkStart,
        layout.visibleChunkEnd,
        layout.heightCacheReused == true,
        layout.chunkIntegrity == true
end
