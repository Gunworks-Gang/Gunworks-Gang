require("ISUI/ISPanelJoypad")
require("ISUI/ISButton")
require("ISUI/ISLabel")
require("ISUI/ISScrollingListBox")

local Ammo = require("WeaponSystems/Utils/Ammo")

-----------------------------------------------------------
-- AmmoPriorityUI
-- Every registered ammo family with its bullet types in the
-- player's reload order. The top entry is what Reload picks
-- first; the order is stored per player and per family.
-----------------------------------------------------------

local FONT_HGT_SMALL      = getTextManager():getFontHeight(UIFont.Small)
local FONT_HGT_MEDIUM     = getTextManager():getFontHeight(UIFont.Medium)
local UI_BORDER_SPACING   = 10
local BUTTON_HGT          = FONT_HGT_SMALL + 6
local COUNT_REFRESH_TICKS = 30

local function fitText(text, maxWidth)
    local textManager = getTextManager()
    if textManager:MeasureStringX(UIFont.Small, text) <= maxWidth then
        return text
    end
    while string.len(text) > 1 do
        text = string.sub(text, 1, string.len(text) - 1)
        if textManager:MeasureStringX(UIFont.Small, text .. "...") <= maxWidth then
            break
        end
    end
    return text .. "..."
end

local function hasItemScript(bulletType)
    return getScriptManager():FindItem(bulletType) ~= nil
end

AmmoPriorityUI = ISPanelJoypad:derive("AmmoPriorityUI")
AmmoPriorityUI.instance = nil

-----------------------------------------------------------
-- Static open
-----------------------------------------------------------
function AmmoPriorityUI.OpenPanel(player, family)
    if not player then return end

    if AmmoPriorityUI.instance then
        AmmoPriorityUI.instance:close()
    end

    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    local width = 520
    local height = 380

    local x = (screenW - width) / 2
    local y = (screenH - height) / 2

    local loader = AmmoLoaderUI.instance
    if loader then
        y = loader:getY()
        x = loader:getRight() + UI_BORDER_SPACING
        if x + width > screenW then
            x = loader:getX() - width - UI_BORDER_SPACING
        end
        if x < 0 then
            x = (screenW - width) / 2
        end
    end

    local ui = AmmoPriorityUI:new(x, y, width, height, player, family)
    ui:initialise()
    ui:instantiate()
    ui:setVisible(true)
    ui:addToUIManager()

    AmmoPriorityUI.instance = ui

    local playerNum = player:getPlayerNum()
    if getJoypadData(playerNum) then
        setJoypadFocus(playerNum, ui)
    end
end

-----------------------------------------------------------
-- Lifecycle
-----------------------------------------------------------
function AmmoPriorityUI:initialise()
    ISPanelJoypad.initialise(self)
end

function AmmoPriorityUI:createSidePanel(x, y, width, height, title, doDrawItem)
    local panel = ISPanel:new(x, y, width, height)
    panel:initialise()
    panel:instantiate()
    panel.backgroundColor = { r = 0.1, g = 0.1, b = 0.1, a = 0.8 }
    panel.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
    self:addChild(panel)

    local titleLabel = ISLabel:new(width / 2, UI_BORDER_SPACING, FONT_HGT_SMALL, title, 1, 1, 1, 1, UIFont.Small, true)
    titleLabel.center = true
    titleLabel:initialise()
    titleLabel:instantiate()
    panel:addChild(titleLabel)

    local list = ISScrollingListBox:new(5, UI_BORDER_SPACING + FONT_HGT_SMALL + 5, width - 10,
        height - FONT_HGT_SMALL - UI_BORDER_SPACING * 2 - 5)
    list:initialise()
    list:instantiate()
    list.itemheight = BUTTON_HGT
    list.selected = 0
    list.font = UIFont.Small
    list.doDrawItem = doDrawItem
    list.backgroundColor = { r = 0.05, g = 0.05, b = 0.05, a = 0.9 }
    list.borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 }
    panel:addChild(list)

    return panel, list
end

function AmmoPriorityUI:createControlButton(x, y, width, text, internal)
    local button = ISButton:new(x, y, width, BUTTON_HGT, text, self, AmmoPriorityUI.onButton)
    button.internal = internal
    button:initialise()
    button:instantiate()
    button.borderColor = { r = 0.7, g = 0.7, b = 0.7, a = 0.5 }
    self:addChild(button)
    return button
end

function AmmoPriorityUI:createChildren()
    ISPanelJoypad.createChildren(self)

    local y = UI_BORDER_SPACING

    self.titleLabel = ISLabel:new(self.width / 2, y, FONT_HGT_MEDIUM,
        getText("IGUI_AmmoPriority_Title"), 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel.center = true
    self.titleLabel:initialise()
    self.titleLabel:instantiate()
    self:addChild(self.titleLabel)

    y = y + FONT_HGT_MEDIUM + UI_BORDER_SPACING

    local familyWidth = 170
    local panelHeight = 220

    self.familyPanel, self.familyList = self:createSidePanel(UI_BORDER_SPACING, y, familyWidth, panelHeight,
        getText("IGUI_AmmoPriority_Calibers"), AmmoPriorityUI.doDrawFamilyItem)
    self.familyList:setOnMouseDownFunction(self, AmmoPriorityUI.onFamilySelected)

    local bulletX = self.familyPanel:getRight() + UI_BORDER_SPACING
    self.bulletPanel, self.bulletList = self:createSidePanel(bulletX, y, self.width - bulletX - UI_BORDER_SPACING,
        panelHeight, getText("IGUI_AmmoPriority_Order"), AmmoPriorityUI.doDrawBulletItem)
    self.bulletList:setOnMouseDownFunction(self, AmmoPriorityUI.onBulletSelected)

    y = self.familyPanel:getBottom() + UI_BORDER_SPACING

    self.hintLabel = ISLabel:new(self.width / 2, y, FONT_HGT_SMALL, getText("IGUI_AmmoPriority_Hint"),
        0.6, 0.6, 0.6, 1, UIFont.Small, true)
    self.hintLabel.center = true
    self.hintLabel:initialise()
    self.hintLabel:instantiate()
    self:addChild(self.hintLabel)

    y = y + FONT_HGT_SMALL + UI_BORDER_SPACING

    local controlWidth = (self.width - UI_BORDER_SPACING * 5) / 4
    self.btnTop = self:createControlButton(UI_BORDER_SPACING, y, controlWidth,
        getText("IGUI_AmmoPriority_Top"), "TOP")
    self.btnUp = self:createControlButton(self.btnTop:getRight() + UI_BORDER_SPACING, y, controlWidth,
        getText("IGUI_AmmoPriority_Up"), "UP")
    self.btnDown = self:createControlButton(self.btnUp:getRight() + UI_BORDER_SPACING, y, controlWidth,
        getText("IGUI_AmmoPriority_Down"), "DOWN")
    self.btnReset = self:createControlButton(self.btnDown:getRight() + UI_BORDER_SPACING, y, controlWidth,
        getText("IGUI_AmmoPriority_Reset"), "RESET")
    self.btnReset:setTooltip(getText("IGUI_AmmoPriority_ResetTooltip"))

    y = self.btnTop:getBottom() + UI_BORDER_SPACING

    self.btnClose = ISButton:new(UI_BORDER_SPACING, y, self.width - UI_BORDER_SPACING * 2, BUTTON_HGT,
        getText("UI_Close"), self, AmmoPriorityUI.onButton)
    self.btnClose.internal = "CLOSE"
    self.btnClose:initialise()
    self.btnClose:instantiate()
    self.btnClose:enableCancelColor()
    self:addChild(self.btnClose)

    self:setHeight(self.btnClose:getBottom() + UI_BORDER_SPACING)

    self:populateFamilyList(self.initialFamily)
end

-----------------------------------------------------------
-- Populate lists
-----------------------------------------------------------
function AmmoPriorityUI:populateFamilyList(selectFamily)
    self.familyList:clear()

    local families = {}
    for family, bullets in pairs(Ammo.AmmoFamilies) do
        local known = false
        for _, entry in ipairs(bullets) do
            if hasItemScript(entry.type) then
                known = true
                break
            end
        end
        if known then
            families[#families + 1] = family
        end
    end
    table.sort(families, function(a, b) return string.lower(a) < string.lower(b) end)

    for _, family in ipairs(families) do
        self.familyList:addItem(family, { family = family, count = 0 })
    end

    if #self.familyList.items == 0 then
        self.selectedFamily = nil
        self.hintLabel:setName(getText("IGUI_AmmoPriority_Empty"))
        self:populateBulletList()
        return
    end

    local row = 1
    for i, listItem in ipairs(self.familyList.items) do
        if listItem.item.family == selectFamily then
            row = i
        end
    end
    self.familyList.selected = row
    self.familyList:ensureVisible(row)
    self.selectedFamily = self.familyList.items[row].item.family
    self:populateBulletList()
end

function AmmoPriorityUI:populateBulletList(selectType)
    self.bulletList:clear()

    if self.selectedFamily then
        for _, bulletType in ipairs(Ammo.GetOrderedBulletTypesForFamily(self.player, self.selectedFamily)) do
            local script = getScriptManager():FindItem(bulletType)
            if script then
                self.bulletList:addItem(script:getDisplayName(), {
                    ammoTypeKey = bulletType,
                    texture = script:getNormalTexture(),
                    count = 0,
                })
            end
        end
    end

    local row = 1
    for i, listItem in ipairs(self.bulletList.items) do
        if listItem.item.ammoTypeKey == selectType then
            row = i
        end
    end
    self.bulletList.selected = row
    self.bulletList:ensureVisible(row)

    self:refreshCounts()
    self:updateButtons()
end

function AmmoPriorityUI:refreshCounts()
    local inventory = self.player:getInventory()

    for _, listItem in ipairs(self.bulletList.items) do
        listItem.item.count = inventory:getCountTypeRecurse(listItem.item.ammoTypeKey)
    end

    for _, listItem in ipairs(self.familyList.items) do
        local total = 0
        for _, entry in ipairs(Ammo.AmmoFamilies[listItem.item.family]) do
            total = total + inventory:getCountTypeRecurse(entry.type)
        end
        listItem.item.count = total
    end
end

-----------------------------------------------------------
-- Selection
-----------------------------------------------------------
function AmmoPriorityUI:onFamilySelected(familyData)
    if familyData.family == self.selectedFamily then return end
    self.selectedFamily = familyData.family
    self:populateBulletList()
end

function AmmoPriorityUI:onBulletSelected(bulletData)
    self:updateButtons()
end

function AmmoPriorityUI:selectFamilyRow(row)
    if row < 1 or row > #self.familyList.items then return end
    self.familyList.selected = row
    self.familyList:ensureVisible(row)
    self:onFamilySelected(self.familyList.items[row].item)
end

function AmmoPriorityUI:selectBulletRow(row)
    if row < 1 or row > #self.bulletList.items then return end
    self.bulletList.selected = row
    self.bulletList:ensureVisible(row)
    self:updateButtons()
end

function AmmoPriorityUI:getSelectedBulletType()
    local listItem = self.bulletList.items[self.bulletList.selected]
    return listItem and listItem.item.ammoTypeKey
end

-----------------------------------------------------------
-- Reordering
-----------------------------------------------------------
function AmmoPriorityUI:moveSelected(direction)
    local items = self.bulletList.items
    local from = self.bulletList.selected
    if from < 1 or from > #items then return end

    local to = from
    if direction == "TOP" then
        to = 1
    elseif direction == "UP" then
        to = from - 1
    elseif direction == "DOWN" then
        to = from + 1
    end
    if to < 1 or to > #items or to == from then return end

    table.insert(items, to, table.remove(items, from))
    self.bulletList.selected = to
    self.bulletList:ensureVisible(to)

    local ordered = {}
    for _, listItem in ipairs(items) do
        ordered[#ordered + 1] = listItem.item.ammoTypeKey
    end
    Ammo.SetReloadPreferenceForFamily(self.player, self.selectedFamily, ordered)

    self:onOrderChanged()
end

function AmmoPriorityUI:resetOrder()
    if not self.selectedFamily then return end
    Ammo.ClearReloadPreferenceForFamily(self.player, self.selectedFamily)
    self:populateBulletList(self:getSelectedBulletType())
    self:onOrderChanged()
end

function AmmoPriorityUI:onOrderChanged()
    self:updateButtons()
    if AmmoLoaderUI.instance then
        AmmoLoaderUI.instance:onAmmoPreferenceChanged(self.selectedFamily)
    end
end

function AmmoPriorityUI:updateButtons()
    local count = #self.bulletList.items
    local selected = self.bulletList.selected
    local canMove = count > 1 and selected >= 1 and selected <= count

    self.btnTop:setEnable(canMove and selected > 1)
    self.btnUp:setEnable(canMove and selected > 1)
    self.btnDown:setEnable(canMove and selected < count)

    local preference = Ammo.GetReloadPreferenceForFamily(self.player, self.selectedFamily)
    self.btnReset:setEnable(preference ~= nil and #preference > 0)
end

-----------------------------------------------------------
-- Draw list items
-----------------------------------------------------------
function AmmoPriorityUI.doDrawFamilyItem(self, y, item, alt)
    local familyData = item.item

    if self.selected == item.index then
        self:drawRect(0, y, self.width, self.itemheight, 0.3, 0.3, 0.5, 0.8)
    elseif alt then
        self:drawRect(0, y, self.width, self.itemheight, 0.1, 0.1, 0.1, 0.1)
    end

    local textY = y + (self.itemheight - FONT_HGT_SMALL) / 2
    local scrollbarWidth = self.vscroll and self.vscroll:getWidth() or 0

    local countText = "x" .. familyData.count
    local countX = self.width - scrollbarWidth - getTextManager():MeasureStringX(UIFont.Small, countText) - 5
    if familyData.count > 0 then
        self:drawText(countText, countX, textY, 0.5, 1, 0.5, 1, UIFont.Small)
    else
        self:drawText(countText, countX, textY, 0.5, 0.5, 0.5, 1, UIFont.Small)
    end

    self:drawText(fitText(item.text, math.max(0, countX - 11)), 5, textY, 1, 1, 1, 1, UIFont.Small)

    return y + self.itemheight
end

function AmmoPriorityUI.doDrawBulletItem(self, y, item, alt)
    local ammoData = item.item

    if self.selected == item.index then
        self:drawRect(0, y, self.width, self.itemheight, 0.3, 0.3, 0.5, 0.8)
    elseif alt then
        self:drawRect(0, y, self.width, self.itemheight, 0.1, 0.1, 0.1, 0.1)
    end

    local textY = y + (self.itemheight - FONT_HGT_SMALL) / 2
    local textX = 5
    local scrollbarWidth = self.vscroll and self.vscroll:getWidth() or 0

    self:drawText(item.index .. ".", textX, textY, 1, 1, 0.5, 1, UIFont.Small)
    textX = textX + getTextManager():MeasureStringX(UIFont.Small, #self.items .. ".") + 5

    if ammoData.texture then
        local iconSize = self.itemheight - 4
        self:drawTextureScaled(ammoData.texture, textX, y + 2, iconSize, iconSize, 1, 1, 1, 1)
        textX = textX + iconSize + 4
    end

    local countText = "x" .. ammoData.count
    local countX = self.width - scrollbarWidth - getTextManager():MeasureStringX(UIFont.Small, countText) - 5
    if ammoData.count > 0 then
        self:drawText(countText, countX, textY, 0.5, 1, 0.5, 1, UIFont.Small)
        self:drawText(fitText(item.text, math.max(0, countX - textX - 6)), textX, textY, 1, 1, 1, 1, UIFont.Small)
    else
        self:drawText(countText, countX, textY, 1, 0.4, 0.4, 1, UIFont.Small)
        self:drawText(fitText(item.text, math.max(0, countX - textX - 6)), textX, textY, 1, 0.4, 0.4, 1, UIFont.Small)
    end

    return y + self.itemheight
end

-----------------------------------------------------------
-- Button handlers
-----------------------------------------------------------
function AmmoPriorityUI:onButton(button)
    if button.internal == "CLOSE" then
        self:close()
    elseif button.internal == "RESET" then
        self:resetOrder()
    else
        self:moveSelected(button.internal)
    end
end

-----------------------------------------------------------
-- Update loop
-----------------------------------------------------------
function AmmoPriorityUI:update()
    ISPanelJoypad.update(self)

    self.countTicks = self.countTicks + 1
    if self.countTicks >= COUNT_REFRESH_TICKS then
        self.countTicks = 0
        self:refreshCounts()
    end
end

-----------------------------------------------------------
-- Render
-----------------------------------------------------------
function AmmoPriorityUI:prerender()
    ISPanelJoypad.prerender(self)
    self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g,
        self.backgroundColor.b)
    self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g,
        self.borderColor.b)
end

-----------------------------------------------------------
-- Close
-----------------------------------------------------------
function AmmoPriorityUI:close()
    AmmoPriorityUI.instance = nil

    local playerNum = self.player:getPlayerNum()
    if JoypadState.players[playerNum + 1] then
        setJoypadFocus(playerNum, AmmoLoaderUI.instance)
    end

    self:setVisible(false)
    self:removeFromUIManager()
end

-----------------------------------------------------------
-- Joypad support
-----------------------------------------------------------
function AmmoPriorityUI:onGainJoypadFocus(joypadData)
    ISPanelJoypad.onGainJoypadFocus(self, joypadData)
    self:setISButtonForA(self.btnUp)
    self:setISButtonForX(self.btnDown)
    self:setISButtonForY(self.btnTop)
    self:setISButtonForB(self.btnClose)
end

function AmmoPriorityUI:onJoypadDown(button, joypadData)
    if button == Joypad.DPadUp then
        self:selectBulletRow(self.bulletList.selected - 1)
    elseif button == Joypad.DPadDown then
        self:selectBulletRow(self.bulletList.selected + 1)
    elseif button == Joypad.DPadLeft then
        self:selectFamilyRow(self.familyList.selected - 1)
    elseif button == Joypad.DPadRight then
        self:selectFamilyRow(self.familyList.selected + 1)
    else
        ISPanelJoypad.onJoypadDown(self, button, joypadData)
    end
end

-----------------------------------------------------------
-- Constructor
-----------------------------------------------------------
function AmmoPriorityUI:new(x, y, width, height, player, family)
    local o = ISPanelJoypad.new(self, x, y, width, height)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
    o.moveWithMouse = true
    o.player = player
    o.playerNum = player:getPlayerNum()
    o.initialFamily = family
    o.selectedFamily = nil
    o.countTicks = 0
    return o
end
