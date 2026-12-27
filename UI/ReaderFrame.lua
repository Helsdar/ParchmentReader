


local Theme = ParchmentReader.Theme
local PRUI = ParchmentReader.PRUI
local L = ParchmentReader.L
local COLLECTION_ROW_POOL_SIZE = 10
local COLLECTION_ROW_HEIGHT = 24
local BOOK_MOVE_ROW_POOL_SIZE = 10
local BOOK_MOVE_ROW_HEIGHT = 24
local BOOKMARK_ROW_POOL_SIZE = 6
local BOOKMARK_ROW_HEIGHT = 40
local BOOKMARK_POPOVER_MAX_WIDTH = 340
local BOOKMARK_POPOVER_HEADER_HEIGHT = 38
local BOOKMARK_POPOVER_FOOTER_HEIGHT = 38
local BOOKMARK_POPOVER_MARGIN = 6
local CONTENTS_ROW_POOL_SIZE = 6
local CONTENTS_ROW_HEIGHT = 28
local CONTENTS_HEADER_HEIGHT = 34
local CONTENTS_FOOTER_HEIGHT = 30

local NATIVE_TOOLTIP_COLORS = {
    collection = {0.82, 0.68, 0.38},
    date = {0.65, 0.65, 0.65},
    action = {0.80, 0.80, 0.80},
}
local READER_FOCUS_MODIFIER_KEYS = {
    LALT = true,
    LCTRL = true,
    LSHIFT = true,
    RALT = true,
    RCTRL = true,
    RSHIFT = true,
}
local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function CollectionExists(name)
    for _, collectionName in ipairs(ParchmentReaderDB.collections or {}) do
        if collectionName == name then return true end
    end
    return false
end

local function SetFontStringColor(fontString, color)
    Theme:BindColor(fontString, "SetTextColor", color)
end

local function SetTextureColor(texture, color)
    Theme:BindColor(texture, "SetVertexColor", color)
end

local function SetCollectionChevronExpanded(chevron, expanded)
    local angle = math.rad(45)
    chevron.left:SetRotation(expanded and angle or -angle)
    chevron.right:SetRotation(expanded and -angle or angle)
end

local function RefreshPinButtonColor(button)
    PRUI.SetButtonTextColor(
        button,
        ParchmentReader:IsReaderPinned()
            and Theme:Get("accent", "gold")
            or nil)
end

local function ConfigureOutsideDismiss(frame, relatedFrameGetter)
    frame:HookScript("OnShow", function(self)
        self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    frame:HookScript("OnHide", function(self)
        self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    frame:SetScript("OnEvent", function(self, event)
        if event ~= "GLOBAL_MOUSE_DOWN" or self:IsMouseOver() then return end
        if self.owner and self.owner:IsMouseOver() then return end
        local relatedFrame = relatedFrameGetter and relatedFrameGetter()
        if relatedFrame and relatedFrame:IsShown() and relatedFrame:IsMouseOver() then
            return
        end
        self:Hide()
    end)
end

local function HideReaderMenus(frame)
    if frame then
        if frame.collectionPopover then frame.collectionPopover:Hide() end
        if frame.bookmarkPopover then frame.bookmarkPopover:Hide() end
        if frame.contentsPopover then frame.contentsPopover:Hide() end
        if frame.searchOptionsPopover then frame.searchOptionsPopover:Hide() end
    end
    local menus = {
        _G.ParchmentReaderCollectionContextMenu,
        _G.ParchmentReaderBookContextMenu,
        _G.ParchmentReaderBookMovePopover,
        _G.ParchmentReaderRecentContextMenu,
        _G.ParchmentReaderLibrarySortMenu,
    }
    for _, menu in pairs(menus) do
        menu:Hide()
    end
end

function ParchmentReader:HideReaderMenus()
    HideReaderMenus(ParchmentReaderFrame)
    GameTooltip:Hide()
end

function ParchmentReader:ConfirmClearReadingHistory()
    StaticPopupDialogs["PARCHMENTREADER_CLEAR_RECENT"] = {
        text = L["Clear reading history? Books and favorites will be kept."],
        button1 = L["Clear History"],
        button2 = L["Cancel"],
        OnAccept = function()
            ParchmentReader:ClearRecentBooks()
            ParchmentReader:RefreshBookList()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
    }
    StaticPopup_Show("PARCHMENTREADER_CLEAR_RECENT")
end

function ParchmentReader:ShowRecentContextMenu(anchor)
    local menu = _G.ParchmentReaderRecentContextMenu
    local wasShown = menu and menu:IsShown()
    HideReaderMenus(ParchmentReaderFrame)
    GameTooltip:Hide()
    anchor.pruiTooltipGeneration = (anchor.pruiTooltipGeneration or 0) + 1
    if wasShown then return end

    if not menu then
        menu = PRUI.Panel(UIParent, {
            name = "ParchmentReaderRecentContextMenu",
            color = Theme:Get("bg", "popover"),
            shadow = false,
        })
        PRUI.SetAddonFrameLayer(menu, PRUI.ADDON_FRAME_LEVELS.POPOVER)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        self:RegisterEscapeClose("ParchmentReaderRecentContextMenu")
        menu.clearButton = PRUI.Button(menu, L["Clear Reading History"] .. "...", {
            height = 24,
            justifyH = "LEFT",
            skinRole = "row",
        })
        menu.clearButton:SetPoint("TOPLEFT", menu, "TOPLEFT", 5, -5)
        menu.clearButton:SetScript("OnClick", function()
            menu:Hide()
            if #ParchmentReader:GetRecentBookKeys() > 0 then
                ParchmentReader:ConfirmClearReadingHistory()
            end
        end)
        local measure = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        measure:SetText(L["Clear Reading History"] .. "...")
        local width = math.max(144, math.ceil(measure:GetStringWidth()) + 26)
        measure:Hide()
        menu:SetSize(width, 34)
        menu.clearButton:SetWidth(width - 10)
        ConfigureOutsideDismiss(menu)
        menu:Hide()
    end
    if #self:GetRecentBookKeys() > 0 then
        menu.clearButton:Enable()
    else
        menu.clearButton:Disable()
    end
    PRUI.RefreshButton(menu.clearButton)
    menu.owner = anchor
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    menu:Show()
end

local LIBRARY_SORT_OPTIONS = {
    {mode = "title", label = "Title (A-Z)"},
    {mode = "modified", label = "Recently modified"},
    {mode = "added", label = "Recently added"},
}
local LIBRARY_SORT_ROW_HEIGHT = 24

local function GetLibrarySortLabel(mode)
    for _, option in ipairs(LIBRARY_SORT_OPTIONS) do
        if option.mode == mode then return L[option.label] end
    end
    return L[LIBRARY_SORT_OPTIONS[1].label]
end

local function SetLibrarySortRowSelected(row, selected)
    PRUI.SetButtonTextColor(
        row,
        Theme:Get(selected and "accent" or "text", selected and "gold" or "secondary"))
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.pruiContent, "LEFT", selected and 15 or 10, 0)
    row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", -8, 0)
    row.selectedRail:SetShown(selected)
end

local function RefreshLibrarySortMenu(menu)
    local mode = ParchmentReader:GetLibrarySortMode()
    for _, row in ipairs(menu.rows) do
        SetLibrarySortRowSelected(row, row.mode == mode)
    end
end

local function GetLibrarySortMenu()
    local menu = _G.ParchmentReaderLibrarySortMenu
    if menu then return menu end

    menu = PRUI.Panel(UIParent, {
        name = "ParchmentReaderLibrarySortMenu",
        color = Theme:Get("bg", "popover"),
        borderColor = Theme:Get("border", "elevated"),

        shadow = false,
    })
    PRUI.SetAddonFrameLayer(menu, PRUI.ADDON_FRAME_LEVELS.POPOVER)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu.rows = {}
    ParchmentReader:RegisterEscapeClose("ParchmentReaderLibrarySortMenu")

    local header = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("LEFT", menu, "TOPLEFT", 9, -14)
    header:SetText(L["SORT BY"])
    SetFontStringColor(header, Theme:Get("accent", "gold"))

    local headerRule = menu:CreateTexture(nil, "BORDER")
    headerRule:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -27)
    headerRule:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -27)
    headerRule:SetHeight(1)
    Theme:BindColor(headerRule, "SetColorTexture", Theme:Get("border", "elevated"))

    local measure = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local width = math.ceil(header:GetStringWidth()) + 18
    for index, option in ipairs(LIBRARY_SORT_OPTIONS) do
        local row = PRUI.Button(menu, L[option.label], {
            height = LIBRARY_SORT_ROW_HEIGHT,
            justifyH = "LEFT",
            skinRole = "row",
        })
        local offset = -(29 + (index - 1) * LIBRARY_SORT_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 5, offset)
        row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -5, offset)
        row.label:SetJustifyH("LEFT")

        row.pruiHoverBorderColor = Theme:Get("state", "clear")
        row.pruiSelectedBorderColor = Theme:Get("state", "clear")
        PRUI.SetButtonBorderColor(row, Theme:Get("state", "clear"))
        PRUI.SetButtonIdleBackgroundAlpha(row, 0)

        local selectedRail = row.pruiContent:CreateTexture(nil, "ARTWORK")
        selectedRail:SetPoint("TOPLEFT", row.pruiContent, "TOPLEFT", 4, -4)
        selectedRail:SetPoint("BOTTOMLEFT", row.pruiContent, "BOTTOMLEFT", 4, 4)
        selectedRail:SetWidth(2)
        Theme:BindColor(selectedRail, "SetColorTexture", Theme:Get("accent", "gold"))
        row.selectedRail = selectedRail
        row.mode = option.mode
        row:SetScript("OnClick", function(button)
            menu:Hide()
            ParchmentReader:ApplyLibrarySortMode(button.mode)
        end)
        menu.rows[index] = row

        measure:SetText(L[option.label])
        width = math.max(width, math.ceil(measure:GetStringWidth()) + 36)
    end
    measure:Hide()
    menu:SetSize(
        math.max(144, math.min(260, width)),
        34 + #LIBRARY_SORT_OPTIONS * LIBRARY_SORT_ROW_HEIGHT)
    ConfigureOutsideDismiss(menu)
    menu:HookScript("OnShow", function(self)
        if self.owner then self.owner.sortMenuOpen = true end
        ParchmentReader:RefreshLibrarySortControl()
    end)
    menu:HookScript("OnHide", function(self)
        if self.owner then self.owner.sortMenuOpen = false end
        ParchmentReader:RefreshLibrarySortControl()
    end)
    menu:Hide()
    return menu
end

function ParchmentReader:ShowLibrarySortMenu(anchor)
    local menu = _G.ParchmentReaderLibrarySortMenu
    local wasShown = menu and menu:IsShown()
    HideReaderMenus(ParchmentReaderFrame)
    GameTooltip:Hide()
    anchor.pruiTooltipGeneration = (anchor.pruiTooltipGeneration or 0) + 1
    if wasShown or self:GetLibraryView() == "recent" then return end

    menu = GetLibrarySortMenu()
    RefreshLibrarySortMenu(menu)
    menu.owner = anchor
    menu:ClearAllPoints()

    menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    menu:Show()
end

function ParchmentReader:RefreshLibrarySortControl()
    local frame = ParchmentReaderFrame
    local button = frame and frame.librarySortButton
    if not button then return end

    local recent = self:GetLibraryView() == "recent"
    if recent then
        local menu = _G.ParchmentReaderLibrarySortMenu
        if menu then menu:Hide() end
        button:Disable()
    else
        button:Enable()
    end
    local color
    if recent then
        color = Theme:Get("text", "muted")
    elseif self:GetLibrarySortMode() ~= "title" then
        color = Theme:Get("accent", "gold")
    elseif button.sortHovered or button.sortMenuOpen then
        color = Theme:Get("text", "primary")
    else
        color = Theme:Get("text", "muted")
    end
    Theme:BindIconColor(button.icon, color)
    button:SetAlpha(recent and 0.5 or 1)
end

function ParchmentReader:ApplyLibrarySortMode(mode)
    local previous = self:GetLibrarySortMode()
    local normalized = self:SetLibrarySortMode(mode)
    local menu = _G.ParchmentReaderLibrarySortMenu
    if menu then menu:Hide() end
    local frame = ParchmentReaderFrame
    if not frame then return normalized end
    self:RefreshLibrarySortControl()
    if normalized ~= previous then
        if frame.sidebarScroll then frame.sidebarScroll:SetVerticalScroll(0) end
        self:RefreshBookList()
    end
    return normalized
end

local function GetCollectionNameDialog()
    local dialog = _G.ParchmentReaderCollectionNameDialog
    if dialog then return dialog end

    dialog = PRUI.Panel(UIParent, {
        name = "ParchmentReaderCollectionNameDialog",
        color = Theme:Get("bg", "base"),
        shadow = true,
    })
    dialog:SetSize(320, 150)
    dialog:SetPoint("CENTER")
    PRUI.SetAddonFrameLayer(dialog, PRUI.ADDON_FRAME_LEVELS.MODAL)
    dialog:SetClampedToScreen(true)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderCollectionNameDialog")

    local topbar = PRUI.Panel(dialog, {color = Theme:Get("bg", "sidebar")})
    topbar:SetPoint("TOPLEFT", 1, -1)
    topbar:SetPoint("TOPRIGHT", -1, -1)
    topbar:SetHeight(30)
    PRUI.MakeMovable(dialog, topbar)

    dialog.title = topbar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    dialog.title:SetPoint("CENTER")
    SetFontStringColor(dialog.title, Theme:Get("text", "primary"))

    local label = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -44)
    label:SetText(L["Collection name"])
    SetFontStringColor(label, Theme:Get("text", "secondary"))

    local input = CreateFrame("EditBox", nil, dialog)
    input:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -64)
    input:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -16, -64)
    input:SetHeight(24)
    input:SetAutoFocus(false)
    input:SetMaxLetters(50)
    input:SetFontObject("GameFontNormal")
    input:SetTextInsets(8, 8, 0, 0)
    SetFontStringColor(input, Theme:Get("text", "primary"))
    local inputBackground = input:CreateTexture(nil, "BACKGROUND", nil, -7)
    inputBackground:SetAllPoints()
    local controlColor = Theme:Get("bg", "control")
    Theme:BindColor(inputBackground, "SetColorTexture", controlColor)
    input.pruiBackground = inputBackground
    input.pruiSurfaceRole = "control"
    PRUI.RegisterClassicSurface(input, "chrome")
    PRUI.AddBorder(input, Theme:Get("border", "subtle"))
    dialog.input = input

    dialog.errorText = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dialog.errorText:SetPoint("TOPLEFT", input, "BOTTOMLEFT", 2, -4)
    dialog.errorText:SetPoint("TOPRIGHT", input, "BOTTOMRIGHT", -2, -4)
    dialog.errorText:SetWordWrap(true)
    dialog.errorText:SetText(
        L["A collection with this name already exists."])
    SetFontStringColor(dialog.errorText, Theme:Get("state", "danger"))
    dialog.errorText:Hide()

    dialog.acceptButton = PRUI.Button(
        dialog, L["Create"], {width = 140, height = 24})
    dialog.acceptButton:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", 16, 12)

    local cancelButton = PRUI.Button(
        dialog, L["Cancel"], {width = 110, height = 24})
    cancelButton:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -16, 12)
    cancelButton:SetScript("OnClick", function()
        dialog:Hide()
    end)

    local function ShowError(message)
        dialog.errorText:SetText(message)
        dialog.errorText:Show()
        dialog:SetHeight(math.max(150, dialog.errorText:GetStringHeight() + 132))
    end

    local function Submit()
        local name = strtrim(dialog.input:GetText() or "")
        if name == "" then return end
        if name ~= dialog.oldName and CollectionExists(name) then
            ShowError(L["A collection with this name already exists."])
            return
        end

        if dialog.oldName then
            local renamed, reason, title =
                ParchmentReader:RenameCollection(dialog.oldName, name)
            if not renamed then
                if reason == "duplicate-collection" then
                    ShowError(L["A collection with this name already exists."])
                elseif reason == "duplicate-book" then
                    ShowError(string.format(
                        L["A book named “%s” already uses the new collection name."],
                        title or L["this book"]))
                else
                    ShowError(L["The collection could not be renamed safely."])
                end
                return
            end
        else
            ParchmentReader:AddCollection(name)
        end
        dialog:Hide()
    end

    dialog.acceptButton:SetScript("OnClick", Submit)
    input:SetScript("OnEnterPressed", Submit)
    input:SetScript("OnEscapePressed", function()
        dialog:Hide()
    end)
    input:SetScript("OnTextChanged", function()
        dialog.errorText:Hide()
        dialog:SetHeight(150)
    end)
    dialog:Hide()
    return dialog
end

local function ShowCollectionNameDialog(oldName)
    local dialog = GetCollectionNameDialog()
    dialog.oldName = oldName
    dialog.title:SetText(oldName and L["Rename Collection"] or L["New Collection"])
    dialog.acceptButton:SetText(oldName and L["Rename"] or L["Create"])
    dialog.input:SetText(oldName or "")
    dialog.errorText:Hide()
    dialog:Show()
    dialog.input:SetFocus()
    if oldName then
        dialog.input:HighlightText()
    end
end

local function GetDeleteCollectionDialog()
    local dialog = _G.ParchmentReaderDeleteCollectionDialog
    if dialog then return dialog end

    dialog = PRUI.Panel(UIParent, {
        name = "ParchmentReaderDeleteCollectionDialog",
        color = Theme:Get("bg", "base"),
        shadow = true,
    })
    dialog:SetSize(440, 174)
    dialog:SetPoint("CENTER")
    PRUI.SetAddonFrameLayer(dialog, PRUI.ADDON_FRAME_LEVELS.MODAL)
    dialog:SetClampedToScreen(true)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderDeleteCollectionDialog")

    local topbar = PRUI.Panel(dialog, {color = Theme:Get("bg", "sidebar")})
    topbar:SetPoint("TOPLEFT", 1, -1)
    topbar:SetPoint("TOPRIGHT", -1, -1)
    topbar:SetHeight(30)
    PRUI.MakeMovable(dialog, topbar)

    local title = topbar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("CENTER")
    title:SetText(L["Delete Collection"])
    SetFontStringColor(title, Theme:Get("text", "primary"))

    dialog.message = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    dialog.message:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, -46)
    dialog.message:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -20, -46)
    dialog.message:SetJustifyH("CENTER")
    dialog.message:SetText(
        L["Books in this collection will be moved to No Collection."])
    SetFontStringColor(dialog.message, Theme:Get("text", "secondary"))

    dialog.errorText = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dialog.errorText:SetPoint("TOPLEFT", dialog.message, "BOTTOMLEFT", 0, -8)
    dialog.errorText:SetPoint("TOPRIGHT", dialog.message, "BOTTOMRIGHT", 0, -8)
    dialog.errorText:SetJustifyH("CENTER")
    SetFontStringColor(dialog.errorText, Theme:Get("state", "danger"))
    dialog.errorText:Hide()

    dialog.deleteButton = PRUI.Button(
        dialog, L["Delete"], {width = 140, height = 24})
    dialog.deleteButton:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", 20, 14)
    PRUI.SetButtonTextColor(dialog.deleteButton, Theme:Get("state", "danger"))
    dialog.deleteButton:SetScript("OnClick", function()
        local collectionName = dialog.collectionName
        local deleted, reason, title =
            ParchmentReader:DeleteCollection(collectionName)
        if not deleted then
            if reason == "duplicate" then
                dialog.errorText:SetText(string.format(
                    L["Move or rename “%s” first; No Collection already has that title."],
                    title or L["this book"]))
            elseif reason == "editing" then
                dialog.errorText:SetText(L[
                    "Close the open book editor before deleting this collection."])
            else
                dialog.errorText:SetText(
                    L["The collection could not be deleted safely."])
            end
            dialog.errorText:Show()
            return
        end

        dialog:Hide()
    end)

    local cancelButton = PRUI.Button(
        dialog, L["Cancel"], {width = 110, height = 24})
    cancelButton:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -20, 14)
    cancelButton:SetScript("OnClick", function()
        dialog:Hide()
    end)
    dialog:Hide()
    return dialog
end

local function ShowDeleteCollectionDialog(collectionName)
    local dialog = GetDeleteCollectionDialog()
    dialog.collectionName = collectionName
    dialog.errorText:Hide()
    Theme:SetText(dialog.message, L["Delete |cFFD1AD61%s|r?\nIts books will be moved to No Collection."],
                collectionName)
    dialog:Show()
end

local function GetCollectionContextMenu()
    local menu = _G.ParchmentReaderCollectionContextMenu
    if menu then return menu end

    menu = PRUI.Panel(UIParent, {
        name = "ParchmentReaderCollectionContextMenu",
        color = Theme:Get("bg", "base"),
        shadow = false,
    })
    menu:SetSize(226, 56)
    PRUI.SetAddonFrameLayer(menu, PRUI.ADDON_FRAME_LEVELS.POPOVER)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderCollectionContextMenu")
    menu.labelMeasure = menu:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    menu.labelMeasure:SetWordWrap(false)
    menu.labelMeasure:Hide()

    menu.renameButton = PRUI.Button(menu, L["Rename Collection"], {
        width = 216,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.renameButton:SetPoint("TOPLEFT", menu, "TOPLEFT", 5, -5)
    menu.renameButton.label:ClearAllPoints()
    menu.renameButton.label:SetPoint("LEFT", menu.renameButton.pruiContent, "LEFT", 8, 0)
    menu.renameButton.label:SetPoint("RIGHT", menu.renameButton.pruiContent, "RIGHT", -8, 0)

    menu.deleteButton = PRUI.Button(menu, L["Delete Collection"], {
        width = 216,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.deleteButton:SetPoint("TOPLEFT", menu.renameButton, "BOTTOMLEFT", 0, 0)
    menu.deleteButton.label:ClearAllPoints()
    menu.deleteButton.label:SetPoint("LEFT", menu.deleteButton.pruiContent, "LEFT", 8, 0)
    menu.deleteButton.label:SetPoint("RIGHT", menu.deleteButton.pruiContent, "RIGHT", -8, 0)
    PRUI.SetButtonTextColor(menu.deleteButton, Theme:Get("state", "danger"))

    menu.renameButton:SetScript("OnClick", function()
        local name = menu.collectionName
        menu:Hide()
        if ParchmentReaderFrame and ParchmentReaderFrame.collectionPopover then
            ParchmentReaderFrame.collectionPopover:Hide()
        end
        ShowCollectionNameDialog(name)
    end)
    menu.deleteButton:SetScript("OnClick", function()
        local name = menu.collectionName
        menu:Hide()
        if ParchmentReaderFrame and ParchmentReaderFrame.collectionPopover then
            ParchmentReaderFrame.collectionPopover:Hide()
        end
        ShowDeleteCollectionDialog(name)
    end)

    ConfigureOutsideDismiss(menu, function()
        return ParchmentReaderFrame and ParchmentReaderFrame.collectionPopover
    end)
    menu:Hide()
    return menu
end

local function SizeCollectionContextMenu(menu)
    local buttons = {menu.renameButton, menu.deleteButton}
    local textWidth = 0
    for _, button in ipairs(buttons) do
        menu.labelMeasure:SetText(button.label:GetText())
        textWidth = math.max(textWidth, menu.labelMeasure:GetStringWidth())
    end

    local width = Clamp(math.ceil(textWidth) + 26, 144, 260)
    menu:SetWidth(width)
    for _, button in ipairs(buttons) do button:SetWidth(width - 10) end
end

local function ShowCollectionContextMenu(collectionName, anchor)
    GameTooltip:Hide()
    anchor.pruiTooltipGeneration = (anchor.pruiTooltipGeneration or 0) + 1
    local menu = GetCollectionContextMenu()
    menu.collectionName = collectionName
    SizeCollectionContextMenu(menu)
    menu.owner = anchor
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
    menu:Show()
end

local function GetCollectionLabelTooltip(button)
    local contextMenu = _G.ParchmentReaderCollectionContextMenu
    if contextMenu and contextMenu:IsShown() then return end
    local text = button.item and button.item.label or button.fullLabel
    if not text then return end
    if not button.collectionLabelMeasure then
        local measure = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        measure:SetWordWrap(false)
        measure:Hide()
        button.collectionLabelMeasure = measure
    end
    local measure = button.collectionLabelMeasure
    measure:SetText(text)
    if measure:GetStringWidth() > button.label:GetWidth() then return text end
end

local function BuildCollectionItems()
    local items = {{label = L["All Collections"], isAll = true}}
    for _, collectionName in ipairs(ParchmentReaderDB.collections or {}) do
        items[#items + 1] = {
            label = collectionName,
            name = collectionName,
        }
    end
    return items
end

local function SetCollectionRowSelected(row, selected)
    row.pruiStackedSelected = selected
    PRUI.SetButtonSelected(row, false)

    local background = Theme:Get("bg", selected and "popoverAction" or "popoverRow")
    Theme:BindColor(row.pruiBackground, "SetColorTexture", background)
    PRUI.SetButtonBorderColor(
        row, Theme:Get("border", selected and "elevated" or "subtle"))
    PRUI.SetButtonTextColor(
        row,
        Theme:Get(selected and "accent" or "text", selected and "gold" or "secondary"))

    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.pruiContent, "LEFT", 15, 0)
    row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", -8, 0)
    if selected then
        row.selectedRail:Show()
    else
        row.selectedRail:Hide()
    end
end

local function NormalizeCollectionOffset(value, maximumOffset)
    if type(value) ~= "number" or value ~= value
        or value == math.huge or value == -math.huge then
        value = 0
    end
    return math.floor(Clamp(value, 0, maximumOffset))
end

local function RefreshCollectionPopover(popover, revealSelection)
    popover.items = BuildCollectionItems()
    local itemCount = #popover.items
    local visibleCount = math.min(itemCount, COLLECTION_ROW_POOL_SIZE)
    local maximumOffset = math.max(0, itemCount - COLLECTION_ROW_POOL_SIZE)
    if revealSelection then
        popover.offset = 0
        for index, item in ipairs(popover.items) do
            if item.name and item.name == ParchmentReader.currentCollection then
                popover.offset = math.max(0, index - visibleCount)
                break
            end
        end
    end
    popover.offset = NormalizeCollectionOffset(popover.offset, maximumOffset)
    popover:SetHeight(45 + visibleCount * COLLECTION_ROW_HEIGHT)

    for poolIndex, row in ipairs(popover.rows) do
        row:SetPoint("TOPRIGHT", popover, "TOPRIGHT", maximumOffset > 0 and -15 or -5,
            -(5 + (poolIndex - 1) * COLLECTION_ROW_HEIGHT))
        local item = popover.items[popover.offset + poolIndex]
        if item then
            row.item = item
            row:SetText(item.label)
            local isSelected = item.isAll
                and ParchmentReader.currentCollection == nil
                or item.name == ParchmentReader.currentCollection
            SetCollectionRowSelected(row, isSelected)
            row:Show()
        else
            row.item = nil
            row:Hide()
        end
    end

    PRUI.SetStackedRows(popover.rows, visibleCount)

    local scrollbar = popover.scrollbar
    local trackHeight = visibleCount * COLLECTION_ROW_HEIGHT
    local thumbHeight = math.min(trackHeight,
        math.max(24, trackHeight * visibleCount / itemCount))
    if scrollbar.StopDragging and (scrollbar.maximumOffset ~= maximumOffset
        or scrollbar.trackHeight ~= trackHeight or scrollbar.thumbHeight ~= thumbHeight) then
        scrollbar.StopDragging()
    end
    scrollbar.maximumOffset, scrollbar.trackHeight = maximumOffset, trackHeight
    scrollbar.thumbHeight = thumbHeight
    scrollbar.thumbTop = maximumOffset > 0
        and (trackHeight - thumbHeight) * popover.offset / maximumOffset or 0
    scrollbar:SetHeight(trackHeight)
    scrollbar.thumb:SetHeight(thumbHeight)
    scrollbar.thumb:ClearAllPoints()
    scrollbar.thumb:SetPoint("TOP", scrollbar, "TOP", 0, -scrollbar.thumbTop)
    scrollbar:SetShown(maximumOffset > 0)
end

local function CreateCollectionPopover(readerFrame)
    local popover = PRUI.Panel(UIParent, {
        name = "ParchmentReaderCollectionPopover",
        color = Theme:Get("bg", "popover"),
        borderColor = Theme:Get("border", "elevated"),
        shadow = false,
    })
    popover:SetWidth(224)
    PRUI.SetAddonFrameLayer(popover, PRUI.ADDON_FRAME_LEVELS.POPOVER)
    popover:SetClampedToScreen(true)
    popover:EnableMouse(true)
    popover:EnableMouseWheel(true)
    popover.offset = 0
    popover.rows = {}
    popover:HookScript("OnShow", function() PRUI.RefreshStackedRowGeometry(popover.rows) end)
    popover:HookScript("OnSizeChanged", function() PRUI.RefreshStackedRowGeometry(popover.rows) end)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderCollectionPopover")

    local actionColor = Theme:Get("bg", "popoverAction")

    for index = 1, COLLECTION_ROW_POOL_SIZE do
        local row = PRUI.Button(popover, "", {
            height = COLLECTION_ROW_HEIGHT,
            justifyH = "LEFT",
            skinRole = "row",
        })
        row:SetPoint("TOPLEFT", popover, "TOPLEFT", 5, -(5 + (index - 1) * COLLECTION_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -5, -(5 + (index - 1) * COLLECTION_ROW_HEIGHT))
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local rowColor = Theme:Get("bg", "popoverRow")
        Theme:BindColor(row.pruiBackground, "SetColorTexture", rowColor)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", row.pruiContent, "LEFT", 10, 0)
        row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", -8, 0)
        row.label:SetJustifyH("LEFT")

        local selectedRail = row.pruiContent:CreateTexture(nil, "ARTWORK")
        selectedRail:SetPoint("TOPLEFT", row.pruiContent, "TOPLEFT", 4, -4)
        selectedRail:SetPoint("BOTTOMLEFT", row.pruiContent, "BOTTOMLEFT", 4, 4)
        selectedRail:SetWidth(2)
        local gold = Theme:Get("accent", "gold")
        Theme:BindColor(selectedRail, "SetColorTexture", gold)
        row.selectedRail = selectedRail

        row:SetScript("OnClick", function(button, mouseButton)
            local item = button.item
            if not item then return end
            if mouseButton == "RightButton" and not item.isAll then
                ShowCollectionContextMenu(item.name, button)
                return
            end

            local contextMenu = _G.ParchmentReaderCollectionContextMenu
            if contextMenu then contextMenu:Hide() end
            popover:Hide()
            ParchmentReader:SetCollection(item.isAll and nil or item.name)
        end)
        PRUI.AttachTooltip(row, GetCollectionLabelTooltip)
        popover.rows[index] = row
    end

    local separator = popover:CreateTexture(nil, "BORDER")
    separator:SetPoint("BOTTOMLEFT", popover, "BOTTOMLEFT", 8, 32)
    separator:SetPoint("BOTTOMRIGHT", popover, "BOTTOMRIGHT", -8, 32)
    separator:SetHeight(1)
    local border = Theme:Get("border", "subtle")
    Theme:BindColor(separator, "SetColorTexture", border)

    local addButton = PRUI.Button(popover, L["+  Add Collection"], {
        height = 25,
        justifyH = "LEFT",
    })
    addButton:SetPoint("BOTTOMLEFT", popover, "BOTTOMLEFT", 5, 5)
    addButton:SetPoint("BOTTOMRIGHT", popover, "BOTTOMRIGHT", -5, 5)
    Theme:BindColor(addButton.pruiBackground, "SetColorTexture", actionColor)
    PRUI.SetButtonBorderColor(addButton, Theme:Get("accent", "goldDim"))
    PRUI.SetButtonTextColor(addButton, Theme:Get("accent", "gold"))
    addButton.label:ClearAllPoints()
    addButton.label:SetPoint("LEFT", addButton.pruiContent, "LEFT", 8, 0)
    addButton.label:SetPoint("RIGHT", addButton.pruiContent, "RIGHT", -8, 0)
    addButton:SetScript("OnClick", function()
        local contextMenu = _G.ParchmentReaderCollectionContextMenu
        if contextMenu then contextMenu:Hide() end
        popover:Hide()
        ShowCollectionNameDialog(nil)
    end)

    local scrollbar = CreateFrame("Frame", nil, popover)
    scrollbar:SetWidth(14)
    scrollbar:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -1, -5)
    scrollbar:EnableMouse(true)
    scrollbar:EnableMouseWheel(true)
    local track = scrollbar:CreateTexture(nil, "BACKGROUND")
    track:SetWidth(2)
    track:SetPoint("TOP", scrollbar, "TOP", 0, 0)
    track:SetPoint("BOTTOM", scrollbar, "BOTTOM", 0, 0)
    Theme:BindColor(track, "SetColorTexture", Theme:Get("bg", "track"))
    local thumb = scrollbar:CreateTexture(nil, "ARTWORK")
    thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
    thumb:SetWidth(3)
    Theme:BindColor(thumb, "SetVertexColor", Theme:Get("text", "muted"))
    scrollbar.thumb = thumb
    popover.scrollbar = scrollbar
    local hovered, pressed = false, false
    local dragCursorY, dragThumbTop
    local function RefreshThumbAlpha()

        thumb:SetAlpha(pressed and 1 or hovered and 0.85 or 0.60)
    end
    local function StopDragging(resetHover)
        pressed = false
        dragCursorY, dragThumbTop = nil, nil
        scrollbar:SetScript("OnUpdate", nil)
        if resetHover then hovered = false end
        RefreshThumbAlpha()
    end
    scrollbar.StopDragging = StopDragging
    local function CursorY()
        local _, physicalY = GetCursorPosition()
        return physicalY / scrollbar:GetEffectiveScale()
    end
    local function MoveThumb(top)
        local travel = scrollbar.trackHeight - scrollbar.thumbHeight
        if travel <= 0 or scrollbar.maximumOffset <= 0 then return end
        local offset = NormalizeCollectionOffset(
            Clamp(top / travel, 0, 1) * scrollbar.maximumOffset + 0.5,
            scrollbar.maximumOffset)
        if offset ~= popover.offset then
            popover.offset = offset
            RefreshCollectionPopover(popover)
        end
    end
    scrollbar:SetScript("OnEnter", function()
        hovered = true
        RefreshThumbAlpha()
    end)
    scrollbar:SetScript("OnLeave", function()
        hovered = false
        RefreshThumbAlpha()
    end)
    scrollbar:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        if not scrollbar.maximumOffset or scrollbar.maximumOffset <= 0 then return end
        local cursorY, barTop = CursorY(), scrollbar:GetTop()
        if not barTop then return end
        local localY = barTop - cursorY
        if localY < scrollbar.thumbTop or localY > scrollbar.thumbTop + scrollbar.thumbHeight then
            MoveThumb(localY - scrollbar.thumbHeight / 2)
        end
        if scrollbar.maximumOffset <= 0 then
            StopDragging(true)
            return
        end


        dragCursorY, dragThumbTop = cursorY, scrollbar.thumbTop
        pressed = true
        RefreshThumbAlpha()
        scrollbar:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then
                StopDragging()
                return
            end
            MoveThumb(dragThumbTop + dragCursorY - CursorY())
        end)
    end)
    scrollbar:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        StopDragging()
    end)
    scrollbar:SetScript("OnDragStop", function()
        StopDragging()
    end)
    scrollbar:SetScript("OnHide", function()
        StopDragging(true)
    end)
    RefreshThumbAlpha()

    local function ScrollCollections(_, delta)
        StopDragging()
        local maximumOffset = math.max(0, #popover.items - COLLECTION_ROW_POOL_SIZE)
        popover.offset = NormalizeCollectionOffset(popover.offset - delta, maximumOffset)
        RefreshCollectionPopover(popover)
    end
    popover:SetScript("OnMouseWheel", ScrollCollections)
    scrollbar:SetScript("OnMouseWheel", ScrollCollections)
    ConfigureOutsideDismiss(popover, function()
        return _G.ParchmentReaderCollectionContextMenu
    end)
    popover:HookScript("OnShow", function()
        PRUI.SetButtonSelected(readerFrame.collectionSelector, true)
        SetCollectionChevronExpanded(
            readerFrame.collectionSelector.chevron, true)
    end)
    popover:HookScript("OnHide", function()
        StopDragging(true)
        PRUI.SetButtonSelected(readerFrame.collectionSelector, false)
        SetCollectionChevronExpanded(
            readerFrame.collectionSelector.chevron, false)
    end)
    popover:Hide()
    return popover
end

function ParchmentReader:ToggleCollectionPopover(anchor)
    local frame = ParchmentReaderFrame
    if not frame then return end
    local bookMenu = _G.ParchmentReaderBookContextMenu
    if bookMenu then bookMenu:Hide() end
    local popover = frame.collectionPopover
    if popover:IsShown() then
        local contextMenu = _G.ParchmentReaderCollectionContextMenu
        if contextMenu then contextMenu:Hide() end
        popover:Hide()
        return
    end

    popover.owner = anchor
    GameTooltip:Hide()
    anchor.pruiTooltipGeneration = (anchor.pruiTooltipGeneration or 0) + 1
    RefreshCollectionPopover(popover, true)
    popover:ClearAllPoints()

    popover:SetPoint("TOPLEFT", frame.sidebarScroll, "TOPLEFT", 0, 0)
    popover:SetPoint("TOPRIGHT", frame.sidebarScroll, "TOPRIGHT", 0, 0)
    popover:Show()
end

function ParchmentReader:RefreshCollectionSelector()
    local frame = ParchmentReaderFrame
    if not frame then return end

    local label = self.currentCollection or L["Collections"]
    frame.collectionSelector:SetText(label)
    frame.collectionSelector.fullLabel = label
    local hasCollectionFilter = self.currentCollection ~= nil
    frame.collectionSelector.pruiSelectedTextColor = Theme:Get(
        hasCollectionFilter and "accent" or "text",
        hasCollectionFilter and "gold" or "secondary")
    frame.collectionSelector.pruiSelectedBorderColor = Theme:Get(
        hasCollectionFilter and "accent" or "border",
        hasCollectionFilter and "gold" or "subtle")
    frame.collectionSelector.pruiHoverBorderColor = hasCollectionFilter
        and Theme:Get("accent", "gold")
        or nil
    PRUI.SetButtonTextColor(
        frame.collectionSelector,
        Theme:Get(
            hasCollectionFilter and "accent" or "text",
            hasCollectionFilter and "gold" or "secondary"))
    PRUI.SetButtonBorderColor(
        frame.collectionSelector,
        Theme:Get(
            hasCollectionFilter and "accent" or "border",
            hasCollectionFilter and "gold" or "subtle"))
    if frame.collectionPopover:IsShown() then
        RefreshCollectionPopover(frame.collectionPopover)
    end
end

function ParchmentReader:RefreshLibraryViewControls()
    local frame = ParchmentReaderFrame
    if not frame or not frame.libraryViewButtons then return end

    local view = self:GetLibraryView()
    for viewId, button in pairs(frame.libraryViewButtons) do
        PRUI.SetButtonSelected(button, viewId == view)
    end
    self:RefreshLibrarySortControl()

    if ParchmentReaderDB.sidebarCollapsed then
        HideReaderMenus(frame)
    end
    frame.sidebarScroll:ClearAllPoints()
    frame.sidebarScroll:SetPoint("TOPLEFT", frame.sidebar, "TOPLEFT", 4, -60)
    frame.sidebarScroll:SetPoint("TOPRIGHT", frame.sidebar, "TOPRIGHT", -4, -60)
    frame.sidebarScroll:SetPoint("BOTTOMRIGHT", frame.sidebar, "BOTTOMRIGHT", -4, 60)
end

function ParchmentReader:SetLibrarySystemView(view)
    HideReaderMenus(ParchmentReaderFrame)
    local normalized = self:SetLibraryView(view)
    local frame = ParchmentReaderFrame
    if frame and frame.sidebarScroll then
        frame.sidebarScroll:SetVerticalScroll(0)
    end
    self:RefreshLibraryViewControls()
    self:RefreshBookList()
    return normalized
end

local function BuildBookMoveItems()
    local items = {{label = L["No Collection"]}}
    for _, collectionName in ipairs(ParchmentReaderDB.collections or {}) do
        items[#items + 1] = {
            label = collectionName,
            collection = collectionName,
        }
    end
    return items
end

local function SetBookMoveRowSelected(row, selected)
    local background = Theme:Get("bg", selected and "popoverAction" or "popoverRow")
    Theme:BindColor(row.pruiBackground, "SetColorTexture", background)
    PRUI.SetButtonBorderColor(
        row, Theme:Get("border", selected and "elevated" or "subtle"))
    PRUI.SetButtonTextColor(
        row,
        Theme:Get(selected and "accent" or "text", selected and "gold" or "secondary"))
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.pruiContent, "LEFT", selected and 15 or 10, 0)
    row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", selected and -57 or -8, 0)
    if selected then
        row.selectedRail:Show()
        row.currentLabel:Show()
    else
        row.selectedRail:Hide()
        row.currentLabel:Hide()
    end
    row.isCurrent = selected
end

local function RefreshBookMovePopover(popover)
    popover.items = BuildBookMoveItems()
    local itemCount = #popover.items
    local visibleCount = math.min(itemCount, BOOK_MOVE_ROW_POOL_SIZE)
    local maximumOffset = math.max(0, itemCount - BOOK_MOVE_ROW_POOL_SIZE)
    popover.offset = Clamp(popover.offset or 0, 0, maximumOffset)
    popover:SetHeight(34 + visibleCount * BOOK_MOVE_ROW_HEIGHT)

    local book = ParchmentReader.books[popover.bookKey]
    for poolIndex, row in ipairs(popover.rows) do
        local item = popover.items[popover.offset + poolIndex]
        if item and book then
            row.item = item
            row:SetText(item.label)
            SetBookMoveRowSelected(row, book.collection == item.collection)
            row:Show()
        else
            row.item = nil
            row:Hide()
        end
    end

    if maximumOffset > 0 then
        popover.scrollHint:Show()
    else
        popover.scrollHint:Hide()
    end
end

local function GetBookMovePopover()
    local popover = _G.ParchmentReaderBookMovePopover
    if popover then return popover end

    popover = PRUI.Panel(UIParent, {
        name = "ParchmentReaderBookMovePopover",
        color = Theme:Get("bg", "popover"),
        borderColor = Theme:Get("border", "elevated"),
        shadow = false,
    })
    popover:SetWidth(240)
    PRUI.SetAddonFrameLayer(
        popover,
        PRUI.ADDON_FRAME_LEVELS.POPOVER + 10)
    popover:SetClampedToScreen(true)
    popover:EnableMouse(true)
    popover:EnableMouseWheel(true)
    popover.offset = 0
    popover.rows = {}
    ParchmentReader:RegisterEscapeClose("ParchmentReaderBookMovePopover")

    local header = popover:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("LEFT", popover, "TOPLEFT", 9, -14)
    header:SetText(L["MOVE TO"])
    SetFontStringColor(header, Theme:Get("accent", "gold"))

    local headerRule = popover:CreateTexture(nil, "BORDER")
    headerRule:SetPoint("TOPLEFT", popover, "TOPLEFT", 1, -27)
    headerRule:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -1, -27)
    headerRule:SetHeight(1)
    local border = Theme:Get("border", "elevated")
    Theme:BindColor(headerRule, "SetColorTexture", border)

    for index = 1, BOOK_MOVE_ROW_POOL_SIZE do
        local row = PRUI.Button(popover, "", {
            height = BOOK_MOVE_ROW_HEIGHT,
            justifyH = "LEFT",
            skinRole = "row",
        })
        row:SetPoint(
            "TOPLEFT",
            popover,
            "TOPLEFT",
            5,
            -(29 + (index - 1) * BOOK_MOVE_ROW_HEIGHT))
        row:SetPoint(
            "TOPRIGHT",
            popover,
            "TOPRIGHT",
            -5,
            -(29 + (index - 1) * BOOK_MOVE_ROW_HEIGHT))
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", row.pruiContent, "LEFT", 10, 0)
        row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", -8, 0)
        row.label:SetJustifyH("LEFT")

        local selectedRail = row.pruiContent:CreateTexture(nil, "ARTWORK")
        selectedRail:SetPoint("TOPLEFT", row.pruiContent, "TOPLEFT", 4, -4)
        selectedRail:SetPoint("BOTTOMLEFT", row.pruiContent, "BOTTOMLEFT", 4, 4)
        selectedRail:SetWidth(2)
        local gold = Theme:Get("accent", "gold")
        Theme:BindColor(selectedRail, "SetColorTexture", gold)
        row.selectedRail = selectedRail

        local currentLabel = row.pruiContent:CreateFontString(
            nil, "OVERLAY", "GameFontNormalSmall")
        currentLabel:SetPoint("RIGHT", row.pruiContent, "RIGHT", -7, 0)
        currentLabel:SetText(L["CURRENT"])
        currentLabel:SetScale(0.80)
        SetFontStringColor(currentLabel, gold)
        row.currentLabel = currentLabel

        row:SetScript("OnClick", function(button)
            local item = button.item
            local bookKey = popover.bookKey
            local book = ParchmentReader.books[bookKey]
            if not item or not book or button.isCurrent then return end

            local moved, _, reason =
                ParchmentReader:MoveBook(bookKey, item.collection)
            if not moved then
                if reason == "duplicate" then
                    ParchmentReader:PrintMessage(
                        "A book with this title already exists in the target collection.")
                elseif reason == "editing" then
                    ParchmentReader:PrintMessage(
                        "Close the open book editor before moving this book.")
                else
                    ParchmentReader:PrintMessage("The book could not be moved.")
                end
                return
            end
            popover:Hide()
            local menu = _G.ParchmentReaderBookContextMenu
            if menu then menu:Hide() end
        end)
        PRUI.AttachTooltip(row, function(button)
            return button.item and button.item.label
        end)
        popover.rows[index] = row
    end


    popover.scrollHint = popover:CreateTexture(nil, "OVERLAY")
    popover.scrollHint:SetSize(12, 12)
    popover.scrollHint:SetPoint("RIGHT", popover, "TOPRIGHT", -9, -14)
    popover.scrollHint:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\Sort")
    SetTextureColor(popover.scrollHint, Theme:Get("text", "muted"))
    popover.scrollHint:Hide()

    popover:SetScript("OnMouseWheel", function(_, delta)
        local maximumOffset = math.max(0, #popover.items - BOOK_MOVE_ROW_POOL_SIZE)
        popover.offset = Clamp(popover.offset - delta, 0, maximumOffset)
        RefreshBookMovePopover(popover)
    end)
    ConfigureOutsideDismiss(popover, function()
        return _G.ParchmentReaderBookContextMenu
    end)
    popover:Hide()
    return popover
end

local BOOK_MENU_TEXT_INSET = 8
local BOOK_MENU_SELECTED_INSET = 15

local function SetBookMenuLineBreakState(row, keep)
    PRUI.SetButtonTextColor(row, keep and Theme:Get("accent", "gold") or nil)
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.pruiContent, "LEFT",
        keep and BOOK_MENU_SELECTED_INSET or BOOK_MENU_TEXT_INSET, 0)
    row.label:SetPoint("RIGHT", row.pruiContent, "RIGHT", -BOOK_MENU_TEXT_INSET, 0)
    row.selectedRail:SetShown(keep)
end

local function GetBookContextMenu()
    local menu = _G.ParchmentReaderBookContextMenu
    if menu then return menu end

    menu = PRUI.Panel(UIParent, {
        name = "ParchmentReaderBookContextMenu",
        color = Theme:Get("bg", "popover"),
        shadow = false,
    })
    menu:SetSize(206, 134)
    PRUI.SetAddonFrameLayer(menu, PRUI.ADDON_FRAME_LEVELS.POPOVER)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    ParchmentReader:RegisterEscapeClose("ParchmentReaderBookContextMenu")
    menu.labelMeasure = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    menu.labelMeasure:SetWordWrap(false)
    menu.labelMeasure:Hide()

    menu.favoriteButton = PRUI.Button(menu, "", {
        width = 196,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.favoriteButton:SetPoint("TOPLEFT", menu, "TOPLEFT", 5, -5)
    menu.favoriteButton.label:ClearAllPoints()
    menu.favoriteButton.label:SetPoint(
        "LEFT", menu.favoriteButton.pruiContent, "LEFT", 8, 0)
    menu.favoriteButton.label:SetPoint(
        "RIGHT", menu.favoriteButton.pruiContent, "RIGHT", -8, 0)

    menu.lineBreakButton = PRUI.Button(menu, L["Keep Line Breaks"], {
        width = 196,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.lineBreakButton:SetPoint("TOPLEFT", menu.favoriteButton, "BOTTOMLEFT", 0, 0)

    local lineBreakRail = menu.lineBreakButton.pruiContent:CreateTexture(nil, "ARTWORK")
    lineBreakRail:SetPoint("TOPLEFT", menu.lineBreakButton.pruiContent, "TOPLEFT", 4, -4)
    lineBreakRail:SetPoint("BOTTOMLEFT", menu.lineBreakButton.pruiContent, "BOTTOMLEFT", 4, 4)
    lineBreakRail:SetWidth(2)
    Theme:BindColor(lineBreakRail, "SetColorTexture", Theme:Get("accent", "gold"))
    menu.lineBreakButton.selectedRail = lineBreakRail
    SetBookMenuLineBreakState(menu.lineBreakButton, false)

    menu.editButton = PRUI.Button(menu, L["Edit Book"], {
        width = 196,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.editButton:SetPoint("TOPLEFT", menu.lineBreakButton, "BOTTOMLEFT", 0, 0)
    menu.editButton.label:ClearAllPoints()
    menu.editButton.label:SetPoint("LEFT", menu.editButton.pruiContent, "LEFT", 8, 0)
    menu.editButton.label:SetPoint("RIGHT", menu.editButton.pruiContent, "RIGHT", -8, 0)

    menu.moveButton = PRUI.Button(menu, L["Move Book…"], {
        width = 196,
        height = 23,
        justifyH = "LEFT",
        skinRole = "row",
    })
    menu.moveButton:SetPoint("TOPLEFT", menu.editButton, "BOTTOMLEFT", 0, 0)
    menu.moveButton.label:ClearAllPoints()
    menu.moveButton.label:SetPoint("LEFT", menu.moveButton.pruiContent, "LEFT", 8, 0)
    menu.moveButton.label:SetPoint("RIGHT", menu.moveButton.pruiContent, "RIGHT", -8, 0)

    local separator = menu:CreateTexture(nil, "ARTWORK")
    separator:SetPoint("TOPLEFT", menu.moveButton, "BOTTOMLEFT", 4, -4)
    separator:SetPoint("TOPRIGHT", menu.moveButton, "BOTTOMRIGHT", -4, -4)
    separator:SetHeight(1)
    Theme:BindColor(separator, "SetColorTexture", Theme:Get("border", "subtle"))
    menu.trashButton = PRUI.Button(menu, L["Move to Trash"], {
        width = 196, height = 23, justifyH = "LEFT", skinRole = "row",
    })
    menu.trashButton:SetPoint("TOPLEFT", menu.moveButton, "BOTTOMLEFT", 0, -9)

    for _, button in ipairs({menu.favoriteButton, menu.lineBreakButton,
        menu.editButton, menu.moveButton, menu.trashButton})
    do
        button.pruiHoverBorderColor = Theme:Get("state", "clear")
        button.pruiSelectedBorderColor = Theme:Get("state", "clear")
        PRUI.SetButtonBorderColor(button, Theme:Get("state", "clear"))
        PRUI.SetButtonIdleBackgroundAlpha(button, 0)
    end
    PRUI.SetButtonTextColor(menu.trashButton, Theme:Get("state", "danger"))
    menu.trashButton:SetScript("OnClick", function()
        local key = menu.bookKey
        menu:Hide()
        ParchmentReader:RequestTrashBook(key)
    end)

    menu.editButton:SetScript("OnClick", function()
        local bookKey = menu.bookKey
        menu:Hide()
        ParchmentReader:ShowBookEditor(bookKey)
    end)
    menu.favoriteButton:SetScript("OnClick", function()
        local bookKey = menu.bookKey
        menu:Hide()
        if not ParchmentReader.books[bookKey] then return end
        ParchmentReader:ToggleFavoriteBook(bookKey)
        ParchmentReader:RefreshBookList()
    end)
    menu.lineBreakButton:SetScript("OnClick", function()
        local bookKey = menu.bookKey
        menu:Hide()
        if not ParchmentReader.books[bookKey] then return end
        local keep = ParchmentReader:GetBookLineBreakMode(bookKey) == "preserve"
        ParchmentReader:SetBookLineBreakMode(bookKey, keep and "auto" or "preserve")
    end)
    menu.moveButton:SetScript("OnClick", function(button)
        local popover = GetBookMovePopover()
        if popover:IsShown() and popover.bookKey == menu.bookKey then
            popover:Hide()
            return
        end

        popover.bookKey = menu.bookKey
        popover.owner = button
        popover.offset = 0
        RefreshBookMovePopover(popover)
        popover:ClearAllPoints()
        popover:SetPoint("TOPLEFT", menu, "TOPRIGHT", 4, 0)
        popover:Show()
    end)

    ConfigureOutsideDismiss(menu, function()
        return _G.ParchmentReaderBookMovePopover
    end)
    menu:HookScript("OnHide", function()
        local popover = _G.ParchmentReaderBookMovePopover
        if popover then popover:Hide() end
    end)
    menu:Hide()
    return menu
end

local function SizeBookContextMenu(menu)
    local buttons = {menu.favoriteButton, menu.lineBreakButton,
        menu.editButton, menu.moveButton, menu.trashButton}
    local textWidth = 0
    for _, button in ipairs(buttons) do
        menu.labelMeasure:SetText(button.label:GetText())

        local extra = button == menu.lineBreakButton
            and BOOK_MENU_SELECTED_INSET - BOOK_MENU_TEXT_INSET or 0
        textWidth = math.max(textWidth, menu.labelMeasure:GetStringWidth() + extra)
    end

    local width = Clamp(math.ceil(textWidth) + 26, 144, 260)
    menu:SetWidth(width)
    for _, button in ipairs(buttons) do button:SetWidth(width - 10) end
end

local function ShowBookContextMenu(bookKey, anchor)
    GameTooltip:Hide()
    local menu = GetBookContextMenu()
    local movePopover = _G.ParchmentReaderBookMovePopover
    if movePopover then movePopover:Hide() end
    local collectionMenu = _G.ParchmentReaderCollectionContextMenu
    if collectionMenu then collectionMenu:Hide() end
    if ParchmentReaderFrame and ParchmentReaderFrame.collectionPopover then
        ParchmentReaderFrame.collectionPopover:Hide()
    end

    menu.bookKey = bookKey
    menu.favoriteButton:SetText(ParchmentReader:IsFavoriteBook(bookKey)
        and L["Remove from Favorites"] or L["Add to Favorites"])
    SetBookMenuLineBreakState(menu.lineBreakButton,
        ParchmentReader:GetBookLineBreakMode(bookKey) == "preserve")
    SizeBookContextMenu(menu)
    menu.owner = anchor
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
    menu:Show()
end

local function ClampBookListScroll(frame)
    local maximum = math.max(
        0,
        frame.bookListScroll:GetHeight() - frame.sidebarScroll:GetHeight())
    local current = frame.sidebarScroll:GetVerticalScroll() or 0
    frame.sidebarScroll:SetVerticalScroll(Clamp(current, 0, maximum))
end

local function ConfigureFrameKeyboard(frame)
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    frame:RegisterEvent("UI_SCALE_CHANGED")
    frame:SetScript("OnEvent", function(readerFrame, event)
        if event == "PLAYER_REGEN_DISABLED" then
            readerFrame.readerInCombat = true
            if readerFrame.searchBox then readerFrame.searchBox:ClearFocus() end
            local bookmarkPopover = readerFrame.bookmarkPopover
            if bookmarkPopover then
                for _, row in ipairs(bookmarkPopover.rows) do
                    if row.renaming then row.renameInput:ClearFocus() end
                end
            end
            ParchmentReader:RefreshBookFindControls()
            ParchmentReader:RefreshReaderTransparency()
            ParchmentReader:SetReaderKeyboardFocus(false)
        elseif event == "PLAYER_REGEN_ENABLED" then
            readerFrame.readerInCombat = false
            ParchmentReader:RefreshBookFindControls()
            ParchmentReader:RefreshReaderTransparency()
            readerFrame:SetPropagateKeyboardInput(true)
            readerFrame:EnableKeyboard(false)
            readerFrame.readerKeyboardFocused = false
            ParchmentReader:RefreshReaderKeyboardFocusVisual()
        elseif event == "GLOBAL_MOUSE_DOWN" then
            if readerFrame.readerKeyboardFocused
                and (not readerFrame.contentScroll
                    or not readerFrame.contentScroll:IsMouseOver())
            then
                ParchmentReader:SetReaderKeyboardFocus(false)
            end
        elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            ParchmentReader:ApplyReaderPosition()
        end
    end)

    frame.readerInCombat = InCombatLockdown() and true or false
    if frame.readerInCombat then
        frame:EnableKeyboard(false)
    else
        frame:SetPropagateKeyboardInput(true)
        frame:EnableKeyboard(false)
    end

    frame:SetScript("OnKeyDown", function(readerFrame, key)
        if InCombatLockdown() then
            readerFrame:EnableKeyboard(false)
            return
        end
        if not readerFrame.readerKeyboardFocused
            or ParchmentReaderDB.readerKeyboardNavigation == false
        then
            readerFrame:SetPropagateKeyboardInput(true)
            return
        end
        if _G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus() then
            ParchmentReader:SetReaderKeyboardFocus(false)
            return
        end
        if key == "ESCAPE" then
            ParchmentReader:SetReaderKeyboardFocus(false, true)
            return
        end
        local handled = ParchmentReader:HandleReaderKey(key)
        if handled then
            readerFrame:SetPropagateKeyboardInput(false)
        elseif READER_FOCUS_MODIFIER_KEYS[key] then
            readerFrame:SetPropagateKeyboardInput(true)
        else
            ParchmentReader:SetReaderKeyboardFocus(false)
        end
    end)
end

local function FinishReaderResize(frame)
    frame.readerResizeActive = false
    frame:StopMovingOrSizing()
    ParchmentReader:UpdateReaderResizeBounds()
    ParchmentReader:SaveReaderPosition()
    ParchmentReader:UpdateContentWidth()
end

local function CreateResizeHandle(frame)
    local handle = CreateFrame("Button", nil, frame)
    handle:SetSize(18, 18)
    handle:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    handle:SetFrameLevel(frame:GetFrameLevel() + 20)
    handle:RegisterForDrag("LeftButton")
    handle.dots = {}

    local muted = Theme:Get("text", "muted")
    for index = 1, 3 do
        local dot = handle:CreateTexture(nil, "ARTWORK")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", handle, "BOTTOMRIGHT", -(3 + (index - 1) * 4), 3 + (index - 1) * 4)
        Theme:BindColor(dot, "SetColorTexture", muted)
        handle.dots[index] = dot
    end

    handle:SetScript("OnDragStart", function()
        ParchmentReader:SyncReadingPosition()
        ParchmentReader:StopReaderScrollAnimation()
        frame.readerResizeActive = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    handle:SetScript("OnDragStop", function()
        FinishReaderResize(frame)
    end)
    handle:SetScript("OnEnter", function()
        local goldDim = Theme:Get("accent", "goldDim")
        for _, dot in ipairs(handle.dots) do
            Theme:BindColor(dot, "SetColorTexture", goldDim)
        end
    end)
    handle:SetScript("OnLeave", function()
        local color = Theme:Get("text", "muted")
        for _, dot in ipairs(handle.dots) do
            Theme:BindColor(dot, "SetColorTexture", color)
        end
    end)
    PRUI.AttachTooltip(handle, L["Drag to resize"])
    return handle
end

local RefreshBookmarkPopover

function ParchmentReader:RefreshBookmarkPreview()
    local frame = ParchmentReaderFrame
    local preview = frame and frame.bookmarkPreview
    local top, height
    if preview and preview.previewRequested
        and frame.bookmarkPopover and frame.bookmarkPopover:IsShown()
    then
        top, height = self:GetReaderBookmarkPreviewBounds()
    end
    if top == nil then
        if preview then preview:Hide() end
        return
    end

    preview:ClearAllPoints()
    preview:SetPoint("TOPLEFT", frame.contentScroll, "TOPLEFT", 0, -top)
    preview:SetPoint("TOPRIGHT", frame.contentScroll, "TOPRIGHT", 0, -top)
    preview:SetHeight(height)
    preview:Show()
end

local function SetBookmarkPreviewShown(frame, shown)
    local preview = frame and frame.bookmarkPreview
    if not preview then return end
    preview.previewRequested = shown == true
    ParchmentReader:RefreshBookmarkPreview()
end

local function CloseBookmarkRename(row, save)
    if not row.renaming then return end

    local name = row.renameInput:GetText()
    local bookmark = row.renameBookmark
    local bookKey = row.renameBookKey
    row.renaming = false
    row.renameBookmark, row.renameBookKey = nil, nil
    row.renameInput:ClearFocus()
    row.renameContainer:Hide()
    row.jumpButton:Show()

    if save and strtrim(name or "") ~= "" then
        ParchmentReader:RenameBookmark(
            bookKey,
            bookmark,
            name)
    end
    RefreshBookmarkPopover(row.popover)
end

local function BeginBookmarkRename(row)
    if type(row.bookmark) ~= "table" then return end
    row.renameBookmark, row.renameBookKey = row.bookmark, row.bookKey
    row.renaming = true
    row.jumpButton:Hide()
    row.renameContainer:Show()
    row.renameInput:SetText(row.bookmarkName or "")
    row.renameInput:SetFocus()
    row.renameInput:HighlightText()
end

local function ConfigureBookmarkRowActions(row)
    local popover = row.popover
    row.jumpButton:SetScript("OnClick", function()
        local layout = ParchmentReader.readerLayoutMetrics
        local bookmark = row.bookmark
        if not layout or not bookmark or row.bookKey ~= ParchmentReader.currentBook
            or layout.bookKey ~= row.bookKey then return end
        local belongsToBook = false
        for _, saved in ipairs(ParchmentReader:GetBookmarks(row.bookKey)) do
            if saved == bookmark then belongsToBook = true; break end
        end
        if not belongsToBook then return end

        local offset = ParchmentReader:ResolveBookmarkOffset(layout.content, bookmark)
        if offset == nil then return end
        ParchmentReader:RefreshBookmarkAnchor(layout.content, bookmark, offset)
        popover.activeBookmark = bookmark
        popover.revealActive = true
        ParchmentReader:EndContentSearchNavigation(true)
        ParchmentReader:ScrollReaderToBookmarkOffset(offset)
        RefreshBookmarkPopover(popover)
    end)
    row.editButton:SetScript("OnClick", function()
        BeginBookmarkRename(row)
    end)
    row.deleteButton:SetScript("OnClick", function()
        if row.bookKey ~= ParchmentReader.currentBook then return end
        local bookmark, bookmarkIndex = ParchmentReader:DeleteBookmark(row.bookKey, row.bookmark)
        if not bookmark then return end

        popover.lastDeleted = {
            bookKey = row.bookKey,
            bookmark = bookmark,
            index = bookmarkIndex,
        }
        if popover.activeBookmark == bookmark then popover.activeBookmark = nil end
        RefreshBookmarkPopover(popover)
        ParchmentReader:RefreshBookmarkControls()
    end)
end

local function CreateBookmarkRow(popover, index)
    local row = CreateFrame("Frame", nil, popover.list)
    row:SetPoint(
        "TOPLEFT",
        popover.list,
        "TOPLEFT",
        0,
        -((index - 1) * BOOKMARK_ROW_HEIGHT))
    row:SetPoint(
        "TOPRIGHT",
        popover.list,
        "TOPRIGHT",
        0,
        -((index - 1) * BOOKMARK_ROW_HEIGHT))
    row:SetHeight(BOOKMARK_ROW_HEIGHT - 2)
    row.popover = popover

    local deleteButton = PRUI.IconButton(row, nil, L["Delete bookmark"], {
        width = 24,
        height = 24,
        iconText = "×",
        fontObject = "GameFontNormal",
    })
    deleteButton:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    PRUI.SetButtonTextColor(deleteButton, Theme:Get("state", "danger"))
    row.deleteButton = deleteButton

    local editButton = PRUI.IconButton(
        row,
        "Interface\\AddOns\\ParchmentReader\\Assets\\Pencil",
        L["Rename bookmark"],
        {
            width = 24,
            height = 24,
            iconSize = 14,
        })
    editButton:SetPoint("RIGHT", deleteButton, "LEFT", -3, 0)
    row.editButton = editButton

    local jumpButton = PRUI.Button(row, "", {
        height = BOOKMARK_ROW_HEIGHT - 2,
        justifyH = "LEFT",
        skinRole = "row",
    })
    jumpButton:SetPoint("LEFT", row, "LEFT", 0, 0)
    jumpButton:SetPoint("RIGHT", editButton, "LEFT", -4, 0)
    jumpButton.label:Hide()
    local rowBackground = Theme:Get("bg", "popoverRow")
    Theme:BindColor(jumpButton.pruiBackground, "SetColorTexture", rowBackground)
    row.jumpButton = jumpButton

    local nameText = jumpButton.pruiContent:CreateFontString(
        nil, "OVERLAY", "GameFontNormal")
    nameText:SetPoint("TOPLEFT", jumpButton.pruiContent, "TOPLEFT", 9, -5)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    nameText:SetMaxLines(1)
    SetFontStringColor(nameText, Theme:Get("text", "primary"))
    row.nameText = nameText

    local progressText = jumpButton.pruiContent:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    progressText:SetPoint("TOPRIGHT", jumpButton.pruiContent, "TOPRIGHT", -7, -5)
    progressText:SetWidth(36)
    progressText:SetJustifyH("RIGHT")
    progressText:SetWordWrap(false)
    progressText:SetMaxLines(1)
    SetFontStringColor(progressText, Theme:Get("text", "secondary"))
    row.progressText = progressText
    nameText:SetPoint("TOPRIGHT", progressText, "TOPLEFT", -5, 0)

    local contextText = jumpButton.pruiContent:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    contextText:SetPoint("BOTTOMLEFT", jumpButton.pruiContent, "BOTTOMLEFT", 9, 4)
    contextText:SetPoint("BOTTOMRIGHT", jumpButton.pruiContent, "BOTTOMRIGHT", -7, 4)
    contextText:SetJustifyH("LEFT")
    contextText:SetWordWrap(false)
    contextText:SetMaxLines(1)
    SetFontStringColor(contextText, Theme:Get("text", "secondary"))
    row.contextText = contextText
    PRUI.AttachTooltip(jumpButton, function()
        local layout = ParchmentReader.readerLayoutMetrics
        if not row.bookmark or not layout
            or layout.bookKey ~= ParchmentReader.currentBook
        then
            return nil
        end
        local excerpt = ParchmentReader:GetBookmarkExcerpt(
            layout.content, row.bookmark, 160, true)
        if excerpt == "" then return nil end

        return (row.bookmarkName .. "\n\n" .. excerpt):gsub("|", "||")
    end, {wrapText = true})

    local renameInput, renameContainer = PRUI.EditBox(row, {
        autoFocus = false,
        fontObject = "GameFontNormalSmall",
        insetLeft = 7,
        insetRight = 7,
        insetTop = 3,
        insetBottom = 3,
    })
    renameContainer:SetPoint("LEFT", row, "LEFT", 0, 0)
    renameContainer:SetPoint("RIGHT", editButton, "LEFT", -4, 0)
    renameContainer:SetHeight(26)
    renameContainer:Hide()
    renameInput:SetMaxLetters(80)
    renameInput:SetScript("OnEnterPressed", function()
        CloseBookmarkRename(row, true)
    end)
    renameInput:SetScript("OnEscapePressed", function()
        CloseBookmarkRename(row, false)
    end)
    renameInput:HookScript("OnEditFocusLost", function()
        if row.renaming then
            CloseBookmarkRename(row, true)
        end
    end)
    row.renameInput = renameInput
    row.renameContainer = renameContainer

    ConfigureBookmarkRowActions(row)

    row:Hide()
    return row
end

local function UpdateBookmarkPopoverGeometry(popover, bookmarkCount)
    local frame = popover.readerFrame
    local metrics = Theme.metrics
    local availableHeight = math.max(
        BOOKMARK_POPOVER_HEADER_HEIGHT
            + BOOKMARK_ROW_HEIGHT
            + BOOKMARK_POPOVER_FOOTER_HEIGHT,
        frame:GetHeight()
            - metrics.topbarHeight
            - metrics.footerHeight
            - (BOOKMARK_POPOVER_MARGIN * 2))
    local rowsByHeight = Clamp(
        math.floor((availableHeight
            - BOOKMARK_POPOVER_HEADER_HEIGHT
            - BOOKMARK_POPOVER_FOOTER_HEIGHT) / BOOKMARK_ROW_HEIGHT),
        1,
        BOOKMARK_ROW_POOL_SIZE)
    local visibleRows = math.min(
        rowsByHeight,
        math.max(1, bookmarkCount or 0))
    local width = math.min(
        BOOKMARK_POPOVER_MAX_WIDTH,
        frame:GetWidth() - (BOOKMARK_POPOVER_MARGIN * 2))
    local height = BOOKMARK_POPOVER_HEADER_HEIGHT
        + (visibleRows * BOOKMARK_ROW_HEIGHT)
        + BOOKMARK_POPOVER_FOOTER_HEIGHT

    popover.visibleRowCount = visibleRows
    popover:SetSize(width, math.min(height, availableHeight))
    popover:ClearAllPoints()
    popover:SetPoint(
        "BOTTOMRIGHT",
        frame,
        "BOTTOMRIGHT",
        -BOOKMARK_POPOVER_MARGIN,
        metrics.footerHeight + 5)
    popover.list:SetHeight(visibleRows * BOOKMARK_ROW_HEIGHT)
    popover.emptyText:SetWidth(math.max(1, width - 32))
end

function ParchmentReader:RefreshBookmarkAddControl(popover)
    if not popover or not popover.addButton then return end
    local bookKey = self.currentBook
    local layout = self.readerLayoutMetrics
    local bookmarkLimit = self:GetBookmarkLimit()
    local atLimit = #self:GetBookmarks(bookKey) >= bookmarkLimit
    local canAdd = layout ~= nil and layout.bookKey == bookKey and #layout.content > 0
    if canAdd and atLimit then
        local offset = self:GetReaderBookmarkAnchor()
        canAdd = offset ~= nil
            and self:FindBookmarkAtOffset(bookKey, layout.content, offset) ~= nil
    end
    popover.addButton:SetText(atLimit and not canAdd
        and string.format(L["%d max"], bookmarkLimit) or L["+  Here"])
    if canAdd then
        popover.addButton:Enable()
    else
        popover.addButton:Disable()
        SetBookmarkPreviewShown(popover.readerFrame, false)
    end
end

RefreshBookmarkPopover = function(popover)
    if not popover then return end

    local bookKey = ParchmentReader.currentBook
    local layout = ParchmentReader.readerLayoutMetrics
    local savedBookmarks = ParchmentReader:GetBookmarks(bookKey)
    popover.bookStates = popover.bookStates or {}
    if popover.bookKey ~= bookKey then
        if popover.bookKey then
            popover.bookStates[popover.bookKey] = {
                activeBookmark = popover.activeBookmark,
                offset = popover.offset,
                bookmarks = popover.bookmarks,
            }
        end
        local state = bookKey and popover.bookStates[bookKey] or {}
        if state and state.bookmarks ~= savedBookmarks then state = nil end
        popover.bookKey = bookKey
        popover.activeBookmark = state and state.activeBookmark
        popover.offset = state and state.offset or 0
        popover.lastDeleted = nil
        popover.revealActive = true
    end
    popover.bookmarks = savedBookmarks
    local content = layout and layout.bookKey == bookKey and layout.content or nil
    local bookmarks = bookKey and ParchmentReader:GetBookmarksByPosition(bookKey, content) or {}
    local previousRowCount = popover.visibleRowCount
    UpdateBookmarkPopoverGeometry(popover, #bookmarks)
    local visibleRowCount = popover.visibleRowCount
    local maximumOffset = math.max(0, #bookmarks - visibleRowCount)
    popover.offset = Clamp(popover.offset or 0, 0, maximumOffset)
    local activeIndex
    for index, bookmark in ipairs(bookmarks) do
        if type(bookmark) == "table" and bookmark == popover.activeBookmark then
            activeIndex = index
            break
        end
    end
    if not activeIndex then popover.activeBookmark = nil end
    if activeIndex and (popover.revealActive or previousRowCount ~= visibleRowCount) then
        if activeIndex <= popover.offset then
            popover.offset = activeIndex - 1
        elseif activeIndex > popover.offset + visibleRowCount then
            popover.offset = activeIndex - visibleRowCount
        end
        popover.offset = Clamp(popover.offset, 0, maximumOffset)
    end
    popover.revealActive = nil

    for poolIndex, row in ipairs(popover.rows) do

        row.jumpButton.pruiTooltipGeneration =
            (row.jumpButton.pruiTooltipGeneration or 0) + 1
        if GameTooltip:IsOwned(row.jumpButton) then GameTooltip:Hide() end
        if row.renaming then
            row.renaming = false
            row.renameBookmark, row.renameBookKey = nil, nil
            row.renameInput:ClearFocus()
        end
        local bookmarkIndex = popover.offset + poolIndex
        local bookmark = poolIndex <= visibleRowCount
            and bookmarks[bookmarkIndex]
            or nil
        if type(bookmark) == "table" then
            row.renameContainer:Hide()
            row.jumpButton:Show()
            row.bookmark = bookmark
            row.bookKey = bookKey
            row.bookmarkId = bookmark.id
            row.bookmarkName = bookmark.name or L["Bookmark"]
            row.nameText:SetText(row.bookmarkName)

            local context = ""
            local percentage = ""
            if layout and layout.bookKey == bookKey then
                local offset = ParchmentReader:ResolveBookmarkOffset(
                    layout.content,
                    bookmark)
                if offset ~= nil then
                    local progress = #layout.content > 0
                        and (offset / #layout.content) * 100
                        or 0
                    local excerpt = ParchmentReader:GetBookmarkExcerpt(
                        layout.content,
                        bookmark)
                    percentage = string.format("%d%%", math.floor(progress + 0.5))
                    context = excerpt
                end
            end
            row.contextText:SetText(context)
            row.progressText:SetText(percentage)
            PRUI.SetButtonSelected(
                row.jumpButton,
                popover.activeBookmark == bookmark)
            row:Show()
        else
            row.bookmark = nil
            row.bookKey = nil
            row.bookmarkId = nil
            row:Hide()
        end
    end

    popover.emptyText:SetShown(#bookmarks == 0)
    ParchmentReader:RefreshBookmarkAddControl(popover)
    if popover.offset > 0 then
        popover.scrollUpButton:Enable()
    else
        popover.scrollUpButton:Disable()
    end
    if popover.offset < maximumOffset then
        popover.scrollDownButton:Enable()
    else
        popover.scrollDownButton:Disable()
    end
    popover.scrollUpButton:SetShown(#bookmarks > visibleRowCount)
    popover.scrollDownButton:SetShown(#bookmarks > visibleRowCount)
    popover.rangeText:SetShown(#bookmarks > visibleRowCount)
    if #bookmarks > visibleRowCount then
        popover.rangeText:SetFormattedText(
            L["%d-%d of %d"],
            popover.offset + 1,
            math.min(#bookmarks, popover.offset + visibleRowCount),
            #bookmarks)
    end

    local canUndo = popover.lastDeleted
        and popover.lastDeleted.bookKey == bookKey
    popover.undoButton:SetShown(canUndo == true)
end

local function CreateBookmarkPopover(frame, owner)
    local popover = PRUI.Panel(frame, {
        name = "ParchmentReaderBookmarkPopover",
        color = Theme:Get("bg", "popover"),
        shadow = false,
    })
    popover:SetSize(
        BOOKMARK_POPOVER_MAX_WIDTH,
        BOOKMARK_POPOVER_HEADER_HEIGHT
            + BOOKMARK_ROW_HEIGHT
            + BOOKMARK_POPOVER_FOOTER_HEIGHT)
    popover:SetPoint(
        "BOTTOMRIGHT",
        frame,
        "BOTTOMRIGHT",
        -BOOKMARK_POPOVER_MARGIN,
        Theme.metrics.footerHeight + 5)
    popover:SetFrameLevel(frame:GetFrameLevel() + 30)
    popover:SetClampedToScreen(true)
    popover:EnableMouse(true)
    popover:EnableMouseWheel(true)
    popover.owner = owner
    popover.readerFrame = frame
    popover.offset = 0
    ParchmentReader:RegisterEscapeClose("ParchmentReaderBookmarkPopover")

    local title = popover:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", popover, "TOPLEFT", 12, -11)
    title:SetText(L["Bookmarks"])
    SetFontStringColor(title, Theme:Get("text", "primary"))

    local addButton = PRUI.Button(popover, L["+  Here"], {
        width = 76,
        height = 24,
    })
    addButton:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -8, -7)
    PRUI.SetButtonBorderColor(addButton, Theme:Get("accent", "goldDim"))
    PRUI.SetButtonTextColor(addButton, Theme:Get("accent", "gold"))
    PRUI.AttachTooltip(addButton, function()
        local bookmarks = ParchmentReader.currentBook
            and ParchmentReader:GetBookmarks(ParchmentReader.currentBook)
            or {}
        if #bookmarks >= ParchmentReader:GetBookmarkLimit() and not addButton:IsEnabled() then
            return string.format(
                L["Maximum %d bookmarks per book"],
                ParchmentReader:GetBookmarkLimit())
        end
        return L["Add a bookmark at the current reading position"]
    end)
    addButton:HookScript("OnEnter", function()
        SetBookmarkPreviewShown(frame, true)
    end)
    addButton:HookScript("OnLeave", function()
        SetBookmarkPreviewShown(frame, false)
    end)
    addButton:SetScript("OnClick", function()
        ParchmentReader:SyncReadingPosition()
        local layout = ParchmentReader.readerLayoutMetrics
        if not layout or layout.bookKey ~= ParchmentReader.currentBook then return end
        local offset = ParchmentReader:GetReaderBookmarkAnchor()
        if offset == nil then return end

        local bookmark, status = ParchmentReader:AddBookmark(
            ParchmentReader.currentBook,
            layout.content,
            offset)
        if not bookmark then return end

        popover.activeBookmark = bookmark
        popover.revealActive = true
        if status ~= "existing" then popover.lastDeleted = nil end
        RefreshBookmarkPopover(popover)
        ParchmentReader:RefreshBookmarkControls()
    end)
    popover.addButton = addButton

    local list = CreateFrame("Frame", nil, popover)
    list:SetPoint("TOPLEFT", popover, "TOPLEFT", 6, -38)
    list:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -6, -38)
    list:SetHeight(BOOKMARK_ROW_POOL_SIZE * BOOKMARK_ROW_HEIGHT)
    popover.list = list

    local emptyText = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    emptyText:SetPoint("CENTER", list, "CENTER", 0, 4)
    emptyText:SetWidth(BOOKMARK_POPOVER_MAX_WIDTH - 32)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetWordWrap(true)
    emptyText:SetText(
        L["No bookmarks yet. Add one at your current position."])
    SetFontStringColor(emptyText, Theme:Get("text", "muted"))
    popover.emptyText = emptyText

    popover.rows = {}
    for index = 1, BOOKMARK_ROW_POOL_SIZE do
        popover.rows[index] = CreateBookmarkRow(popover, index)
    end

    local undoButton = PRUI.Button(popover, L["Undo Delete"], {
        width = 136,
        height = 22,
    })
    undoButton:SetPoint("BOTTOMLEFT", popover, "BOTTOMLEFT", 7, 7)
    undoButton:SetScript("OnClick", function()
        local deleted = popover.lastDeleted
        if not deleted or deleted.bookKey ~= ParchmentReader.currentBook then return end

        local restored = ParchmentReader:RestoreBookmark(
            deleted.bookKey,
            deleted.bookmark,
            deleted.index)
        if not restored then return end
        popover.lastDeleted = nil
        RefreshBookmarkPopover(popover)
        ParchmentReader:RefreshBookmarkControls()
    end)
    undoButton:Hide()
    popover.undoButton = undoButton

    local scrollDownButton = PRUI.IconButton(
        popover, nil, L["Later bookmarks"], {
        width = 22,
        height = 22,
        iconText = ">",
        fontObject = "GameFontNormalSmall",
    })
    scrollDownButton:SetPoint("BOTTOMRIGHT", popover, "BOTTOMRIGHT", -7, 7)
    scrollDownButton:SetScript("OnClick", function()
        popover.offset = (popover.offset or 0) + 1
        RefreshBookmarkPopover(popover)
    end)
    popover.scrollDownButton = scrollDownButton

    local scrollUpButton = PRUI.IconButton(
        popover, nil, L["Earlier bookmarks"], {
        width = 22,
        height = 22,
        iconText = "<",
        fontObject = "GameFontNormalSmall",
    })
    scrollUpButton:SetPoint("RIGHT", scrollDownButton, "LEFT", -3, 0)
    scrollUpButton:SetScript("OnClick", function()
        popover.offset = (popover.offset or 0) - 1
        RefreshBookmarkPopover(popover)
    end)
    popover.scrollUpButton = scrollUpButton

    local rangeText = popover:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    rangeText:SetPoint("RIGHT", scrollUpButton, "LEFT", -7, 0)
    rangeText:SetJustifyH("RIGHT")
    SetFontStringColor(rangeText, Theme:Get("text", "muted"))
    popover.rangeText = rangeText

    popover:SetScript("OnMouseWheel", function(_, delta)
        popover.offset = (popover.offset or 0) - delta
        RefreshBookmarkPopover(popover)
    end)
    ConfigureOutsideDismiss(popover)
    popover:HookScript("OnShow", function()
        popover.revealActive = true
        popover.lastDeleted = nil
        RefreshBookmarkPopover(popover)
    end)
    popover:HookScript("OnHide", function()
        SetBookmarkPreviewShown(frame, false)
        for _, row in ipairs(popover.rows) do
            if row.renaming then
                CloseBookmarkRename(row, true)
            end
        end
        popover.lastDeleted = nil
    end)
    popover:Hide()
    return popover
end

function ParchmentReader:RefreshBookmarkControls()
    local frame = ParchmentReaderFrame
    if not frame or not frame.bookmarkButton then return end

    local hasBook = self.currentBook ~= nil and self.books[self.currentBook] ~= nil
    local bookmarks = hasBook and self:GetBookmarks(self.currentBook) or {}
    if hasBook then
        frame.bookmarkButton:Enable()
    else
        frame.bookmarkButton:Disable()
    end
    frame.bookmarkCount:SetText(#bookmarks > 0 and tostring(#bookmarks) or "")
    frame.bookmarkCount:SetShown(#bookmarks > 0)

    frame.bookmarkButton.icon:ClearAllPoints()
    local iconOffset = #bookmarks > 0 and -4 or 0
    frame.bookmarkButton.icon:SetPoint("CENTER", frame.bookmarkButton.pruiContent,
        "CENTER", iconOffset, iconOffset)
    if not hasBook and frame.bookmarkPopover:IsShown() then
        frame.bookmarkPopover:Hide()
        return
    end
    if frame.bookmarkPopover and frame.bookmarkPopover:IsShown() then
        RefreshBookmarkPopover(frame.bookmarkPopover)
    end
end

local LIGHT_TRANSPARENT_PAGE_ALPHA = 0.88
local LIGHT_TRANSPARENT_BORDER_ALPHA = 0.50
local TRANSPARENT_BORDER_ALPHA = 0.42
local TRANSPARENT_SHADOW_ALPHA = 0.28
local TRANSPARENT_CONTROL_IDLE_ALPHA = 0.40
local TRANSPARENT_DENSE_CONTROL_IDLE_ALPHA = 0.55
local READER_PROGRESS_IDLE_HEIGHT = 4
local READER_PROGRESS_HOVER_HEIGHT = 6
local READER_PROGRESS_HIT_HEIGHT = 12

local function SetReaderBorderAppearance(surface, transparent, focused)
    local lightTransparent = transparent and (Theme:IsLight()
        or (Theme:IsHybrid() and surface.pruiInkSurface == "paper"))
    PRUI.SetBorderColor(surface,
        focused and Theme:Get("accent", "goldDim") or Theme:Get("border", "subtle"),
        lightTransparent and (focused and 0.80 or LIGHT_TRANSPARENT_BORDER_ALPHA) or nil)
    local borderAlpha = focused and 1
        or (transparent and not lightTransparent and TRANSPARENT_BORDER_ALPHA or 1)
    for _, texture in pairs(surface.pruiBorder or {}) do
        texture:SetAlpha(borderAlpha)
    end
end

function ParchmentReader:RefreshReaderKeyboardFocusVisual()
    local frame = ParchmentReaderFrame
    if not frame or not frame.contentSurface then return end
    SetReaderBorderAppearance(frame.contentSurface,
        frame.readerBackgroundTransparent == true, frame.readerKeyboardFocused == true)
end

function ParchmentReader:SetReaderKeyboardFocus(focused, consumeCurrentKey)
    local frame = ParchmentReaderFrame
    if not frame then return end

    local shouldFocus = focused == true
        and ParchmentReaderDB.readerKeyboardNavigation ~= false
        and frame:IsShown()
        and self.currentBook ~= nil
        and self.readerLayoutMetrics ~= nil
        and not InCombatLockdown()

    frame.readerKeyboardFocused = shouldFocus
    if shouldFocus then
        frame:RegisterEvent("GLOBAL_MOUSE_DOWN")
    else
        frame:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    end

    if InCombatLockdown() then
        frame:EnableKeyboard(false)
    elseif consumeCurrentKey and not shouldFocus then
        frame:SetPropagateKeyboardInput(false)
        frame:EnableKeyboard(false)
        C_Timer.After(0, function()
            if not frame.readerKeyboardFocused and not InCombatLockdown() then
                frame:SetPropagateKeyboardInput(true)
            end
        end)
    else
        frame:SetPropagateKeyboardInput(true)
        frame:EnableKeyboard(shouldFocus)
    end
    self:RefreshReaderKeyboardFocusVisual()
end

function ParchmentReader:SetReaderKeyboardNavigationEnabled(enabled)
    ParchmentReaderDB.readerKeyboardNavigation = enabled == true
    if not ParchmentReaderDB.readerKeyboardNavigation then
        self:SetReaderKeyboardFocus(false)
    else
        self:RefreshReaderKeyboardFocusVisual()
    end
end

local function SetSeasonalSurfaceAlpha(surface, alpha)
    surface.pruiSeasonalAlpha = alpha
    for _, texture in ipairs(surface.pruiSeasonalTextures or {}) do
        texture:SetAlpha(texture.pruiSeasonalOpacity * alpha)
    end
end

local function SetReaderSurfaceTransparency(surface, transparent, customAmount)
    if not surface then return end

    local backgroundAlpha = transparent and Theme:TransparentBackgroundAlpha() or 1
    local frame = ParchmentReaderFrame
    local readingPage = frame and surface == frame.contentSurface
    if transparent and frame and ((Theme:IsLight()
        and (readingPage or surface == frame.topbar or surface == frame.footer))
        or (Theme:IsHybrid() and readingPage)) then

        backgroundAlpha = LIGHT_TRANSPARENT_PAGE_ALPHA
    end
    if customAmount ~= nil then
        backgroundAlpha = 1 - customAmount / 100
    end
    local shadowAlpha = transparent and TRANSPARENT_SHADOW_ALPHA or 1
    if surface.pruiBackground then



        local shellHidden = transparent and (Theme:IsLight() or Theme:IsHybrid() or customAmount ~= nil)
            and surface == ParchmentReaderFrame
        surface.pruiBackground:SetAlpha(shellHidden and 0 or backgroundAlpha)
        PRUI.SetClassicSurfaceAlpha(surface, shellHidden and 0 or backgroundAlpha)
    end
    PRUI.SetPaperSurfaceAlpha(surface, backgroundAlpha)
    SetSeasonalSurfaceAlpha(surface, backgroundAlpha)
    for _, texture in ipairs(surface.pruiPaperEdges or {}) do
        texture:SetAlpha(backgroundAlpha)
    end
    SetReaderBorderAppearance(surface, transparent,
        readingPage and frame.readerKeyboardFocused == true)
    if surface.pruiShadow then
        for _, texture in pairs(surface.pruiShadow) do
            texture:SetAlpha(shadowAlpha)
        end
    end
end



local SEASONAL_PAGE_OPACITY = 0.22
local SEASONAL_PAGE_ASPECT = 2

local function RefreshSeasonalSurface(surface, active)
    if not surface then return end
    if active and not surface.pruiSeasonalPage then
        local illustration = surface:CreateTexture(nil, "BACKGROUND", nil, -5)
        illustration:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\HallowsEndBackdropBC1")
        illustration:SetVertexColor(1, 1, 1, 1)
        illustration:SetPoint("TOPLEFT", surface, "TOPLEFT", 2, -2)
        illustration:SetPoint("BOTTOMRIGHT", surface, "BOTTOMRIGHT", -2, 2)
        illustration.pruiSeasonalOpacity = SEASONAL_PAGE_OPACITY
        surface.pruiSeasonalPage = illustration
        surface.pruiSeasonalTextures = {illustration}
        surface:HookScript("OnSizeChanged", function()
            RefreshSeasonalSurface(surface, Theme.paletteName == "HallowsEnd")
        end)
    end
    local illustration = surface.pruiSeasonalPage
    if not illustration then return end
    local width, height = math.max(0, (surface:GetWidth() or 0) - 4),
        math.max(0, (surface:GetHeight() or 0) - 4)
    if width > 0 and height > 0 then


        local aspect = width / height
        if aspect < SEASONAL_PAGE_ASPECT then
            illustration:SetTexCoord(1 - aspect / SEASONAL_PAGE_ASPECT, 1, 0, 1)
        else
            local fraction = SEASONAL_PAGE_ASPECT / aspect
            illustration:SetTexCoord(0, 1, (1 - fraction) / 2, (1 + fraction) / 2)
        end
    end
    illustration:SetShown(active and width > 0 and height > 0)
    SetSeasonalSurfaceAlpha(surface, surface.pruiSeasonalAlpha or 1)
end

function ParchmentReader:RefreshSeasonalDecoration(frame)
    frame = frame or ParchmentReaderFrame
    if not frame then return end
    local available = self:CanUseHolidayAppearance()
    local active = Theme.paletteName == "HallowsEnd" and available
    RefreshSeasonalSurface(frame.contentSurface, active)
    local icon = frame.brandIcon
    if icon then
        icon:SetTexture(available and "Interface\\AddOns\\ParchmentReader\\Assets\\ThemePumpkin"
            or "Interface\\Icons\\INV_Misc_Book_09")
        icon:SetSize(available and 20 or 14, available and 20 or 14)
        if available then icon:SetTexCoord(0, 1, 0, 1)
        else icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
    local button = frame.hallowsEndButton
    if button then


        button:EnableMouse(available)
        if not available then
            button.pruiHovered, button.pruiPressed = false, false
            button.pruiTooltipGeneration = (button.pruiTooltipGeneration or 0) + 1
            if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        end
        PRUI.SetButtonSelected(button, active)
        for _, border in pairs(button.pruiBorder or {}) do border:SetShown(active) end
    end
end

function ParchmentReader:DismissHolidayDiscovery(frame)
    frame = frame or ParchmentReaderFrame
    if frame and frame.holidayDiscoveryHint then frame.holidayDiscoveryHint:Hide() end
end



local HOLIDAY_DISCOVERY_COLORS = {
    background = {24 / 255, 36 / 255, 30 / 255, 1},
    border = {158 / 255, 115 / 255, 72 / 255, 1},
    title = {244 / 255, 210 / 255, 154 / 255, 1},
    ink = {222 / 255, 216 / 255, 195 / 255, 1},
    button = {87 / 255, 63 / 255, 39 / 255, 1},
    buttonInk = {1, 240 / 255, 206 / 255, 1},
    clear = {0, 0, 0, 0},
    hover = {244 / 255, 210 / 255, 154 / 255, 0.10},
    pressed = {244 / 255, 210 / 255, 154 / 255, 0.18},
}

local function MeasureHolidayDiscoveryText(text, fallback)
    local height = text:GetStringHeight()
    if type(height) == "number" and height > 0 and height < math.huge then return height end
    return fallback
end

local function LayoutDiscoveryCard(frame, hint)
    if not hint then return false end
    local frameWidth, frameHeight = frame:GetWidth(), frame:GetHeight()
    if not frameWidth or not frameHeight or frameWidth <= 34 or frameHeight <= 0 then
        hint:Hide()
        return false
    end
    local width = math.min(284, frameWidth - 10)
    hint:SetWidth(width)
    hint.title:SetWidth(math.max(1, width - 86))
    hint.title:SetHeight(0)
    local titleHeight = math.max(14, MeasureHolidayDiscoveryText(hint.title, 14))
    local headerHeight = math.max(32, titleHeight)
    hint.title:SetHeight(titleHeight)
    hint.label:SetWidth(math.max(1, width - 24))
    hint.label:SetHeight(0)
    local bodyHeight = MeasureHolidayDiscoveryText(hint.label, 36)
    hint.label:SetHeight(bodyHeight)
    local actionHeight, actionWidth = 24, width - 24
    local stacked = false
    if hint.laterButton then


        local first = hint.actionButton.label:GetStringWidth()
        local second = hint.laterButton.label:GetStringWidth()
        stacked = first + second + 32 + 6 > actionWidth
        if stacked then actionHeight = 52 end
    end
    local padding, bodyGap, actionGap = 12, 6, 10
    local maxHeight = frameHeight - Theme.metrics.topbarHeight - 6
    local height = padding * 2 + headerHeight + bodyGap + bodyHeight + actionGap + actionHeight
    if height > maxHeight then
        padding, bodyGap, actionGap = 8, 4, 6
        height = padding * 2 + headerHeight + bodyGap + bodyHeight + actionGap + actionHeight
    end
    hint.title:ClearAllPoints()
    hint.title:SetPoint("TOPLEFT", hint, "TOPLEFT", 52, -padding - (headerHeight - titleHeight) / 2)
    hint.icon:ClearAllPoints()
    hint.icon:SetPoint("TOPLEFT", hint, "TOPLEFT", 12, -padding)
    local bodyY = padding + headerHeight + bodyGap
    hint.label:ClearAllPoints()
    hint.label:SetPoint("TOPLEFT", hint, "TOPLEFT", 12, -bodyY)
    local actionY = bodyY + bodyHeight + actionGap
    if hint.laterButton and not stacked then
        local first = hint.actionButton.label:GetStringWidth() + 16
        local second = hint.laterButton.label:GetStringWidth() + 16
        actionWidth = first + (actionWidth - 6 - first - second) / 2
    end
    hint.actionButton:SetSize(actionWidth, 24)
    hint.actionButton:ClearAllPoints()
    hint.actionButton:SetPoint("TOPLEFT", hint, "TOPLEFT", 12, -actionY)
    if hint.laterButton then
        hint.laterButton:SetSize(stacked and width - 24 or width - 30 - actionWidth, 24)
        hint.laterButton:ClearAllPoints()
        if stacked then hint.laterButton:SetPoint("TOPLEFT", hint.actionButton, "BOTTOMLEFT", 0, -4)
        else hint.laterButton:SetPoint("TOPLEFT", hint.actionButton, "TOPRIGHT", 6, 0) end
    end
    hint:SetHeight(height)
    return true
end

local function LayoutHolidayDiscovery(frame)
    return LayoutDiscoveryCard(frame, frame.holidayDiscoveryHint)
end

local function StyleHolidayDiscoveryButton(button, background, ink)
    button.pruiTextColor, button.pruiSelectedTextColor = ink, ink
    button.pruiBorderColor = HOLIDAY_DISCOVERY_COLORS.border
    button.pruiHoverBorderColor = HOLIDAY_DISCOVERY_COLORS.title
    button.pruiSelectedBorderColor = HOLIDAY_DISCOVERY_COLORS.title
    Theme:BindColor(button.pruiBackground, "SetColorTexture", background)
    PRUI.RefreshButton(button)
    local function RefreshSeasonalInk()



        local state = HOLIDAY_DISCOVERY_COLORS.clear
        if button:IsEnabled() then
            if button.pruiPressed then state = HOLIDAY_DISCOVERY_COLORS.pressed
            elseif button.pruiHovered then state = HOLIDAY_DISCOVERY_COLORS.hover end
        end
        Theme:BindColor(button.pruiState, "SetColorTexture", state)
        Theme:BindColor(button.label, "SetTextColor", ink)
    end
    for _, event in ipairs({"OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp", "OnEnable", "OnDisable"}) do
        button:HookScript(event, RefreshSeasonalInk)
    end
    button:HookScript("OnHide", function()
        button.pruiHovered, button.pruiPressed = false, false
        PRUI.RefreshButton(button)
        RefreshSeasonalInk()
    end)
    RefreshSeasonalInk()
end

local function ShowHolidayDiscovery(reader, frame, preview)
    frame = frame or ParchmentReaderFrame
    local event = Theme:GetAvailableHoliday()
    if not frame or not frame.pruiReaderOpened or not frame:IsVisible() or not event
        or not reader:IsHolidayAppearanceEnabled() or Theme.paletteName == "HallowsEnd"
        or (not preview and ParchmentReaderDB.holidayAppearanceSeenSeason == event.seasonId) then return end
    local hint = frame.holidayDiscoveryHint
    if not hint then


        local colors = HOLIDAY_DISCOVERY_COLORS
        hint = PRUI.Panel(frame, {color = colors.background, borderColor = colors.border})
        hint:SetPoint("TOPLEFT", frame.hallowsEndButton, "BOTTOMLEFT", 0, -6)
        hint:SetFrameLevel(frame:GetFrameLevel() + 20)
        hint:EnableMouse(false)
        local icon = hint:CreateTexture(nil, "ARTWORK")
        icon:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\ThemePumpkin")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", hint, "TOPLEFT", 12, -12)
        hint.icon = icon
        local title = hint:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetJustifyH("LEFT")
        title:SetWordWrap(true)
        title:SetText(L["Hallow's End"])
        SetFontStringColor(title, colors.title)
        hint.title = title
        local text = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetJustifyH("LEFT")
        text:SetWordWrap(true)
        text:SetText(L["Give your books a touch of autumn magic. Use the pumpkin to switch back."])
        SetFontStringColor(text, colors.ink)
        hint.label = text
        local action = PRUI.Button(hint, L["Try appearance"], {height = 24})
        action:EnableMouse(true)
        StyleHolidayDiscoveryButton(action, colors.button, colors.buttonInk)
        action:SetScript("OnClick", function()
            if hint:IsShown() and frame:IsVisible() and reader:CanUseHolidayAppearance()
                and Theme.paletteName ~= "HallowsEnd" then
                reader:ToggleHallowsEnd()
            end
        end)
        hint.actionButton = action
        local close = PRUI.IconButton(hint, nil, L["Close"], {width = 24, height = 24,
            iconText = "×", fontObject = "GameFontNormal"})
        close:SetPoint("TOPRIGHT", hint, "TOPRIGHT", -4, -4)
        close:EnableMouse(true)
        StyleHolidayDiscoveryButton(close, colors.background, colors.ink)
        close:SetScript("OnClick", function() hint:Hide() end)
        hint.closeButton = close
        frame.holidayDiscoveryHint = hint
        frame:HookScript("OnSizeChanged", LayoutHolidayDiscovery)
    end
    if not LayoutHolidayDiscovery(frame) then return end
    hint:Show()


    if not preview then ParchmentReaderDB.holidayAppearanceSeenSeason = event.seasonId end
end

function ParchmentReader:ShowHolidayDiscovery(frame)
    ShowHolidayDiscovery(self, frame, false)
end



function ParchmentReader:PreviewHolidayDiscovery()
    ShowHolidayDiscovery(self, ParchmentReaderFrame, true)
end

function ParchmentReader:InitializeHolidayDiscovery(frame)
    frame:HookScript("OnShow", function()
        ParchmentReader:RefreshHolidayAppearance(frame)
        ParchmentReader:ShowHolidayDiscovery(frame)
    end)
    frame:HookScript("OnHide", function() ParchmentReader:DismissHolidayDiscovery(frame) end)
end




local FOREVER_DISCOVERY_ID = "forever-appearance-2026"

function ParchmentReader:IsForeverDiscoveryClient()


    if type(WOW_PROJECT_CAMELOT) == "number" then
        return WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
    end
    if WOW_PROJECT_ID ~= nil then return false end
    if type(GetBuildInfo) ~= "function" then return false end
    local _, _, _, interface = GetBuildInfo()
    return tonumber(interface) == 16001
end




function ParchmentReader:NoteForeverThemeUsed()
    if ParchmentReaderDB and self:IsForeverDiscoveryClient() then
        ParchmentReaderDB.foreverAppearanceSeenNews = FOREVER_DISCOVERY_ID
    end
end

function ParchmentReader:DismissForeverDiscovery(frame)
    frame = frame or ParchmentReaderFrame
    if frame and frame.foreverDiscoveryHint then frame.foreverDiscoveryHint:Hide() end
end

local function CanShowForeverDiscovery(reader, frame, preview)
    return frame and frame.pruiReaderOpened and frame:IsVisible()
        and Theme.paletteName ~= "Forever"
        and (preview or reader:IsForeverDiscoveryClient())
end

local function ShowForeverDiscovery(reader, frame, preview)
    frame = frame or ParchmentReaderFrame
    if not CanShowForeverDiscovery(reader, frame, preview)
        or (not preview and ParchmentReaderDB.foreverAppearanceSeenNews == FOREVER_DISCOVERY_ID) then return end
    local hint = frame.foreverDiscoveryHint
    if not hint then
        local colors = HOLIDAY_DISCOVERY_COLORS
        hint = PRUI.Panel(frame, {color = colors.background, borderColor = colors.border})
        hint:SetPoint("TOPLEFT", frame.hallowsEndButton, "BOTTOMLEFT", 0, -6)
        hint:SetFrameLevel(frame:GetFrameLevel() + 20)
        hint:EnableMouse(false)
        local icon = hint:CreateTexture(nil, "ARTWORK")
        icon:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\LibraryBook")
        icon:SetSize(32, 32)
        hint.icon = icon
        local title = hint:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetJustifyH("LEFT")
        title:SetWordWrap(true)
        title:SetText(L["Forever appearance"])
        SetFontStringColor(title, colors.title)
        hint.title = title
        local text = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetJustifyH("LEFT")
        text:SetWordWrap(true)
        text:SetText(L["Try the Forever design, inspired by WoW Forever. Change it anytime in Settings > Appearance."])
        SetFontStringColor(text, colors.ink)
        hint.label = text
        local action = PRUI.Button(hint, L["Enable now"], {height = 24})
        action:EnableMouse(true)
        StyleHolidayDiscoveryButton(action, colors.button, colors.buttonInk)
        action:SetScript("OnClick", function()


            if frame.foreverDiscoveryHint == hint and hint:IsVisible()
                and CanShowForeverDiscovery(reader, frame, hint.pruiPreview) then
                reader:SetTheme("Forever")
            end
        end)
        hint.actionButton = action
        local later = PRUI.Button(hint, L["Later"], {height = 24})
        later:EnableMouse(true)
        StyleHolidayDiscoveryButton(later, colors.button, colors.buttonInk)
        later:SetScript("OnClick", function() hint:Hide() end)
        hint.laterButton = later
        local close = PRUI.IconButton(hint, nil, L["Close"], {width = 24, height = 24,
            iconText = "×", fontObject = "GameFontNormal"})
        close:SetPoint("TOPRIGHT", hint, "TOPRIGHT", -4, -4)
        close:EnableMouse(true)
        StyleHolidayDiscoveryButton(close, colors.background, colors.ink)
        close:SetScript("OnClick", function() hint:Hide() end)
        hint.closeButton = close
        frame.foreverDiscoveryHint = hint
        frame:HookScript("OnSizeChanged", function(owner) LayoutDiscoveryCard(owner, hint) end)
    end
    if not LayoutDiscoveryCard(frame, hint) then return end
    reader:DismissHolidayDiscovery(frame)
    hint.pruiPreview = preview == true
    hint:Show()
    if not preview and hint:IsVisible() then ParchmentReaderDB.foreverAppearanceSeenNews = FOREVER_DISCOVERY_ID end
end

function ParchmentReader:ShowForeverDiscovery(frame)
    ShowForeverDiscovery(self, frame, false)
end



function ParchmentReader:PreviewForeverDiscovery()
    ShowForeverDiscovery(self, ParchmentReaderFrame, true)
end

function ParchmentReader:InitializeForeverDiscovery(frame)
    frame:HookScript("OnShow", function() ParchmentReader:ShowForeverDiscovery(frame) end)
    frame:HookScript("OnHide", function() ParchmentReader:DismissForeverDiscovery(frame) end)
end



function ParchmentReader:PreviewClassicDiscovery()
    self:PreviewForeverDiscovery()
end

local function CompareNormalizedBookTitles(
    leftTitle, leftNormalized, rightTitle, rightNormalized)
    if leftNormalized == rightNormalized then
        local leftSource = type(leftTitle) == "string" and leftTitle or ""
        local rightSource = type(rightTitle) == "string" and rightTitle or ""
        return leftSource < rightSource
    end
    return leftNormalized < rightNormalized
end

function ParchmentReader:CompareBookTitles(leftTitle, rightTitle)
    return CompareNormalizedBookTitles(
        leftTitle,
        self:NormalizeSearchText(leftTitle),
        rightTitle,
        self:NormalizeSearchText(rightTitle))
end

local function SetReaderControlTransparency(frame, transparent)
    local controlAlpha = transparent and TRANSPARENT_CONTROL_IDLE_ALPHA or 1
    local denseControlAlpha =
        transparent and TRANSPARENT_DENSE_CONTROL_IDLE_ALPHA or 1

    for _, button in ipairs(frame.readerTransparencyControls or {}) do
        PRUI.SetButtonIdleBackgroundAlpha(button, controlAlpha)
    end
    for _, button in ipairs(frame.bookButtons or {}) do
        PRUI.SetButtonIdleBackgroundAlpha(button, denseControlAlpha)
    end
    if frame.searchBox then
        PRUI.SetEditBoxIdleBackgroundAlpha(frame.searchBox, denseControlAlpha)
    end
end

local function GetProgressAtCursor(progressBar)
    local cursorX = GetCursorPosition()
    local effectiveScale = progressBar:GetEffectiveScale()
    local left = progressBar:GetLeft()
    local width = progressBar:GetWidth()
    if not cursorX or not effectiveScale or effectiveScale <= 0
        or not left or not width or width <= 0
    then
        return (progressBar.value or 0) / 100
    end
    return Clamp((cursorX / effectiveScale - left) / width, 0, 1)
end

local function SetReaderProgressSeekVisual(progressBar, active)
    local emphasized = active and ParchmentReader:CanSeekReader()
    local height = emphasized
        and READER_PROGRESS_HOVER_HEIGHT
        or READER_PROGRESS_IDLE_HEIGHT
    progressBar.track:SetHeight(height)
    progressBar.fill:SetHeight(height)
    progressBar.thumb:SetShown(emphasized)
end

local function ConfigureReaderProgressSeek(progressBar)
    progressBar:SetHeight(READER_PROGRESS_HIT_HEIGHT)
    progressBar.track:ClearAllPoints()
    progressBar.track:SetPoint("LEFT")
    progressBar.track:SetPoint("RIGHT")
    progressBar.track:SetHeight(READER_PROGRESS_IDLE_HEIGHT)
    progressBar.fill:ClearAllPoints()
    progressBar.fill:SetPoint("LEFT")
    progressBar.fill:SetHeight(READER_PROGRESS_IDLE_HEIGHT)

    local thumb = progressBar:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(8, 8)
    local gold = Theme:Get("accent", "gold")
    Theme:BindColor(thumb, "SetColorTexture", gold)
    thumb:Hide()
    progressBar.thumb = thumb
    progressBar:SetValue(progressBar.value or 0)

    local function UpdateSeek(commit)
        local progress = GetProgressAtCursor(progressBar)
        if not commit
            and progressBar.seekProgress
            and math.abs(progressBar.seekProgress - progress) < 0.0001
        then
            return true
        end
        progressBar.seekProgress = progress
        return ParchmentReader:SeekReaderToProgress(progress, commit == true)
    end

    local function FinishSeek()
        if not progressBar.seekDragging then return end
        UpdateSeek(true)
        progressBar.seekDragging = false
        progressBar:SetScript("OnUpdate", nil)
        SetReaderProgressSeekVisual(progressBar, progressBar:IsMouseOver())
    end

    progressBar:EnableMouse(true)
    progressBar:RegisterForDrag("LeftButton")
    progressBar:SetScript("OnEnter", function(self)
        SetReaderProgressSeekVisual(self, true)
    end)
    progressBar:SetScript("OnLeave", function(self)
        if not self.seekDragging then
            SetReaderProgressSeekVisual(self, false)
        end
    end)
    progressBar:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or not ParchmentReader:CanSeekReader() then
            return
        end
        self.seekProgress = nil
        self.seekDragging = true
        UpdateSeek(false)
        SetReaderProgressSeekVisual(self, true)
        self:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then
                FinishSeek()
                return
            end
            UpdateSeek(false)
        end)
    end)
    progressBar:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            FinishSeek()
        end
    end)
    progressBar:SetScript("OnDragStop", FinishSeek)
    progressBar:HookScript("OnHide", function(self)
        self.seekDragging = false
        self:SetScript("OnUpdate", nil)
    end)
    SetReaderProgressSeekVisual(progressBar, false)
end

local function IsShownAndMouseOver(region)
    return region and region:IsShown() and region:IsMouseOver()
end

local function IsReaderInteractionActive(frame)
    if frame:IsMouseOver()
        or frame.readerResizeActive
        or frame.readerKeyboardFocused
    then
        return true
    end

    return IsShownAndMouseOver(frame.collectionPopover)
        or IsShownAndMouseOver(frame.bookmarkPopover)
        or IsShownAndMouseOver(frame.contentsPopover)
        or IsShownAndMouseOver(_G.ParchmentReaderCollectionContextMenu)
        or IsShownAndMouseOver(_G.ParchmentReaderBookContextMenu)
        or IsShownAndMouseOver(_G.ParchmentReaderBookMovePopover)
        or IsShownAndMouseOver(_G.ParchmentReaderRecentContextMenu)
        or IsShownAndMouseOver(_G.ParchmentReaderLibrarySortMenu)
end

function ParchmentReader:RefreshReaderTransparency()
    local frame = ParchmentReaderFrame
    if not frame or not frame.readerTransparencySurfaces then return end

    local mode = self:NormalizeTransparencyMode(ParchmentReaderDB.transparencyMode)
    local combatOverride = ParchmentReaderDB.readerCombatTransparency == true
        and frame.readerInCombat == true
    local customMode = mode == "custom"
    local untilHovered = ParchmentReaderDB.readerCustomTransparencyUntilHovered == true
    local transparent = combatOverride or mode == "always"
        or (mode == "smart" and not IsReaderInteractionActive(frame))
        or (customMode and (not untilHovered or not IsReaderInteractionActive(frame)))
    local customAmount = customMode and (transparent
        and self:NormalizeCustomTransparency(ParchmentReaderDB.readerCustomTransparency) or 0) or nil

    if customMode then transparent = customAmount > 0 end
    if frame.readerBackgroundTransparent == transparent
        and frame.readerBackgroundCustomTransparency == customAmount then return end

    frame.readerBackgroundTransparent = transparent
    frame.readerBackgroundCustomTransparency = customAmount
    for _, surface in ipairs(frame.readerTransparencySurfaces) do
        SetReaderSurfaceTransparency(surface, transparent, customAmount)
    end
    SetReaderControlTransparency(frame, transparent)
end

function ParchmentReader:SetReaderCustomTransparency(amount)
    ParchmentReaderDB.readerCustomTransparency = self:NormalizeCustomTransparency(amount)
    self:RefreshReaderTransparency()
end

function ParchmentReader:SetReaderCustomTransparencyUntilHovered(enabled)
    ParchmentReaderDB.readerCustomTransparencyUntilHovered = enabled == true
    self:RefreshReaderTransparency()
end

function ParchmentReader:SetReaderTransparencyMode(mode)
    ParchmentReaderDB.transparencyMode = self:NormalizeTransparencyMode(mode)
    if ParchmentReaderFrame then
        ParchmentReaderFrame.readerBackgroundTransparent = nil
        ParchmentReaderFrame.readerTransparencyElapsed = 0
        self:RefreshReaderTransparency()
    end
end

function ParchmentReader:SetReaderCombatTransparencyEnabled(enabled)
    ParchmentReaderDB.readerCombatTransparency = enabled == true
    if ParchmentReaderFrame then
        ParchmentReaderFrame.readerBackgroundTransparent = nil
        ParchmentReaderFrame.readerTransparencyElapsed = 0
        self:RefreshReaderTransparency()
    end
end

local FLOATING_LAUNCHER_SIZE = 42
local FLOATING_LAUNCHER_MARGIN = 8
local READER_SCREEN_MARGIN = 8

local function RoundPosition(value)
    if value < 0 then
        return math.ceil(value - 0.5)
    end
    return math.floor(value + 0.5)
end

local function ClampReaderPosition(frame, x, y)
    local parentWidth = UIParent:GetWidth() or 0
    local parentHeight = UIParent:GetHeight() or 0
    local frameWidth = frame:GetWidth() or 0
    local frameHeight = frame:GetHeight() or 0
    local horizontalLimit = math.max(
        0,
        parentWidth / 2 - frameWidth / 2 - READER_SCREEN_MARGIN)
    local verticalLimit = math.max(
        0,
        parentHeight / 2 - frameHeight / 2 - READER_SCREEN_MARGIN)
    return Clamp(x, -horizontalLimit, horizontalLimit),
        Clamp(y, -verticalLimit, verticalLimit)
end

function ParchmentReader:RefreshListRowBorders()
    local frame = ParchmentReaderFrame
    if not frame then return end
    PRUI.RefreshStackedRowGeometry(frame.bookButtons)
    if frame.collectionPopover then
        PRUI.RefreshStackedRowGeometry(frame.collectionPopover.rows)
    end
end

function ParchmentReader:ApplyReaderPosition()
    local frame = ParchmentReaderFrame
    if not frame then return end

    local x = tonumber(ParchmentReaderDB.windowX) or 0
    local y = tonumber(ParchmentReaderDB.windowY) or 0
    x, y = ClampReaderPosition(frame, x, y)
    x = RoundPosition(x)
    y = RoundPosition(y)
    ParchmentReaderDB.windowX = x
    ParchmentReaderDB.windowY = y

    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", x, y)
    self:RefreshListRowBorders()
end

function ParchmentReader:SaveReaderPosition()
    local frame = ParchmentReaderFrame
    if not frame then return end

    self:SaveReaderSize()

    local frameX, frameY = frame:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    if not frameX or not frameY or not parentX or not parentY then return end

    local x, y = ClampReaderPosition(
        frame,
        frameX - parentX,
        frameY - parentY)
    ParchmentReaderDB.windowX = RoundPosition(x)
    ParchmentReaderDB.windowY = RoundPosition(y)
    self:ApplyReaderPosition()
end

local function ClampFloatingLauncherPosition(x, y)
    local parentWidth = UIParent:GetWidth() or 0
    local parentHeight = UIParent:GetHeight() or 0
    local halfSize = FLOATING_LAUNCHER_SIZE / 2
    local horizontalLimit = math.max(
        0,
        parentWidth / 2 - halfSize - FLOATING_LAUNCHER_MARGIN)
    local verticalLimit = math.max(
        0,
        parentHeight / 2 - halfSize - FLOATING_LAUNCHER_MARGIN)
    return Clamp(x, -horizontalLimit, horizontalLimit),
        Clamp(y, -verticalLimit, verticalLimit)
end




local LAUNCHER_PALETTE = Theme.palettes.AzerothGlass
local LAUNCHER_COLORS = {
    base = LAUNCHER_PALETTE.bg.base,
    popover = LAUNCHER_PALETTE.bg.popover,
    control = LAUNCHER_PALETTE.bg.control,
    border = LAUNCHER_PALETTE.border.subtle,
    hover = LAUNCHER_PALETTE.state.hover,
    active = LAUNCHER_PALETTE.state.active,
    accent = LAUNCHER_PALETTE.accent.goldDim,
    clear = LAUNCHER_PALETTE.state.clear,
    text = LAUNCHER_PALETTE.text.secondary,
    textHover = LAUNCHER_PALETTE.text.primary,
}

local function AddLauncherBorder(frame, color)
    local border = {}
    for _, edge in ipairs({
        {"TOPLEFT", "TOPRIGHT", "SetHeight"}, {"BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight"},
        {"TOPLEFT", "BOTTOMLEFT", "SetWidth"}, {"TOPRIGHT", "BOTTOMRIGHT", "SetWidth"},
    }) do
        local texture = frame:CreateTexture(nil, "BORDER")
        texture:SetPoint(edge[1])
        texture:SetPoint(edge[2])
        texture[edge[3]](texture, 1)
        texture:SetColorTexture(unpack(color))
        border[#border + 1] = texture
    end
    return border
end

local function PaintLauncherSurface(frame, color)
    frame.background = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    frame.background:SetAllPoints()
    frame.background:SetColorTexture(unpack(color))
    frame.border = AddLauncherBorder(frame, LAUNCHER_COLORS.border)
end

local function RefreshLauncherControl(control)
    local emphasized = control.pressed or control.hovered
    control.state:SetColorTexture(unpack(control.pressed and LAUNCHER_COLORS.active
        or control.hovered and LAUNCHER_COLORS.hover or LAUNCHER_COLORS.clear))
    local border = emphasized and LAUNCHER_COLORS.accent or LAUNCHER_COLORS.border
    for _, texture in ipairs(control.border) do texture:SetColorTexture(unpack(border)) end
    local offset = control.pressed and -1 or 0
    if control.icon then
        control.icon:ClearAllPoints()
        control.icon:SetPoint("CENTER", control, "CENTER", 0, offset)
    end
    if control.label then
        control.label:SetTextColor(unpack(emphasized and LAUNCHER_COLORS.textHover
            or LAUNCHER_COLORS.text))
        control.label:ClearAllPoints()
        control.label:SetPoint("LEFT", control, "LEFT", 8, offset)
        control.label:SetPoint("RIGHT", control, "RIGHT", -8, offset)
    end
end

local function CreateLauncherControl(parent, width, height, text)
    local control = CreateFrame("Button", nil, parent)
    control:SetSize(width, height)
    PaintLauncherSurface(control, LAUNCHER_COLORS.control)
    control.state = control:CreateTexture(nil, "BACKGROUND", nil, 1)
    control.state:SetAllPoints()
    if text then
        control.label = control:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        control.label:SetJustifyH("LEFT")
        control.label:SetWordWrap(false)
        control.label:SetMaxLines(1)
        control.label:SetText(text)
        function control:SetText(value) self.label:SetText(value or "") end
    end
    control:SetScript("OnEnter", function(self)
        self.hovered = true
        RefreshLauncherControl(self)
    end)
    control:SetScript("OnLeave", function(self)
        self.hovered, self.pressed = false, false
        RefreshLauncherControl(self)
    end)
    control:SetScript("OnMouseDown", function(self, mouseButton)
        self.pressed = mouseButton == "LeftButton"
        RefreshLauncherControl(self)
    end)
    control:SetScript("OnMouseUp", function(self)
        self.pressed = false
        RefreshLauncherControl(self)
    end)
    control:HookScript("OnHide", function(self)
        self.hovered, self.pressed = false, false
        RefreshLauncherControl(self)
    end)
    RefreshLauncherControl(control)
    return control
end

local function RefreshFloatingLauncherMenu(menu)
    if not menu then return end
    menu.lockButton:SetText(
        ParchmentReaderDB.floatingLauncherLocked and L["Unlock"] or L["Lock"])
end

local function CreateFloatingLauncherMenu(launcher)
    local menu = CreateFrame("Frame", nil, UIParent)
    PaintLauncherSurface(menu, LAUNCHER_COLORS.popover)
    menu:SetSize(226, 82)
    PRUI.SetAddonFrameLayer(menu, PRUI.ADDON_FRAME_LEVELS.POPOVER)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu.owner = launcher.button

    local lockButton = CreateLauncherControl(menu, 216, 24, L["Lock"])
    lockButton:SetPoint("TOPLEFT", menu, "TOPLEFT", 5, -5)
    lockButton:SetScript("OnClick", function()
        ParchmentReaderDB.floatingLauncherLocked =
            not ParchmentReaderDB.floatingLauncherLocked
        RefreshFloatingLauncherMenu(menu)
        menu:Hide()
    end)
    menu.lockButton = lockButton

    local settingsButton = CreateLauncherControl(menu, 216, 24, L["Open Settings"])
    settingsButton:SetPoint("TOPLEFT", lockButton, "BOTTOMLEFT", 0, 0)
    settingsButton:SetScript("OnClick", function()
        menu:Hide()
        ParchmentReader:ShowSettings()
    end)
    menu.settingsButton = settingsButton

    local closeButton = CreateLauncherControl(menu, 216, 24, L["Close"])
    closeButton:SetPoint("TOPLEFT", settingsButton, "BOTTOMLEFT", 0, 0)
    closeButton:SetScript("OnClick", function()
        menu:Hide()
        ParchmentReader:CloseReader()
    end)
    menu.closeButton = closeButton

    ConfigureOutsideDismiss(menu)
    menu:Hide()
    return menu
end

function ParchmentReader:ApplyFloatingLauncherPosition()
    local launcher = self.floatingLauncher
    if not launcher then return end

    local x = tonumber(ParchmentReaderDB.floatingLauncherX)
        or self.DEFAULT_LAUNCHER_X
    local y = tonumber(ParchmentReaderDB.floatingLauncherY)
        or self.DEFAULT_LAUNCHER_Y
    x, y = ClampFloatingLauncherPosition(x, y)
    ParchmentReaderDB.floatingLauncherX = x
    ParchmentReaderDB.floatingLauncherY = y

    launcher:ClearAllPoints()
    launcher:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

function ParchmentReader:SaveFloatingLauncherPosition()
    local launcher = self.floatingLauncher
    if not launcher then return end

    local launcherX, launcherY = launcher:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    if not launcherX or not launcherY or not parentX or not parentY then return end

    local x, y = ClampFloatingLauncherPosition(
        launcherX - parentX,
        launcherY - parentY)
    ParchmentReaderDB.floatingLauncherX = x
    ParchmentReaderDB.floatingLauncherY = y
    self:ApplyFloatingLauncherPosition()
end

function ParchmentReader:ResetFloatingLauncherSettings()
    ParchmentReaderDB.floatingLauncherX = self.DEFAULT_LAUNCHER_X
    ParchmentReaderDB.floatingLauncherY = self.DEFAULT_LAUNCHER_Y
    ParchmentReaderDB.floatingLauncherLocked = false
    self:ApplyFloatingLauncherPosition()
    if self.floatingLauncher and self.floatingLauncher.menu then
        RefreshFloatingLauncherMenu(self.floatingLauncher.menu)
    end
end

function ParchmentReader:CreateFloatingLauncher()
    if self.floatingLauncher then return self.floatingLauncher end

    local launcher = CreateFrame("Frame", "ParchmentReaderFloatingLauncher", UIParent)
    launcher:SetSize(FLOATING_LAUNCHER_SIZE, FLOATING_LAUNCHER_SIZE)
    PRUI.SetAddonFrameLayer(launcher, PRUI.ADDON_FRAME_LEVELS.READER)
    launcher:SetClampedToScreen(true)
    launcher:SetMovable(true)
    PaintLauncherSurface(launcher, LAUNCHER_COLORS.base)

    local button = CreateLauncherControl(
        launcher, FLOATING_LAUNCHER_SIZE - 4, FLOATING_LAUNCHER_SIZE - 4)
    button:SetPoint("CENTER")
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(25, 25)
    button.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon:SetVertexColor(1, 1, 1, 1)
    RefreshLauncherControl(button)
    PRUI.AttachTooltip(button, L["Left-click to restore Parchment Reader\nRight-click for menu"])
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    launcher.button = button

    button:SetScript("OnDragStart", function()
        if ParchmentReaderDB.floatingLauncherLocked then return end
        launcher.dragging = true
        launcher:StartMoving()
    end)
    button:SetScript("OnDragStop", function()
        if not launcher.dragging then return end
        launcher.dragging = false
        launcher:StopMovingOrSizing()
        ParchmentReader:SaveFloatingLauncherPosition()
        launcher.suppressClick = true
        C_Timer.After(0, function()
            launcher.suppressClick = false
        end)
    end)

    launcher.menu = CreateFloatingLauncherMenu(launcher)
    button:SetScript("OnClick", function(_, mouseButton)
        if launcher.suppressClick then return end
        if mouseButton == "LeftButton" then
            launcher.menu:Hide()
            ParchmentReader:ShowReader()
        elseif mouseButton == "RightButton" then
            if launcher.menu:IsShown() then
                launcher.menu:Hide()
            else
                RefreshFloatingLauncherMenu(launcher.menu)
                launcher.menu:ClearAllPoints()
                launcher.menu:SetPoint("TOPLEFT", launcher, "BOTTOMRIGHT", 4, -4)
                launcher.menu:Show()
            end
        end
    end)

    launcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
    launcher:RegisterEvent("UI_SCALE_CHANGED")
    launcher:SetScript("OnEvent", function()
        ParchmentReader:ApplyFloatingLauncherPosition()
    end)
    launcher:SetScript("OnShow", function()
        ParchmentReader:ApplyFloatingLauncherPosition()
    end)
    launcher:SetScript("OnHide", function()
        launcher.menu:Hide()
    end)

    self.floatingLauncher = launcher
    self:ApplyFloatingLauncherPosition()
    launcher:Hide()
    return launcher
end

function ParchmentReader:ShowFloatingLauncher()
    local launcher = self:CreateFloatingLauncher()
    self:ApplyFloatingLauncherPosition()
    launcher:Show()
end

function ParchmentReader:HideFloatingLauncher()
    if self.floatingLauncher then
        self.floatingLauncher:Hide()
    end
end

function ParchmentReader:RefreshReaderPinState()
    local button = ParchmentReaderFrame and ParchmentReaderFrame.pinButton
    if not button then return end

    local pinned = self:IsReaderPinned()
    button.tooltipText = pinned
        and L["Unpin Reader"]
        or L["Pin Reader"]
    PRUI.SetButtonSelected(button, pinned)
    RefreshPinButtonColor(button)
    if ParchmentReaderFrame.resizeHandle then
        ParchmentReaderFrame.resizeHandle:SetShown(not pinned)
    end
end

function ParchmentReader:CloseBookFind(restorePosition)
    local frame = ParchmentReaderFrame
    local bar = frame and frame.bookFindBar
    if not bar then return end
    bar:HideEmptyHint()
    bar.findOpen = false
    bar.bookKey, bar.bookContent, bar.content = nil, nil, nil
    bar:Hide()
    bar.input:ClearFocus()
    if InCombatLockdown() then frame.bookFindButton:Disable() end
    if self.readerSearchNavigation and self.readerSearchNavigation.source == "book" then
        self:EndContentSearchNavigation(restorePosition ~= false)
    elseif self.RefreshContentSearchNavigationControls then
        self:RefreshContentSearchNavigationControls()
    end
end

function ParchmentReader:RefreshBookFindControls()
    local frame = ParchmentReaderFrame
    if not frame or not frame.bookFindButton then return end
    local book = self.currentBook and self.books[self.currentBook]
    local bar = frame.bookFindBar
    if not bar then return end
    if bar.findOpen and (not book or bar.bookKey ~= self.currentBook
        or bar.bookContent ~= book.content)
    then
        self:CloseBookFind(false)
    end
    local combat = InCombatLockdown()
    if book and (not combat or bar.findOpen) then
        frame.bookFindButton:Enable()
    else
        frame.bookFindButton:Disable()
    end
    if combat then
        bar:HideEmptyHint()
        bar.input:ClearFocus()
        bar.input:Disable()
    else
        bar.input:Enable()
    end
    if self.RefreshContentSearchNavigationControls then
        self:RefreshContentSearchNavigationControls()
    end
end

function ParchmentReader:SubmitBookFind()
    local frame = ParchmentReaderFrame
    local bar = frame and frame.bookFindBar
    if not bar or not bar.findOpen then return false end
    self:RefreshBookFindControls()
    if not bar.findOpen then return false end
    local phrase = self:GetSearchPhrase(bar.input:GetText())
    bar.input:ClearFocus()
    bar:HideEmptyHint()
    if phrase == "" then
        bar.feedbackText, bar.noMatches = nil, false
        bar:SetMatchCount(nil, nil)
        bar:ShowEmptyHint()
        return false
    end
    local navigation = self.readerSearchNavigation
    if navigation and navigation.source == "book" and navigation.phrase == phrase then
        return self:NextContentSearchMatch()
    end
    bar.feedbackText, bar.noMatches = nil, false
    if not self:StartContentSearchNavigation(bar.bookKey, phrase, "book") then
        bar.feedbackText, bar.noMatches = L["No matches in this book."], true
        bar:SetMatchCount(nil, nil)
        return false
    end
    return true
end

function ParchmentReader:ShowBookFind()
    local frame = ParchmentReaderFrame
    local bar = frame and frame.bookFindBar
    local book = self.currentBook and self.books[self.currentBook]
    if not bar or not frame:IsShown() or not book or not self.readerLayoutMetrics then
        return false
    end
    if bar.findOpen then
        self:CloseBookFind(true)
        return true
    end
    if InCombatLockdown() then return false end

    self:EndContentsNavigation(true)
    HideReaderMenus(frame)
    self:SetReaderKeyboardFocus(false)
    if frame.searchBox then frame.searchBox:ClearFocus() end
    bar.bookKey, bar.bookContent = self.currentBook, book.content
    bar.content = self.readerLayoutMetrics.content
    bar.input:SetText("")
    bar.feedbackText, bar.noMatches = nil, false
    bar.findOpen = true
    self:RefreshBookFindControls()
    bar.input:SetFocus()
    return true
end

local function CreateBookFindControls(frame, topbar)
    local button = PRUI.IconButton(topbar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\Search", L["Find in this book"], {
            width = 24, height = 24, iconSize = 14,
        })
    button.pruiSelectedTextColor = Theme:Get("accent", "gold")
    button:SetScript("OnClick", function() ParchmentReader:ShowBookFind() end)
    frame.bookFindButton = button
    return button
end

local function CenterButtonSymbol(button)
    button.label:ClearAllPoints()
    button.label:SetPoint("CENTER", button.pruiContent, "CENTER", 0, 0)
    button.label:SetJustifyH("CENTER")
end


local function BookFindWidth(footerWidth)
    return Clamp(footerWidth - 40, 180, 380)
end

local function CreateBookFindBar(frame, footer)
    local bar = CreateFrame("Frame", "ParchmentReaderBookFindBar", footer)
    bar:SetPoint("CENTER", footer, "CENTER", 0, 0)
    bar:SetHeight(26)
    bar:SetWidth(BookFindWidth(footer:GetWidth()))
    frame.bookFindBar = bar
    local close = PRUI.IconButton(bar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\SearchClose", L["Return to saved reading position"], {
        width = 24, height = 24, iconSize = 16,
    })
    close:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    close:SetScript("OnClick", function() ParchmentReader:CloseBookFind(true) end)
    local separator = bar:CreateTexture(nil, "ARTWORK")
    separator:SetSize(1, 16)
    separator:SetPoint("RIGHT", close, "LEFT", -5, 0)
    Theme:BindColor(separator, "SetColorTexture", Theme:Get("border", "subtle"))
    local nextMatch = PRUI.IconButton(bar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\SearchNext", nil, {
        width = 22, height = 22, iconSize = 16,
    })
    nextMatch:SetPoint("RIGHT", close, "LEFT", -12, 0)
    nextMatch:SetScript("OnClick", function()
        bar.input:ClearFocus()
        ParchmentReader:NextContentSearchMatch()
    end)
    local count = CreateFrame("Frame", nil, bar)
    count:SetSize(42, 22)
    count:SetPoint("RIGHT", nextMatch, "LEFT", -2, 0)
    count:EnableMouse(true)
    local text = count:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER", count, "CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
    text:SetMaxLines(1)
    SetFontStringColor(text, Theme:Get("accent", "gold"))
    PRUI.AttachTooltip(count, function()
        if bar.feedbackText then return bar.feedbackText end
        if bar.fullMatchText ~= text:GetText() then return bar.fullMatchText end
    end)
    function bar:RefreshMatchCount()
        local full = self.matchIndex and string.format("%d / %d", self.matchIndex, self.matchCount)
            or (self.noMatches and "0" or "")
        self.fullMatchText = full

        if GameTooltip:IsOwned(count) then GameTooltip:Hide() end

        local budget = math.max(42, self:GetWidth() - 90 - 80)


        local display = full
        text:SetText(self.matchCount and string.format("%d / %d", self.matchCount, self.matchCount)
            or full)
        if self.matchIndex and text:GetStringWidth() + 4 > budget then
            display = string.format("%d/%d", self.matchIndex, self.matchCount)
            text:SetText(string.format("%d/%d", self.matchCount, self.matchCount))
            if text:GetStringWidth() + 4 > budget then
                display = tostring(self.matchIndex)
                text:SetText(tostring(self.matchCount))
            end
        end
        count:SetWidth(math.max(42, math.min(budget, text:GetStringWidth() + 4)))
        text:SetText(display)
    end
    function bar:SetMatchCount(index, total)
        self.matchIndex, self.matchCount = index, total
        self:RefreshMatchCount()
    end
    local previousMatch = PRUI.IconButton(bar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\SearchPrevious", nil, {
        width = 22, height = 22, iconSize = 16,
    })
    previousMatch:SetPoint("RIGHT", count, "LEFT", -2, 0)
    previousMatch:SetScript("OnClick", function()
        bar.input:ClearFocus()
        ParchmentReader:PreviousContentSearchMatch()
    end)
    local input, container = PRUI.EditBox(bar, {
        autoFocus = false, fontObject = "GameFontNormalSmall",
        insetLeft = 1, insetRight = 5, insetTop = 3, insetBottom = 3,
    })
    container:SetPoint("LEFT", bar, "LEFT", 0, 0)
    container:SetPoint("RIGHT", previousMatch, "LEFT", -6, 0)
    container:SetHeight(24)
    function bar:HideEmptyHint()
        self.emptyHintGeneration = (self.emptyHintGeneration or 0) + 1
        if self.emptyHint then self.emptyHint:Hide() end
    end
    function bar:LayoutEmptyHint()
        local hint = self.emptyHint
        if not hint then return end
        local width = math.min(280, self:GetWidth())
        hint:SetWidth(width)
        hint.label:SetWidth(width - 20)
        hint.label:SetHeight(0)
        hint:SetHeight(math.max(16, hint.label:GetStringHeight() or 32) + 16)
    end
    function bar:ShowEmptyHint()
        if InCombatLockdown() then return end
        local hint = self.emptyHint
        if not hint then
            hint = PRUI.Panel(self, {color = Theme:Get("bg", "popover"),
                borderColor = Theme:Get("border", "elevated")})
            hint:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 0, 6)
            hint:SetFrameLevel(frame:GetFrameLevel() + 20)
            hint:EnableMouse(false)
            local label = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            label:SetPoint("TOPLEFT", hint, "TOPLEFT", 10, -8)
            label:SetJustifyH("LEFT")
            label:SetWordWrap(true)
            label:SetText(L["Enter a phrase to find in this book."])
            SetFontStringColor(label, Theme:Get("text", "primary"))
            hint.label = label
            self.emptyHint = hint
        end

        local submit = self.submitButton
        submit.pruiTooltipGeneration = (submit.pruiTooltipGeneration or 0) + 1
        if GameTooltip:IsOwned(submit) then GameTooltip:Hide() end
        self:LayoutEmptyHint()
        hint:Show()
        local generation = self.emptyHintGeneration
        C_Timer.After(4, function()
            if self.emptyHintGeneration == generation then self:HideEmptyHint() end
        end)
    end
    bar:HookScript("OnSizeChanged", function() bar:LayoutEmptyHint() end)


    local submit = CreateFrame("Button", nil, container)
    submit:SetSize(22, 22)
    submit:SetPoint("LEFT", container, "LEFT", 1, 0)
    local magnifier = submit:CreateTexture(nil, "ARTWORK")
    magnifier:SetSize(14, 14)
    magnifier:SetPoint("CENTER")
    magnifier:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\Search")
    submit.icon = magnifier
    local function RefreshSubmitIcon(hovered)
        Theme:BindIconColor(magnifier, Theme:Get("text", hovered and "primary" or "secondary"))
    end
    RefreshSubmitIcon(false)
    submit:SetScript("OnEnter", function() RefreshSubmitIcon(true) end)
    submit:SetScript("OnLeave", function() RefreshSubmitIcon(false) end)
    submit:HookScript("OnHide", function() RefreshSubmitIcon(false) end)
    submit:SetScript("OnClick", function() ParchmentReader:SubmitBookFind() end)
    PRUI.AttachTooltip(submit, function()
        if not bar.emptyHint or not bar.emptyHint:IsShown() then return L["Find in this book"] end
    end)
    input:ClearAllPoints()
    input:SetPoint("TOPLEFT", submit, "TOPRIGHT", 0, 0)
    input:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -1, 1)
    input:SetMaxLetters(80)
    local placeholder = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeholder:SetPoint("LEFT", input, "LEFT", 1, 0)
    placeholder:SetPoint("RIGHT", input, "RIGHT", -5, 0)
    placeholder:SetJustifyH("LEFT")
    placeholder:SetWordWrap(false)
    placeholder:SetMaxLines(1)
    placeholder:SetText(L["In this book…"])
    SetFontStringColor(placeholder, Theme:Get("text", "muted"))
    input:SetScript("OnEnterPressed", function() ParchmentReader:SubmitBookFind() end)
    input:SetScript("OnEscapePressed", function() ParchmentReader:CloseBookFind(true) end)
    input:HookScript("OnTextChanged", function()
        placeholder:SetShown(input:GetText() == "")
        bar:HideEmptyHint()
        bar.feedbackText, bar.noMatches = nil, false
        if bar.findOpen and ParchmentReader.readerSearchNavigation
            and ParchmentReader.readerSearchNavigation.source == "book"
        then

            ParchmentReader:EndContentSearchNavigation(true)
        elseif bar.findOpen then
            ParchmentReader:RefreshContentSearchNavigationControls()
        end
    end)
    bar.input, bar.inputContainer, bar.placeholder = input, container, placeholder
    bar.matchText, bar.count = text, count
    bar.separator = separator
    bar.submitButton, bar.closeButton = submit, close
    bar.previousMatchButton, bar.nextMatchButton = previousMatch, nextMatch
    PRUI.BindEditorFocusRelease(bar, {input})
    bar:HookScript("OnHide", function()
        bar:HideEmptyHint()
        if bar.findOpen then ParchmentReader:CloseBookFind(true) end
    end)
    bar:Hide()
    ParchmentReader:RegisterEscapeClose("ParchmentReaderBookFindBar")
    return bar
end

local function ContentsTitle(section)
    return ((section and section.title or ""):gsub("|", "||"))
end

local function RefreshContentsPopover(popover)
    local reader = ParchmentReader
    local frame = popover.readerFrame
    local sections = reader:GetBookContents(reader.currentBook)
    if #sections == 0 then popover:Hide() return end

    local book = reader.books[reader.currentBook]
    if popover.bookKey and (popover.bookKey ~= reader.currentBook
        or popover.bookContent ~= book.content) then
        popover:Hide()
        return
    end
    if popover.bookKey ~= reader.currentBook or popover.bookContent ~= book.content then
        popover.bookKey, popover.bookContent = reader.currentBook, book.content
        popover.offset, popover.revealCurrent = 0, true
    end
    local availableHeight = frame:GetHeight() - Theme.metrics.topbarHeight
        - Theme.metrics.footerHeight - 12
    local withoutFooter = Clamp(math.floor((availableHeight - CONTENTS_HEADER_HEIGHT - 6)
        / CONTENTS_ROW_HEIGHT), 1, CONTENTS_ROW_POOL_SIZE)
    local overflow = #sections > withoutFooter
    local visibleRows = overflow and Clamp(math.floor((availableHeight
        - CONTENTS_HEADER_HEIGHT - CONTENTS_FOOTER_HEIGHT) / CONTENTS_ROW_HEIGHT),
        1, CONTENTS_ROW_POOL_SIZE) or #sections
    local previousRowCount = popover.visibleRowCount
    popover.visibleRowCount = visibleRows
    popover:SetSize(math.min(340, frame:GetWidth() - 12),
        CONTENTS_HEADER_HEIGHT + visibleRows * CONTENTS_ROW_HEIGHT
            + (overflow and CONTENTS_FOOTER_HEIGHT or 6))
    popover:ClearAllPoints()
    popover:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -Theme.metrics.topbarHeight - 6)
    local maximumOffset = math.max(0, #sections - visibleRows)
    local activeIndex = reader:GetContentsNavigationState()
    if not activeIndex then
        local readingOffset = reader.currentReadingOffset or 0
        for index, section in ipairs(sections) do
            if section.offset <= readingOffset then activeIndex = index else break end
        end
    end
    if activeIndex and (popover.revealCurrent or previousRowCount ~= visibleRows) then
        if activeIndex <= popover.offset then
            popover.offset = activeIndex - 1
        elseif activeIndex > popover.offset + visibleRows then
            popover.offset = activeIndex - visibleRows
        end
    end
    popover.offset = Clamp(popover.offset or 0, 0, maximumOffset)
    popover.revealCurrent = nil
    for poolIndex, row in ipairs(popover.rows) do

        row.pruiTooltipGeneration = (row.pruiTooltipGeneration or 0) + 1
        if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
        local sectionIndex = popover.offset + poolIndex
        local section = poolIndex <= visibleRows and sections[sectionIndex] or nil
        row.sectionIndex, row.section = section and sectionIndex or nil, section
        row:SetText(ContentsTitle(section))
        PRUI.SetButtonSelected(row, section ~= nil and sectionIndex == activeIndex)
        row:SetShown(section ~= nil)
    end
    popover.rangeText:SetFormattedText(L["%d-%d of %d"], popover.offset + 1,
        math.min(#sections, popover.offset + visibleRows), #sections)
    popover.rangeText:SetShown(overflow)
    popover.scrollUpButton:SetShown(overflow)
    popover.scrollDownButton:SetShown(overflow)
    if popover.offset > 0 then popover.scrollUpButton:Enable()
    else popover.scrollUpButton:Disable() end
    if popover.offset < maximumOffset then popover.scrollDownButton:Enable()
    else popover.scrollDownButton:Disable() end
end

local function CreateContentsPopover(frame, owner)
    local popover = PRUI.Panel(frame, {
        name = "ParchmentReaderContentsPopover", color = Theme:Get("bg", "popover"),
        borderColor = Theme:Get("border", "elevated"), shadow = false,
    })
    popover:SetFrameLevel(frame:GetFrameLevel() + 30)
    popover:SetClampedToScreen(true)
    popover:EnableMouse(true)
    popover:EnableMouseWheel(true)
    popover.owner, popover.readerFrame = owner, frame
    popover.offset, popover.rows = 0, {}

    local title = popover:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", popover, "TOPLEFT", 12, -10)
    title:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -38, -10)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(L["Contents"])
    SetFontStringColor(title, Theme:Get("text", "primary"))
    local close = PRUI.IconButton(popover,
        "Interface\\AddOns\\ParchmentReader\\Assets\\SearchClose", L["Close"],
        {width = 22, height = 22, iconSize = 14})
    close:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() popover:Hide() end)
    popover.closeButton = close

    for index = 1, CONTENTS_ROW_POOL_SIZE do
        local row = PRUI.Button(popover, "", {
            height = CONTENTS_ROW_HEIGHT, justifyH = "LEFT", skinRole = "row",
            fontObject = "GameFontNormal",
        })
        row:SetPoint("TOPLEFT", popover, "TOPLEFT", 6,
            -CONTENTS_HEADER_HEIGHT - (index - 1) * CONTENTS_ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", popover, "TOPRIGHT", -6,
            -CONTENTS_HEADER_HEIGHT - (index - 1) * CONTENTS_ROW_HEIGHT)
        row:SetScript("OnClick", function(self)
            if self.sectionIndex and ParchmentReader:StartContentsNavigation(
                popover.bookKey, self.sectionIndex) then popover:Hide() end
        end)
        PRUI.AttachTooltip(row, function(self)
            if self.section and self.label:IsTruncated() then return ContentsTitle(self.section) end
        end, {wrapText = true})
        popover.rows[index] = row
    end
    local down = PRUI.IconButton(popover, nil, L["Later sections"],
        {width = 22, height = 22, iconText = ">", fontObject = "GameFontNormalSmall"})
    CenterButtonSymbol(down)
    down:SetPoint("BOTTOMRIGHT", popover, "BOTTOMRIGHT", -6, 4)
    down:SetScript("OnClick", function()
        popover.offset = popover.offset + 1
        RefreshContentsPopover(popover)
    end)
    local up = PRUI.IconButton(popover, nil, L["Earlier sections"],
        {width = 22, height = 22, iconText = "<", fontObject = "GameFontNormalSmall"})
    CenterButtonSymbol(up)
    up:SetPoint("RIGHT", down, "LEFT", -3, 0)
    up:SetScript("OnClick", function()
        popover.offset = popover.offset - 1
        RefreshContentsPopover(popover)
    end)
    local range = popover:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    range:SetPoint("BOTTOMLEFT", popover, "BOTTOMLEFT", 12, 8)
    range:SetPoint("BOTTOMRIGHT", up, "BOTTOMLEFT", -7, 4)
    range:SetJustifyH("LEFT")
    SetFontStringColor(range, Theme:Get("text", "muted"))
    popover.scrollUpButton, popover.scrollDownButton, popover.rangeText = up, down, range
    popover:SetScript("OnMouseWheel", function(_, delta)
        popover.offset = popover.offset - delta
        RefreshContentsPopover(popover)
    end)
    ConfigureOutsideDismiss(popover)
    popover:HookScript("OnShow", function()
        popover.revealCurrent = true
        RefreshContentsPopover(popover)
    end)
    popover:HookScript("OnHide", function()
        popover.bookKey, popover.bookContent = nil, nil
        for _, row in ipairs(popover.rows) do
            row.pruiTooltipGeneration = (row.pruiTooltipGeneration or 0) + 1
            if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
            row.sectionIndex, row.section = nil, nil
            row:SetText("")
        end
    end)
    popover:Hide()
    ParchmentReader:RegisterEscapeClose("ParchmentReaderContentsPopover")
    return popover
end

function ParchmentReader:ShowBookContents()
    local frame = ParchmentReaderFrame
    if not frame or not frame:IsShown() or #self:GetBookContents(self.currentBook) == 0 then
        return false
    end
    if frame.contentsPopover:IsShown() then frame.contentsPopover:Hide() return true end
    self:CloseBookFind(true)
    self:EndContentSearchNavigation(true)
    HideReaderMenus(frame)
    self:SetReaderKeyboardFocus(false)
    if frame.searchBox then frame.searchBox:ClearFocus() end
    frame.contentsPopover:Show()
    return true
end

local function CreateContentsControls(frame, topbar)
    local button = PRUI.IconButton(topbar, nil, L["Contents"], {width = 24, height = 24})
    button.label:Hide()

    local glyph = CreateFrame("Frame", nil, button.pruiContent)
    glyph:SetSize(14, 14)
    glyph:SetPoint("CENTER")
    glyph.lines = {}
    for index = 1, 3 do
        local line = glyph:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 1)
        line:SetSize(12, 2)
        line:SetPoint("TOPLEFT", glyph, "TOPLEFT", 1, -2 - (index - 1) * 4)
        glyph.lines[index] = line
    end
    function glyph:SetVertexColor(...)
        for _, line in ipairs(self.lines) do line:SetVertexColor(...) end
    end
    button.icon = glyph
    button.pruiSelectedTextColor = Theme:Get("accent", "gold")
    PRUI.RefreshButton(button)
    button:SetScript("OnClick", function() ParchmentReader:ShowBookContents() end)
    frame.contentsButton = button
    frame.contentsPopover = CreateContentsPopover(frame, button)
    return button
end

local function CreateContentsBar(frame, footer)
    local bar = CreateFrame("Frame", "ParchmentReaderContentsBar", footer)
    bar:SetPoint("CENTER", footer, "CENTER", 0, 0)
    bar:SetSize(BookFindWidth(footer:GetWidth()), 24)
    local keep = PRUI.Button(bar, L["Stay here"], {height = 22})
    keep:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    keep:SetScript("OnClick", function() ParchmentReader:KeepContentsPosition() end)
    PRUI.AttachTooltip(keep, L["Keep reading from this position"])
    local back = PRUI.Button(bar, L["Return"], {height = 22})
    back:SetPoint("RIGHT", keep, "LEFT", -4, 0)
    back:SetScript("OnClick", function() ParchmentReader:EndContentsNavigation(true) end)
    PRUI.AttachTooltip(back, L["Return to original passage"])
    local labelArea = CreateFrame("Frame", nil, bar)
    labelArea:SetPoint("LEFT", bar, "LEFT", 0, 0)
    labelArea:SetPoint("RIGHT", back, "LEFT", -6, 0)
    labelArea:SetHeight(22)
    labelArea:EnableMouse(true)
    local label = labelArea:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetAllPoints()
    label:SetWordWrap(false)
    label:SetMaxLines(1)
    label:SetJustifyH("LEFT")
    SetFontStringColor(label, Theme:Get("accent", "gold"))
    PRUI.AttachTooltip(labelArea, function()
        if label:IsTruncated() then return label:GetText() end
    end, {wrapText = true})
    bar.label, bar.labelArea, bar.returnButton, bar.keepButton = label, labelArea, back, keep
    function bar:Refresh(index)
        local sections = ParchmentReader:GetBookContents(ParchmentReader.currentBook)
        local section = index and sections[index]
        self.label:SetText(ContentsTitle(section))

        self.returnButton:SetWidth(math.min(self:GetWidth() * 0.38,
            math.max(48, self.returnButton.label:GetStringWidth() + 18)))
        self.keepButton:SetWidth(math.min(self:GetWidth() * 0.42,
            math.max(62, self.keepButton.label:GetStringWidth() + 18)))
        self:SetShown(section ~= nil)
    end
    bar:HookScript("OnHide", function()
        if ParchmentReader:GetContentsNavigationState() then
            ParchmentReader:EndContentsNavigation(true)
        end
    end)
    bar:Hide()
    ParchmentReader:RegisterEscapeClose("ParchmentReaderContentsBar")
    frame.contentsBar = bar
    return bar
end

function ParchmentReader:RefreshContentsControls()
    local frame = ParchmentReaderFrame
    if not frame or not frame.contentsButton then return end
    local sections = self:GetBookContents(self.currentBook)
    local hasSections = #sections > 0
    local visibilityChanged = frame.contentsButton:IsShown() ~= hasSections
    frame.contentsButton:SetShown(hasSections)
    PRUI.SetButtonSelected(frame.contentsButton, self:GetContentsNavigationState() ~= nil)
    if frame.contentsPopover:IsShown() then RefreshContentsPopover(frame.contentsPopover) end
    if not hasSections then frame.contentsPopover:Hide() end
    if visibilityChanged and frame.RefreshTitleAreaLayout then frame:RefreshTitleAreaLayout() end
    if self.RefreshContentSearchNavigationControls then self:RefreshContentSearchNavigationControls() end
end

function ParchmentReader:CreateReaderFrame()
    local metrics = Theme.metrics
    local minWidth, minHeight = self:GetReaderMinimumSize()
    local modeWidth, modeHeight = self:GetSavedReaderSize(
        ParchmentReaderDB.sidebarCollapsed == true)
    local width = Clamp(
        modeWidth
            or tonumber(ParchmentReaderDB.windowWidth)
            or metrics.defaultWidth,
        minWidth,
        metrics.maxWidth)
    local height = Clamp(
        modeHeight
            or tonumber(ParchmentReaderDB.windowHeight)
            or metrics.defaultHeight,
        minHeight,
        metrics.maxHeight)
    ParchmentReaderDB.windowWidth = width
    ParchmentReaderDB.windowHeight = height

    local frame = PRUI.Panel(UIParent, {
        name = "ParchmentReaderFrame",
        color = Theme:Get("bg", "base"),
        shadow = true,
    })
    frame:SetSize(width, height)
    PRUI.ApplyClassicFrame(frame)
    frame:SetClampedToScreen(true)
    self:ApplyReaderPosition()
    PRUI.SetAddonFrameLayer(frame, PRUI.ADDON_FRAME_LEVELS.READER)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(
            minWidth,
            minHeight,
            metrics.maxWidth,
            metrics.maxHeight)
    elseif frame.SetMinResize and frame.SetMaxResize then
        frame:SetMinResize(minWidth, minHeight)
        frame:SetMaxResize(metrics.maxWidth, metrics.maxHeight)
    end
    self:RegisterEscapeClose("ParchmentReaderFrame")
    ConfigureFrameKeyboard(frame)

    local topbar = PRUI.Panel(frame, {color = Theme:Get("bg", "sidebar")})
    topbar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    topbar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    topbar:SetHeight(metrics.topbarHeight)
    frame.topbar = topbar
    PRUI.MakeMovable(frame, topbar, function()
        return not ParchmentReader:IsReaderPinned()
    end)
    topbar:HookScript("OnDragStop", function()
        ParchmentReader:SaveReaderPosition()
    end)

    local brandSlot = PRUI.IconButton(topbar,
        "Interface\\Icons\\INV_Misc_Book_09", nil,
        {width = 24, height = 24, iconSize = 14, iconRole = "artwork",
            texCoord = {0.08, 0.92, 0.08, 0.92}})
    brandSlot:SetPoint("LEFT", topbar, "LEFT", 4, 0)



    brandSlot.pruiBackground:Hide()
    Theme.classicSurfaces[brandSlot] = nil
    PRUI.RefreshClassicSurface(brandSlot)
    PRUI.RefreshButtonBevel(brandSlot)
    for _, border in pairs(brandSlot.pruiBorder) do border:Hide() end
    brandSlot:SetScript("OnClick", function()
        ParchmentReader:ToggleHallowsEnd()
    end)
    PRUI.AttachTooltip(brandSlot, function()
        if not ParchmentReader:CanUseHolidayAppearance() then return end
        return L["Hallow's End"] .. "\n" .. L[Theme.paletteName == "HallowsEnd"
            and "Return to previous theme" or "Enable holiday appearance"]
    end, {wrapText = true})
    frame.brandIcon = brandSlot.icon
    frame.hallowsEndButton = brandSlot
    ParchmentReader:RefreshSeasonalDecoration(frame)

    local addonLabel = topbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    addonLabel:SetPoint("LEFT", brandSlot, "RIGHT", 3, 0)
    addonLabel:SetText(L["Parchment Reader"])
    addonLabel.pruiWindowTitle = true
    SetFontStringColor(addonLabel, Theme:Get("text", "secondary"))

    local pinButton = PRUI.IconButton(
        topbar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\Pin",
        nil,
        {
            width = 24,
            height = 24,
            iconSize = 16,
            skinRole = "action",
        })
    pinButton:SetPoint("LEFT", addonLabel, "RIGHT", 7, 0)
    pinButton:SetScript("OnClick", function()
        ParchmentReader:ToggleReaderPinned()
    end)
    PRUI.AttachTooltip(pinButton, function(button)
        return button.tooltipText
    end)
    frame.pinButton = pinButton

    local closeButton = PRUI.IconButton(topbar, nil, L["Close"], {
        width = 24,
        height = 24,
        iconText = "×",
        fontObject = "GameFontNormal",
        skinRole = "action",
    })
    closeButton:SetPoint("RIGHT", topbar, "RIGHT", -4, 0)
    closeButton:SetScript("OnClick", function()
        ParchmentReader:CloseReader()
    end)

    local minimizeButton = PRUI.IconButton(topbar, nil, L["Minimize"], {
        width = 24,
        height = 24,
        iconText = "",
    })
    local minimizeLine = minimizeButton.pruiContent:CreateTexture(nil, "ARTWORK")
    minimizeLine:SetSize(8, 1)
    minimizeLine:SetPoint("CENTER")
    minimizeLine:SetColorTexture(1, 1, 1, 1)
    minimizeButton.icon = minimizeLine
    PRUI.RefreshButton(minimizeButton)
    minimizeButton:SetPoint("RIGHT", closeButton, "LEFT", -3, 0)
    minimizeButton:SetScript("OnClick", function()
        ParchmentReader:MinimizeReader()
    end)
    frame.minimizeButton = minimizeButton

    local settingsButton = PRUI.IconButton(
        topbar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\SettingsCog",
        L["Settings"],
        {
            width = 24,
            height = 24,
            iconSize = 16,
        })
    settingsButton:SetPoint("RIGHT", minimizeButton, "LEFT", -3, 0)
    settingsButton:SetScript("OnClick", function()
        ParchmentReader:ToggleSettings()
    end)
    frame.settingsButton = settingsButton

    local themeButton = PRUI.IconButton(topbar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\ThemeSun", nil,
        {width = 24, height = 24, iconSize = 16})
    themeButton:SetPoint("RIGHT", settingsButton, "LEFT", -3, 0)
    themeButton:SetScript("OnClick", function()
        ParchmentReader:ToggleTheme()
    end)
    PRUI.AttachTooltip(themeButton, function()
        return L[Theme.paletteName == "HallowsEnd" and "Return to previous theme" or "Toggle theme"]
    end)
    frame.themeButton = themeButton

    ParchmentReader:InitializeHolidayDiscovery(frame)
    ParchmentReader:InitializeForeverDiscovery(frame)
    ParchmentReader:RefreshThemeButton(frame)

    local helpButton = PRUI.IconButton(topbar, nil, L["Keyboard Help"], {
        width = 24,
        height = 24,
        iconText = "?",
        fontObject = "GameFontNormalSmall",
    })
    helpButton:SetPoint("RIGHT", themeButton, "LEFT", -3, 0)
    helpButton:SetScript("OnClick", function()
        if frame.searchBox then
            frame.searchBox:ClearFocus()
        end
        ParchmentReader:ToggleKeyboardHelp()
    end)
    frame.helpButton = helpButton

    local bookFindButton = CreateBookFindControls(frame, topbar)
    local contentsButton = CreateContentsControls(frame, topbar)

    local titleArea = CreateFrame("Button", nil, topbar)
    titleArea:SetHeight(metrics.topbarHeight - 4)
    titleArea:RegisterForDrag("LeftButton")
    titleArea:SetScript("OnDragStart", function()
        if ParchmentReader:IsReaderPinned() then return end
        frame:StartMoving()
    end)
    titleArea:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        ParchmentReader:SaveReaderPosition()
    end)
    frame.titleArea = titleArea

    frame.title = titleArea:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetAllPoints()
    frame.title.pruiWindowTitle = true
    frame.title:SetJustifyH("CENTER")
    frame.title:SetWordWrap(false)
    frame.title:SetMaxLines(1)
    local currentBook = self.currentBook and self.books[self.currentBook]
    frame.title:SetText(currentBook and currentBook.title or "")
    SetFontStringColor(frame.title, Theme:Get("text", "primary"))
    PRUI.AttachTooltip(titleArea, function()
        local book = ParchmentReader.currentBook
            and ParchmentReader.books[ParchmentReader.currentBook]
        return book and book.title
    end)

    local sidebar = PRUI.Panel(frame, {color = Theme:Get("bg", "sidebar")})
    sidebar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(metrics.topbarHeight + 1))
    sidebar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(metrics.sidebarWidth)
    frame.sidebar = sidebar

    local footer = PRUI.Panel(frame, {color = Theme:Get("bg", "base")})
    footer:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    footer:SetHeight(metrics.footerHeight)
    frame.footer = footer

    local contentSurface = PRUI.Panel(frame, {color = Theme:Get("bg", "surface")})
    contentSurface:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 0, 0)
    contentSurface:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 0)
    PRUI.ApplyPaperSurface(contentSurface, true)
    frame.contentSurface = contentSurface
    frame.parchment = contentSurface
    frame.readerTransparencySurfaces = {
        frame,
        topbar,
        sidebar,
        footer,
        contentSurface,
    }

    local collectionSelector = PRUI.Button(sidebar, L["Collections"], {
        height = 24,
        justifyH = "LEFT",
        skinRole = "control",
    })
    collectionSelector:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 82, -32)
    collectionSelector:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -4, -32)
    collectionSelector.label:ClearAllPoints()
    collectionSelector.label:SetPoint("LEFT", collectionSelector.pruiContent, "LEFT", 8, 0)
    collectionSelector.label:SetPoint("RIGHT", collectionSelector.pruiContent, "RIGHT", -20, 0)
    collectionSelector.label:SetJustifyH("LEFT")

    local chevron = CreateFrame("Frame", nil, collectionSelector.pruiContent)
    chevron:SetSize(8, 6)
    chevron:SetPoint("RIGHT", collectionSelector.pruiContent, "RIGHT", -7, 0)
    chevron.left = chevron:CreateTexture(nil, "ARTWORK")
    chevron.left:SetTexture("Interface\\Buttons\\WHITE8X8")
    chevron.left:SetSize(5, 1)
    chevron.left:SetPoint("CENTER", chevron, "CENTER", -1.75, 0)
    chevron.right = chevron:CreateTexture(nil, "ARTWORK")
    chevron.right:SetTexture("Interface\\Buttons\\WHITE8X8")
    chevron.right:SetSize(5, 1)
    chevron.right:SetPoint("CENTER", chevron, "CENTER", 1.75, 0)
    local chevronColor = Theme:Get("text", "muted")
    SetTextureColor(chevron.left, chevronColor)
    SetTextureColor(chevron.right, chevronColor)
    SetCollectionChevronExpanded(chevron, false)
    collectionSelector.chevron = chevron
    collectionSelector.pruiSelectedStateColor = Theme:Get("state", "clear")
    collectionSelector:SetScript("OnClick", function(button)
        ParchmentReader:ToggleCollectionPopover(button)
    end)
    PRUI.AttachTooltip(collectionSelector, GetCollectionLabelTooltip)
    frame.collectionSelector = collectionSelector

    local searchBox, searchContainer = PRUI.EditBox(sidebar, {
        autoFocus = false,
        insetLeft = 8,
        insetRight = 4,
        insetTop = 4,
        insetBottom = 4,
        fontObject = "GameFontNormalSmall",
    })
    searchContainer:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 4, -4)
    searchContainer:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -28, -4)
    searchContainer:SetHeight(24)
    searchBox:ClearAllPoints()
    searchBox:SetPoint("TOPLEFT", searchContainer, "TOPLEFT", 1, -1)
    searchBox:SetMaxLetters(80)

    local searchHint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    searchHint:SetPoint("LEFT", searchBox, "LEFT", 8, 0)
    searchHint:SetPoint("RIGHT", searchBox, "RIGHT", -4, 0)
    searchHint:SetJustifyH("LEFT")
    searchHint:SetWordWrap(false)
    searchHint:SetText(L["Search books…"])
    SetFontStringColor(searchHint, Theme:Get("text", "muted"))

    local clearSearchButton = PRUI.IconButton(
        searchContainer, nil, L["Clear Search"], {
        width = 24,
        height = 20,
        iconText = "×",
        fontObject = "GameFontNormal",
    })
    clearSearchButton.label:ClearAllPoints()
    clearSearchButton.label:SetPoint("CENTER")
    clearSearchButton:SetPoint("RIGHT", searchContainer, "RIGHT", -2, 0)
    clearSearchButton:SetScript("OnClick", function()
        searchBox:SetText("")
        searchBox:SetFocus()
    end)
    clearSearchButton:Hide()

    local searchContentButton = PRUI.IconButton(
        searchContainer, "Interface\\AddOns\\ParchmentReader\\Assets\\SearchOptions", nil, {
            width = 26,
            height = 20,
            iconSize = 14,
        })
    PRUI.SetButtonIdleBackgroundAlpha(searchContentButton, 0.35)
    searchBox:SetPoint(
        "BOTTOMRIGHT", searchContentButton, "BOTTOMLEFT", 0, -1)

    local searchOptionsPopover = PRUI.Panel(frame, {
        name = "ParchmentReaderSearchOptionsPopover",
        color = Theme:Get("bg", "popover"),
        borderColor = Theme:Get("border", "elevated"),
        shadow = false,
    })
    searchOptionsPopover:SetHeight(38)
    searchOptionsPopover:SetClampedToScreen(true)
    searchOptionsPopover:EnableMouse(true)
    searchOptionsPopover.owner = searchContentButton
    local includeBookText = PRUI.Checkbox(
        searchOptionsPopover, L["Include book text"], {
            height = 22,
            uncheckedBorderColor = Theme:Get("border", "elevated"),
        })
    includeBookText:SetPoint("TOPLEFT", searchOptionsPopover, "TOPLEFT", 8, -8)
    includeBookText:SetPoint("TOPRIGHT", searchOptionsPopover, "TOPRIGHT", -8, -8)
    searchOptionsPopover.includeBookText = includeBookText
    local searchOptionMeasure = searchOptionsPopover:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    searchOptionMeasure:SetText(L["Include book text"])
    searchOptionMeasure:Hide()
    ConfigureOutsideDismiss(searchOptionsPopover)
    searchOptionsPopover:Hide()
    ParchmentReader:RegisterEscapeClose("ParchmentReaderSearchOptionsPopover")

    local function SetContentSearchEnabled(enabled)
        PRUI.SetButtonTextColor(
            searchContentButton,
            enabled and Theme:Get("accent", "gold") or Theme:Get("text", "muted"))
        PRUI.SetButtonSelected(searchContentButton, enabled == true)
        includeBookText:SetChecked(enabled == true)
        PRUI.RefreshCheckbox(includeBookText)
        searchHint:SetText(enabled and L["Title or text…"] or L["Search books…"])
        searchContentButton.tooltipText = L["Library search options"] .. "\n" .. (enabled
            and L["Search book text — on"]
            or L["Search book text — off"])
    end
    local function PositionSearchContentButton(hasText)
        searchContentButton:ClearAllPoints()
        searchContentButton:SetPoint(
            "RIGHT", searchContainer, "RIGHT", hasText and -28 or -2, 0)
    end
    SetContentSearchEnabled(false)
    PositionSearchContentButton(false)
    local function ToggleContentSearch()
        SetContentSearchEnabled(searchContentButton.pruiSelected ~= true)
        searchOptionsPopover:Hide()
        if not frame.suppressBookListRefresh and frame.sidebarScroll then
            frame.sidebarScroll:SetVerticalScroll(0)
            ParchmentReader:RefreshBookList()
        end
    end
    includeBookText:SetScript("OnClick", ToggleContentSearch)
    searchContentButton:SetScript("OnClick", function()
        searchBox:ClearFocus()
        GameTooltip:Hide()
        if searchOptionsPopover:IsShown() then
            searchOptionsPopover:Hide()
            return
        end
        ParchmentReader:HideReaderMenus()
        local width = math.max(160, searchOptionMeasure:GetStringWidth() + 50)
        searchOptionsPopover:SetWidth(width)
        PRUI.SetAddonFrameLayer(searchOptionsPopover, frame:GetFrameLevel() + 30)
        searchOptionsPopover:ClearAllPoints()
        searchOptionsPopover:SetPoint("TOPLEFT", searchContainer, "BOTTOMLEFT", 0, -4)
        searchOptionsPopover:Show()
    end)
    searchContainer:HookScript("OnHide", function()
        searchOptionsPopover:Hide()
        searchBox:ClearFocus()
    end)
    searchBox:HookScript("OnEditFocusGained", function() searchOptionsPopover:Hide() end)
    PRUI.AttachTooltip(searchContentButton, function(button)
        return button.tooltipText
    end)

    searchBox:HookScript("OnTextChanged", function(input)
        local hasText = input:GetText() ~= ""
        if hasText then
            searchHint:Hide()
            clearSearchButton:Show()
        else
            searchHint:Show()
            clearSearchButton:Hide()
        end
        PositionSearchContentButton(hasText)
        if not frame.suppressBookListRefresh and frame.sidebarScroll then
            frame.sidebarScroll:SetVerticalScroll(0)
            ParchmentReader:RefreshBookList()
        end
    end)
    searchBox:SetScript("OnEnterPressed", function(input)
        searchOptionsPopover:Hide()
        ParchmentReader:ActivateFirstBookSearchResult()
        input:ClearFocus()
    end)
    searchBox:SetScript("OnEscapePressed", function(input)
        if searchOptionsPopover:IsShown() then
            searchOptionsPopover:Hide()
        elseif input:GetText() ~= "" then
            input:SetText("")
        else
            input:ClearFocus()
        end
    end)
    PRUI.AttachTooltip(
        searchBox,
        function()
            local scope = searchContentButton.pruiSelected
                and L["Search by book title, collection, or book text"]
                or L["Search by book title or collection"]
            return scope .. "\n" .. L["Press Enter to open the first search result"]
        end)
    frame.searchBox = searchBox
    frame.searchContainer = searchContainer
    frame.clearSearchButton = clearSearchButton
    frame.searchHint = searchHint
    frame.searchOptionsPopover = searchOptionsPopover
    frame.searchContentButton = searchContentButton

    local libraryViewGroup = CreateFrame("Frame", nil, sidebar)
    libraryViewGroup:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 4, -32)
    libraryViewGroup:SetSize(72, 24)
    local libraryViewButtons = {}
    local libraryViewDefinitions = {
        {
            id = "all",
            icon = "Interface\\AddOns\\ParchmentReader\\Assets\\LibraryBook",
            tooltip = L["Library"],
        },
        {
            id = "favorites",
            icon = "Interface\\AddOns\\ParchmentReader\\Assets\\FavoriteOutline",
            tooltip = L["Favorites"],
        },
        {
            id = "recent",
            icon = "Interface\\AddOns\\ParchmentReader\\Assets\\RecentHistory",
            tooltip = L["Recent"],
        },
    }
    for index, definition in ipairs(libraryViewDefinitions) do
        local viewId = definition.id
        local button = PRUI.IconButton(
            libraryViewGroup,
            definition.icon,
            viewId ~= "recent" and definition.tooltip or nil,
            {
                width = 24,
                height = 24,
                iconSize = 14,
                iconRole = definition.iconRole,
                texCoord = definition.texCoord,
            })
        button:SetPoint("TOPLEFT", libraryViewGroup, "TOPLEFT", (index - 1) * 24, 0)
        button.pruiSelectedStateColor = Theme:Get("state", "active")
        button.pruiSelectedBorderColor = Theme:Get("accent", "gold")
        if viewId == "recent" then
            button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            PRUI.AttachTooltip(button, function()
                local menu = _G.ParchmentReaderRecentContextMenu
                if menu and menu:IsShown() then return end
                return definition.tooltip
            end)
        end
        button:SetScript("OnClick", function(self, mouseButton)
            if viewId == "recent" and mouseButton == "RightButton" then
                ParchmentReader:ShowRecentContextMenu(self)
            else
                ParchmentReader:SetLibrarySystemView(viewId)
            end
        end)
        libraryViewButtons[viewId] = button
    end
    frame.libraryViewGroup = libraryViewGroup
    frame.libraryViewButtons = libraryViewButtons


    local librarySortButton = CreateFrame("Button", nil, searchContainer)
    librarySortButton:SetSize(20, 24)
    librarySortButton:SetPoint("LEFT", searchContainer, "RIGHT", 4, 0)
    local librarySortIcon = librarySortButton:CreateTexture(nil, "ARTWORK")
    librarySortIcon:SetSize(14, 14)
    librarySortIcon:SetPoint("CENTER")
    librarySortIcon:SetTexture("Interface\\AddOns\\ParchmentReader\\Assets\\Sort")
    librarySortButton.icon = librarySortIcon
    librarySortButton:SetScript("OnEnter", function(self)
        self.sortHovered = true
        ParchmentReader:RefreshLibrarySortControl()
    end)
    librarySortButton:SetScript("OnLeave", function(self)
        self.sortHovered = false
        ParchmentReader:RefreshLibrarySortControl()
    end)
    librarySortButton:SetScript("OnClick", function(self)
        ParchmentReader:ShowLibrarySortMenu(self)
    end)
    PRUI.AttachTooltip(librarySortButton, function()
        local menu = _G.ParchmentReaderLibrarySortMenu
        if menu and menu:IsShown() then return end
        if ParchmentReader:GetLibraryView() == "recent" then
            return L["Recent is sorted by last opened"]
        end
        return string.format(
            L["Sort: %s"],
            GetLibrarySortLabel(ParchmentReader:GetLibrarySortMode()))
    end)
    frame.librarySortButton = librarySortButton

    local collapsedLibraryButton = PRUI.IconButton(
        sidebar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\LibraryBook",
        L["Exit Compact Mode — show library"],
        {
            width = 20,
            height = 22,
            iconSize = 14,
        })
    collapsedLibraryButton:SetPoint("TOP", sidebar, "TOP", 0, -4)
    collapsedLibraryButton:SetScript("OnClick", function()
        ParchmentReader:ApplySidebarState(false)
    end)
    frame.collapsedLibraryButton = collapsedLibraryButton

    local collapsedQuickNoteButton = PRUI.IconButton(
        sidebar,
        "Interface\\AddOns\\ParchmentReader\\Assets\\QuickNoteFeather",
        L["Quick Note"],
        {
            width = 20,
            height = 22,
            iconSize = 14,
        })
    collapsedQuickNoteButton:SetPoint(
        "TOP", collapsedLibraryButton, "BOTTOM", 0, -14)
    PRUI.SetButtonBorderColor(
        collapsedQuickNoteButton, Theme:Get("accent", "goldDim"))
    PRUI.SetButtonTextColor(
        collapsedQuickNoteButton, Theme:Get("accent", "gold"))
    collapsedQuickNoteButton:SetScript("OnClick", function()
        ParchmentReader:ShowQuickNote()
    end)
    collapsedQuickNoteButton:Hide()
    frame.collapsedQuickNoteButton = collapsedQuickNoteButton

    local addBookButton = PRUI.Button(sidebar, L["+  Add Book"], {
        height = 24,
        justifyH = "LEFT",
    })
    addBookButton:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 4, 32)
    addBookButton:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -4, 32)
    addBookButton.label:SetJustifyH("LEFT")
    local addBookBackground = Theme:Get("bg", "popoverAction")
    Theme:BindColor(addBookButton.pruiBackground, "SetColorTexture", addBookBackground)
    PRUI.SetButtonBorderColor(addBookButton, Theme:Get("accent", "goldDim"))
    PRUI.SetButtonTextColor(addBookButton, Theme:Get("accent", "gold"))
    addBookButton:SetScript("OnClick", function()
        ParchmentReader:ShowBookEditor(nil)
    end)
    frame.addBookBtn = addBookButton

    local toggleButton = PRUI.Button(
        sidebar, L["«  Compact Mode"], {height = 22})
    toggleButton:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 3, 3)
    toggleButton:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -3, 3)
    toggleButton.tooltipText = L["Compact Mode — hide library"]
    toggleButton:SetScript("OnClick", function()
        ParchmentReader:ToggleSidebar()
    end)
    PRUI.AttachTooltip(toggleButton, function(button)
        return button.tooltipText
    end)
    frame.toggleBtn = toggleButton

    local sidebarScroll = CreateFrame("ScrollFrame", nil, sidebar)
    sidebarScroll:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 4, -60)
    sidebarScroll:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -4, -60)
    sidebarScroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -4, 60)
    sidebarScroll:SetClipsChildren(true)
    sidebarScroll:EnableMouseWheel(true)
    local bookListScroll = CreateFrame("Frame", nil, sidebarScroll)
    bookListScroll:SetSize(1, 1)
    sidebarScroll:SetScrollChild(bookListScroll)
    frame.sidebarScroll = sidebarScroll
    frame.bookListScroll = bookListScroll
    frame.bookButtons = {}

    local emptyState = CreateFrame("Frame", nil, bookListScroll)
    emptyState:SetPoint("TOPLEFT", bookListScroll, "TOPLEFT", 10, 0)
    emptyState:SetPoint("TOPRIGHT", bookListScroll, "TOPRIGHT", -10, 0)
    emptyState:SetHeight(104)
    emptyState:SetFrameLevel(sidebarScroll:GetFrameLevel() + 2)

    local emptyIcon = emptyState:CreateTexture(nil, "ARTWORK")
    emptyIcon:SetSize(24, 24)
    emptyIcon:SetPoint("TOP", emptyState, "TOP", 0, 0)
    emptyIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    Theme:BindIconColor(emptyIcon, nil, "artwork")
    emptyIcon:SetDesaturated(true)
    emptyIcon:SetAlpha(0.55)

    local emptyTitle = emptyState:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    emptyTitle:SetPoint("TOPLEFT", emptyState, "TOPLEFT", 2, -28)
    emptyTitle:SetPoint("TOPRIGHT", emptyState, "TOPRIGHT", -2, -28)
    emptyTitle:SetJustifyH("CENTER")
    emptyTitle:SetWordWrap(true)
    SetFontStringColor(emptyTitle, Theme:Get("text", "secondary"))

    local emptyMessage = emptyState:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    emptyMessage:SetPoint("TOPLEFT", emptyTitle, "BOTTOMLEFT", 0, -4)
    emptyMessage:SetPoint("TOPRIGHT", emptyTitle, "BOTTOMRIGHT", 0, -4)
    emptyMessage:SetJustifyH("CENTER")
    emptyMessage:SetJustifyV("TOP")
    emptyMessage:SetSpacing(2)
    SetFontStringColor(emptyMessage, Theme:Get("text", "muted"))

    local emptyAction = PRUI.Button(emptyState, "", {width = 160, height = 22})
    emptyAction:SetPoint("BOTTOM", emptyState, "BOTTOM", 0, 0)
    emptyAction:SetScript("OnClick", function(button)
        if button.action == "clear-search" then
            searchBox:SetText("")
            searchBox:SetFocus()
        elseif button.action == "add-book" then
            ParchmentReader:ShowBookEditor(nil)
        elseif button.action == "show-all-books" then
            ParchmentReader:SetLibrarySystemView("all")
        elseif button.action == "clear-collection" then
            ParchmentReader:SetCollection(nil)
        end
    end)

    emptyState.title = emptyTitle
    emptyState.message = emptyMessage
    emptyState.actionButton = emptyAction
    function emptyState:RefreshLayout()
        local titleHeight = math.max(12, self.title:GetStringHeight() or 0)
        local messageHeight = math.max(12, self.message:GetStringHeight() or 0)
        local desiredHeight = 24 + 4 + titleHeight + 4 + messageHeight + 10 + 22
        self:SetHeight(math.max(104, desiredHeight))
        bookListScroll:SetHeight(self:GetHeight())
    end
    emptyState:Hide()
    frame.bookListEmptyState = emptyState

    sidebarScroll:SetScript("OnVerticalScroll", function()
        PRUI.RefreshStackedRowGeometry(frame.bookButtons, sidebarScroll)
    end)
    bookListScroll:HookScript("OnShow", function()
        PRUI.RefreshStackedRowGeometry(frame.bookButtons)
    end)
    sidebarScroll:SetScript("OnMouseWheel", function(_, delta)
        local current = sidebarScroll:GetVerticalScroll() or 0
        sidebarScroll:SetVerticalScroll(current - delta * 52)
        ClampBookListScroll(frame)
    end)
    sidebarScroll:SetScript("OnSizeChanged", function(_, scrollWidth)
        bookListScroll:SetWidth(math.max(1, scrollWidth))
        PRUI.RefreshStackedRowGeometry(frame.bookButtons)
        if emptyState:IsShown() then emptyState:RefreshLayout() end
        ClampBookListScroll(frame)
    end)

    local contentScroll = CreateFrame("ScrollFrame", nil, contentSurface)
    contentScroll:SetPoint(
        "TOPLEFT",
        contentSurface,
        "TOPLEFT",
        metrics.contentInsetX,
        0)
    contentScroll:SetPoint(
        "BOTTOMRIGHT",
        contentSurface,
        "BOTTOMRIGHT",
        -metrics.contentInsetX,
        metrics.contentFooterGap)
    contentScroll:EnableMouseWheel(true)
    contentScroll:SetClipsChildren(true)

    local contentChild = CreateFrame("Frame", nil, contentScroll)
    contentChild:SetWidth(math.max(1, contentScroll:GetWidth()))
    contentChild:SetHeight(1)
    contentScroll:SetScrollChild(contentChild)
    frame.contentScroll = contentScroll
    frame.contentChild = contentChild

    self:InitializeReaderTextObjects(frame)

    local bookmarkPreview = CreateFrame("Frame", nil, contentScroll)
    bookmarkPreview:SetPoint("TOPLEFT", contentScroll, "TOPLEFT", 0, 0)
    bookmarkPreview:SetPoint("TOPRIGHT", contentScroll, "TOPRIGHT", 0, 0)
    bookmarkPreview:SetHeight(18)
    bookmarkPreview:SetFrameLevel(contentScroll:GetFrameLevel() + 12)

    local previewFill = bookmarkPreview:CreateTexture(nil, "BACKGROUND")
    previewFill:SetAllPoints()
    local previewGold = Theme:Get("accent", "gold")
    Theme:BindColor(previewFill, "SetColorTexture", previewGold, 0.20)

    local previewRail = bookmarkPreview:CreateTexture(nil, "ARTWORK")
    previewRail:SetPoint("TOPLEFT", bookmarkPreview, "TOPLEFT", 0, 0)
    previewRail:SetPoint("BOTTOMLEFT", bookmarkPreview, "BOTTOMLEFT", 0, 0)
    previewRail:SetWidth(4)
    Theme:BindColor(previewRail, "SetColorTexture", previewGold, 0.9)

    local previewUnderline = bookmarkPreview:CreateTexture(nil, "ARTWORK")
    previewUnderline:SetPoint("BOTTOMLEFT", bookmarkPreview, "BOTTOMLEFT", 8, 0)
    previewUnderline:SetPoint("BOTTOMRIGHT", bookmarkPreview, "BOTTOMRIGHT", -8, 0)
    previewUnderline:SetHeight(1)
    Theme:BindColor(previewUnderline, "SetColorTexture", previewGold, 0.65)

    bookmarkPreview:Hide()
    frame.bookmarkPreview = bookmarkPreview

    frame.readerMessage:SetText(L["Select a book from the library."])
    contentScroll:EnableMouse(true)
    contentScroll:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            ParchmentReader:SetReaderKeyboardFocus(true)
        end
    end)
    contentScroll:SetScript("OnMouseWheel", function(_, delta)
        ParchmentReader:HandleReaderMouseWheel(delta)
    end)
    contentScroll:SetScript("OnVerticalScroll", function(_, offset)
        ParchmentReader:HandleReaderScroll(offset)
    end)
    contentSurface:SetScript("OnSizeChanged", function()
        ParchmentReader:UpdateContentWidth()
    end)

    local navigation = CreateFrame("Frame", nil, footer)
    navigation:SetPoint("CENTER")
    navigation:SetHeight(metrics.footerHeight - 4)
    frame.navigation = navigation

    local previousButton = PRUI.IconButton(
        navigation, nil, L["Previous screen"], {
        width = 28,
        height = 22,
        iconText = "<",
        skinRole = "action",
    })
    previousButton:SetPoint("LEFT", navigation, "LEFT", 0, 0)
    previousButton:SetScript("OnClick", function()
        ParchmentReader:PrevPage()
    end)
    frame.prevButton = previousButton

    local nextButton = PRUI.IconButton(
        navigation, nil, L["Next screen"], {
        width = 28,
        height = 22,
        iconText = ">",
        skinRole = "action",
    })
    nextButton:SetPoint("RIGHT", navigation, "RIGHT", 0, 0)
    nextButton:SetScript("OnClick", function()
        ParchmentReader:NextPage()
    end)
    frame.nextButton = nextButton

    local pageText = navigation:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pageText:SetPoint("RIGHT", nextButton, "LEFT", -6, 0)
    pageText:SetWidth(38)
    pageText:SetJustifyH("RIGHT")
    pageText:SetText("")
    SetFontStringColor(pageText, Theme:Get("text", "secondary"))
    frame.pageText = pageText

    local progressBar = PRUI.ProgressBar(navigation, {
        height = READER_PROGRESS_HIT_HEIGHT,
    })
    progressBar:ClearAllPoints()
    progressBar:SetPoint("LEFT", previousButton, "RIGHT", 8, 0)
    progressBar:SetPoint("RIGHT", pageText, "LEFT", -8, 0)
    ConfigureReaderProgressSeek(progressBar)
    frame.progressBar = progressBar

    local bookmarkButton = PRUI.IconButton(
        navigation,
        "Interface\\AddOns\\ParchmentReader\\Assets\\BookmarkRibbon",
        nil,
        {
            width = 24,
            height = 22,
            iconSize = 14,
        })
    bookmarkButton:SetPoint("RIGHT", navigation, "RIGHT", 0, 0)
    nextButton:ClearAllPoints()
    nextButton:SetPoint("RIGHT", bookmarkButton, "LEFT", -3, 0)
    PRUI.SetButtonBorderColor(bookmarkButton, Theme:Get("accent", "goldDim"))
    PRUI.SetButtonTextColor(bookmarkButton, Theme:Get("accent", "gold"))
    PRUI.AttachTooltip(bookmarkButton, function()
        local count = ParchmentReader.currentBook
            and #ParchmentReader:GetBookmarks(ParchmentReader.currentBook)
            or 0
        return count > 0
            and string.format(L["Bookmarks (%d)"], count)
            or L["Bookmarks"]
    end)
    frame.bookmarkButton = bookmarkButton

    local bookmarkCount = bookmarkButton.pruiContent:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    bookmarkCount:SetPoint(
        "TOPRIGHT",
        bookmarkButton.pruiContent,
        "TOPRIGHT",
        -2,
        -2)
    bookmarkCount:SetJustifyH("RIGHT")
    bookmarkCount:SetText("")
    bookmarkCount:SetScale(0.78)
    bookmarkCount:SetShadowColor(0, 0, 0, 1)
    bookmarkCount:SetShadowOffset(1, -1)
    SetFontStringColor(bookmarkCount, Theme:Get("accent", "gold"))
    frame.bookmarkCount = bookmarkCount

    local bookFindBar = CreateBookFindBar(frame, footer)
    local contentsBar = CreateContentsBar(frame, footer)

    local searchMatchBar = CreateFrame("Frame", nil, navigation)
    searchMatchBar:SetPoint("LEFT", navigation, "LEFT", 0, 0)
    searchMatchBar:SetPoint("RIGHT", bookmarkButton, "LEFT", -3, 0)
    searchMatchBar:SetHeight(22)

    local previousMatchButton = PRUI.IconButton(
        searchMatchBar, nil, nil, {
            width = 28,
            height = 22,
            iconText = "<",
        })
    previousMatchButton:SetPoint("LEFT", searchMatchBar, "LEFT", 0, 0)
    previousMatchButton:SetScript("OnClick", function()
        ParchmentReader:PreviousContentSearchMatch()
    end)

    local returnToReadingButton = PRUI.IconButton(
        searchMatchBar, nil, L["Return to saved reading position"], {
            width = 24,
            height = 22,
            iconText = "×",
            fontObject = "GameFontNormal",
        })
    CenterButtonSymbol(returnToReadingButton)
    returnToReadingButton:SetPoint("RIGHT", searchMatchBar, "RIGHT", 0, 0)
    returnToReadingButton:SetScript("OnClick", function()
        ParchmentReader:EndContentSearchNavigation(true)
    end)

    local nextMatchButton = PRUI.IconButton(
        searchMatchBar, nil, nil, {
            width = 28,
            height = 22,
            iconText = ">",
        })
    nextMatchButton:SetPoint("RIGHT", returnToReadingButton, "LEFT", -3, 0)
    nextMatchButton:SetScript("OnClick", function()
        ParchmentReader:NextContentSearchMatch()
    end)

    local searchMatchText = searchMatchBar:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    searchMatchText:SetPoint("LEFT", previousMatchButton, "RIGHT", 6, 0)
    searchMatchText:SetPoint("RIGHT", nextMatchButton, "LEFT", -6, 0)
    searchMatchText:SetJustifyH("CENTER")
    searchMatchText:SetText("")
    SetFontStringColor(searchMatchText, Theme:Get("accent", "gold"))

    frame.searchMatchBar = searchMatchBar
    frame.previousMatchButton = previousMatchButton
    frame.nextMatchButton = nextMatchButton
    frame.returnToReadingButton = returnToReadingButton
    frame.searchMatchText = searchMatchText

    function ParchmentReader:RefreshContentSearchNavigationControls()
        local matchIndex, matchCount = self:GetContentSearchNavigationState()
        local active = matchIndex ~= nil
        local localFind = bookFindBar.findOpen == true
        local contentsIndex = self:GetContentsNavigationState()
        navigation:SetShown(not localFind and contentsIndex == nil)
        contentsBar:Refresh(contentsIndex)
        bookFindBar:SetShown(localFind)
        PRUI.SetButtonSelected(bookFindButton, localFind)
        if localFind then
            local localMatches = active and self.readerSearchNavigation.source == "book"
            bookFindBar:SetMatchCount(localMatches and matchIndex or nil,
                localMatches and matchCount or nil)
            if localMatches and matchCount > 1 then
                bookFindBar.previousMatchButton:Enable()
                bookFindBar.nextMatchButton:Enable()
            else
                bookFindBar.previousMatchButton:Disable()
                bookFindBar.nextMatchButton:Disable()
            end
        end
        previousButton:SetShown(not active)
        nextButton:SetShown(not active)
        pageText:SetShown(not active)
        progressBar:SetShown(not active)
        searchMatchBar:SetShown(active)
        if not active then return end

        searchMatchText:SetFormattedText("%d / %d", matchIndex, matchCount)
        if matchCount > 1 then
            previousMatchButton:Enable()
            nextMatchButton:Enable()
        else
            previousMatchButton:Disable()
            nextMatchButton:Disable()
        end
    end
    self:RefreshContentSearchNavigationControls()

    local bookmarkPopover = CreateBookmarkPopover(frame, bookmarkButton)
    frame.bookmarkPopover = bookmarkPopover
    bookmarkButton:SetScript("OnClick", function()
        if bookmarkPopover:IsShown() then
            bookmarkPopover:Hide()
            return
        end

        ParchmentReader:EndContentsNavigation(true)
        frame.contentsPopover:Hide()
        frame.collectionPopover:Hide()
        local collectionMenu = _G.ParchmentReaderCollectionContextMenu
        if collectionMenu then collectionMenu:Hide() end
        local bookMenu = _G.ParchmentReaderBookContextMenu
        if bookMenu then bookMenu:Hide() end
        local movePopover = _G.ParchmentReaderBookMovePopover
        if movePopover then movePopover:Hide() end
        bookmarkPopover:Show()
    end)

    footer:SetScript("OnSizeChanged", function(_, footerWidth)
        PRUI.RefreshClassicSurface(footer)
        navigation:SetWidth(math.max(180, math.min(380, footerWidth - 68)))
        bookFindBar:SetWidth(BookFindWidth(footerWidth))
        bookFindBar:RefreshMatchCount()
        contentsBar:SetWidth(BookFindWidth(footerWidth))
        contentsBar:Refresh(ParchmentReader:GetContentsNavigationState())
    end)

    frame.collectionPopover = CreateCollectionPopover(frame)
    frame.resizeHandle = CreateResizeHandle(frame)
    frame.readerTransparencyControls = {
        closeButton,
        minimizeButton,
        settingsButton,
        themeButton,
        brandSlot,
        helpButton,
        bookFindButton,
        contentsButton,
        contentsBar.returnButton,
        contentsBar.keepButton,
        bookFindBar.previousMatchButton,
        bookFindBar.nextMatchButton,
        bookFindBar.closeButton,
        collectionSelector,
        libraryViewButtons.all,
        libraryViewButtons.favorites,
        libraryViewButtons.recent,
        clearSearchButton,
        searchContentButton,
        collapsedLibraryButton,
        collapsedQuickNoteButton,
        addBookButton,
        toggleButton,
        emptyAction,
        previousButton,
        nextButton,
        previousMatchButton,
        nextMatchButton,
        returnToReadingButton,
        bookmarkButton,
    }

    function frame:RefreshTopbarIdentityLayout(compact)
        addonLabel:SetShown(not compact)
        pinButton:ClearAllPoints()
        pinButton:SetPoint(
            "LEFT",
            compact and brandSlot or addonLabel,
            "RIGHT",
            compact and 3 or 7,
            0)
        ParchmentReader:RefreshSeasonalDecoration(self)
    end

    function frame:RefreshTitleAreaLayout()
        local rightControl = ParchmentReaderDB.sidebarCollapsed
            and themeButton
            or helpButton
        bookFindButton:ClearAllPoints()
        bookFindButton:SetPoint("RIGHT", rightControl, "LEFT", -3, 0)
        contentsButton:ClearAllPoints()
        contentsButton:SetPoint("RIGHT", bookFindButton, "LEFT", -3, 0)
        titleArea:ClearAllPoints()
        titleArea:SetPoint("LEFT", pinButton, "RIGHT", 8, 0)
        titleArea:SetPoint("RIGHT", contentsButton:IsShown() and contentsButton or bookFindButton,
            "LEFT", -8, 0)
        titleArea:Show()
    end

    frame:SetScript("OnSizeChanged", function()
        PRUI.RefreshClassicSurface(frame)
        ParchmentReader:RefreshBookFindControls()
        ParchmentReader:RefreshContentsControls()
        if frame.bookmarkPopover:IsShown() then
            for _, row in ipairs(frame.bookmarkPopover.rows) do
                if row.renaming then
                    CloseBookmarkRename(row, true)
                    return
                end
            end
            RefreshBookmarkPopover(frame.bookmarkPopover)
        end
    end)
    frame:HookScript("OnHide", function()
        ParchmentReader:SetReaderKeyboardFocus(false)
        ParchmentReader:CancelReaderJumpRequests()
        searchBox:ClearFocus()
        if frame.readerResizeActive then
            FinishReaderResize(frame)
        else
            frame:StopMovingOrSizing()
        end
        ParchmentReader:EndContentsNavigation(true)
        ParchmentReader:SyncReadingPosition()
        ParchmentReader:SaveReaderPosition()
        ParchmentReader:StopReaderScrollAnimation()
        ParchmentReader:CloseBookFind(true)
        HideReaderMenus(frame)
        if not ParchmentReader.readerMinimized then
            ParchmentReader:HideFloatingLauncher()
        end
    end)
    frame:HookScript("OnShow", function()
        ParchmentReader:UpdateContentWidth()
        ParchmentReader:RefreshCollectionSelector()
        ParchmentReader:RefreshBookList()
        ParchmentReader:RefreshBookmarkControls()
        ParchmentReader:RefreshContentsControls()
        frame.readerBackgroundTransparent = nil
        ParchmentReader:RefreshReaderTransparency()
    end)
    frame:HookScript("OnUpdate", function(_, elapsed)
        if ParchmentReaderDB.transparencyMode ~= "smart"
            and not (ParchmentReaderDB.transparencyMode == "custom"
                and ParchmentReaderDB.readerCustomTransparencyUntilHovered == true) then return end
        frame.readerTransparencyElapsed = (frame.readerTransparencyElapsed or 0) + elapsed
        if frame.readerTransparencyElapsed < 0.08 then return end
        frame.readerTransparencyElapsed = 0
        ParchmentReader:RefreshReaderTransparency()
    end)

    self:RefreshReaderPinState()
    navigation:SetWidth(math.max(
        180,
        math.min(380, width - metrics.sidebarWidth - 68)))
    self:RefreshCollectionSelector()
    self:RefreshBookList()
    self:RefreshBookmarkControls()
    self:RefreshContentsControls()
    self:ApplySidebarState(ParchmentReaderDB.sidebarCollapsed)
    self:RefreshReaderTransparency()
    self:RefreshReaderKeyboardFocusVisual()
    frame:Hide()
    return frame
end

function ParchmentReader:ActivateBookSearchResult(bookKey)
    local frame = ParchmentReaderFrame
    if not frame or not bookKey or not self.books[bookKey] then return false end

    self:CloseBookFind(true)

    if not self:ActivateLibraryBook(bookKey) then return false end
    local contentSearchEnabled = frame.searchContentButton
        and frame.searchContentButton.pruiSelected == true
    local phrase = contentSearchEnabled
        and self:GetSearchPhrase(frame.searchBox and frame.searchBox:GetText())
        or ""
    if phrase ~= "" then
        self:StartContentSearchNavigation(bookKey, phrase)
    end
    return true
end

function ParchmentReader:ActivateFirstBookSearchResult()
    local frame = ParchmentReaderFrame
    if not frame or not frame.firstSearchResultKey then return false end
    return self:ActivateBookSearchResult(frame.firstSearchResultKey)
end

function ParchmentReader:RefreshBookList()
    local frame = ParchmentReaderFrame
    if not frame then return end

    for _, button in ipairs(frame.bookButtons) do
        button:Hide()
    end
    frame.firstSearchResultKey = nil
    self:RefreshLibraryViewControls()

    local searchText = frame.searchBox and frame.searchBox:GetText()
    local searchTerms = self:GetSearchTerms(searchText)
    local hasSearch = #searchTerms > 0
    local includeContent = frame.searchContentButton
        and frame.searchContentButton.pruiSelected == true
    local searchPhrase = includeContent and hasSearch
        and self:GetSearchPhrase(searchText) or ""
    self:SyncContentSearchNavigationContext(includeContent, searchPhrase)
    if hasSearch and includeContent then
        self:PruneIndex(self.books)
    end

    local view = self:GetLibraryView()
    local orderedBooks = {}
    if view == "recent" then
        for _, bookKey in ipairs(self:GetRecentBookKeys()) do
            local bookData = self.books[bookKey]
            if bookData then
                orderedBooks[#orderedBooks + 1] = {key = bookKey, data = bookData}
            end
        end
    else
        local sortMode = self:GetLibrarySortMode()
        local timeOf = sortMode == "modified" and self.GetBookModifiedTime
            or sortMode == "added" and self.GetBookCreatedTime or nil
        for bookKey, bookData in pairs(self.books) do
            if view == "all" or self:IsFavoriteBook(bookKey) then
                orderedBooks[#orderedBooks + 1] = {
                    key = bookKey,
                    data = bookData,
                    normalizedTitle = self:NormalizeSearchText(bookData.title),
                    sortTime = timeOf and timeOf(self, bookKey) or nil,
                }
            end
        end
        table.sort(orderedBooks, function(a, b)
            if timeOf and a.sortTime ~= b.sortTime then
                if not a.sortTime then return false end
                if not b.sortTime then return true end
                return a.sortTime > b.sortTime
            end
            return CompareNormalizedBookTitles(
                a.data.title,
                a.normalizedTitle,
                b.data.title,
                b.normalizedTitle)
        end)
    end

    local visibleIndex = 1
    local buttonHeight = 26
    for _, entry in ipairs(orderedBooks) do
        local bookKey = entry.key
        local bookData = entry.data
        local visible = not self.currentCollection
            or bookData.custom and bookData.collection == self.currentCollection
        if visible and hasSearch then
            visible = self:BookMatchesSearch(
                bookKey, bookData, searchTerms, includeContent, searchPhrase)
        end

        if visible then
            if hasSearch and not frame.firstSearchResultKey then
                frame.firstSearchResultKey = bookKey
            end
            local button = frame.bookButtons[visibleIndex]
            if not button then
                button = PRUI.Button(frame.bookListScroll, "", {
                    height = buttonHeight,
                    justifyH = "LEFT",
                    skinRole = "row",
                })
                button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                button.label:ClearAllPoints()
                button.label:SetPoint("LEFT", button.pruiContent, "LEFT", 18, 0)
                button.label:SetPoint("RIGHT", button.pruiContent, "RIGHT", -8, 0)
                button.label:SetJustifyH("LEFT")

                local activeDot = button.pruiContent:CreateTexture(nil, "ARTWORK")
                activeDot:SetSize(5, 5)
                activeDot:SetPoint("LEFT", button.pruiContent, "LEFT", 7, 0)
                local gold = Theme:Get("accent", "gold")
                Theme:BindColor(activeDot, "SetColorTexture", gold)
                button.activeDot = activeDot

                local favoriteMarker = button.pruiContent:CreateTexture(
                    nil, "ARTWORK")
                favoriteMarker:SetSize(13, 13)
                favoriteMarker:SetPoint("RIGHT", button.pruiContent, "RIGHT", -4, 0)
                favoriteMarker:SetTexture(
                    "Interface\\AddOns\\ParchmentReader\\Assets\\FavoriteFilled")
                Theme:BindIconColor(favoriteMarker, Theme:Get("accent", "gold"))
                favoriteMarker:Hide()
                button.favoriteMarker = favoriteMarker

                button:SetScript("OnClick", function(bookButton, mouseButton)
                    local data = ParchmentReader.books[bookButton.bookKey]
                    if not data then return end
                    if mouseButton == "LeftButton" then
                        local menu = _G.ParchmentReaderBookContextMenu
                        if menu then menu:Hide() end
                        ParchmentReader:ActivateBookSearchResult(
                            bookButton.bookKey)
                    elseif mouseButton == "RightButton" then
                        ShowBookContextMenu(bookButton.bookKey, bookButton)
                    end
                end)
                button:HookScript("OnEnter", function(bookButton)
                    local menu = _G.ParchmentReaderBookContextMenu
                    if menu and menu:IsShown() then return end
                    local data = ParchmentReader.books[bookButton.bookKey]
                    if not data then return end
                    GameTooltip:SetOwner(bookButton, "ANCHOR_RIGHT")
                    GameTooltip:ClearLines()
                    GameTooltip:SetText(data.title)
                    if not ParchmentReader.currentCollection and data.collection then
                        local accent = NATIVE_TOOLTIP_COLORS.collection
                        GameTooltip:AddLine(data.collection, accent[1], accent[2], accent[3])
                    end
                    local saved = ParchmentReaderDB.customBooks
                        and ParchmentReaderDB.customBooks[bookButton.bookKey]
                    if saved and saved.createdAt then
                        local muted = NATIVE_TOOLTIP_COLORS.date
                        GameTooltip:AddLine(
                            date("%Y-%m-%d", saved.createdAt),
                            muted[1],
                            muted[2],
                            muted[3])
                    end
                    local secondary = NATIVE_TOOLTIP_COLORS.action
                    GameTooltip:AddLine(
                        L["Right-click for book actions"],
                        secondary[1],
                        secondary[2],
                        secondary[3])
                    GameTooltip:Show()
                end)
                button:HookScript("OnLeave", function()
                    GameTooltip:Hide()
                end)
                PRUI.SetButtonIdleBackgroundAlpha(
                    button,
                    frame.readerBackgroundTransparent
                        and TRANSPARENT_DENSE_CONTROL_IDLE_ALPHA
                        or 1)
                frame.bookButtons[visibleIndex] = button
            end

            button.bookKey = bookKey
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", frame.bookListScroll, "TOPLEFT", 0, -(visibleIndex - 1) * buttonHeight)
            button:SetPoint("TOPRIGHT", frame.bookListScroll, "TOPRIGHT", 0, -(visibleIndex - 1) * buttonHeight)
            button:SetHeight(buttonHeight)
            button:SetText(bookData.title)
            local isFavorite = self:IsFavoriteBook(bookKey)
            button.favoriteMarker:SetShown(isFavorite)
            button.label:ClearAllPoints()
            button.label:SetPoint("LEFT", button.pruiContent, "LEFT", 18, 0)
            button.label:SetPoint(
                "RIGHT", button.pruiContent, "RIGHT", isFavorite and -22 or -8, 0)
            local isCurrent = self.currentBook == bookKey
            PRUI.SetButtonSelected(button, isCurrent)
            if isCurrent then
                button.activeDot:Show()
            else
                button.activeDot:Hide()
            end
            button:Show()
            visibleIndex = visibleIndex + 1
        end
    end

    PRUI.SetStackedRows(frame.bookButtons, visibleIndex - 1)

    local contentHeight = math.max(1, (visibleIndex - 1) * buttonHeight)
    frame.bookListScroll:SetHeight(contentHeight)
    frame.bookListScroll:SetWidth(math.max(1, frame.sidebarScroll:GetWidth()))
    if visibleIndex == 1 then
        local emptyState = frame.bookListEmptyState
        local globalViewHasBooks = self:HasBooksInLibraryView(view)
        local displaySearchText = strtrim(searchText or "")
        if view == "favorites" and not globalViewHasBooks then
            emptyState.title:SetText(L["No favorite books yet"])
            emptyState.message:SetText(
                L["Right-click a book and choose Add to Favorites."])
            emptyState.actionButton:SetText(L["Show Library"])
            emptyState.actionButton.action = "show-all-books"
        elseif view == "recent" and not globalViewHasBooks then
            emptyState.title:SetText(L["No recent books yet"])
            emptyState.message:SetText(
                L["Books you open appear here, newest first."])
            emptyState.actionButton:SetText(L["Show Library"])
            emptyState.actionButton.action = "show-all-books"
        elseif self.currentCollection and globalViewHasBooks and hasSearch then
            emptyState.title:SetText(L["No books found"])
            if view == "favorites" then
                Theme:SetText(emptyState.message, L["No favorite books in |cFFD1AD61%s|r match \"%s\"."],
                self.currentCollection,
                    displaySearchText)
            elseif view == "recent" then
                Theme:SetText(emptyState.message, L["No recent books in |cFFD1AD61%s|r match \"%s\"."],
                self.currentCollection,
                    displaySearchText)
            else
                Theme:SetText(emptyState.message, L["No books in |cFFD1AD61%s|r match \"%s\"."],
                self.currentCollection,
                    displaySearchText)
            end
            emptyState.actionButton:SetText(L["All Collections"])
            emptyState.actionButton.action = "clear-collection"
        elseif view == "favorites"
            and self.currentCollection
            and globalViewHasBooks
        then
            emptyState.title:SetText(L["No favorites in this collection"])
            Theme:SetText(emptyState.message, L["Favorite books from |cFFD1AD61%s|r will appear here."],
                self.currentCollection)
            emptyState.actionButton:SetText(L["All Collections"])
            emptyState.actionButton.action = "clear-collection"
        elseif view == "recent"
            and self.currentCollection
            and globalViewHasBooks
        then
            emptyState.title:SetText(L["No recent books in this collection"])
            Theme:SetText(emptyState.message, L["Recent books from |cFFD1AD61%s|r will appear here."],
                self.currentCollection)
            emptyState.actionButton:SetText(L["All Collections"])
            emptyState.actionButton.action = "clear-collection"
        elseif hasSearch then
            emptyState.title:SetText(L["No books found"])
            if view == "favorites" then
                emptyState.message:SetText(L["No favorite books match this search."])
            elseif view == "recent" then
                emptyState.message:SetText(L["No recent books match this search."])
            else
                emptyState.message:SetText(includeContent
                    and L["Try another title, collection, or text passage, or clear the search."]
                    or L["Try another title or collection name, or clear the search."])
            end
            emptyState.actionButton:SetText(L["Clear Search"])
            emptyState.actionButton.action = "clear-search"
        elseif self.currentCollection then
            emptyState.title:SetText(L["This collection is empty"])
            emptyState.message:SetText(
                L["Add a book to start filling this collection."])
            emptyState.actionButton:SetText(L["+  Add Book"])
            emptyState.actionButton.action = "add-book"
        else
            emptyState.title:SetText(L["Your library is empty"])
            emptyState.message:SetText(
                L["Add your first book to begin your library."])
            emptyState.actionButton:SetText(L["+  Add First Book"])
            emptyState.actionButton.action = "add-book"
        end
        emptyState:RefreshLayout()
        emptyState:Show()
    else
        frame.bookListEmptyState:Hide()
    end
    ClampBookListScroll(frame)
end
