--- === Scooch ===
---
--- Auto-tiling for Stage Manager. Arranges the windows on your current stage by how
--- many there are, and leaves the ones in the strip alone.
---
---   1 window    three quarters of the width, centered, until you size it yourself
---   2 windows   halves
---   3 windows   one large and two small, or three columns; each stage remembers which
---   4 windows   four quarters
---   5 or more   the same four spots, with the rest layered at the bottom left
---
--- Drag a window by its title bar and drop it on another to swap the two. With three,
--- drop one on the line between left and right for columns, or, in columns, on the
--- bottom of another to stack them.
---
--- In ~/.hammerspoon/init.lua:
---   hs.loadSpoon("Scooch"):bindHotkeys(spoon.Scooch.defaultHotkeys):start()
---
--- Home: https://github.com/officialerictm/scooch

local Scooch = {
    name = "Scooch",
    version = "1.0.0",
    author = "Eric Martin",
    license = "MIT - https://opensource.org/licenses/MIT",
    homepage = "https://github.com/officialerictm/scooch",
}
Scooch.__index = Scooch

---------------------------------------------------------------- settings
-- To change one, set it in your init.lua before start(), for example:
--   spoon.Scooch.moveTime = 0.2

--- Scooch.defaults
--- What the settings window starts from and Reset to Defaults goes back to. Choices
--- made in that window are remembered and win over these.
Scooch.defaults = {
    gap = 8,            -- space between windows, 0 to 40
    edge = 8,           -- space around the edges of the screen, 0 to 40
    size = 75,          -- a window on its own: how much room it takes, 30 to 100 percent
    shape = "full",     -- and its shape: "full" (height), "5:4", "4:3", "square" or "wide"
    three = "big",      -- three windows: "big" (one large, two small) or "columns"
    peek = true,        -- resting the pointer at the strip's edge moves windows aside to show it
    room = false,       -- true always keeps windows clear of the strip
}

--- Scooch.moveTime
--- Seconds a move takes. 0 turns the animation off.
Scooch.moveTime = 0.3

--- Scooch.leftShare
--- The left side's width to start with, as a share of the screen.
Scooch.leftShare = 0.5

--- Scooch.showTarget
--- While you drag a window, show what letting go would do.
Scooch.showTarget = true

--- Scooch.leaveAlone
--- Apps that are never arranged, by bundle ID.
Scooch.leaveAlone = {
    ["com.apple.systempreferences"] = true,
    ["org.hammerspoon.Hammerspoon"] = true,
}

--- Scooch.resizeOnce
--- Apps that flicker while changing size, by bundle ID. They glide, but take their new
--- size in one step. For example: spoon.Scooch.resizeOnce["com.example.app"] = true
Scooch.resizeOnce = {}

--- Scooch.edgeZone, Scooch.restTime, Scooch.leaveTime, Scooch.showTime
--- How close to the screen's edge, in points, counts as resting there; how many seconds
--- the pointer rests before windows move aside; how long it's away before they come
--- back; and how long Show the Strip lasts.
Scooch.edgeZone = 24
Scooch.restTime = 0.3
Scooch.leaveTime = 0.6
Scooch.showTime = 8

--- Scooch.defaultHotkeys
--- For bindHotkeys(). Leave that call out if you'd rather have no shortcuts.
Scooch.defaultHotkeys = {
    main     = { { "alt", "shift" }, "return" },        -- the window you're in becomes the main one
    wider    = { { "alt", "shift" }, "l" },             -- left side wider
    narrower = { { "alt", "shift" }, "h" },             -- left side narrower
    show     = { { "alt", "shift" }, "i" },             -- show what Scooch sees
    pause    = { { "ctrl", "alt", "shift" }, "t" },     -- arranging off or on
}
---------------------------------------------------------------- end of settings

local LINE_REACH = 50                 -- how close to the line between left and right counts as on it
local BOTTOM_PART = 0.3               -- how much of a column, from the bottom, counts as its bottom
local STICKY = 15                     -- how much further you must go to leave either one again
local STEP = 0.05                     -- how far the wider and narrower keys move the line
local MIN_SHARE, MAX_SHARE = 0.25, 0.85
local MIN_COLUMN = 0.15               -- no column gets narrower than this share by dragging or by key
local TITLE_ZONE = 10                 -- the edge zone beside a window's title bar, clear of its buttons
local STRIP_WIDTH = 190               -- the strip's width, until it can be measured

local LOOK_EVERY = 0.15               -- seconds between looks at the window list
local MOUSE_EVERY = 0.05              -- seconds between looks at the mouse button
local FRAME_TIME = 1 / 60
local REAL_DRAG = 10                  -- points the mouse must travel before it counts as a drag
local TRIES = 8                       -- looks before settling for "can't tell"

local SAVED_AS = "scooch"             -- the names Hammerspoon keeps the settings
local STAGES_AS = "scooch.stages"     -- and each stage's own choice under
local STAGES_KEPT = 60
local SHAPES = { full = 0, ["5:4"] = 5 / 4, ["4:3"] = 4 / 3, square = 1, wide = 16 / 9 }

-- Fills in anything missing and reins in anything out of range.
local function tidy(given)
    given = type(given) == "table" and given or {}
    local function number(name, low, high)
        local n = tonumber(given[name])
        if not n or n ~= n then n = Scooch.defaults[name] end
        return math.floor(math.min(high, math.max(low, n)) + 0.5)
    end
    local function yes(name)
        if type(given[name]) == "boolean" then return given[name] end
        return Scooch.defaults[name]
    end
    return {
        gap = number("gap", 0, 40), edge = number("edge", 0, 40), size = number("size", 30, 100),
        shape = SHAPES[given.shape] and given.shape or Scooch.defaults.shape,
        room = yes("room"), peek = yes("peek"),
        three = (given.three == "big" or given.three == "columns") and given.three or Scooch.defaults.three,
    }
end
local set                             -- the settings in use

local share = 0.5                     -- the left side's width now
local columnShares = { 1 / 3, 1 / 3, 1 / 3 }
local paused = false
local lastPicture, handledPicture     -- the window list as text: at the last look, and when last dealt with
local lastShown = {}                  -- window id -> its line in that picture
local tries, steady, needed = 0, 0, 2 -- looks at this picture; how many were alike; how many must be
local wanted = false                  -- a key asked for a rearrange that hasn't happened yet
local moving                          -- the animation under way, if any
local drag                            -- while the mouse is down: { from, rest, at, id, on, looks, action, armed }
local drop                            -- a window just let go: { id, action, wait }
local place, nextPlace = {}, 1        -- window id -> its place in line; the lowest on a stage is main
local wide = {}                       -- the same for width, learned in columns
local tellIfTight = false             -- columns were just asked for, so say so if they don't fit
local tall = {}                       -- window id -> the least height it takes, once it has refused less
local rested = {}                     -- window id -> { spot, frame }: the spot it was given, and where it came to rest
local solo = {}                       -- window id -> { frame, area }: the size you gave it when it was on its own
local arranged = {}                   -- screen id -> { key, ids, wins, apps, columns, area, spots, passes, frames (nil until seen), pids }
local status = "Hasn't looked yet."
local onStage = {}                    -- window id -> how it was drawn, for all on a stage at the last proper look
local strip = {}                      -- screen id -> { out, reach, width, seen }: Stage Manager's strip there
local heldAt, disturbed = -99, false  -- when we last kept still for the strip, and whether we have since a proper look
local peek                            -- windows are aside for the strip: { screen, manual, ends, leftAt }
local restingSince, peekReady         -- since when the pointer has been at the edge, and whether it may count
local touched = false                 -- you've dragged something since then

local function near(a, b, slack) return math.abs(a - b) <= slack end

local function sameFrame(a, b, slack)
    return near(a.x, b.x, slack) and near(a.y, b.y, slack) and near(a.w, b.w, slack) and near(a.h, b.h, slack)
end

local function inside(point, f)
    return point.x >= f.x and point.x < f.x + f.w and point.y >= f.y and point.y < f.y + f.h
end

-- Where each of `count` windows goes, main first. `needs` holds the least height
-- of any window known to refuse less; the line across its column moves to fit it.
function Scooch._spots(count, area, leftShare, needs)
    needs = needs or {}
    local function round(n) return math.floor(n + 0.5) end
    local left, top = round(area.x) + set.edge, round(area.y) + set.edge
    local right, bottom = round(area.x + area.w) - set.edge, round(area.y + area.h) - set.edge
    local before = math.floor(set.gap / 2)     -- how much of a gap falls before its line
    local after = set.gap - before

    local split = round(left + (right - left) * leftShare)
    local function line(upper, lowerFrom, lowerTo)
        local at, lower = math.max(round((top + bottom) / 2), top + (needs[upper] or 0) + before), 0
        for i = lowerFrom, lowerTo do lower = math.max(lower, needs[i] or 0) end
        return math.min(at, bottom - lower - after)    -- if both can't fit, the lower one stays on screen
    end
    local function box(x1, x2, y1, y2) return { x = x1, y = y1, w = x2 - x1, h = y2 - y1 } end

    if count == 1 then
        local ratio, w, h = SHAPES[set.shape], (right - left) * set.size / 100, bottom - top
        if ratio > 0 then               -- the largest box of that shape that fits, scaled to size
            w = math.min(right - left, h * ratio) * set.size / 100
            h = w / ratio
        end
        w, h = round(w), round(h)
        local x, y = left + math.floor((right - left - w) / 2), top + math.floor((bottom - top - h) / 2)
        return { box(x, x + w, y, y + h) }
    end
    local leftLine, rightLine = line(1, 4, count), line(2, 3, 3)
    local four = {
        box(left, split - before, top, count > 3 and leftLine - before or bottom),
        box(split + after, right, top, count > 2 and rightLine - before or bottom),
        box(split + after, right, rightLine + after, bottom),
        box(left, split - before, leftLine + after, bottom),
    }
    local spots = {}
    for i = 1, count do spots[i] = four[math.min(i, 4)] end
    return spots
end

-- Three full-height columns, or nil if they can't all have the width they need.
function Scooch._columns(area, shares, needs)
    local left, top = math.floor(area.x + 0.5) + set.edge, math.floor(area.y + 0.5) + set.edge
    local right, bottom = math.floor(area.x + area.w + 0.5) - set.edge, math.floor(area.y + area.h + 0.5) - set.edge
    local room = right - left - 2 * set.gap
    if (needs[1] or 0) + (needs[2] or 0) + (needs[3] or 0) > room then return nil end

    -- Give any column that needs more than its share what it needs, and split the rest.
    local width, fixed = {}, {}
    repeat
        local free, sharesLeft, changed = room, 0, false
        for i = 1, 3 do
            if fixed[i] then free = free - width[i] else sharesLeft = sharesLeft + shares[i] end
        end
        for i = 1, 3 do
            if not fixed[i] then
                width[i] = free * shares[i] / sharesLeft
                if needs[i] and needs[i] > width[i] then width[i], fixed[i], changed = needs[i], true, true break end
            end
        end
    until not changed

    local spots, x = {}, left
    for i = 1, 3 do
        local from, to = math.floor(x + 0.5), i == 3 and right or math.floor(x + width[i] + 0.5)
        spots[i] = { x = from, y = top, w = to - from, h = bottom - top }
        x = x + width[i] + set.gap
    end
    return spots
end

-- What each stage of three was last switched to, newest last. A stage is known by
-- the apps on it, so its choice outlives its windows, and only app names are kept.
local stages = {}
for _, s in ipairs(type(hs.settings.get(STAGES_AS)) == "table" and hs.settings.get(STAGES_AS) or {}) do
    if type(s) == "table" and type(s.apps) == "string" and (s.three == "big" or s.three == "columns") then
        stages[#stages + 1] = { apps = s.apps, three = s.three }
    end
end

local function wantsColumns(apps)
    for _, s in ipairs(stages) do if s.apps == apps then return s.three == "columns" end end
    return set.three == "columns"
end

local function remember(apps, three)
    for i, s in ipairs(stages) do if s.apps == apps then table.remove(stages, i) break end end
    stages[#stages + 1] = { apps = apps, three = three }
    if #stages > STAGES_KEPT then table.remove(stages, 1) end
    hs.settings.set(STAGES_AS, stages)
end

-- What the window server shows: ordinary windows only, plus the frames of Stage
-- Manager's own. Cheap, and it asks no app anything.
local function look()
    local windows, boxes, parts, lines = {}, {}, {}, {}
    for _, w in ipairs(hs.window.list(true) or {}) do
        local b = w.kCGWindowBounds
        if w.kCGWindowOwnerName == "WindowManager" then
            -- It keeps a few 1x1 windows even when the strip is empty.
            if b and b.Width >= 20 and b.Height >= 20 then boxes[#boxes + 1] = { x = b.X, y = b.Y, w = b.Width, h = b.Height } end
        elseif w.kCGWindowLayer == 0 and b and (w.kCGWindowAlpha or 1) > 0 then
            local id = w.kCGWindowNumber
            windows[#windows + 1] = {
                id = id, depth = #windows,        -- the list runs from front to back
                pid = w.kCGWindowOwnerPID, owner = w.kCGWindowOwnerName or "?",
                shown = { x = b.X, y = b.Y, w = b.Width, h = b.Height },
            }
            lines[id] = string.format("%d:%.0f,%.0f,%.0f,%.0f", id, b.X, b.Y, b.Width, b.Height)
            parts[#parts + 1] = lines[id]
        end
    end
    table.sort(parts)      -- so that switching between windows doesn't count as a change
    return windows, boxes, table.concat(parts, ";"), lines
end

local function clock() return hs.timer.absoluteTime() / 1e9 end

-- The strip is on the left, or on the right when the Dock is on the left.
local stripOnRight, dockReadAt = false, -99
local function readDock()
    if clock() - dockReadAt < 30 then return end
    dockReadAt = clock()
    local ok, dock = pcall(hs.plist.read, os.getenv("HOME") .. "/Library/Preferences/com.apple.dock.plist")
    if ok and type(dock) == "table" then stripOnRight = dock.orientation == "left" end
end

-- Follows the strip on each screen from the frames of Stage Manager's own windows:
-- whether it's out, how far it reaches in from the edge, and how wide it is.
local function followStrip(boxes)
    readDock()
    local now = clock()
    for _, screen in ipairs(hs.screen.allScreens()) do
        local full, id = screen:fullFrame(), screen:id()
        local s = strip[id] or { seen = -99 }
        strip[id] = s
        s.out, s.reach = false, 0
        local near1, far, any = math.huge, 0, false
        for _, b in ipairs(boxes) do
            -- Distances in from the strip's edge of this screen. Tucked away, they're below zero.
            local from = stripOnRight and full.x + full.w - b.x - b.w or b.x - full.x
            local middle = from + b.w / 2
            if middle > -300 and middle < 300 and b.y + b.h / 2 >= full.y and b.y + b.h / 2 < full.y + full.h then
                any = true
                near1, far = math.min(near1, from), math.max(far, from + b.w)
                if middle >= 0 then s.out, s.reach = true, math.max(s.reach, from + b.w) end
            end
        end
        if any then
            s.seen = now
            -- Measured only when it's fully out, and never shrunk, so windows don't keep shifting.
            if s.out and near1 >= 0 then s.width = math.max(s.width or 0, math.min(280, math.ceil((far + 12) / 10) * 10)) end
        end
    end
end

-- The part of a screen that windows may use.
local function usable(screen)
    local a, s = screen:frame(), strip[screen:id()]
    local aside = peek ~= nil and peek.screen == screen:id()
    if not aside and not (set.room and s and clock() - s.seen <= 1.5) then return a end
    local full = screen:fullFrame()
    local width = s and s.width or STRIP_WIDTH
    local left, right = a.x, a.x + a.w
    if stripOnRight then right = math.min(right, full.x + full.w - width) else left = math.max(left, full.x + width) end
    return { x = left, y = a.y, w = right - left, h = a.h }
end

-- The screen a point is on, and how far in from the strip's edge of it. Some
-- pointers land a hair outside every screen, so near enough will do.
local function fromEdge(at)
    local best
    for _, screen in ipairs(hs.screen.allScreens()) do
        local f = screen:fullFrame()
        if inside(at, f) then best = screen break end
        if inside(at, { x = f.x - 5, y = f.y - 5, w = f.w + 10, h = f.h + 10 }) then best = best or screen end
    end
    if not best then return nil, math.huge end
    local full = best:fullFrame()
    return best, math.max(0, stripOnRight and full.x + full.w - 1 - at.x or at.x - full.x)
end

local function overStrip(at)
    local screen, from = fromEdge(at)
    local s = screen and strip[screen:id()]
    return s ~= nil and s.out and from <= s.reach + 24, screen, from
end

-- Whether a window has joined or left a stage since the last proper look. Judged
-- by how windows are drawn, so it asks no app anything.
local function stageChanged(windows)
    local drawn = {}
    for _, w in ipairs(windows) do
        drawn[w.id] = w.shown
        if not onStage[w.id] and w.shown.w >= 260 and w.shown.h >= 160 then return true end
    end
    for id, size in pairs(onStage) do
        if not drawn[id] or drawn[id].w < size.w * 0.5 then return true end
    end
    return false
end

-- True while you're reaching for the strip or using it, which is no time to touch
-- any window. Picking something from it changes the stage, and that ends the wait.
local function reachingForStrip(windows)
    local now, over, _, from = clock(), overStrip(hs.mouse.absolutePosition())
    if over or from <= 3 then heldAt = now end
    if now - heldAt > 0.8 then return false end      -- a moment for it to slide in or out
    return not stageChanged(windows)
end

-- The ids of the windows that Stage Manager says are in its strip.
local function stripIds()
    local ids = {}
    local app = hs.application.applicationsForBundleID("com.apple.WindowManager")[1]
    if not app then return ids end
    local manager = hs.axuielement.applicationElementForPID(app:pid())
    if not manager then return ids end
    manager:setTimeout(0.2)
    for _, group in ipairs(manager:childrenWithRole("AXGroup")) do
        for _, list in ipairs(group:childrenWithRole("AXList")) do
            for _, button in ipairs(list:childrenWithRole("AXButton")) do
                for _, id in ipairs(button:attributeValue("AXWindowsIDs") or {}) do ids[id] = true end
            end
        end
    end
    return ids
end

-- Sorts the windows into stage and strip. A window on the stage is drawn at its
-- real size. One in the strip is drawn small, though its app still reports the
-- real size. Returns nil and a reason if any window fits neither.
local function sort(windows, boxes, lastTry)
    local strip = stripIds()
    local anyStrip = next(strip) ~= nil
    local stage, inStrip = {}, {}
    local byPid = {}

    for _, w in ipairs(windows) do
        if not byPid[w.pid] then
            byPid[w.pid] = {}
            local app = hs.application.applicationForPID(w.pid)
            if app and app:kind() >= 0 then
                for _, win in ipairs(app:allWindows()) do
                    local id = win:id()
                    if id then byPid[w.pid][id] = win end
                end
            end
        end
        local win = byPid[w.pid][w.id]
        if win then
            local real = win:frame()
            local drawnReal = sameFrame(w.shown, real, 4)
            local drawnSmall = w.shown.w < real.w * 0.6 and w.shown.h < real.h * 0.6
            if strip[w.id] and (drawnSmall or lastTry) then
                inStrip[#inStrip + 1] = w
            elseif strip[w.id] then
                return nil, w.owner .. " is listed in the strip but drawn full size"
            elseif drawnSmall then
                inStrip[#inStrip + 1] = w
            elseif not drawnReal then
                return nil, w.owner .. " is drawn at a size that fits neither the stage nor the strip"
            else
                w.win, w.frame = win, real
                stage[#stage + 1] = w
            end
        elseif not lastTry and w.shown.w >= 200 and w.shown.h >= 200 then
            return nil, w.owner .. " hasn't described its window yet"
        end
    end

    -- Stage Manager is showing a strip, yet nothing looks like it's in it.
    if #boxes >= 2 and not anyStrip and #inStrip == 0 then
        return nil, "Stage Manager shows a strip, but I can't see which windows are in it"
    end
    return stage, inStrip
end

local function arrangeable(w)
    if not w.win:isStandard() or w.win:isFullScreen() then return false end
    local app = w.win:application()
    w.app = app and app:bundleID() or ""
    if not app or Scooch.leaveAlone[w.app] then return false end
    local element = hs.axuielement.windowElement(w.win)
    return element ~= nil and element:isAttributeSettable("AXSize") == true
end

local function giveNewPlaces(stage, inStrip, previous)
    local here, new = {}, {}
    for _, w in ipairs(inStrip) do here[w.id] = true end
    for _, w in ipairs(stage) do here[w.id] = true end
    for _, w in ipairs(stage) do if not place[w.id] then new[#new + 1] = w end end
    table.sort(new, function(a, b)
        if a.frame.x ~= b.frame.x then return a.frame.x < b.frame.x end
        if a.frame.y ~= b.frame.y then return a.frame.y < b.frame.y end
        return a.id < b.id
    end)
    for _, w in ipairs(new) do
        -- Switching tabs swaps one window for another in the same spot. Keep its place.
        if previous and previous.frames then
            for _, id in ipairs(previous.ids) do
                if not here[id] and place[id] and previous.pids[id] == w.pid
                    and sameFrame(previous.frames[id], w.frame, 4) then
                    place[w.id], place[id] = place[id], nil
                    break
                end
            end
        end
        if not place[w.id] then place[w.id], nextPlace = nextPlace, nextPlace + 1 end
    end
end

-- If the edge between left and right was dragged, returns the new share.
local function draggedShare(was, stage)
    if #stage < 2 then return nil end
    for i, w in ipairs(stage) do
        local old, new = was.frames[w.id], w.frame
        if old and near(old.y, new.y, 4) and near(old.h, new.h, 4) then
            local onLeft = i == 1 or i > 3
            local split
            if onLeft and near(old.x, new.x, 4) and not near(old.w, new.w, 10) then
                split = new.x + new.w + set.gap / 2
            elseif not onLeft and near(old.x + old.w, new.x + new.w, 4) and not near(old.x, new.x, 10) then
                split = new.x - set.gap / 2
            end
            if split then return (split - was.area.x - set.edge) / (was.area.w - 2 * set.edge) end
        end
    end
end

-- The same for columns: returns the three new shares.
local function draggedColumns(was, stage)
    for i, w in ipairs(stage) do
        local old, new = was.frames[w.id], w.frame
        if old and near(old.y, new.y, 4) and near(old.h, new.h, 4) then
            local room = was.area.w - 2 * set.edge - 2 * set.gap
            local rightEdge = near(old.x, new.x, 4) and not near(old.w, new.w, 10)
            local leftEdge = near(old.x + old.w, new.x + new.w, 4) and not near(old.x, new.x, 10)
            local first = rightEdge and i or i - 1          -- the column to the left of the dragged edge
            if (rightEdge or leftEdge) and first >= 1 and first <= 2 then
                local a, b = was.spots[first], was.spots[first + 1]
                local both = (a.w + b.w) / room
                local one = rightEdge and new.w / room or both - new.w / room
                one = math.min(both - MIN_COLUMN, math.max(MIN_COLUMN, one))
                local shares = {}
                for n = 1, 3 do shares[n] = was.spots[n].w / room end
                shares[first], shares[first + 1] = one, both - one
                return shares
            end
        end
    end
end

-- Compares where windows ended up with the spots they were given, and remembers
-- the height of any that came out taller. Returns true if it learned something.
local function learnHeights(was, stage)
    local learned = false
    for i, w in ipairs(stage) do
        local h = w.frame.h
        -- Close to full height means it hasn't resized yet, not that it can't.
        if h > was.spots[i].h + 4 and h <= was.area.h * 0.75 and h > (tall[w.id] or 0) + 4 then
            tall[w.id], learned = h, true
        end
    end
    return learned
end

-- Like learnHeights, for windows wider than their column. A width that hasn't
-- changed at all may only mean a slow app, so that gets one more try first.
local function learnWidths(was, stage)
    local again = false
    for i, w in ipairs(stage) do
        local width = w.frame.w
        if width > was.spots[i].w + 4 and width <= was.area.w * 0.75 and width > (wide[w.id] or 0) + 4 then
            again = true
            if was.passes > 1 or not near(width, was.widths[w.id] or 0, 2) then wide[w.id] = width end
        end
    end
    return again
end

local function setShare(value) share = math.min(MAX_SHARE, math.max(MIN_SHARE, value)) end

local function names(windows)
    local list = {}
    for i, w in ipairs(windows) do list[i] = w.owner end
    return #list > 0 and table.concat(list, ", ") or "none"
end

-- Puts every window exactly on its spot and ends the animation.
local function finishMoving()
    moving.timer:stop()
    for _, m in ipairs(moving.windows) do pcall(function() m.win:setFrame(m.to, 0) end) end
    moving = nil
    lastPicture, handledPicture = nil, nil      -- look again once they've come to rest
end

-- One step of the animation. It goes by the clock, so a slow app costs steps, not time.
local function stepMoving()
    if not moving then return end
    local done = (hs.timer.absoluteTime() / 1e9 - moving.began) / Scooch.moveTime
    -- If you press the mouse, get out of the way at once.
    if done >= 1 or hs.eventtap.checkMouseButtons().left then return finishMoving() end
    local eased = done * done * (3 - 2 * done)      -- a gentle start and a gentle stop

    for _, m in ipairs(moving.windows) do
        -- Edges, not sizes, are what glide, so an edge that shouldn't move stays exactly still.
        local function edge(k, size)
            local a, b = m.from[k] + (size and m.from[size] or 0), m.to[k] + (size and m.to[size] or 0)
            return math.floor(a + (b - a) * eased + 0.5)
        end
        local x, y = edge("x"), edge("y")
        local w, h = edge("x", "w") - x, edge("y", "h") - y
        if m.once then w, h = m.w, m.h end
        local resize = w ~= m.w or h ~= m.h
        local started = hs.timer.absoluteTime() / 1e9
        -- An app that is slow to redraw gets fewer steps, spread over the same time.
        if not resize or started >= m.ready then
            pcall(function()
                if x ~= m.x or y ~= m.y then
                    m.x, m.y = x, y
                    m.win:_setTopLeft({ x = x, y = y })
                end
                if resize then
                    m.w, m.h = w, h
                    m.win:_setSize({ w = w, h = h })
                    local ended = hs.timer.absoluteTime() / 1e9
                    m.ready = ended + (ended - started)
                end
            end)
        end
    end
end

-- Moves all the windows together. `moves` is a list of { id, win, app, from, to }.
local function moveAll(moves)
    if #moves == 0 then return end
    if Scooch.moveTime <= 0 or not moves[1].win._setTopLeft or not moves[1].win._setSize then
        for _, m in ipairs(moves) do m.win:setFrame(m.to, 0) end
        return
    end
    for _, m in ipairs(moves) do
        m.x, m.y, m.w, m.h, m.ready = m.from.x, m.from.y, m.from.w, m.from.h, 0
        if Scooch.resizeOnce[m.app] then
            m.once, m.w, m.h = true, m.to.w, m.to.h
            pcall(function() m.win:_setSize({ w = m.w, h = m.h }) end)
        end
    end
    moving = { windows = moves, began = hs.timer.absoluteTime() / 1e9 }
    moving.timer = hs.timer.new(FRAME_TIME, stepMoving, true):start()
end

-- The spots for these windows, allowing for tall and wide ones and for a size you
-- gave a lone one. Also returns whether they're columns.
local function spotsFor(ids, area, apps)
    local yours = #ids == 1 and solo[ids[1]]
    if yours and sameFrame(yours.area, area, 1) then
        local f = yours.frame
        return { { x = f.x, y = f.y, w = f.w, h = f.h } }
    end
    if #ids == 3 and wantsColumns(apps) then
        local columns = Scooch._columns(area, columnShares, { wide[ids[1]], wide[ids[2]], wide[ids[3]] })
        if columns then return columns, true end
        if tellIfTight then
            tellIfTight = false
            remember(apps, "big")
            hs.alert.show("Not enough room here for three columns")
        end
    end
    local needs = {}
    for i, id in ipairs(ids) do needs[i] = tall[id] end
    return Scooch._spots(#ids, area, share, needs), false
end

-- Which spot a point is in, or nil.
local function spotAt(point, spots)
    for i, spot in ipairs(spots) do if inside(point, spot) then return i end end
end

-- Whether x is on the line between left and right.
local function onLine(a, x, reach)
    return near(x, (a.spots[1].x + a.spots[1].w + a.spots[2].x) / 2, reach)
end

-- What dropping window `id` at this point would do, or nil for nothing:
--   { kind = "swap", to = spot, spots = { the spot } }
--   { kind = "columns" or "big", order = ids, spots = all three, mine = which is the dragged one }
--   { kind = "tight" } where columns wouldn't fit
-- `before` is the last answer, which holds on a little at the borders. `armed` is
-- false while a drag that began on the line hasn't left it yet.
function Scooch._dropAction(a, id, point, before, armed)
    local own
    for i, other in ipairs(a.ids) do if other == id then own = i end end
    if not own or not inside(point, a.area) then return nil end
    local to = spotAt(point, a.spots)
    local kept = before and before.kind

    if #a.ids == 3 and not a.columns then
        local held = kept == "columns" or kept == "tight"
        if onLine(a, point.x, LINE_REACH + (held and STICKY or 0)) then
            if not armed then return nil end
            local others = {}
            for _, other in ipairs(a.ids) do if other ~= id then others[#others + 1] = other end end
            local order = { others[1], id, others[2] }
            local spots = Scooch._columns(a.area, columnShares, { wide[order[1]], wide[order[2]], wide[order[3]] })
            if not spots then return { kind = "tight" } end
            return { kind = "columns", order = order, spots = spots, mine = 2 }
        end
    elseif #a.ids == 3 and to and to ~= own then
        local spot = a.spots[to]
        local held = kept == "big" and before.over == to
        if point.y >= spot.y + spot.h * (1 - BOTTOM_PART) - (held and STICKY or 0) then
            local order = { a.ids[6 - own - to], a.ids[to], id }        -- the third one becomes main
            local spots = Scooch._spots(3, a.area, share, { nil, tall[order[2]], tall[order[3]] })
            return { kind = "big", order = order, spots = spots, mine = 3, over = to }
        end
    end

    if not to or sameFrame(a.spots[own], a.spots[to], 1) then return nil end
    return { kind = "swap", to = to, spots = { a.spots[to] } }
end

-- Carries out what the drop called for. No action means the window just goes back.
-- Where several are layered in a spot, a swap is with the one in front.
local function applyDrop(was, stage)
    local action = drop.action
    if not action then return end
    if action.kind == "swap" then
        local front
        for i, w in ipairs(stage) do
            if sameFrame(was.spots[i], was.spots[action.to], 1) and (not front or w.depth < front.depth) then front = w end
        end
        place[drop.id], place[front.id] = place[front.id], place[drop.id]
    elseif action.kind == "tight" then
        hs.alert.show("Not enough room here for three columns")
    else
        local places = {}
        for i, id in ipairs(was.ids) do places[i] = place[id] end
        for i, id in ipairs(action.order) do place[id] = places[i] end
        remember(was.apps, action.kind)
        tellIfTight = action.kind == "columns"
    end
end

-- Returns true once the picture has been dealt with, false to look again.
local function deal(windows, boxes, lastTry, force)
    local stage, rest = sort(windows, boxes, lastTry)
    if not stage then
        status = "Leaving everything alone: " .. rest .. "."
        return false
    end

    onStage = {}
    for _, w in ipairs(stage) do onStage[w.id] = w.shown end

    local screens = {}
    for _, w in ipairs(stage) do
        if arrangeable(w) then
            local screen = w.win:screen()
            if screen then
                local id = screen:id()
                screens[id] = screens[id] or { area = usable(screen), windows = {} }
                table.insert(screens[id].windows, w)
            end
        end
    end
    for id in pairs(arranged) do if not screens[id] then arranged[id] = nil end end

    local summary, moves = {}, {}
    for id, s in pairs(screens) do
        local was = arranged[id]
        giveNewPlaces(s.windows, rest, was)
        table.sort(s.windows, function(a, b) return place[a.id] < place[b.id] end)

        local ids, pids, apps = {}, {}, {}
        for i, w in ipairs(s.windows) do ids[i], pids[w.id], apps[i] = w.id, w.pid, w.app end
        table.sort(apps)
        apps = table.concat(apps, " ")
        local a = s.area
        local key = string.format("%s|%.0f,%.0f,%.0f,%.0f", table.concat(ids, ","), a.x, a.y, a.w, a.h)
        local move, passes = force or not was or was.key ~= key, 1

        local dropped = false
        if drop and not move and #ids > 1 then
            for _, id in ipairs(ids) do dropped = dropped or id == drop.id end
        end

        if dropped then
            applyDrop(was, s.windows)
            table.sort(s.windows, function(a, b) return place[a.id] < place[b.id] end)
            for i, w in ipairs(s.windows) do ids[i] = w.id end
            key = string.format("%s|%.0f,%.0f,%.0f,%.0f", table.concat(ids, ","), a.x, a.y, a.w, a.h)
            move = true                         -- to its new spot, or back to its own
        elseif not move and not was.frames then
            -- First look after arranging. Some apps won't take the exact size: make
            -- room for any that came out too tall, or note where they all ended up.
            local learned
            if was.columns then learned = learnWidths(was, s.windows) else learned = learnHeights(was, s.windows) end
            if was.passes < 4 and learned then
                move, passes = true, was.passes + 1
            else
                tellIfTight = false
                was.frames = {}
                for i, w in ipairs(s.windows) do
                    was.frames[w.id] = w.frame
                    local close = sameFrame(w.frame, was.spots[i], 30)
                    rested[w.id] = close and { spot = was.spots[i], frame = w.frame } or nil
                end
            end
        elseif not move and disturbed and not touched then
            -- Stage Manager was busy at the edge. Whatever shifted, you didn't move it.
            for _, w in ipairs(s.windows) do
                if not sameFrame(was.frames[w.id], w.frame, 4) then move = true end
            end
        elseif not move and #ids == 1 then
            -- You sized or moved it yourself: that's its size from now on.
            local w = s.windows[1]
            if not sameFrame(was.frames[w.id], w.frame, 1) then
                solo[w.id] = { frame = w.frame, area = a }
                was.frames[w.id] = w.frame
            end
        elseif not move then
            local dragged
            if was.columns then dragged = draggedColumns(was, s.windows) else dragged = draggedShare(was, s.windows) end
            if dragged then
                if was.columns then columnShares = dragged else setShare(dragged) end
                move = true
            else                                -- moved some other way: leave it, and remember where
                for _, w in ipairs(s.windows) do was.frames[w.id] = w.frame end
            end
        end

        if move then
            local spots, columns = spotsFor(ids, a, apps)
            local wins, widths = {}, {}
            for i, spot in ipairs(spots) do
                local w = s.windows[i]
                wins[w.id], widths[w.id] = w.win, w.frame.w
                -- Some apps rest a little off their spot. Coming back to a stage, leave them be.
                local rest = rested[w.id]
                local resting = rest and sameFrame(rest.spot, spot, 1) and sameFrame(rest.frame, w.frame, 1)
                if not resting and not sameFrame(w.frame, spot, 1) then
                    moves[#moves + 1] = { id = w.id, win = w.win, app = w.app, from = w.frame, to = spot }
                end
            end
            arranged[id] = {
                key = key, ids = ids, wins = wins, pids = pids, apps = apps, columns = columns,
                area = a, spots = spots, widths = widths, passes = passes,
            }
        end
        summary[#summary + 1] = names(s.windows)
    end
    moveAll(moves)
    disturbed, touched = false, false

    status = "Arranging: " .. (#summary > 0 and table.concat(summary, " / ") or "none")
        .. "\nIn the strip: " .. names(rest)
    return true
end

local function tick()
    if paused or moving or not hs.accessibilityState() then return end
    if hs.eventtap.checkMouseButtons().left then
        lastPicture = nil
        return
    end
    local windows, boxes, picture, shown = look()
    followStrip(boxes)
    if peek and stageChanged(windows) then      -- you picked something: arrange that instead
        peek, peekReady = nil, false
    end
    if not wanted and reachingForStrip(windows) then
        lastPicture, disturbed = nil, true
        return
    end
    if set.room or peek then                    -- its coming and going changes the room there is
        for _, screen in ipairs(hs.screen.allScreens()) do picture = string.format("%s|%.0f", picture, usable(screen).w) end
    end
    if picture ~= lastPicture then
        -- If windows only went away and nothing else stirred, there's little to wait for.
        needed = 2
        if lastPicture and next(shown) then
            needed = 1
            for id, line in pairs(shown) do if lastShown[id] ~= line then needed = 2 end end
        end
        lastPicture, lastShown, tries, steady = picture, shown, 0, 0
    else
        steady = steady + 1
        if picture == handledPicture and not wanted and not drop then return end
    end
    -- Still changing? Wait for it to settle, unless you asked for something just now.
    if steady < needed and not wanted and not (drop and not drop.wait) then return end
    tries = tries + 1
    -- An app can quit halfway through a look. Treat any error as "can't tell".
    local ok, done = pcall(deal, windows, boxes, tries >= TRIES, wanted)
    if not ok then status = "Leaving everything alone: " .. tostring(done) end
    if ok and done then
        wanted, drop = false, nil
        -- Look once more at the result, even if nothing had to move.
        handledPicture = nil
        for _, a in pairs(arranged) do if not a.frames then return end end
        handledPicture = picture
    elseif tries >= TRIES then
        wanted, drop = false, nil
        handledPicture = picture                -- can't tell: wait for the next change
    end
end

-- Asked for by a key or the menu. If windows are moving, it happens as soon as they stop.
local function rearrange()
    wanted = true
    tick()
end

-- The arranged window that has moved, at the same size, since the mouse went down
-- on it, or that has come along with the pointer. Text selections, resizes and
-- drags inside a window all come back nil.
local function draggedWindow(from, rest, at)
    local shown = {}
    for _, w in ipairs((look())) do shown[w.id] = w.shown end
    for _, a in pairs(arranged) do
        for i, id in ipairs(a.ids) do
            local before, slack = a.spots[i], 30
            if a.frames then before, slack = a.frames[id], 4 end
            local now = shown[id]
            if #a.ids > 1 and now and (inside(from, before) or inside(rest, before) or inside(at, now))
                and near(now.w, before.w, slack) and near(now.h, before.h, slack)
                and not (near(now.x, before.x, slack + 4) and near(now.y, before.y, slack + 4)) then
                return id, a
            end
        end
    end
end

local function travelled(from, to)
    return not (near(from.x, to.x, REAL_DRAG) and near(from.y, to.y, REAL_DRAG))
end

local function hideTarget()
    if Scooch._target then Scooch._target:delete() Scooch._target = nil end
end

-- Shows what letting go would do: a filled spot for a swap, and all three outlined,
-- with the dragged window's own filled in, for a change of arrangement.
local function showTarget(action, area)
    local shape = { action.kind }
    for _, f in ipairs(action.spots) do shape[#shape + 1] = string.format("%d,%d,%d,%d", f.x, f.y, f.w, f.h) end
    shape = table.concat(shape, " ")
    if Scooch._target and Scooch._targetShape == shape then return end
    Scooch._targetShape = shape

    local parts = {}
    for i, f in ipairs(action.spots) do
        local strong = action.kind == "swap" or i == action.mine
        local inset = action.kind == "swap" and 0 or 2
        parts[i] = {
            type = "rectangle", action = action.kind == "swap" and "fill" or "strokeAndFill",
            frame = { x = f.x - area.x + inset, y = f.y - area.y + inset, w = f.w - 2 * inset, h = f.h - 2 * inset },
            roundedRectRadii = { xRadius = 10, yRadius = 10 }, strokeWidth = 4,
            strokeColor = { red = 0.25, green = 0.55, blue = 1, alpha = 0.9 },
            fillColor = { red = 0.25, green = 0.55, blue = 1, alpha = strong and 0.22 or 0.06 },
        }
    end
    if Scooch._target then
        Scooch._target:replaceElements(table.unpack(parts))
    else
        Scooch._target = hs.canvas.new({ x = area.x, y = area.y, w = area.w, h = area.h })
            :level("floating"):appendElements(table.unpack(parts)):show(0.1)
    end
end

-- Finds out whether a window is being dragged, and what dropping it here would do.
local function watchDrag(at)
    drag.at = at
    if not drag.id then
        if drag.looks >= 10 or not travelled(drag.from, at) and not travelled(drag.rest, at) then return end
        drag.looks = drag.looks + 1             -- not a window drag if it hasn't moved by the tenth
        drag.id, drag.on = draggedWindow(drag.from, drag.rest, at)
        if not drag.id then return end
        drag.armed = not onLine(drag.on, drag.from.x, LINE_REACH)
    end
    drag.armed = drag.armed or not onLine(drag.on, at.x, LINE_REACH + STICKY)
    drag.action = Scooch._dropAction(drag.on, drag.id, at, drag.action, drag.armed)
    if Scooch.showTarget and drag.action and drag.action.spots then showTarget(drag.action, drag.on.area) else hideTarget() end
end

local function letGo()
    local d = drag
    drag = nil
    hideTarget()
    local far = travelled(d.from, d.at)
    if not far and not travelled(d.rest, d.at) then return end
    touched = touched or far or d.id ~= nil
    if not d.id then
        d.id, d.on = draggedWindow(d.from, d.rest, d.at)
        if not d.id then return end
        d.action = Scooch._dropAction(d.on, d.id, d.at, nil, not onLine(d.on, d.from.x, LINE_REACH))
    end
    -- At the very edge of the screen macOS may tile the window itself. Let it finish first.
    local a = d.on.area
    local edge = not inside(d.at, { x = a.x + 12, y = a.y + 12, w = a.w - 24, h = a.h - 24 })
    drop = { id = d.id, action = d.action, wait = edge }
    lastPicture, handledPicture = nil, nil
    if not edge then tick() end
end

-- Asks for the button and the pointer rather than listening in on clicks, so that
-- a busy moment here can never hold up your mouse.
-- Some pointers jump from place to place, so it keeps both the last spot before
-- the press and the first one after it.
local restingAt
local watchEdge
local function watchMouse()
    local at, down = hs.mouse.absolutePosition(), hs.eventtap.checkMouseButtons().left
    if paused then
        drag = nil
    elseif down and not drag then
        drop = nil
        local mine = Scooch._panel ~= nil and inside(at, Scooch._panel:frame())      -- a slider, or our own title bar
        drag = { from = at, rest = restingAt or at, at = at, looks = 0, mine = mine }
    elseif down then
        if not drag.mine then watchDrag(at) end
    elseif drag then
        if drag.mine then drag = nil else letGo() end
    end
    if not down then restingAt = at end
    if not paused then watchEdge(at, down) end
end

local function startPeek(screen, manual)
    peek = { screen = screen:id(), manual = manual, ends = manual and clock() + Scooch.showTime or nil }
    peekReady, restingSince = false, nil
    rearrange()
end

local function endPeek()
    peek, peekReady, restingSince = nil, false, nil
    rearrange()
end

-- Whether moving windows aside on this screen would bring the strip into view.
local function hidesStrip(screen)
    local s = strip[screen:id()]
    if set.room or peek or not s or s.out or clock() - s.seen > 1.5 then return false end
    local a, full, width = arranged[screen:id()], screen:fullFrame(), s.width or STRIP_WIDTH
    if not a then return false end
    for _, f in ipairs(a.spots) do
        local from = stripOnRight and full.x + full.w - f.x - f.w or f.x - full.x
        if from < width then return true end
    end
    return false
end

-- Buttons live in title bars, so the zone is narrower beside one.
local function zoneAt(at, screen)
    local a = arranged[screen:id()]
    for _, f in ipairs(a and a.spots or {}) do
        if at.y >= f.y and at.y < f.y + 44 then return TITLE_ZONE end
    end
    return Scooch.edgeZone
end

-- Resting the pointer at the strip's edge moves the windows aside, so the strip
-- has room to show. It works by where the pointer is, not by pushing against the
-- edge, which some pointers can't do.
watchEdge = function(at, down)
    local now = clock()
    -- After a click or a drag, the pointer has to leave the edge once before it counts again.
    if down then restingSince, peekReady = nil, false end
    local screen, from = fromEdge(at)
    if peek then
        local s = strip[peek.screen]
        local close = screen ~= nil and screen:id() == peek.screen
            and from <= math.max(s and s.width or STRIP_WIDTH, s and s.reach or 0) + 24
        if close or down then peek.leftAt = nil else peek.leftAt = peek.leftAt or now end
        local away = peek.leftAt ~= nil and now - peek.leftAt >= Scooch.leaveTime
        if away and not (peek.manual and now < peek.ends) and not moving then endPeek() end
        return
    end
    if not screen or from > zoneAt(at, screen) then
        restingSince, peekReady = nil, true
        return
    end
    if not set.peek or not peekReady or down or moving then
        restingSince = nil
        return
    end
    restingSince = restingSince or now
    if now - restingSince >= Scooch.restTime and hidesStrip(screen) then startPeek(screen, false) end
end

local function makeMain()
    local win = hs.window.focusedWindow()
    local id = win and win:id()
    for _, a in pairs(arranged) do
        for _, other in ipairs(a.ids) do
            if other == id and id ~= a.ids[1] then
                place[id], place[a.ids[1]] = place[a.ids[1]], place[id]
                return rearrange()
            end
        end
    end
end

-- Puts the open windows on their spots right away, with no animation, so they
-- follow a slider as it moves.
local function preview()
    if paused or not hs.accessibilityState() then return end
    if moving then
        moving.timer:stop()
        moving = nil
    end
    for _, a in pairs(arranged) do
        local spots, columns = spotsFor(a.ids, a.area, a.apps)
        for i, id in ipairs(a.ids) do
            pcall(function() a.wins[id]:setFrame(spots[i], 0) end)
        end
        a.spots, a.columns, a.frames = spots, columns, nil
    end
end

local function change(given)
    local before = set
    if given.reset then
        hs.settings.clear(SAVED_AS)
        set = tidy(nil)
    else
        set = tidy(given)
        hs.settings.set(SAVED_AS, set)
    end
    -- A new size or shape is for every lone window, also one you had sized by hand.
    if given.reset or set.size ~= before.size or set.shape ~= before.shape then solo = {} end
    wanted = true                               -- a proper look follows once the mouse is up
    -- Switching to columns, or making room for the strip, glides instead.
    if set.three == before.three and set.room == before.room and not peek then preview() end
end

local PAGE = [==[
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Scooch Settings</title>
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<style>
:root { color-scheme: light dark; --bg: #ececec; --card: #ffffff; --line: #0000001a; --text: #1d1d1f; --soft: #6e6e73; --fill: #0000000d; --off: #00000033; --accent: #0a6cff; }
@media (prefers-color-scheme: dark) { :root { --bg: #1e1e1e; --card: #2a2a2c; --line: #ffffff1f; --text: #f5f5f7; --soft: #a1a1a6; --fill: #ffffff14; --off: #ffffff33; --accent: #3b8cff; } }
* { box-sizing: border-box; }
body { margin: 0; padding: 16px; background: var(--bg); color: var(--text); font: 13px/1.35 -apple-system, "Helvetica Neue", sans-serif; cursor: default; -webkit-user-select: none; user-select: none; }
h2 { margin: 0 0 6px 10px; font-size: 13px; font-weight: 600; }
section { margin-bottom: 16px; }
.card { background: var(--card); border: 1px solid var(--line); border-radius: 10px; }
.row { display: flex; align-items: center; gap: 12px; min-height: 40px; padding: 6px 12px; }
.row + .row { border-top: 1px solid var(--line); }
.row > label { width: 116px; flex: none; }
.row output { width: 44px; flex: none; text-align: right; color: var(--soft); font-variant-numeric: tabular-nums; }
.row > label:has(+ [role=switch]) { flex: 1; width: auto; }
[role=switch] { -webkit-appearance: none; appearance: none; position: relative; width: 36px; height: 21px; margin: 0; border-radius: 11px; background: var(--off); }
[role=switch]::after { content: ""; position: absolute; top: 2px; left: 2px; width: 17px; height: 17px; border-radius: 9px; background: #fff; box-shadow: 0 1px 2px #0004; transition: left .15s; }
[role=switch]:checked { background: var(--accent); }
[role=switch]:checked::after { left: 17px; }
input[type=range] { flex: 1; min-width: 0; margin: 0; accent-color: var(--accent); }
fieldset { display: flex; flex: 1; gap: 2px; margin: 0; padding: 2px; border: 0; border-radius: 7px; background: var(--fill); }
fieldset label { position: relative; flex: 1 1 auto; text-align: center; }
fieldset input { position: absolute; inset: 0; width: 100%; height: 100%; margin: 0; opacity: 0; }
fieldset span { display: block; padding: 4px 6px; border-radius: 5px; white-space: nowrap; }
fieldset input:checked + span { background: var(--accent); color: #fff; }
fieldset input:focus-visible + span, button:focus-visible, [role=switch]:focus-visible { outline: 3px solid color-mix(in srgb, var(--accent) 50%, transparent); outline-offset: 1px; }
.picture { display: flex; justify-content: center; padding: 14px 12px 12px; }
#screen { position: relative; height: 92px; border-radius: 6px; background: var(--fill); border: 1px solid var(--line); }
#window { position: absolute; border-radius: 3px; background: var(--accent); }
footer { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
#hint { margin: 6px 10px 0; color: var(--soft); font-size: 12px; }
footer p { margin: 0; color: var(--soft); font-size: 12px; }
button { flex: none; font: inherit; color: var(--text); padding: 4px 12px; border: 1px solid var(--line); border-radius: 6px; background: var(--card); }
button:active { background: var(--fill); }
</style></head><body>
<section aria-labelledby="spacing"><h2 id="spacing">Spacing</h2><div class="card">
  <div class="row"><label for="gap">Between windows</label><input id="gap" type="range" min="0" max="40" step="1" tabindex="0"><output for="gap"></output></div>
  <div class="row"><label for="edge">Around the edges</label><input id="edge" type="range" min="0" max="40" step="1" tabindex="0"><output for="edge"></output></div>
</div></section>
<section aria-labelledby="strip"><h2 id="strip">Stage Manager strip</h2><div class="card">
  <div class="row"><label for="peek">Show it when the pointer rests at the edge</label><input id="peek" type="checkbox" role="switch" tabindex="0"></div>
  <div class="row"><label for="room">Always leave room for it</label><input id="room" type="checkbox" role="switch" tabindex="0"></div>
</div></section>
<section aria-labelledby="single"><h2 id="single">Single window</h2><div class="card">
  <div class="picture" aria-hidden="true"><div id="screen"><div id="window"></div></div></div>
  <div class="row"><label for="size">Size</label><input id="size" type="range" min="30" max="100" step="1" tabindex="0"><output for="size"></output></div>
  <div class="row"><fieldset id="shape" aria-label="Shape">
    <label><input type="radio" name="shape" value="full" tabindex="0"><span>Full height</span></label>
    <label><input type="radio" name="shape" value="5:4" tabindex="0"><span>5:4</span></label>
    <label><input type="radio" name="shape" value="4:3" tabindex="0"><span>4:3</span></label>
    <label><input type="radio" name="shape" value="square" tabindex="0"><span>Square</span></label>
    <label><input type="radio" name="shape" value="wide" tabindex="0"><span>Wide</span></label>
  </fieldset></div>
</div></section>
<section aria-labelledby="threes"><h2 id="threes">Three windows</h2><div class="card">
  <div class="row"><fieldset aria-label="Three windows" aria-describedby="hint">
    <label><input type="radio" name="three" value="big" tabindex="0"><span>One large, two small</span></label>
    <label><input type="radio" name="three" value="columns" tabindex="0"><span>Three columns</span></label>
  </fieldset></div>
</div><p id="hint">To switch one stage, drag a window onto the line between left and right. In columns, drop one on the bottom of another. The stage remembers.</p></section>
<footer><p id="note" role="status"></p><button id="reset" type="button" tabindex="0">Reset to Defaults</button></footer>
<script>
const $ = (id) => document.getElementById(id);
const sliders = ['gap', 'edge', 'size'];
const ratios = { '5:4': 5 / 4, '4:3': 4 / 3, square: 1, wide: 16 / 9 };
let area = { w: 16, h: 10 }, busy = false, waiting = null, timer;

function read() {
  const now = { room: $('room').checked, peek: $('peek').checked };
  ['shape', 'three'].forEach((name) => { now[name] = document.querySelector('[name=' + name + ']:checked').value; });
  sliders.forEach((id) => { now[id] = Number($(id).value); });
  return now;
}
// Sends one change at a time. While Scooch is still moving windows for the last
// one, only the newest is kept, so nothing piles up.
function send(message) {
  if (busy) { waiting = message; return; }
  busy = true;
  timer = setTimeout(ready, 1000);
  try { webkit.messageHandlers.scooch.postMessage(message); } catch (e) { ready(); }
}
function ready() {
  clearTimeout(timer);
  busy = false;
  if (waiting) { const next = waiting; waiting = null; send(next); }
}
function draw() {
  const now = read();
  sliders.forEach((id) => {
    const unit = id === 'size' ? '%' : ' px';
    document.querySelector('output[for=' + id + ']').textContent = now[id] + unit;
    $(id).setAttribute('aria-valuetext', now[id] + (id === 'size' ? ' percent' : ' pixels'));
  });
  const scale = Math.min(92 / area.h, 300 / area.w);
  const W = area.w - 2 * now.edge, H = area.h - 2 * now.edge, ratio = ratios[now.shape];
  let w = W * now.size / 100, h = H;
  if (ratio) { w = Math.min(W, H * ratio) * now.size / 100; h = w / ratio; }
  $('screen').style.width = area.w * scale + 'px';
  $('screen').style.height = area.h * scale + 'px';
  Object.assign($('window').style, { width: w * scale + 'px', height: h * scale + 'px', left: (area.w - w) / 2 * scale + 'px', top: (area.h - h) / 2 * scale + 'px' });
}
// Called by Scooch, with everything the page shows.
function show(state) {
  sliders.forEach((id) => { $(id).value = state[id]; });
  ['shape', 'three'].forEach((name) => { document.querySelector('[name=' + name + '][value="' + state[name] + '"]').checked = true; });
  $('room').checked = state.room;
  $('peek').checked = state.peek;
  area = state.area;
  note(state.paused);
  draw();
}
function note(paused) { $('note').textContent = paused ? 'Scooch is paused, so windows stay put.' : ''; }
document.body.addEventListener('input', () => { draw(); send(read()); });
$('reset').addEventListener('click', () => { waiting = null; send({ reset: true }); });
show(__STATE__);
$('gap').focus({ preventScroll: true });
</script></body></html>
]==]

local function pageState()
    local screen = Scooch._panelArea or hs.screen.mainScreen():frame()
    return hs.json.encode({
        gap = set.gap, edge = set.edge, size = set.size, shape = set.shape, three = set.three, room = set.room, peek = set.peek, paused = paused,
        area = { w = screen.w, h = screen.h },
    })
end

local function closeSettings()
    local panel = Scooch._panel
    Scooch._panel = nil
    if panel then panel:delete() end
end

local function openSettings()
    if Scooch._panel then return Scooch._panel:show() end
    local area = hs.screen.mainScreen():frame()
    Scooch._panelArea = area
    local w, h = 400, 708
    local port = hs.webview.usercontent.new("scooch"):setCallback(function(message)
        if type(message.body) ~= "table" then return end
        local ok, problem = pcall(change, message.body)
        if not ok then status = "Settings went wrong: " .. tostring(problem) end
        if not Scooch._panel then return end
        if message.body.reset then Scooch._panel:evaluateJavaScript("show(" .. pageState() .. ")") end
        Scooch._panel:evaluateJavaScript("ready()")
    end)
    -- It floats above the stage without joining it, so your windows stay where you can see them.
    Scooch._panel = hs.webview.new({ x = area.x + area.w - w - 24, y = area.y + 24, w = w, h = h }, {}, port)
        :windowStyle({ "titled", "closable", "nonactivating" })
        :windowTitle("Scooch Settings")
        :level(hs.canvas.windowLevels.floating)
        :behaviorAsLabels({ "canJoinAllSpaces" })
        :allowTextEntry(true)                   -- lets the keyboard work in it
        :closeOnEscape(true)
        :shadow(true)
        :windowCallback(function(action) if action == "closing" then Scooch._panel = nil end end)
        :html((PAGE:gsub("__STATE__", function() return pageState() end)))
        :show()
end

local function setPaused(value)
    if moving then finishMoving() end
    paused = value
    drag, drop = nil, nil
    if peek then peek, wanted = nil, true end
    hideTarget()
    lastPicture, handledPicture = nil, nil
    if Scooch._panel then Scooch._panel:evaluateJavaScript("note(" .. tostring(paused) .. ")") end
    hs.alert.show(paused and "Scooch is paused" or "Scooch is on")
end

local function showStatus() hs.alert.show(paused and "Scooch is paused." or status, 5) end

-- One tall window and two stacked ones, as a menu bar icon.
local function icon()
    local canvas = hs.canvas.new({ x = 0, y = 0, w = 18, h = 18 })
    for _, f in ipairs({ { 1, 3, 9, 12 }, { 11, 3, 6, 5.5 }, { 11, 9.5, 6, 5.5 } }) do
        canvas:appendElements({
            type = "rectangle", action = "fill", fillColor = { white = 0, alpha = 1 },
            frame = { x = f[1], y = f[2], w = f[3], h = f[4] }, roundedRectRadii = { xRadius = 1.5, yRadius = 1.5 },
        })
    end
    local image = canvas:imageFromCanvas()
    canvas:delete()
    return image
end

-- The arrangement the keys act on: the one with the window you're in, or the only one.
local function current()
    local win = hs.window.focusedWindow()
    local id, first, count = win and win:id(), nil, 0
    for _, a in pairs(arranged) do
        first, count = a, count + 1
        if a.wins[id or 0] then return a end
    end
    if count == 1 then return first end
end

-- Wider or narrower: the left side, or the left column with the other two keeping their proportion.
local function resizeLeft(step)
    local a = current()
    if a and a.columns then
        local one = math.min(1 - 2 * MIN_COLUMN, math.max(MIN_COLUMN, columnShares[1] + step))
        local others = columnShares[2] + columnShares[3]
        local two = (1 - one) * columnShares[2] / others
        two = math.min(1 - one - MIN_COLUMN, math.max(MIN_COLUMN, two))
        columnShares = { one, two, 1 - one - two }
    else
        setShare(share + step)
    end
    rearrange()
end

local function flip()
    local a = current()
    if paused or not a then return end
    if #a.ids ~= 3 then return hs.alert.show("Scooch only makes columns of three windows") end
    tellIfTight = not a.columns
    remember(a.apps, a.columns and "big" or "columns")
    rearrange()
end

local function menu()
    local a = current()
    local three = a ~= nil and #a.ids == 3
    local screen
    for _, one in ipairs(hs.screen.allScreens()) do if a and arranged[one:id()] == a then screen = one end end
    return {
        { title = paused and "Scooch is paused" or "Scooch is on", disabled = true },
        { title = "-" },
        {
            title = three and a.columns and "Switch to One Large, Two Small" or "Switch to Three Columns",
            disabled = paused or not three, fn = flip,
        },
        { title = "Show the Strip", disabled = paused or not screen or not hidesStrip(screen), fn = function() startPeek(screen, true) end },
        { title = "Settings…", fn = openSettings },
        { title = paused and "Resume" or "Pause", fn = function() setPaused(not paused) end },
        { title = "Show What Scooch Sees", fn = showStatus },
        { title = "-" },
        { title = "Turn Off Until Hammerspoon Restarts", fn = function() Scooch:stop() end },
    }
end

--- Scooch:bindHotkeys(mapping)
--- Sets keyboard shortcuts for any of main, wider, narrower, show and pause.
function Scooch:bindHotkeys(mapping)
    local actions = {
        main = makeMain,
        wider = function() resizeLeft(STEP) end,
        narrower = function() resizeLeft(-STEP) end,
        show = showStatus,
        pause = function() setPaused(not paused) end,
    }
    for _, key in pairs(self._keys or {}) do key:delete() end
    self._keys = {}
    for name, key in pairs(mapping) do
        if actions[name] then self._keys[name] = hs.hotkey.bind(key[1], key[2], actions[name]) end
    end
    return self
end

--- Scooch:start()
--- Starts arranging, and adds Scooch to the menu bar.
function Scooch:start()
    if self._timer then return self end
    set = tidy(hs.settings.get(SAVED_AS))
    setShare(self.leftShare)
    self._menu = hs.menubar.new(true, "Scooch")
    if self._menu then
        self._menu:setIcon(icon(), true)
        self._menu:setTooltip("Scooch")
        self._menu:setMenu(menu)
    end
    self._mouse = hs.timer.new(MOUSE_EVERY, watchMouse, true):start()
    self._timer = hs.timer.new(LOOK_EVERY, tick, true):start()
    return self
end

--- Scooch:stop()
--- Stops arranging, and takes away the shortcuts and the menu bar icon. Windows stay where they are.
function Scooch:stop()
    if not self._timer then return self end
    if moving then finishMoving() end
    peek, drag, drop = nil, nil, nil
    lastPicture, handledPicture = nil, nil
    self._mouse:stop()
    self._timer:stop()
    hideTarget()
    closeSettings()
    for _, key in pairs(self._keys or {}) do key:delete() end
    if self._menu then self._menu:delete() end
    self._keys, self._menu, self._mouse, self._timer = nil, nil, nil, nil
    return self
end

return Scooch
