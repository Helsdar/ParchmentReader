

local Format = {}
ParchmentReader.FormattedText = Format
local ITALIC_PATH = "Interface\\AddOns\\ParchmentReader\\Assets\\ReaderItalic.ttf"



local italicFonts = {}
local function ApplyFace(text, italic, descriptor)
    local face = italic and ITALIC_PATH or descriptor.font
    local size = descriptor.fontSize
    if text.formatFace == face and text.formatSize == size then return end
    if italic then
        local italicFont = italicFonts[size]
        if not italicFont then
            italicFont = CreateFont("ParchmentReaderItalic_" .. tostring(size):gsub("[^%w]", "_"))
            italicFont:SetFont(ITALIC_PATH, size, "")
            italicFonts[size] = italicFont
        end
        text:SetFontObject(italicFont)
        ParchmentReader.Theme:ApplyTextShadow(text, italicFont)
    else
        ParchmentReader:ApplyFontTo(text)
    end
    text.formatFace, text.formatSize = face, size
end


function Format:Measurer(frame, descriptor)
    local probes = frame.formatProbes or {}
    frame.formatProbes = probes
    for _, face in ipairs({"regular", "italic"}) do
        if not probes[face] then
            local probe = frame.contentChild:CreateFontString(nil, "OVERLAY")
            probe:SetPoint("TOPLEFT", frame.contentChild, "TOPLEFT")
            probes[face] = probe
        end
        ApplyFace(probes[face], face == "italic", descriptor)


        probes[face]:SetAlpha(0)
    end
    local lineHeight = math.max(1, tonumber(descriptor.fontSize) or 1)
    for _, probe in pairs(probes) do
        probe:SetText("Ag")
        lineHeight = math.max(lineHeight, probe:GetStringHeight() or 0)
        probe:SetText("")
    end
    local function Width(text, kind)
        local probe = kind == "italic" and probes.italic or probes.regular
        probe:SetText(text)
        local width = probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth()
        probe:SetText("")
        return width
    end
    return Width, lineHeight
end



local function FitWord(content, first, last, width, measure, kind)
    local low, high = first, math.min(last, first + 1024)
    while low < high do
        local mid = math.floor((low + high + 1) / 2)
        local boundary = ParchmentReader:SnapReadingOffset(content, mid)
        if measure(content:sub(first + 1, boundary), kind) <= width then
            low = mid
        else
            high = mid - 1
        end
    end
    local finish = ParchmentReader:SnapReadingOffset(content, low)
    if finish == first then
        finish = first + 1
        while finish < last and content:byte(finish + 1) >= 128 and content:byte(finish + 1) < 192 do
            finish = finish + 1
        end
    end
    return finish
end

function Format:AppendRows(chunks, content, line, descriptor, measure)
    local indent = line.kind == "prose" and 0 or math.floor(descriptor.fontSize * 1.15)
    local limit = math.max(indent + 1, descriptor.width - 1)
    local row, cursor
    local function NewRow(first)
        if row then
            row.endOffset = first
            row.text = content:sub(row.startOffset + 1, first)
        end
        row = {
            startOffset = first, parts = {}, indent = indent,
            quote = line.kind == "quote",
            bullet = line.kind == "list" and first == line.offset,
        }
        chunks[#chunks + 1] = row
        cursor = indent
    end
    NewRow(line.offset)

    local function Append(first, last, span, suffixWidth)
        if last <= first then return end
        local kind = span and span.kind
        local str = content:sub(first + 1, last)
        local spaceWidth
        local function Gap(start, stop)

            if not spaceWidth then
                spaceWidth = math.max(1, measure("M M", kind) - measure("MM", kind))
            end
            return (stop - start) * spaceWidth
        end
        local pos = 1
        while pos <= #str do
            local a, b = str:find("%S+", pos)
            if not a then cursor = cursor + Gap(pos, #str + 1) break end
            local start, stop = first + a - 1, first + b
            if pos < a then cursor = cursor + Gap(pos, a) end
            while start < stop do
                local previous = row.parts[#row.parts]
                local merge = previous and previous.span == span and previous.sourceEnd >= first
                local x = merge and previous.x or cursor
                local left = merge and previous.sourceStart or start
                local w = stop - left <= 1024 and measure(content:sub(left + 1, stop), kind) or math.huge


                local suffix = stop == last and suffixWidth or 0
                if x + w + suffix > limit and previous then
                    NewRow(start)
                else
                    local finish = stop
                    if x + w > limit then
                        x, left = indent, start
                        finish = FitWord(content, start, stop, limit - x, measure, kind)
                        w = measure(content:sub(start + 1, finish), kind)
                    end
                    local part = merge and previous or {x = x, span = span, sourceStart = left}
                    part.width, part.sourceEnd = w, finish
                    if not merge then row.parts[#row.parts + 1] = part end
                    row.displayStartOffset = row.displayStartOffset or left
                    row.displayEndOffset = finish
                    cursor = x + w
                    start = finish
                    if start < stop then NewRow(start) end
                end
            end
            pos = b + 1
        end
    end

    local at = line.displayStartOffset
    for _, span in ipairs(line.spans) do
        Append(at, span.startOffset)
        local suffix = content:match("^[.,!?;:%)%]]+", span.endOffset + 1)
        Append(span.displayStartOffset, span.displayEndOffset, span, suffix and measure(suffix))
        at = span.endOffset
    end
    Append(at, line.displayEndOffset)
    row.endOffset = line.endOffset
    row.text = content:sub(row.startOffset + 1, row.endOffset)
end



function Format:Reset(frame)
    local pool = frame.formatPool
    if not pool then return end
    for i = 1, pool.used do
        local slot = pool[i]
        slot.text:Hide()
        if slot.weight then slot.weight:Hide() end
        if slot.mark then slot.mark:Hide() end
        if slot.button then
            slot.button:Hide()
            slot.button.bookKey, slot.button.targetIndex = nil, nil
        end
    end
    pool.used = 0
end

local function Acquire(frame)
    local pool = frame.formatPool
    if not pool then pool = {used = 0}; frame.formatPool = pool end
    pool.used = pool.used + 1
    local slot = pool[pool.used]
    if not slot then
        local text = frame.contentChild:CreateFontString(nil, "OVERLAY")
        text:SetJustifyH("LEFT")
        text:SetJustifyV("TOP")
        slot = {text = text}
        pool[pool.used] = slot
    end
    return slot
end

local function DrawMark(slot, child, x, y, width, height)
    if not slot.mark then
        slot.mark = child:CreateTexture(nil, "ARTWORK")
        slot.mark:SetColorTexture(1, 1, 1, 1)
        local theme = ParchmentReader.Theme
        theme:BindColor(slot.mark, "SetVertexColor", theme:Get("accent", "gold"))
    end
    local rule = slot.mark
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
    rule:SetSize(math.max(1, width), math.max(1, height))
    rule:Show()
end

local function FollowLink(button)
    local reader, frame = ParchmentReader, ParchmentReaderFrame
    local bookKey, target = button.bookKey, button.targetIndex
    if not target or bookKey ~= reader.currentBook then return end
    if frame.contentsPopover then frame.contentsPopover:Hide() end
    if frame.bookFindBar and frame.bookFindBar.findOpen then reader:CloseBookFind(true) end
    reader:StartContentsNavigation(bookKey, target)
end

local function BindLink(slot, child, layout, part, x, y, height)
    if not slot.button then
        local button = CreateFrame("Button", nil, child)
        button:SetScript("OnClick", FollowLink)
        button:SetScript("OnMouseDown", function(_, mouseButton)
            if mouseButton == "LeftButton" then
                ParchmentReader:SetReaderKeyboardFocus(true)
            end
        end)
        button:EnableMouseWheel(true)
        button:SetScript("OnMouseWheel", function(_, delta)
            ParchmentReader:HandleReaderMouseWheel(delta)
        end)
        button:SetScript("OnEnter", function() slot.mark:SetHeight(2) end)
        button:SetScript("OnLeave", function() slot.mark:SetHeight(1) end)
        slot.button = button
    end
    local button = slot.button
    button.bookKey, button.targetIndex = layout.bookKey, part.span.targetIndex
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
    button:SetSize(math.max(1, part.width), height)
    DrawMark(slot, child, x, y + height - 1, part.width, 1)
    button:Show()
end

local function PartText(layout, row, part, match)
    local first, last = part.sourceStart, part.sourceEnd
    local source = layout.content
    if match then
        local left = math.max(first, match.startOffset)
        local right = math.min(last, match.endOffset)
        local span = part.span

        if (span and match.startOffset >= span.startOffset and match.endOffset <= span.endOffset
            and (match.endOffset <= span.displayStartOffset or match.startOffset >= span.displayEndOffset))
            or (match.startOffset >= row.startOffset and match.endOffset <= row.displayStartOffset)
        then
            left, right = first, last
        end
        if left < right then
            return source:sub(first + 1, left) .. ParchmentReader.Theme:SearchMatchColor()
                .. source:sub(left + 1, right) .. "|r" .. source:sub(right + 1, last)
        end
    end
    return source:sub(first + 1, last)
end

function Format:Render(frame, layout, row, left, y, match)
    local child, theme = frame.contentChild, ParchmentReader.Theme
    local size = layout.descriptor.fontSize
    local height = row.height or layout.lineHeight
    for i, part in ipairs(row.parts) do
        local slot = Acquire(frame)
        local label = slot.text
        local kind = part.span and part.span.kind
        local text = PartText(layout, row, part, match)
        local x = left + part.x
        local color = kind == "link" and theme:Get("accent", "gold") or theme:Get("text", "primary")
        ApplyFace(label, kind == "italic", layout.descriptor)
        theme:BindColor(label, "SetTextColor", color)
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
        label:SetText(text)
        label:Show()
        if kind == "bold" then
            if not slot.weight then slot.weight = child:CreateFontString(nil, "OVERLAY") end
            local weight = slot.weight
            ApplyFace(weight, false, layout.descriptor)
            theme:BindColor(weight, "SetTextColor", color)
            weight:ClearAllPoints()
            weight:SetPoint("TOPLEFT", label, "TOPLEFT", 0.65, 0)
            weight:SetText(text)
            weight:Show()
        elseif kind == "link" and layout.example then
            DrawMark(slot, child, x, y + height - 1, part.width, 1)
        elseif kind == "link" then
            BindLink(slot, child, layout, part, x, y, height)
        end
        if i == 1 and (row.quote or row.bullet) then
            local decoration = Acquire(frame)
            decoration.text:Hide()
            local center = left + row.indent * 0.4
            if row.quote then
                DrawMark(decoration, child, center, y, 2, height + (row.quoteGap or 0))
            else
                local side = math.max(3, math.floor(size / 4))
                DrawMark(decoration, child, center - side / 2, y + (height - side) / 2, side, side)
            end
        end
    end
end



function Format:Preview(panel, source, heading, width, top)
    local preview = panel.formatPreview or {contentChild = panel}
    panel.formatPreview = preview
    self:Reset(preview)
    if width < 40 then return 0 end
    local descriptor = {
        width = width, fontSize = tonumber(ParchmentReaderDB.fontSize) or 14,
        font = ParchmentReaderDB.fontName or "ChatFontNormal",
    }
    local content = source == heading and source or source .. "\n" .. heading
    local lines, headings = ParchmentReader:ParseBookFormatting(content)
    if source == heading then
        local title = headings[1]
        if not title then return 0 end
        lines = {{
            offset = 0, endOffset = #source, kind = "prose",
            displayStartOffset = title.titleOffset, displayEndOffset = title.titleEndOffset,
            spans = {{kind = "bold", startOffset = title.titleOffset, endOffset = title.titleEndOffset,
                displayStartOffset = title.titleOffset, displayEndOffset = title.titleEndOffset}},
        }}
    end
    if #lines == 0 then return 0 end
    local measure, lineHeight = self:Measurer(preview, descriptor)
    local rows = {}
    for _, line in ipairs(lines) do
        self:AppendRows(rows, content, line, descriptor, measure)
    end
    local layout = {example = true, content = content, descriptor = descriptor, lineHeight = lineHeight}
    local height = 6
    for _, row in ipairs(rows) do
        self:Render(preview, layout, row, 9, top + height)
        height = height + layout.lineHeight + 3
    end
    return height
end
