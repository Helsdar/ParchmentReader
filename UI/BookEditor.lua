


local L = ParchmentReader.L



local editorBodyFont
local function GetEditorBodyFont()
    if not editorBodyFont then
        editorBodyFont = CreateFont("ParchmentReaderEditorBodyFont")
        editorBodyFont:CopyFontObject(ChatFontNormal)
        editorBodyFont:SetFontHeight(14)
        editorBodyFont:SetShadowColor(0, 0, 0, 0)
        editorBodyFont:SetShadowOffset(0, 0)
    end
    return editorBodyFont
end

local function CaptureFormattingHelpFocus(editor)
    for _, input in ipairs({editor.titleInput, editor.contentInput}) do
        if input:HasFocus() then return {input = input} end
    end
end


local function FormatTimeAgo(timestamp)
    local delta = math.max(0, time() - timestamp)
    if delta < 60 then
        return L["just now"]
    elseif delta < 3600 then
        return ParchmentReader:LocalizePlural(
            "MINUTES_AGO", math.floor(delta / 60))
    elseif delta < 86400 then
        return ParchmentReader:LocalizePlural(
            "HOURS_AGO", math.floor(delta / 3600))
    else
        return ParchmentReader:LocalizePlural(
            "DAYS_AGO", math.floor(delta / 86400))
    end
end


local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

local function RefreshCharacterCount(frame)
    if not frame.characterCount or not frame.contentInput then return end
    local count = ParchmentReader:CountUTF8Characters(frame.contentInput:GetText())
    frame.characterCount:SetText(
        ParchmentReader:LocalizePlural("CHARACTER_COUNT", count))
end

local function RefreshEditorDirtyState(frame)
    local baseline = frame.editorBaseline
    if frame.syncingEditor or not baseline then return end

    frame.isDirty = (frame.titleInput:GetText() or "") ~= baseline.title
        or (frame.contentInput:GetText() or "") ~= baseline.content
        or frame.selectedCollection ~= baseline.collection
    ParchmentReader:SyncEditorDraft(frame)
end

local function CaptureEditorBaseline(frame)
    frame.editorBaseline = {
        title = frame.titleInput:GetText() or "",
        content = frame.contentInput:GetText() or "",
        collection = frame.selectedCollection,
    }
    frame.savedBookBaseline = ParchmentReader:CaptureSavedBookBaseline(frame.editingBook)
    frame.isDirty = false
    ParchmentReader:CaptureEditorDraft(frame, "book", frame.editorBaseline)
    RefreshCharacterCount(frame)
end

local function ClearPendingEditorAction(frame)
    frame.pendingEditorAction = nil
    frame.pendingBookKey = nil
end

local function InvalidateEditorConfirmations(frame)
    local discardPopup, deletePopup = frame.discardPopup, frame.deletePopup

    frame.draftGeneration = (frame.draftGeneration or 0) + 1
    frame.discardPopup, frame.deletePopup = nil, nil
    frame.pendingDiscardData, frame.pendingDeleteData = nil, nil
    ClearPendingEditorAction(frame)
    if discardPopup then discardPopup:Hide() end
    if deletePopup then deletePopup:Hide() end
end

local function ShowDiscardConfirmation(frame, action, bookKey)
    frame.pendingEditorAction = action or "close"
    frame.pendingBookKey = bookKey
    if frame.discardPopup and frame.discardPopup:IsShown() then return end

    frame.pendingDiscardData = {editorFrame = frame, generation = frame.draftGeneration}
    frame.discardPopup = StaticPopup_Show(
        "PARCHMENTREADER_DISCARD_CHANGES", nil, nil, frame.pendingDiscardData)
end

local function RequestEditorClose(frame)
    if frame.isDirty then
        ShowDiscardConfirmation(frame)
    else
        InvalidateEditorConfirmations(frame)
        frame:Hide()
    end
end

local function RefreshContentInputHitRect(frame)
    local scrollFrame = frame.contentScroll
    local editBox = frame.contentInput
    if not scrollFrame or not editBox then return end

    local scrollRange = scrollFrame:GetVerticalScrollRange() or 0
    if scrollRange <= 0 then
        editBox:SetHitRectInsets(0, 0, 0, 0)
        return
    end

    local offset = math.max(0, scrollFrame:GetVerticalScroll() or 0)
    local viewportHeight = math.max(0, scrollFrame:GetHeight() or 0)
    local editBoxHeight = math.max(0, editBox:GetHeight() or 0)
    editBox:SetHitRectInsets(
        0,
        0,
        math.min(offset, editBoxHeight),
        math.max(0, editBoxHeight - offset - viewportHeight))
end

local function RefreshContentInputLayout(frame)
    local scrollFrame = frame.contentScroll
    local editBox = frame.contentInput
    if not scrollFrame or not editBox then return end

    local width = math.floor(scrollFrame:GetWidth() or 0)
    if width < 1 then return end

    editBox:SetWidth(width)
    scrollFrame:UpdateScrollChildRect()
    RefreshContentInputHitRect(frame)
end

local function ResetContentInputState(frame)
    local editBox = frame.contentInput
    if not editBox then return end

    editBox:ClearHighlightText()
    editBox:SetCursorPosition(0)
    editBox:ClearFocus()
    if frame.contentScroll then
        frame.contentScroll:SetVerticalScroll(0)
    end
end


local function BuildCollectionPickerItems()
    local items = {{text = L["No Collection"], pinned = true}}
    for _, name in ipairs(ParchmentReaderDB.collections or {}) do
        items[#items + 1] = {text = name, value = name}
    end
    return items
end


local function CreateFormattingHelp(editor)
    local Theme, PRUI = ParchmentReader.Theme, ParchmentReader.PRUI
    local help = PRUI.Window(editor, {
        name = "ParchmentReaderFormattingHelpFrame",
        title = L["Formatting Help"],
        glassBackgroundAlpha = 0.98,
    })
    local function FitScreen()
        help:SetSize(math.max(240, math.min(500, UIParent:GetWidth() - 32)),
            math.max(180, math.min(450, UIParent:GetHeight() - 32)))
    end
    FitScreen()
    help:SetPoint("CENTER", editor, "CENTER")
    help:SetToplevel(true)
    help:EnableMouse(true)
    PRUI.SetAddonFrameLayer(help, PRUI.ADDON_FRAME_LEVELS.MODAL)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderFormattingHelpFrame")

    local surface = PRUI.Panel(help, {color = Theme:Get("bg", "surface")})
    surface:SetPoint("TOPLEFT", help, "TOPLEFT", 16, -46)
    surface:SetPoint("BOTTOMRIGHT", help, "BOTTOMRIGHT", -16, 48)
    local scroll = CreateFrame("ScrollFrame", nil, surface, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", surface, "TOPLEFT", 10, -10)
    scroll:SetPoint("BOTTOMRIGHT", surface, "BOTTOMRIGHT", -26, 10)
    PRUI.StyleScrollFrame(scroll)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    help.scroll, help.scrollChild, help.sections = scroll, child, {}

    local sections = {
        {body = L["FORMAT_INTRO"]},
        {title = L["FORMAT_HEADINGS_TITLE"], body = L["FORMAT_HEADINGS_BODY"],
            example = L["FORMAT_HEADINGS_EXAMPLE"]},
        {title = L["FORMAT_LINKS_TITLE"], body = string.format(L["FORMAT_LINKS_BODY"],
            L["Return"], L["Stay here"]), example = L["FORMAT_LINKS_EXAMPLE"]},
        {title = L["FORMAT_LISTS_TITLE"], body = L["FORMAT_LISTS_BODY"],
            example = L["FORMAT_LISTS_EXAMPLE"]},
        {title = L["FORMAT_QUOTES_TITLE"], body = L["FORMAT_QUOTES_BODY"],
            example = L["FORMAT_QUOTES_EXAMPLE"]},
        {title = L["FORMAT_EMPHASIS_TITLE"], body = L["FORMAT_EMPHASIS_BODY"],
            example = L["FORMAT_EMPHASIS_EXAMPLE"]},
        {title = L["Keep Line Breaks"], body = string.format(L["FORMAT_BREAKS_BODY"],
            L["Keep Line Breaks"]), example = L["FORMAT_BREAKS_EXAMPLE"]},
        {title = L["FORMAT_TROUBLE_TITLE"], body = L["FORMAT_TROUBLE_BODY"]},
    }
    local function Text(text, heading)
        local label = child:CreateFontString(nil, "OVERLAY",
            heading and "GameFontNormal" or "GameFontHighlightSmall")
        label:SetText(text)
        label:SetJustifyH("LEFT")
        label:SetJustifyV("TOP")
        label:SetWordWrap(true)
        label:SetNonSpaceWrap(true)
        label:SetSpacing(2)
        PRUI.SetFontStringColor(label, heading and Theme:Get("accent", "gold")
            or Theme:Get("text", "secondary"))
        return label
    end
    for _, section in ipairs(sections) do
        local row = {body = Text(section.body)}
        if section.title then row.title = Text(section.title, true) end
        if section.example then
            row.exampleSurface = PRUI.Panel(child, {color = Theme:Get("bg", "control")})
            row.example = row.exampleSurface:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.example:SetText(section.example)
            row.example:SetJustifyH("LEFT")
            row.example:SetJustifyV("TOP")
            row.example:SetWordWrap(true)
            row.example:SetNonSpaceWrap(true)
            row.example:SetSpacing(2)
            PRUI.SetFontStringColor(row.example, Theme:Get("text", "primary"))
        end
        help.sections[#help.sections + 1] = row
    end
    local function Layout()
        local width = math.max(1, scroll:GetWidth())
        child:SetWidth(width)
        local y = 0
        local function Place(label)
            label:ClearAllPoints()
            label:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
            label:SetWidth(width)
            y = y + label:GetStringHeight() + 6
        end
        for _, row in ipairs(help.sections) do
            if row.title then Place(row.title) end
            Place(row.body)
            if row.example then
                local panel = row.exampleSurface
                panel:ClearAllPoints()
                panel:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
                panel:SetWidth(width)
                row.example:ClearAllPoints()
                row.example:SetPoint("TOPLEFT", panel, "TOPLEFT", 9, -7)
                row.example:SetWidth(math.max(1, width - 18))
                local height = row.example:GetStringHeight() + 14
                height = height + ParchmentReader.FormattedText:Preview(panel,
                    row.example:GetText(), L["FORMAT_HEADINGS_EXAMPLE"], width - 18, height - 7)
                panel:SetHeight(height)
                y = y + height + 6
            end
            y = y + 14
        end
        child:SetHeight(math.max(1, y - 14))
        scroll:UpdateScrollChildRect()
    end
    function help:RefreshFormattingPreview()
        if self:IsShown() then Layout() end
    end
    scroll:HookScript("OnSizeChanged", Layout)
    help:HookScript("OnShow", function()


        local pending = editor.formattingHelpOpeningFocus
        editor.formattingHelpOpeningFocus = nil
        help.focusReturn = CaptureFormattingHelpFocus(editor)
            or (pending and (not pending.expires or pending.expires >= GetTime()) and pending or nil)
        local focused = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if focused and focused ~= editor.titleInput and focused ~= editor.contentInput then
            help.focusReturn = nil
        end
        help:RegisterEvent("GLOBAL_MOUSE_DOWN")
        FitScreen()
        Layout()
    end)
    help:HookScript("OnEvent", function(_, event)
        if event == "GLOBAL_MOUSE_DOWN" and not help:IsMouseOver()
            and not editor.formattingButton:IsMouseOver() then


            help.focusReturn = nil
        end
    end)
    help:HookScript("OnHide", function()
        help:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        local pending = help.focusReturn
        if not pending then return end

        C_Timer.After(0, function()
            if help.focusReturn ~= pending then return end
            help.focusReturn = nil
            if not help:IsShown() and editor:IsShown() and pending.input:IsEnabled()
                and GetCurrentKeyBoardFocus and not GetCurrentKeyBoardFocus() then
                pending.input:SetFocus()
            end
        end)
    end)
    local close = PRUI.Button(help, L["Close"], {width = 104, height = 26})
    close:SetPoint("BOTTOMRIGHT", help, "BOTTOMRIGHT", -16, 12)
    close:SetScript("OnClick", function() help:Hide() end)
    help.dismissButton = close
    help:Hide()
    return help
end

local function DismissFormattingHelp(frame)
    if frame.formattingHelp and frame.formattingHelp:IsShown() then
        frame.formattingHelp:Hide()
        return true
    end
    return false
end

function ParchmentReader:CreateBookEditorFrame()
    local Theme = self.Theme
    local PRUI = self.PRUI
    local frame = PRUI.Window(UIParent, {
        name = "ParchmentReaderEditorFrame",
        title = L["Add Book"],
    })
    frame:SetSize(540, 500)
    frame.draftGeneration = 0
    frame:SetPoint("CENTER")
    frame:EnableMouse(true)
    PRUI.SetAddonFrameLayer(frame, PRUI.ADDON_FRAME_LEVELS.WINDOW)
    frame:SetToplevel(true)
    self:RegisterEscapeClose("ParchmentReaderEditorFrame")

    StaticPopupDialogs["PARCHMENTREADER_DISCARD_CHANGES"] = {
        text = L["Discard unsaved changes?"],
        button1 = L["Discard Changes"],
        button2 = L["Keep Editing"],
        OnAccept = function(_, data)
            local editorFrame = data.editorFrame
            if editorFrame.draftGeneration ~= data.generation
                or editorFrame.pendingDiscardData ~= data then return end
            local action = editorFrame.pendingEditorAction or "close"
            local pendingBookKey = editorFrame.pendingBookKey
            ParchmentReader:ClearEditorDraft(editorFrame)
            InvalidateEditorConfirmations(editorFrame)
            editorFrame.isDirty = false
            if action == "open" then
                ParchmentReader:ShowBookEditor(pendingBookKey)
            else
                editorFrame:Hide()
            end
        end,
        OnCancel = function(_, data)
            local editorFrame = data.editorFrame
            if editorFrame.draftGeneration ~= data.generation
                or editorFrame.pendingDiscardData ~= data then return end
            editorFrame.discardPopup = nil
            editorFrame.pendingDiscardData = nil
            ClearPendingEditorAction(editorFrame)
            editorFrame:Show()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
    }

    frame.closeButton:SetScript("OnClick", function()
        RequestEditorClose(frame)
    end)

    local helpButton = PRUI.IconButton(frame.topbar, nil, L["Keyboard Help"], {
        width = 24,
        height = 24,
        iconText = "?",
        fontObject = "GameFontNormalSmall",
    })
    helpButton:SetPoint("RIGHT", frame.closeButton, "LEFT", -4, 0)
    helpButton:SetScript("OnClick", function()
        frame.titleInput:ClearFocus()
        frame.contentInput:ClearFocus()
        ParchmentReader:ToggleKeyboardHelp()
    end)
    frame.helpButton = helpButton
    local formattingButton = PRUI.Button(frame.topbar, L["Formatting Help"], {
        width = 156, height = 24, fontObject = "GameFontNormalSmall",
    })
    formattingButton:SetWidth(math.max(156,
        (formattingButton.label:GetStringWidth() or 0) + 20))
    formattingButton:SetPoint("RIGHT", helpButton, "LEFT", -6, 0)
    formattingButton:HookScript("OnMouseDown", function()



        if not (frame.formattingHelp and frame.formattingHelp:IsShown()) then
            local pending = CaptureFormattingHelpFocus(frame) or frame.formattingHelpOpeningFocus
            if pending and (not pending.expires or pending.expires >= GetTime()) then
                pending.expires = nil
                frame.formattingHelpOpeningFocus = pending
            else
                frame.formattingHelpOpeningFocus = nil
            end
        end
    end)
    formattingButton:HookScript("OnMouseUp", function()
        local pending = frame.formattingHelpOpeningFocus
        C_Timer.After(0, function()


            if frame.formattingHelpOpeningFocus == pending then
                frame.formattingHelpOpeningFocus = nil
            end
        end)
    end)
    formattingButton:SetScript("OnClick", function()
        if DismissFormattingHelp(frame) then
            frame.formattingHelpOpeningFocus = nil
            return
        end
        frame.formattingHelp = frame.formattingHelp or CreateFormattingHelp(frame)
        frame.formattingHelp:Show()
        frame.formattingHelp:Raise()
    end)
    frame.formattingButton = formattingButton
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", frame.topbar, "LEFT", 12, 0)
    frame.title:SetPoint("RIGHT", formattingButton, "LEFT", -8, 0)


    local titleLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -50)
    titleLabel:SetText(L["Book Title:"])
    PRUI.SetFontStringColor(titleLabel, Theme:Get("text", "secondary"))

    local titleInput, titleSurface = PRUI.EditBox(frame)
    titleSurface:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 0, -6)
    titleSurface:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    titleSurface:SetHeight(28)
    titleInput:SetMaxLetters(100)
    titleInput:SetScript("OnEscapePressed", function(input)
        if not DismissFormattingHelp(frame) then input:ClearFocus() end
    end)
    titleInput:HookScript("OnTextChanged", function()
        RefreshEditorDirtyState(frame)
    end)
    frame.titleInput = titleInput


    local collLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    collLabel:SetPoint("TOPLEFT", titleSurface, "BOTTOMLEFT", 0, -14)
    collLabel:SetText(L["Collection:"])
    PRUI.SetFontStringColor(collLabel, Theme:Get("text", "secondary"))
    frame.collLabel = collLabel

    local collectionPicker = PRUI.Dropdown(frame, {
        popoverName = "ParchmentReaderEditorCollectionPopover", popoverShadow = false,
        items = BuildCollectionPickerItems(), getItems = BuildCollectionPickerItems,
        searchable = true, searchThreshold = 8, maxRows = 8,
        onValueChanged = function(value)
            frame.selectedCollection = value
            RefreshEditorDirtyState(frame)
        end,
    })
    collectionPicker:SetPoint("LEFT", collLabel, "RIGHT", 8, 0)
    collectionPicker:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    frame.collectionPicker = collectionPicker
    frame.selectedCollection = nil


    local contentLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    contentLabel:SetPoint("TOPLEFT", collLabel, "BOTTOMLEFT", 0, -24)
    contentLabel:SetText(L["Book Content:"])
    PRUI.SetFontStringColor(contentLabel, Theme:Get("text", "secondary"))

    local characterCount = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    characterCount:SetPoint("TOP", contentLabel, "TOP", 0, 0)
    characterCount:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    characterCount:SetJustifyH("RIGHT")
    PRUI.SetFontStringColor(characterCount, Theme:Get("text", "muted"))
    frame.characterCount = characterCount


    local contentSurface = PRUI.Panel(frame, {color = Theme:Get("bg", "surface")})
    contentSurface:SetPoint("TOPLEFT", contentLabel, "BOTTOMLEFT", 0, -6)
    contentSurface:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 56)
    PRUI.ApplyPaperSurface(contentSurface)
    PRUI.ApplyHolidayBackground(frame, "HallowsEndQuickNoteBC1", 2, 0.20, {
        inset = 1, alignY = 0, surfaces = {contentSurface},
    })
    frame.contentSurface = contentSurface

    local scrollFrame = CreateFrame(
        "ScrollFrame", "BookEditorScrollFrame", contentSurface, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", contentSurface, "TOPLEFT", 8, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", contentSurface, "BOTTOMRIGHT", -24, 8)
    PRUI.StyleScrollFrame(scrollFrame)
    frame.contentScroll = scrollFrame

    local editBox = CreateFrame("EditBox", nil, scrollFrame)
    editBox:SetMultiLine(true)
    editBox:SetAllPoints(scrollFrame)
    editBox:SetFontObject(GetEditorBodyFont())
    PRUI.SetFontStringColor(editBox, Theme:Get("text", "primary"))
    editBox:SetAutoFocus(false)
    editBox:EnableMouse(true)
    editBox:EnableKeyboard(true)
    if InCombatLockdown() then
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    else
        editBox:SetPropagateKeyboardInput(false)
    end
    editBox:SetAltArrowKeyMode(false)
    local selectionColor = Theme:Get("accent", "gold")
    Theme:BindColor(editBox, "SetHighlightColor", selectionColor, 0.38)
    editBox.pruiContainer = contentSurface

    editBox:SetScript("OnEscapePressed", function(input)
        if not DismissFormattingHelp(frame) then input:ClearFocus() end
    end)
    editBox:SetScript("OnEditFocusGained", function()
        if not editBox.pruiInvalid then
            PRUI.SetBorderColor(contentSurface, Theme:Get("accent", "goldDim"))
        end
    end)
    editBox:SetScript("OnEditFocusLost", function()
        if not editBox.pruiInvalid then
            PRUI.SetBorderColor(contentSurface, Theme:Get("border", "subtle"))
        end
    end)
    editBox:SetScript("OnCursorChanged", function(_, _x, y, _cursorWidth, height)
        if editBox.pruiRefreshingThemeInk then return end
        local cursorTop = -(y or 0)
        local cursorBottom = cursorTop + (height or 0)
        local scrollOffset = scrollFrame:GetVerticalScroll() or 0
        local viewportHeight = scrollFrame:GetHeight() or 0
        if cursorTop < scrollOffset then
            scrollFrame:SetVerticalScroll(cursorTop)
        elseif cursorBottom > scrollOffset + viewportHeight then
            scrollFrame:SetVerticalScroll(cursorBottom - viewportHeight)
        end
    end)
    editBox:SetScript("OnTextChanged", function(input)
        if input.pruiInvalid then
            PRUI.SetEditBoxInvalid(input, false)
        end
        RefreshContentInputLayout(frame)
        RefreshCharacterCount(frame)
        RefreshEditorDirtyState(frame)
    end)

    scrollFrame:SetScrollChild(editBox)
    editBox:SetFrameLevel(scrollFrame:GetFrameLevel() + 1)
    frame.contentInput = editBox
    for _, input in ipairs({titleInput, editBox}) do
        input:HookScript("OnEditFocusLost", function(lostInput)



            if frame:IsShown() and formattingButton:IsMouseOver()
                and not (frame.formattingHelp and frame.formattingHelp:IsShown()) then
                local pending = frame.formattingHelpOpeningFocus
                if not pending or pending.input ~= lostInput or pending.expires then
                    frame.formattingHelpOpeningFocus = {input = lostInput, expires = GetTime() + 0.5}
                end
            end
        end)
    end

    local function FocusContentInput()
        if editBox:IsEnabled() then
            editBox:SetFocus()
        end
    end

    contentSurface:EnableMouse(true)
    contentSurface:SetScript("OnMouseDown", FocusContentInput)
    scrollFrame:SetScript("OnSizeChanged", function()
        RefreshContentInputLayout(frame)
    end)
    scrollFrame:HookScript("OnVerticalScroll", function()
        RefreshContentInputHitRect(frame)
    end)
    scrollFrame:HookScript("OnScrollRangeChanged", function()
        RefreshContentInputHitRect(frame)
    end)
    frame:HookScript("OnShow", function()
        RefreshContentInputLayout(frame)
    end)
    frame:SetScript("OnEvent", function(editorFrame, event)
        if event == "PLAYER_REGEN_ENABLED" then
            editorFrame.contentInput:SetPropagateKeyboardInput(false)
            editorFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        end
    end)
    frame:HookScript("OnHide", function()
        frame.formattingHelpOpeningFocus = nil
        if frame.formattingHelp then frame.formattingHelp.focusReturn = nil end
        DismissFormattingHelp(frame)
        titleInput:ClearFocus()
        editBox:ClearFocus()
        if frame.isDirty then
            frame:Show()
            ShowDiscardConfirmation(frame)
        end
    end)


    local relatedRegions = {
        IsShown = function() return true end,
        IsMouseOver = function()
            local help = frame.formattingHelp
            return collectionPicker.popover:IsShown() and collectionPicker.popover:IsMouseOver()
                or help and help:IsShown() and help:IsMouseOver()
        end,
    }
    PRUI.BindEditorFocusRelease(frame, {titleInput, editBox}, relatedRegions)


    local saveBtn = PRUI.Button(frame, L["Save Book"], {width = 132, height = 26})
    saveBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 16)
    PRUI.SetButtonTextColor(saveBtn, Theme:Get("accent", "gold"))
    saveBtn:SetScript("OnClick", function()
        ParchmentReader:SaveBook()
    end)


    local deleteBtn = PRUI.Button(frame, L["Move to Trash"], {width = 136, height = 26})
    deleteBtn:SetPoint("LEFT", saveBtn, "RIGHT", 8, 0)
    PRUI.SetButtonTextColor(deleteBtn, Theme:Get("state", "danger"))
    deleteBtn:SetScript("OnClick", function()
        ParchmentReader:DeleteBook()
    end)
    frame.deleteBtn = deleteBtn


    local cancelBtn = PRUI.Button(frame, L["Cancel"], {width = 104, height = 26})
    cancelBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 16)
    cancelBtn:SetScript("OnClick", function()
        RequestEditorClose(frame)
    end)


    local statusLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusLabel:SetPoint("LEFT", deleteBtn, "RIGHT", 10, 0)
    statusLabel:SetPoint("RIGHT", cancelBtn, "LEFT", -10, 0)
    statusLabel:SetJustifyH("CENTER")
    PRUI.SetFontStringColor(statusLabel, Theme:Get("text", "muted"))
    frame.statusLabel = statusLabel

    frame:Hide()
    return frame
end

local function RefreshCollectionPicker(frame, activeCollection)
    local items = BuildCollectionPickerItems()
    frame.selectedCollection = activeCollection
    frame.collectionPicker.popover:Hide()
    frame.collectionPicker:SetItems(items)
    frame.collectionPicker:SetValue(activeCollection, true)
end

function ParchmentReader:RefreshEditorCollections()
    local frame = ParchmentReaderEditorFrame
    if not frame or not frame.collectionPicker then return end
    local items = BuildCollectionPickerItems()

    frame.collectionPicker:SetItems(items)
    frame.collectionPicker:SetValue(frame.selectedCollection, true)
    RefreshEditorDirtyState(frame)
end

function ParchmentReader:ShowBookEditor(bookKey)
    local quick = ParchmentReaderQuickNoteFrame
    if bookKey and quick and quick:IsShown() and quick.editingBook == bookKey then
        self:ShowQuickNote()
        return
    end
    local existing = ParchmentReaderEditorFrame
    if bookKey and existing and existing:IsShown() and existing.editingBook == bookKey then
        existing:Raise()
        return
    end
    local quickDraft = self:GetEditorDraft("quickNote")
    if bookKey and quickDraft and quickDraft.source and quickDraft.source.key == bookKey
        and not (quick and quick:IsShown() and quick.draftSlot) then
        self:OfferEditorDraft("quickNote", function() self:ShowBookEditor(bookKey) end,
            function(draft, copy) self:RestoreQuickNoteDraft(draft, copy) end)
        return
    end
    if not (existing and existing:IsShown() and existing.draftSlot) then
        if self:OfferEditorDraft("book", function() self:ShowBookEditor(bookKey) end,
            function(draft, copy) self:RestoreBookDraft(draft, copy) end) then return end
    end
    if bookKey then
        local book = self.books[bookKey]
        if not book then
            self:PrintMessage("Book not found.")
            return
        end
    end

    if not ParchmentReaderEditorFrame then
        self:CreateBookEditorFrame()
    end

    local frame = ParchmentReaderEditorFrame
    if frame:IsShown() and frame.isDirty then
        ShowDiscardConfirmation(frame, "open", bookKey)
        return
    end

    InvalidateEditorConfirmations(frame)
    frame.quickNoteSave = nil
    frame.editingBook = bookKey
    frame.syncingEditor = true

    if bookKey then

        local book = self.books[bookKey]
        local displayTitle = book and book.title or bookKey
        frame.title:SetText(string.format(L["Edit Book: %s"], displayTitle))
        frame.titleInput:SetText(displayTitle)
        frame.titleInput:Enable()

        if book then
            frame.contentInput:SetText(book.content)
            ResetContentInputState(frame)
            RefreshCollectionPicker(frame, book.collection)
        else
            RefreshCollectionPicker(frame, nil)
        end

        local saved = ParchmentReaderDB.customBooks and ParchmentReaderDB.customBooks[bookKey]
        local modifiedAt = saved and saved.modifiedAt
        if modifiedAt then
            frame.statusLabel:SetText(string.format(
                L["Modified: %s"], FormatTimeAgo(modifiedAt)))
            frame.statusLabel:Show()
        else
            frame.statusLabel:Hide()
        end

        frame.deleteBtn:Show()
    else

        frame.title:SetText(L["Add Book"])
        frame.titleInput:SetText("")
        frame.titleInput:Enable()
        frame.contentInput:SetText("")
        ResetContentInputState(frame)

        RefreshCollectionPicker(frame, ParchmentReader.currentCollection)
        frame.statusLabel:Hide()
        frame.deleteBtn:Hide()
    end

    frame.syncingEditor = false
    CaptureEditorBaseline(frame)

    frame:Show()
    frame:Raise()
    RefreshContentInputLayout(frame)
end

function ParchmentReader:RestoreBookDraft(draft, copy)
    local source = not copy and draft.source or nil
    local quick = ParchmentReaderQuickNoteFrame
    if source and quick and quick:IsShown() and quick.editingBook == source.key then
        self:PrintMessage("This book is already open in another editor. Close it before restoring this draft.")
        return
    end

    local drafts = ParchmentReaderDB.editorDrafts
    drafts.book = nil
    self:ShowBookEditor(source and source.key)
    drafts.book = draft
    local frame = ParchmentReaderEditorFrame
    frame.syncingEditor = true
    local collection = self:DraftCollection(draft.collection)
    frame.titleInput:SetText(copy and self:UniqueDraftTitle(collection, draft.title) or draft.title)
    frame.contentInput:SetText(draft.content)
    RefreshCollectionPicker(frame, collection)
    frame.editorBaseline = copy and {title = "", content = "", collection = collection}
        or {title = draft.original.title, content = draft.original.content,
            collection = self:DraftCollection(draft.original.collection)}
    frame.quickNoteSave = draft.quickNoteSave
    self:CaptureEditorDraft(frame, "book", frame.editorBaseline)
    frame.syncingEditor = false
    frame.isDirty = true
    RefreshCharacterCount(frame)
    if copy then self:SyncEditorDraft(frame) end
end

function ParchmentReader:SaveBook()
    local frame = ParchmentReaderEditorFrame
    local title = trim(frame.titleInput:GetText() or "")
    local content = frame.contentInput:GetText()
    local titleInvalid = title == ""
    local contentInvalid = not content or trim(content) == ""
    self.PRUI.SetEditBoxInvalid(frame.titleInput, titleInvalid)
    self.PRUI.SetEditBoxInvalid(frame.contentInput, contentInvalid)

    if titleInvalid then
        self:PrintMessage("Please enter a book title.")
        return
    end

    if contentInvalid then
        self:PrintMessage("Please enter book content.")
        return
    end

    local ok, newKey, reason = self:SaveCustomBook(
        frame.editingBook, title, content, frame.selectedCollection, frame.savedBookBaseline)
    if not ok then
        if reason == "duplicate" then self.PRUI.SetEditBoxInvalid(frame.titleInput, true) end
        return
    end
    if frame.quickNoteSave then ParchmentReaderDB.lastQuickNote = newKey end
    self:ClearEditorDraft(frame)
    if self.RefreshQuickNoteResumeRow then self:RefreshQuickNoteResumeRow() end
    frame.isDirty = false
    InvalidateEditorConfirmations(frame)
    frame:Hide()
end


function ParchmentReader:SaveCustomBook(oldKey, title, content, collection, baseline, options)
    if collection ~= nil then
        local found = false
        for _, name in ipairs(ParchmentReaderDB.collections or {}) do
            if name == collection then found = true; break end
        end
        if not found then
            self:PrintMessage("The selected collection no longer exists. Choose another collection.")
            return false
        end
    end
    local newKey = self:BookKey(collection, title)
    local savedBooks = ParchmentReaderDB.customBooks or {}
    local oldBook = oldKey and self.books[oldKey]
    if oldKey and not oldBook then
        self:PrintMessage(baseline and "This book changed or was deleted. Your draft has been kept." or "Book not found.")
        return false
    end


    if oldKey ~= newKey and (self.books[newKey] or savedBooks[newKey]) then
        self:PrintMessage(
            "A book with this title already exists in the selected collection.")
        return false, nil, "duplicate"
    end

    if oldKey and baseline and not self:SavedBookMatchesBaseline(oldKey, baseline) then
        self:PrintMessage("This book changed or was deleted. Your draft has been kept.")
        return false
    end

    local oldSaved = oldKey and savedBooks[oldKey]
    local createdAt = type(oldSaved) == "table" and oldSaved.createdAt or nil
    local rekeyed = oldKey and oldKey ~= newKey
    local contentChanged = oldBook and oldBook.content ~= content

    if oldKey and self.currentBook == oldKey then

        self:SyncReadingPosition()
        if rekeyed or contentChanged then
            self:CancelReaderJumpRequests()
        end
        if contentChanged then
            if self.readerContentsNavigation then self:EndContentsNavigation(true) end
            self:EndContentSearchNavigation(true)
            if rekeyed then
                self.currentReadingOffset = self:ResolveReadingPosition(
                    self:NormalizeLayoutText(content, self:GetBookLineBreakMode(oldKey)),
                    self:GetSavedReadingPosition(oldKey)) or self.currentReadingOffset
            end
        elseif rekeyed and self.readerSearchNavigation
            and self.readerSearchNavigation.bookKey == oldKey
        then
            self.readerSearchNavigation.bookKey = newKey
        end
    end

    if rekeyed then
        savedBooks[oldKey] = nil
        self.books[oldKey] = nil
        if ParchmentReaderDB.bookPages and ParchmentReaderDB.bookPages[oldKey] then
            ParchmentReaderDB.bookPages[newKey] = ParchmentReaderDB.bookPages[oldKey]
            ParchmentReaderDB.bookPages[oldKey] = nil
        end
        self:MoveReadingPosition(oldKey, newKey)
        self:RekeyLibraryViewBook(oldKey, newKey)
        if ParchmentReaderDB.selectedBook == oldKey then
            ParchmentReaderDB.selectedBook = newKey
        end
        if self.currentBook == oldKey then
            self.currentBook = newKey
        end
    end


    ParchmentReaderDB.customBooks = savedBooks
    local now = time()

    local lineBreakMode
    if oldKey then

        lineBreakMode = self:NormalizeLineBreakMode(
            type(oldSaved) == "table" and oldSaved.lineBreaks or nil)
    else
        lineBreakMode = self:NormalizeLineBreakMode(options and options.lineBreaks)
    end
    ParchmentReaderDB.customBooks[newKey] = {
        content    = content,
        collection = collection,
        createdAt  = createdAt or now,
        modifiedAt = now,
        revision = (type(oldSaved) == "table" and oldSaved.revision or 0) + 1,
        lineBreaks = lineBreakMode == "preserve" and "preserve" or nil,
    }


    self.books[newKey] = {
        title      = title,
        content    = content,
        totalPages = 1,
        custom     = true,
        collection = collection,
    }

    if rekeyed then self:RekeyOpenBookReferences(oldKey, newKey) end


    if ParchmentReaderFrame then
        ParchmentReader:RefreshBookList()
    end


    if ParchmentReaderFrame and ParchmentReaderFrame:IsShown() then
        if self.currentBook == newKey then
            self:UpdateReader(rekeyed and "book-key-changed" or nil)
        end
    end
    if self.RefreshQuickNoteResumeRow then self:RefreshQuickNoteResumeRow() end
    return true, newKey
end

function ParchmentReader:DeleteBook()
    local frame = ParchmentReaderEditorFrame
    if frame and frame.editingBook then
        return self:RequestTrashBook(frame.editingBook, frame)
    end
end
