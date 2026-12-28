-- Runs Scooch against a pretend Mac: windows, a stage, a strip, displays, a mouse and
-- a clock, all in plain Lua, so it needs no Mac and no Hammerspoon.
--
--   lua5.4 tests/test.lua
--
-- What it can't tell you is how macOS itself behaves. That takes a real Mac.

local path = arg[1] or "Scooch.spoon/init.lua"
local source = assert(io.open(path)):read("a")
local clock, options = 0, {}
local mod, saved -- the running Spoon, and what Hammerspoon has saved
local AREA = { x = 0, y = 34, w = 1710, h = 991 }
local mac, keys, alerts, moves
local function win(id, app, f, o)
    o = o or {}
    o.id, o.app, o.f = id, app, f
    return o
end

local bundles = { Settings = "com.apple.systempreferences" }
local function reset(keep)
    if not keep then saved = {} end
    mac = {
        wins = {},
        strip = {},
        area = AREA,
        mouse = false,
        wm = 0,
        ax = true,
        axStrip = true,
        noAX = {},
        order = 1,
        log = {},
        steps = {},
        timers = {},
        at = { x = 900, y = 600 },
        screens = nil,
        dock = "bottom",
        lit = {},
    }
    keys, alerts, moves = {}, {}, 0
    local function add(w)
        mac.wins[#mac.wins + 1] = w
    end
    local pids, n = {}, 100
    local function pid(app)
        if not pids[app] then
            n = n + 1
            pids[app] = n
            pids[n] = app
        end
        return pids[app]
    end
    local function app(name)
        return {
            pid = function()
                return pid(name)
            end,
            kind = function()
                return 1
            end,
            bundleID = function()
                return bundles[name] or ("test." .. name)
            end,
            allWindows = function()
                if mac.noAX[name] then return {} end
                local r = {}
                for _, w in ipairs(mac.wins) do
                    if w.app == name then r[#r + 1] = w.obj end
                end
                return r
            end,
        }
    end
    local function obj(w)
        w.obj = {
            id = function()
                return w.id
            end,
            frame = function()
                return {
                    x = w.f.x + (mac.shift and mac.out and not mac.strip[w.id] and mac.shift or 0),
                    y = w.f.y,
                    w = w.f.w,
                    h = w.f.h,
                }
            end,
            isStandard = function()
                return not w.dialog
            end,
            isFullScreen = function()
                return false
            end,
            application = function()
                return app(w.app)
            end,
            screen = function()
                return mac.screenOf(w)
            end,
            setFrame = function(_, f, d)
                assert(d == 0)
                assert(not mac.strip[w.id], "moved a strip window: " .. w.app)
                moves = moves + 1
                mac.log[#mac.log + 1] = w.id
                w.f =
                    { x = f.x, y = f.y, w = math.max(f.w, w.minw or 0), h = math.max(f.h - (w.snap or 0), w.minh or 0) }
            end,
            w = w,
            _setTopLeft = function(_, p)
                assert(not mac.strip[w.id])
                if w.gone then error("gone") end
                moves = moves + 1
                w.f.x, w.f.y = p.x, p.y
                mac.steps[#mac.steps + 1] = { id = w.id, x = p.x, y = p.y, t = clock }
            end,
            _setSize = function(_, z)
                assert(not mac.strip[w.id])
                clock = clock + (w.lag or 0)
                moves = moves + 1
                w.sizes = (w.sizes or 0) + 1
                w.f.w, w.f.h = math.max(z.w, w.minw or 0), math.max(z.h - (w.snap or 0), w.minh or 0)
            end,
        }
        return w
    end
    mac.open = function(...)
        add(obj(win(...)))
    end
    mac.close = function(id)
        for i, w in ipairs(mac.wins) do
            if w.id == id then table.remove(mac.wins, i) end
        end
    end
    mac.get = function(id)
        for _, w in ipairs(mac.wins) do
            if w.id == id then return w end
        end
    end
    local function screen(i)
        local s = mac.screens and mac.screens[i]
        return {
            id = function()
                return i
            end,
            frame = function()
                return s and s.area or mac.area
            end,
            fullFrame = function()
                return s and s.full or { x = mac.area.x, y = mac.area.y - 34, w = mac.area.w, h = mac.area.h + 116 }
            end,
        }
    end
    mac.screenOf = function(w)
        for i, s in ipairs(mac.screens or {}) do
            local x = w.f.x + w.f.w / 2
            if x >= s.full.x and x < s.full.x + s.full.w then return screen(i) end
        end
        return screen(1)
    end
    hs = {
        plist = {
            read = function(path)
                assert(path:find("com.apple.dock.plist"))
                return { orientation = mac.dock }
            end,
        },
        window = {
            list = function()
                local r = {}
                local full = (mac.screens or { { full = { x = 0, y = 0, w = 1710, h = 1107 } } })[mac.stripOn or 1].full
                if mac.auto then -- as macOS does it: the strip is out when nothing covers its place, or you push at the edge
                    mac.out = mac.push and math.abs(mac.at.x - full.x) < 1
                    local covered = false
                    for _, w in ipairs(mac.wins) do
                        if not mac.strip[w.id] and w.f.x < full.x + 170 and w.f.x + w.f.w > full.x then
                            covered = true
                        end
                    end
                    mac.out = mac.out or not covered
                end
                local function thumb(id)
                    local right = mac.dock == "left"
                    local x = mac.out and 20 or -184
                    return {
                        x = right and full.x + full.w - x - 130 or full.x + x,
                        y = full.y + 200 + id * 90,
                        w = 130,
                        h = 80,
                    }
                end
                for k = 1, #mac.wins do
                    local w = mac.wins[mac.order == 1 and k or #mac.wins + 1 - k]
                    local b = w.f
                    if mac.strip[w.id] and not mac.stripFull then
                        b = w.thumb or thumb(w.id)
                        if mac.shift and not mac.stripFull then b = b end
                    end
                    if mac.shift and mac.out and not mac.strip[w.id] then
                        b = { x = w.f.x + mac.shift, y = w.f.y, w = w.f.w, h = w.f.h }
                    end
                    if w.odd then b = w.odd end
                    r[#r + 1] = {
                        kCGWindowNumber = w.id,
                        kCGWindowLayer = w.layer or 0,
                        kCGWindowAlpha = 1,
                        kCGWindowOwnerPID = pid(w.app),
                        kCGWindowOwnerName = w.app,
                        kCGWindowBounds = { X = b.x, Y = b.y, Width = b.w, Height = b.h },
                    }
                end
                for i = 1, 3 do
                    r[#r + 1] = {
                        kCGWindowNumber = 8000 + i,
                        kCGWindowLayer = 0,
                        kCGWindowOwnerPID = 1,
                        kCGWindowOwnerName = "WindowManager",
                        kCGWindowBounds = { X = 1e9, Y = 1e9, Width = 1, Height = 1 },
                    }
                end
                for id in pairs(mac.strip) do
                    local b = thumb(id)
                    r[#r + 1] = {
                        kCGWindowNumber = 7000 + id,
                        kCGWindowLayer = 0,
                        kCGWindowOwnerPID = 1,
                        kCGWindowOwnerName = "WindowManager",
                        kCGWindowBounds = { X = b.x, Y = b.y, Width = b.w, Height = b.h },
                    }
                end
                for i = 1, mac.wm do
                    r[#r + 1] = {
                        kCGWindowNumber = 9000 + i,
                        kCGWindowLayer = 0,
                        kCGWindowOwnerPID = 1,
                        kCGWindowOwnerName = "WindowManager",
                        kCGWindowBounds = { X = -207, Y = 400, Width = 66, Height = 82 },
                    }
                end
                return r
            end,
            focusedWindow = function()
                return mac.focus and mac.get(mac.focus).obj
            end,
        },
        application = {
            applicationsForBundleID = function()
                return { {
                    pid = function()
                        return 1
                    end,
                } }
            end,
            applicationForPID = function(p)
                return pids[p] and app(pids[p])
            end,
        },
        axuielement = {
            applicationElementForPID = function()
                local ids = {}
                for id in pairs(mac.strip) do
                    ids[#ids + 1] = id
                end
                local b = {
                    attributeValue = function(_, a)
                        assert(a == "AXWindowsIDs")
                        return ids
                    end,
                }
                local l = {
                    childrenWithRole = function(_, r)
                        return r == "AXButton" and mac.axStrip and #ids > 0 and { b } or {}
                    end,
                }
                local g = {
                    childrenWithRole = function(_, r)
                        return r == "AXList" and { l } or {}
                    end,
                }
                return {
                    setTimeout = function() end,
                    childrenWithRole = function(_, r)
                        return r == "AXGroup" and { g } or {}
                    end,
                }
            end,
            windowElement = function(o)
                return {
                    isAttributeSettable = function(_, a)
                        assert(a == "AXSize")
                        return not o.w.fixed
                    end,
                }
            end,
        },
        accessibilityState = function()
            return mac.ax
        end,
        eventtap = {
            checkMouseButtons = function()
                return { left = mac.mouse or nil }
            end,
        },
        mouse = {
            absolutePosition = function()
                return { x = mac.at.x, y = mac.at.y }
            end,
        },
        canvas = {
            windowLevels = { floating = 3 },
            new = function(at)
                local c = {}
                local function lit(...)
                    if at.w <= 18 then return end
                    local parts = { ... }
                    mac.target = {}
                    mac.lit[#mac.lit + 1] = mac.target
                    for i, p in ipairs(parts) do
                        assert(
                            p.frame.x >= 0
                                and p.frame.y >= 0
                                and p.frame.x + p.frame.w <= at.w
                                and p.frame.y + p.frame.h <= at.h,
                            "drawn off its canvas"
                        )
                        mac.target[i] = {
                            x = p.frame.x + at.x,
                            y = p.frame.y + at.y,
                            w = p.frame.w,
                            h = p.frame.h,
                            strong = p.fillColor.alpha > 0.1,
                            outlined = p.action == "strokeAndFill",
                        }
                    end
                end
                function c.level(s, l)
                    assert(l == "floating")
                    return s
                end
                function c.appendElements(s, ...)
                    if at.w > 18 then mac.canvases = (mac.canvases or 0) + 1 end
                    lit(...)
                    return s
                end
                function c.replaceElements(s, ...)
                    lit(...)
                    return s
                end
                function c.show(s)
                    return s
                end
                function c.imageFromCanvas()
                    return "icon"
                end
                function c.delete()
                    if at.w > 18 then mac.target = nil end
                end
                return c
            end,
        },
        settings = {
            get = function(k)
                return saved[k]
            end,
            set = function(k, v)
                saved[k] = v
            end,
            clear = function(k)
                saved[k] = nil
            end,
        },
        screen = {
            mainScreen = function()
                return screen(1)
            end,
            allScreens = function()
                local r = {}
                for i = 1, #(mac.screens or { 1 }) do
                    r[i] = screen(i)
                end
                return r
            end,
        },
        json = {
            encode = function(v)
                mac.encoded = v
                return "{}"
            end,
        },
        menubar = {
            new = function(shown, name)
                assert(shown and name == "Scooch")
                mac.bar = {
                    setIcon = function(s, i, template)
                        assert(i == "icon" and template)
                        return s
                    end,
                    setTooltip = function(s)
                        return s
                    end,
                    setMenu = function(s, f)
                        s.menu = f
                        return s
                    end,
                    delete = function()
                        mac.bar = nil
                    end,
                }
                return mac.bar
            end,
        },
        webview = {
            usercontent = {
                new = function(name)
                    assert(name == "scooch")
                    return {
                        setCallback = function(s, f)
                            mac.post = function(body)
                                f({ body = body })
                            end
                            return s
                        end,
                    }
                end,
            },
            new = function(rect, _, port)
                assert(port)
                local v = { js = {} }
                mac.panel = v
                for _, name in ipairs({
                    "windowStyle",
                    "windowTitle",
                    "behaviorAsLabels",
                    "allowTextEntry",
                    "closeOnEscape",
                    "shadow",
                }) do
                    v[name] = function(s)
                        return s
                    end
                end
                function v.level(s, l)
                    assert(l == 3)
                    return s
                end
                function v.html(s, h, extra)
                    assert(extra == nil and not h:find("__STATE__"))
                    return s
                end
                function v.show(s)
                    s.shown = (s.shown or 0) + 1
                    return s
                end
                function v.frame()
                    return rect
                end
                function v.windowCallback(s, f)
                    s.closed = function()
                        f("closing")
                    end
                    return s
                end
                function v.evaluateJavaScript(s, j)
                    s.js[#s.js + 1] = j
                    return s
                end
                function v.delete()
                    mac.panel = nil
                end
                return v
            end,
        },
        alert = {
            show = function(t)
                alerts[#alerts + 1] = t
            end,
        },
        hotkey = {
            bind = function(m, k, f)
                keys[k] = f
                return {
                    delete = function()
                        keys[k] = nil
                    end,
                }
            end,
        },
        timer = {
            absoluteTime = function()
                return clock * 1e9
            end,
            new = function(every, f, c)
                assert(c == true)
                local t = { every = every, f = f, next = clock + every }
                function t.start(s)
                    mac.timers[t] = true
                    return s
                end
                function t.stop(s)
                    mac.timers[t] = nil
                    return s
                end
                return t
            end,
        },
    }
    mod = assert(load(source, "@" .. path))()
    for name, value in pairs(options) do
        if mod.defaults[name] ~= nil then
            mod.defaults[name] = value
        else
            assert(mod[name] ~= nil, name)
            mod[name] = value
        end
    end
    mod:bindHotkeys(mod.defaultHotkeys):start()
end

local function pass(seconds)
    local finish = clock + seconds
    while true do
        local soonest
        for t in pairs(mac.timers) do
            if not soonest or t.next < soonest.next then soonest = t end
        end
        if soonest.next > finish + 1e-9 then
            clock = math.max(clock, finish)
            return
        end
        clock = math.max(clock, soonest.next)
        soonest.next = clock + soonest.every
        soonest.f()
    end
end

local function run(n)
    pass(0.3 * (n or 12))
end

local function at(id, x, y, w, h, msg)
    local f = mac.get(id).f
    assert(
        f.x == x and f.y == y and f.w == w and f.h == h,
        string.format("%s: window %d at %g,%g %gx%g, wanted %g,%g %gx%g", msg, id, f.x, f.y, f.w, f.h, x, y, w, h)
    )
end

-- Press at a point, travel to another in about a third of a second, and let go. `drags` is the window that comes along.
local function dragTo(fx, fy, tx, ty, drags, during)
    mac.at = { x = fx, y = fy }
    pass(0.1)
    mac.mouse = true
    local w = drags and mac.get(drags)
    local ox, oy = w and w.f.x, w and w.f.y
    for i = 1, 8 do
        mac.at = { x = fx + (tx - fx) * i / 8, y = fy + (ty - fy) * i / 8 }
        if w then w.f = { x = ox + mac.at.x - fx, y = oy + mac.at.y - fy, w = w.f.w, h = w.f.h } end
        pass(0.05)
    end
    if during then during() end
    pass(0.06)
    mac.mouse = false
end

local function saw()
    keys.i()
    return alerts[#alerts]
end

local function f(x, y, w, h)
    return { x = x or 300, y = y or 200, w = w or 800, h = h or 600 }
end

local T, B = 34, 1025 -- top and bottom; middle rounds to 530
local count = 0
local function test(name, fn)
    reset()
    local ok, e = pcall(fn)
    if not ok then
        print("FAIL " .. name .. ": " .. e)
        os.exit(1)
    end
    count = count + 1
end

local function layoutTests()
    test("1 to 5 windows, one at a time, holding places", function()
        mac.open(1, "Mail", f())
        run()
        at(1, 0, 34, 1710, 991, "one")
        mac.open(2, "Finder", f())
        run()
        at(1, 0, 34, 855, 991, "two")
        at(2, 855, 34, 855, 991, "two")
        mac.open(3, "Music", f())
        run()
        at(1, 0, 34, 855, 991, "three")
        at(2, 855, 34, 855, 496, "three")
        at(3, 855, 530, 855, 495, "three")
        mac.open(4, "Browser", f())
        run()
        at(1, 0, 34, 855, 496, "four")
        at(2, 855, 34, 855, 496, "four")
        at(3, 855, 530, 855, 495, "four")
        at(4, 0, 530, 855, 495, "four")
        mac.open(5, "Photos", f())
        run()
        at(5, 0, 530, 855, 495, "five")
        at(4, 0, 530, 855, 495, "five")
        at(1, 0, 34, 855, 496, "five")
        mac.close(5)
        mac.close(4)
        run()
        at(1, 0, 34, 855, 991, "back to three")
        at(3, 855, 530, 855, 495, "back to three")
    end)
    test("strip windows are skipped and never moved", function()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f(0, 530, 855, 495))
        mac.open(3, "Music", f(855, 530, 856, 499))
        mac.strip = { [2] = true, [3] = true }
        mac.wm = 3
        run()
        at(1, 0, 34, 1710, 991, "mail fills")
        at(2, 0, 530, 855, 495, "finder untouched")
        assert(saw():find("Arranging: Mail\nIn the strip: Finder, Music", 1, true), saw())
        mac.strip = { [3] = true }
        run()
        at(1, 0, 34, 855, 991, "finder joins")
        at(2, 855, 34, 855, 991, "finder joins")
    end)
    test("each signal works without the other", function()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f())
        mac.strip = { [2] = true }
        mac.wm = 3
        mac.axStrip = false
        run()
        at(1, 0, 34, 1710, 991, "sizes only")
        reset()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f())
        mac.strip = { [2] = true }
        mac.stripFull = true
        run()
        at(1, 0, 34, 1710, 991, "list only")
        at(2, 300, 200, 800, 600, "list only")
    end)
    test("does nothing when it can't tell", function()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f(), { odd = { x = 50, y = 50, w = 700, h = 100 } })
        run()
        assert(moves == 0)
        assert(saw():find("Finder is drawn at a size"))
        reset()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f())
        mac.wm = 3
        run() -- strip shown, neither signal
        assert(moves == 0)
        assert(saw():find("can't see which"))
        reset()
        mac.ax = false
        mac.open(1, "Mail", f())
        run()
        assert(moves == 0)
        mac.ax = true
        run()
        assert(moves >= 1)
    end)
    test("waits for the mouse and for things to settle", function()
        mac.open(1, "Mail", f())
        mac.mouse = true
        run()
        assert(moves == 0)
        mac.mouse = false
        for i = 1, 10 do
            mac.get(1).f.x = i
            run(1)
        end
        assert(moves == 0)
        run()
        assert(moves >= 1)
    end)
    test("your own move stays; dragging the split follows", function()
        for i = 1, 3 do
            mac.open(i, "App" .. i, f(i * 10))
        end
        run()
        local m = moves
        mac.get(2).f = f(500, 300, 855, 496)
        run()
        assert(moves == m, "moved it back")
        mac.open(4, "App4", f())
        run()
        at(2, 855, 34, 855, 496, "new window rearranges")
        mac.get(1).f.w = 1000
        run()
        at(2, 1000, 34, 710, 496, "drag")
        at(4, 0, 530, 1000, 495, "drag")
        mac.get(3).f = { x = 700, y = 530, w = 1010, h = 495 }
        run()
        at(1, 0, 34, 700, 496, "drag from the right")
    end)
    test("stubborn sizes don't cause a loop", function()
        mac.open(1, "Music", f(), { snap = 7 })
        mac.open(2, "Browser", f(400), { minw = 1000 })
        run(4)
        local m = moves
        run(50)
        assert(moves == m, "kept moving")
    end)
    test("main key, widths and pause", function()
        for i = 1, 3 do
            mac.open(i, "App" .. i, f(i * 10))
        end
        run()
        mac.focus = 3
        keys["return"]()
        pass(0.3)
        at(3, 0, 34, 855, 991, "main")
        at(1, 855, 530, 855, 495, "main")
        run()
        mac.order = 2
        local m = moves
        run()
        assert(moves == m, "changing focus moved windows")
        keys.l()
        run()
        at(3, 0, 34, 941, 991, "wider")
        keys.h()
        keys.h()
        run()
        at(3, 0, 34, 770, 991, "narrower")
        keys.t()
        mac.open(4, "App4", f())
        m = moves
        run()
        assert(moves == m)
        assert(saw() == "Scooch is paused.")
        keys.t()
        run()
        assert(moves > m)
    end)
    test("tabs keep the place, dialogs and left-alone apps are skipped", function()
        mac.open(1, "Finder", f(10))
        mac.open(2, "Browser", f(20))
        run()
        local old = mac.get(1).f
        mac.close(1)
        mac.open(7, "Finder", { x = old.x, y = old.y, w = old.w, h = old.h })
        run()
        at(7, 0, 34, 855, 991, "tab")
        local m = moves
        mac.open(8, "Settings", f(1, 1, 740, 600))
        mac.open(9, "Browser", f(), { dialog = true })
        mac.open(10, "Tool", f(), { fixed = true })
        run()
        assert(moves == m)
    end)
    test("a stage keeps its places while it's in the strip", function()
        mac.open(1, "Finder", f(10))
        mac.open(2, "Browser", f(20))
        run()
        mac.open(3, "Finder", { x = 0, y = 34, w = 855, h = 991 })
        mac.strip = { [1] = true, [2] = true }
        run()
        at(3, 0, 34, 1710, 991, "other stage")
        mac.strip = { [3] = true }
        run()
        at(1, 0, 34, 855, 991, "return")
        at(2, 855, 34, 855, 991, "return")
    end)
    test("a new display size rearranges", function()
        mac.open(1, "A", f(1))
        mac.open(2, "B", f(2))
        run()
        mac.area = { x = -1080, y = -400, w = 1080, h = 1895 }
        mac.get(1).f.x = -900
        run()
        at(1, -1080, -400, 540, 1895, "portrait")
        at(2, -540, -400, 540, 1895, "portrait")
    end)
    test("an app that stops answering", function()
        mac.open(1, "A", f(1))
        mac.open(2, "B", f(2))
        mac.noAX.B = true
        run(4)
        assert(moves == 0)
        run()
        assert(moves >= 1)
        mac.get(1).obj.frame = function()
            error("gone")
        end
        mac.open(3, "C", f())
        run()
        assert(saw():find("Leaving everything alone"))
    end)
    test("strip hidden off screen, and a window that won't go below 552", function()
        mac.open(1, "Mail", { x = 8, y = 42, w = 844, h = 975 })
        mac.open(2, "Calendar", { x = 860, y = 42, w = 842, h = 552 }, { minh = 552 })
        mac.open(3, "Music", { x = 860, y = 534, w = 842, h = 484 })
        mac.open(4, "Finder", f(0, 530, 855, 495), { thumb = { x = -184, y = 640, w = 130, h = 105 } })
        mac.open(5, "Photos", f(), { thumb = { x = -184, y = 396, w = 130, h = 102 } })
        mac.open(6, "Maps", f(), { thumb = { x = -184, y = 522, w = 130, h = 97 } })
        mac.strip = { [4] = true, [5] = true, [6] = true }
        mac.wm = 6
        run()
        assert(
            saw() == "Arranging: Mail, Calendar, Music\nIn the strip: Finder, Photos, Maps"
                or saw():find("In the strip: Finder"),
            saw()
        )
        at(1, 0, 34, 855, 991, "main")
        at(2, 855, 34, 855, 552, "tall one")
        at(3, 855, 586, 855, 439, "neighbour below it")
        local m = moves
        run(50)
        assert(moves == m, "kept moving")
        mac.area = { x = 8, y = 42, w = 1694, h = 976 }
        mac.get(1).f.x = 9
        run()
        at(2, 855, 42, 847, 552, "inset")
        at(3, 855, 594, 847, 424, "inset")
        mac.focus = 2
        keys["return"]()
        run()
        at(2, 8, 42, 847, 976, "main now")
        at(1, 855, 42, 847, 488, "back to halves")
        at(3, 855, 530, 847, 488, "back to halves")
    end)
    test("tall windows in the other spots", function()
        for i = 1, 4 do
            mac.open(i, "App" .. i, f(i * 10))
        end
        mac.get(4).minh = 600
        run()
        at(4, 0, 425, 855, 600, "lower left")
        at(1, 0, 34, 855, 391, "above it")
        at(2, 855, 34, 855, 496, "right side")
        at(3, 855, 530, 855, 495, "right side")
        mac.open(5, "App5", f(), { minh = 650 })
        run()
        at(5, 0, 375, 855, 650, "layered")
        at(4, 0, 375, 855, 650, "layered")
        at(1, 0, 34, 855, 341, "layered")
        reset()
        for i = 1, 3 do
            mac.open(i, "App" .. i, f(i * 10), { minh = 600 })
        end
        run(40)
        at(3, 855, 425, 855, 600, "both too tall, lower stays on screen")
        at(2, 855, 34, 855, 600, "both too tall")
        local m = moves
        run(50)
        assert(moves == m, "kept moving")
    end)
    test("everything on the stage, strip empty", function()
        mac.open(1, "Mail", f())
        mac.open(2, "Finder", f(400))
        run()
        at(1, 0, 34, 855, 991, "empty strip")
    end)
    test("a slow window isn't taken for a tall one", function()
        for i = 1, 2 do
            mac.open(i, "App" .. i, f(i * 10))
        end
        run()
        mac.get(2).minh = 991
        mac.open(3, "App3", f())
        run()
        mac.get(2).minh = nil
        mac.open(4, "App4", f())
        run()
        at(2, 855, 34, 855, 496, "slow")
    end)
end

local plain = { gap = 0, edge = 0, size = 100, moveTime = 0 }
options = plain
layoutTests()
options = { gap = 0, edge = 0, size = 100 }
layoutTests() -- the same results, animated
options = {}

test("8 px between windows and around the edges", function()
    mac.open(1, "A", f(1))
    run()
    at(1, 219, 42, 1271, 975, "one")
    mac.open(2, "B", f(2))
    run()
    at(1, 8, 42, 843, 975, "two")
    at(2, 859, 42, 843, 975, "two")
    mac.open(3, "C", f(3))
    run()
    at(2, 859, 42, 843, 484, "three")
    at(3, 859, 534, 843, 483, "three")
    mac.open(4, "D", f(4))
    run()
    at(1, 8, 42, 843, 484, "four")
    at(4, 8, 534, 843, 483, "four")
end)

test("gaps on many screens: equal, whole and never overlapping", function()
    local M = mod
    for _, a in ipairs({
        { 0, 34, 1710, 991 },
        { 0, 25, 1440, 875 },
        { -3840, -300, 3840, 2135 },
        { 1440, 0, 1920, 1055 },
        { -1080, -411, 1080, 1895 },
        { 7, 13, 1021, 701 },
        { 0, 0, 5120, 1415 },
    }) do
        local area = { x = a[1], y = a[2], w = a[3], h = a[4] }
        for n = 1, 6 do
            for _, share in ipairs({ 0.25, 0.5, 0.61, 0.85 }) do
                for _, needs in ipairs({ {}, { [2] = 552 }, { [3] = 400 }, { [4] = 390, [1] = 200 } }) do
                    local s = M._spots(n, area, share, needs)
                    local r, b = area.x + area.w - 8, area.y + area.h - 8
                    for i, w in ipairs(s) do
                        assert(w.x % 1 == 0 and w.y % 1 == 0 and w.w > 0 and w.h > 0)
                        assert(w.x >= area.x + 8 and w.y >= area.y + 8 and w.x + w.w <= r and w.y + w.h <= b, "edges")
                    end
                    local function gapX(l, q)
                        assert(s[q].x - (s[l].x + s[l].w) == 8, "gap across")
                    end
                    local function gapY(u, l)
                        assert(s[l].y - (s[u].y + s[u].h) == 8, "gap down")
                    end
                    if n >= 2 then gapX(1, 2) end
                    if n >= 3 then
                        gapX(1, 3)
                        gapY(2, 3)
                    end
                    if n >= 4 then
                        gapY(1, 4)
                        gapX(4, 3)
                    end
                    if n >= 3 and needs[2] then assert(s[2].h >= 552) end
                end
            end
        end
    end
end)

test("a least height of 552 with gaps, and a drag of the split", function()
    mac.open(1, "Mail", f(1))
    mac.open(2, "Calendar", f(2), { minh = 552 })
    mac.open(3, "Music", f(3))
    run(20)
    at(2, 859, 42, 843, 552, "tall")
    at(3, 859, 602, 843, 415, "8 below it")
    local m = moves
    run(50)
    assert(moves == m, "kept moving")
    mac.get(1).f.w = 1000
    run()
    assert(mac.get(1).f.w == 1000, "left width kept: " .. mac.get(1).f.w)
    at(2, 1016, 42, 686, 552, "right follows the drag")
end)

test("one window: 75% by default, and your own size sticks", function()
    mac.open(1, "A", f(1))
    run()
    at(1, 219, 42, 1271, 975, "default")
    mac.get(1).f = f(100, 80, 1500, 900)
    run()
    at(1, 100, 80, 1500, 900, "yours stays")
    mac.open(2, "B", f(2))
    mac.strip = { [1] = true }
    run()
    at(2, 219, 42, 1271, 975, "another stage gets the default")
    mac.strip = { [2] = true }
    run()
    at(1, 100, 80, 1500, 900, "still yours on coming back")
    mac.strip = {}
    run()
    at(1, 8, 42, 843, 975, "two")
    at(2, 859, 42, 843, 975, "two")
    mac.close(2)
    run()
    at(1, 100, 80, 1500, 900, "yours again on its own")
    mac.area = { x = 0, y = 25, w = 1440, h = 875 }
    mac.get(1).f.x = 90
    run()
    at(1, 186, 33, 1068, 859, "a different screen starts from the default")
end)

local function pick(title)
    for _, item in ipairs(mac.bar.menu()) do
        if item.title == title then return item.fn() end
    end
    error("no menu item " .. title)
end

test("one window: sizes and shapes on any screen", function()
    local M = mod
    local function solo(size, shape, w, h)
        mac.area = { x = 0, y = 0, w = w + 16, h = h + 16 }
        if not mac.panel then pick("Settings…") end
        mac.post({ gap = 8, edge = 8, size = size, shape = shape })
        return M._spots(1, mac.area, 0.5)[1]
    end
    local function is(s, w, h)
        assert(s.w == w and s.h == h, s.w .. "x" .. s.h .. ", wanted " .. w .. "x" .. h)
        assert(
            math.abs((s.x - 8) - (mac.area.w - 8 - s.x - s.w)) <= 1
                and math.abs((s.y - 8) - (mac.area.h - 8 - s.y - s.h)) <= 1,
            "not centered"
        )
    end
    is(solo(75, "full", 1600, 1000), 1200, 1000)
    is(solo(100, "5:4", 1600, 1000), 1250, 1000)
    is(solo(80, "5:4", 1600, 1000), 1000, 800)
    is(solo(60, "4:3", 1600, 1200), 960, 720)
    is(solo(50, "square", 1600, 1000), 500, 500)
    is(solo(100, "wide", 1600, 1000), 1600, 900)
    is(solo(100, "wide", 1000, 1600), 1000, 563)
    is(solo(100, "square", 1000, 1600), 1000, 1000)
    is(solo(30, "full", 5000, 1000), 1500, 1000)
end)

test("sliders move the real windows at once, and the choice is kept", function()
    for i = 1, 3 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    run()
    pick("Settings…")
    assert(mac.panel.shown == 1)
    mac.at = { x = 1400, y = 120 }
    pass(0.1)
    mac.mouse = true -- on a slider, over window 2
    for g = 9, 30 do
        mac.at.x = 1400 + g * 5
        mac.post({ gap = g, edge = 8, size = 75, shape = "full" })
        assert(mac.get(2).f.x - (mac.get(1).f.x + mac.get(1).f.w) == g, "lags behind")
        pass(0.05)
    end
    assert(#mac.lit == 0 and mac.panel.js[#mac.panel.js] == "ready()")
    mac.mouse = false
    run()
    at(1, 8, 42, 832, 975, "30 apart")
    at(2, 870, 42, 832, 473, "30 apart")
    at(3, 870, 545, 832, 472, "30 apart")
    local m = moves
    run(40)
    assert(moves == m, "kept moving")
    mac.post({ gap = 30, edge = 0, size = 75, shape = "full" })
    run()
    at(1, 0, 34, 840, 991, "no edge")
    reset(true)
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    at(1, 0, 34, 840, 991, "after a restart")
end)

test("reset goes back to the defaults in the file", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    pick("Settings…")
    mac.post({ gap = 40, edge = 40, size = 30, shape = "square" })
    run()
    at(1, 40, 74, 795, 911, "wide apart")
    mac.post({ reset = true })
    run()
    at(1, 8, 42, 843, 975, "reset")
    assert(next(saved) == nil)
    assert(
        mac.encoded.gap == 8
            and mac.encoded.size == 75
            and mac.encoded.shape == "full"
            and mac.panel.js[#mac.panel.js - 1]:find("^show")
    )
end)

test("a lone window you sized takes a new size, but not a new edge", function()
    mac.open(1, "A", f(1))
    run()
    mac.get(1).f = f(100, 80, 1500, 900)
    run()
    pick("Settings…")
    mac.post({ gap = 8, edge = 20, size = 75, shape = "full" })
    run()
    at(1, 100, 80, 1500, 900, "edge")
    mac.post({ gap = 8, edge = 8, size = 80, shape = "5:4" })
    at(1, 367, 139, 975, 780, "at once")
    run()
    at(1, 367, 139, 975, 780, "size")
    mac.post({ gap = 8, edge = 8, size = 50, shape = "5:4" })
    run()
    at(1, 550, 285, 609, 488, "a second change isn't taken for yours")
end)

test("a change halfway through a move, or while paused", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run(3)
    pass(0.05)
    pick("Settings…")
    mac.post({ gap = 20, edge = 8, size = 75, shape = "full" })
    at(2, 865, 42, 837, 975, "halfway")
    run()
    at(2, 865, 42, 837, 975, "halfway")
    pick("Pause")
    assert(alerts[#alerts] == "Scooch is paused" and mac.panel.js[#mac.panel.js] == "note(true)")
    local m = moves
    mac.post({ gap = 0, edge = 8, size = 75, shape = "full" })
    run()
    assert(moves == m, "moved while paused")
    pick("Resume")
    run()
    at(2, 855, 42, 847, 975, "resumed")
end)

test("nonsense in the saved settings is reined in", function()
    saved.scooch = { gap = 900, edge = "x", size = -4, shape = "blob" }
    reset(true)
    mac.open(1, "A", f(1))
    run()
    at(1, 601, 42, 508, 975, "reined in")
    saved.scooch = "junk"
    reset(true)
    mac.open(1, "A", f(1))
    run()
    at(1, 219, 42, 1271, 975, "junk")
    pick("Settings…")
    mac.post("hello")
    mac.post({})
    run()
    at(1, 219, 42, 1271, 975, "empty")
end)

test("dragging the settings window, closing it, and turning Scooch off", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    pick("Settings…")
    local m = moves
    dragTo(1500, 70, 300, 300)
    run()
    assert(moves == m and #mac.lit == 0)
    mac.panel.closed()
    dragTo(1200, 50, 300, 300, 2)
    run()
    at(2, 8, 42, 843, 975, "closed, so a drag is a drag")
    pick("Settings…")
    pick("Settings…")
    assert(mac.panel.shown == 2)
    pick("Turn Off Until Hammerspoon Restarts")
    assert(not mac.bar and not mac.panel and next(mac.timers) == nil and next(keys) == nil)
    m = moves
    mac.open(3, "C", f(3))
    clock = clock + 1
    assert(moves == m)
end)

test("moves are smooth, eased and together", function()
    mac.open(1, "A", { x = 300, y = 100, w = 900, h = 700 })
    mac.open(2, "B", { x = 700, y = 100, w = 900, h = 700 })
    run(2)
    pass(0.31)
    local seen = { {}, {} }
    for _, s in ipairs(mac.steps) do
        table.insert(seen[s.id], s)
    end
    assert(#seen[1] >= 8 and #seen[2] >= 8, "too few steps: " .. #seen[1] .. " " .. #seen[2])
    for id = 1, 2 do
        local last, gap = nil, math.huge
        for i, s in ipairs(seen[id]) do
            assert(not last or (id == 1 and s.x <= last.x or id == 2 and s.x >= last.x), "went backwards")
            last = s
        end
        local a, z = seen[id][2], seen[id][#seen[id]]
        local n = #seen[id]
        local function step(i)
            return math.abs(seen[id][i].x - seen[id][i - 1].x)
        end
        local mid = step(n // 2 + 1)
        assert(math.abs(seen[id][1].x - (id == 1 and 300 or 700)) < mid and step(n) < mid, "not eased")
        for i = 2, n do
            assert(step(i) <= 40, "jolt of " .. step(i))
        end
    end
    assert(math.abs(seen[1][1].t - seen[2][1].t) < 1e-6, "not together")
    assert(seen[1][#seen[1]].t - seen[1][1].t <= 0.31)
    run()
    at(1, 8, 42, 843, 975, "end")
    at(2, 859, 42, 843, 975, "end")
end)

test("a window opened, closed or quit halfway settles cleanly", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run(2)
    pass(0.1)
    mac.open(3, "C", f(3))
    run()
    at(1, 8, 42, 843, 975, "opened")
    at(2, 859, 42, 843, 484, "opened")
    at(3, 859, 534, 843, 483, "opened")
    mac.open(4, "D", f(4))
    run(2)
    pass(0.1)
    mac.get(4).gone = true
    pass(0.02)
    mac.close(4)
    run()
    at(1, 8, 42, 843, 975, "quit")
    at(3, 859, 534, 843, 483, "quit")
end)

test("pressing the mouse ends the animation at once and leaves you in charge", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run(2)
    pass(0.1)
    mac.mouse = true
    pass(0.02)
    at(1, 8, 42, 843, 975, "mouse")
    local m = moves
    mac.get(2).f = f(600, 300, 843, 975)
    pass(2)
    assert(moves == m)
    mac.mouse = false
    run()
    at(2, 600, 300, 843, 975, "your move stays")
end)

test("keys pressed halfway aren't lost", function()
    for i = 1, 3 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    run()
    mac.focus = 3
    keys["return"]()
    pass(0.1)
    keys.l()
    keys.l()
    run()
    at(3, 8, 42, 1012, 975, "main and wider")
    at(1, 1028, 534, 674, 483, "main and wider")
    keys.t()
    local m = moves
    pass(1)
    assert(moves == m)
    keys.t()
    run()
    mac.focus = 1
    keys["return"]()
    pass(0.1)
    keys.t()
    at(1, 8, 42, 1012, 975, "pausing finishes the move")
end)

test("every app grows smoothly; the edge that stays put never stirs", function()
    bundles.Mail = "com.example.mail"
    mac.open(1, "Music", f(1))
    mac.open(2, "Finder", f(2))
    mac.open(3, "Mail", f(3))
    run()
    mac.steps = {}
    local w, heights, gone = mac.get(3), {}, clock
    local set = w.obj._setSize
    w.obj._setSize = function(o, z)
        set(o, z)
        heights[#heights + 1] = { h = z.h, bottom = w.f.y + w.f.h, t = clock }
    end
    mac.close(2)
    run()
    at(3, 859, 42, 843, 975, "grown")
    assert(#heights >= 14, "only " .. #heights .. " steps")
    bundles.Mail = nil
    assert(heights[1].t - gone <= 0.35, "waited " .. heights[1].t - gone)
    for i, x in ipairs(heights) do
        assert(x.bottom == 1017, "bottom edge at " .. x.bottom)
        assert(i == 1 or x.h - heights[i - 1].h <= 45, "jolt")
    end
    for _, s in ipairs(mac.steps) do
        assert(s.x == 859, "sideways")
    end
end)

test("growing in place changes the size alone", function()
    for i = 1, 3 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    run()
    mac.steps = {}
    mac.close(3)
    run()
    at(2, 859, 42, 843, 975, "grown downward")
    assert(#mac.steps == 0, "it was moved too")
end)

test("a slow app gets fewer steps in the same time, not one jump", function()
    mac.open(1, "A", f(1))
    mac.open(2, "Slow", f(2), { lag = 0.03 })
    mac.open(3, "C", f(3))
    run()
    mac.get(2).sizes = 0
    local began = clock
    mac.close(3)
    while mac.get(2).f.h < 975 do
        pass(0.01)
        assert(clock - began < 0.8, "too long")
    end
    assert(mac.get(2).sizes >= 4 and mac.get(2).sizes <= 8, mac.get(2).sizes .. " steps")
    run()
    at(2, 859, 42, 843, 975, "slow")
end)

test("an app on the resizeOnce list still changes in one step", function()
    options = { resizeOnce = { ["test.A"] = true } }
    reset()
    options = {}
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    assert(mac.get(1).sizes == 1)
    at(1, 8, 42, 843, 975, "once")
end)

test("dropping one window on another swaps them", function()
    for i = 1, 3 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    run()
    dragTo(1200, 550, 400, 500, 3, function()
        assert(
            mac.target
                and #mac.target == 1
                and mac.target[1].x == 8
                and mac.target[1].h == 975
                and not mac.target[1].outlined,
            "target not lit"
        )
    end)
    pass(0.45)
    at(3, 8, 42, 843, 975, "swapped with main")
    at(1, 859, 534, 843, 483, "swapped with main")
    at(2, 859, 42, 843, 484, "left alone")
    assert(not mac.target and mac.canvases == 1, "highlight")
    run()
    local m = moves
    run(50)
    assert(moves == m, "kept moving")
    dragTo(1200, 60, 1300, 700, 2)
    run()
    at(2, 859, 534, 843, 483, "within the right side")
    at(1, 859, 42, 843, 484, "within the right side")
    mac.open(4, "App4", f(4))
    run()
    at(3, 8, 42, 843, 484, "places hold")
    at(4, 8, 534, 843, 483, "places hold")
end)

test("dropped anywhere else, it glides back", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    dragTo(1200, 50, 1000, 300, 2)
    run()
    at(2, 859, 42, 843, 975, "own spot")
    dragTo(1200, 50, 855, 300, 2)
    run()
    at(2, 859, 42, 843, 975, "between the two")
    dragTo(300, 50, 300, 1060, 1)
    run()
    at(1, 8, 42, 843, 975, "over the Dock")
end)

test("text selections, clicks and resizes never swap", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    local m = moves
    dragTo(1200, 300, 300, 600)
    run()
    dragTo(1200, 50, 1204, 52, 2)
    run()
    assert(moves == m, "moved")
    assert(#mac.lit == 0, "lit up")
    mac.at = { x = 851, y = 500 }
    pass(0.1)
    mac.mouse = true
    for i = 1, 6 do
        mac.at.x = 851 + i * 20
        mac.get(1).f.w = 843 + i * 20
        pass(0.05)
    end
    mac.mouse = false
    run()
    assert(#mac.lit == 0)
    at(1, 8, 42, 963, 975, "split drag")
    at(2, 979, 42, 723, 975, "split drag")
    mac.at = { x = 980, y = 500 }
    pass(0.1)
    mac.mouse = true
    for i = 1, 6 do
        mac.at.x = 980 - i * 30
        local w = mac.get(2).f
        w.x, w.w = 979 - i * 30, 723 + i * 30
        pass(0.05)
    end
    mac.mouse = false
    run()
    assert(#mac.lit == 0, "lit up while resizing")
    at(1, 8, 42, 783, 975, "split drag from the right")
    at(2, 799, 42, 903, 975, "split drag from the right")
end)

test("a lone window is still yours to move", function()
    mac.open(1, "A", f(1))
    run()
    dragTo(600, 50, 900, 200, 1)
    run()
    at(1, 519, 192, 1271, 975, "stays")
    assert(#mac.lit == 0)
end)

test("layered windows: it trades with the one in front", function()
    for i = 1, 6 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    mac.order = 2
    run() -- 6 is in front
    dragTo(1200, 50, 300, 700, 2)
    run()
    at(2, 8, 534, 843, 483, "down")
    at(6, 859, 42, 843, 484, "up")
    at(4, 8, 534, 843, 483, "behind")
    at(5, 8, 534, 843, 483, "behind")
    dragTo(300, 540, 400, 900, 5)
    run()
    at(5, 8, 534, 843, 483, "same layer goes back")
    at(6, 859, 42, 843, 484, "same layer goes back")
end)

test("a tall window keeps its room after a swap", function()
    mac.open(1, "Mail", f(1))
    mac.open(2, "Calendar", f(2), { minh = 552 })
    mac.open(3, "Music", f(3))
    run(20)
    dragTo(1200, 50, 1200, 800, 2)
    run(20)
    at(2, 859, 465, 843, 552, "below")
    at(3, 859, 42, 843, 415, "above")
    dragTo(1200, 470, 300, 500, 2)
    run(20)
    at(2, 8, 42, 843, 975, "main")
    at(1, 859, 534, 843, 483, "Mail")
end)

test("dragged into the strip or to the very edge", function()
    for i = 1, 3 do
        mac.open(i, "App" .. i, f(i * 10))
    end
    run()
    dragTo(1200, 550, 20, 500, 3, function()
        mac.strip = { [3] = true }
    end)
    run()
    at(1, 8, 42, 843, 975, "strip")
    at(2, 859, 42, 843, 975, "strip")
    assert(not mac.target)
    mac.strip = {}
    run()
    dragTo(1200, 550, 1709, 600, 3)
    mac.get(3).f = { x = 855, y = 34, w = 855, h = 991 }
    run()
    at(3, 859, 534, 843, 483, "macOS tiled it, so it goes back")
    dragTo(1200, 550, 9, 300, 3)
    pass(0.02)
    mac.get(3).f = { x = 0, y = 34, w = 855, h = 991 }
    run()
    at(3, 8, 42, 843, 975, "tiled left on main: a swap")
    at(1, 859, 534, 843, 483, "a swap")
end)

test("no swap while paused, and a drop just after windows settle", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    keys.t()
    dragTo(1200, 50, 300, 300, 2)
    run()
    assert(mac.get(1).f.x == 8 and mac.get(2).f.x == -41 and #mac.lit == 0)
    keys.t()
    reset()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    while mac.get(2).f.x ~= 859 or mac.get(1).f.x ~= 8 do
        pass(0.01)
    end
    pass(0.02)
    dragTo(1200, 50, 300, 300, 2)
    run()
    at(2, 8, 42, 843, 975, "early drag")
    at(1, 859, 42, 843, 975, "early drag")
end)

test("a window that rests off its spot isn't nudged on every visit", function()
    mac.open(1, "Music", f(1), { snap = 7 })
    mac.open(2, "B", f(2))
    run()
    mac.open(3, "C", f(3))
    mac.strip = { [1] = true, [2] = true }
    run()
    local m = moves
    mac.strip = { [3] = true }
    run()
    assert(moves == m, "nudged")
    mac.get(1).f.x = 400
    mac.strip = { [1] = true, [2] = true }
    run()
    mac.strip = { [3] = true }
    run()
    at(1, 8, 42, 843, 968, "but a moved one goes back")
end)

local COL = { { 8, 559 }, { 575, 560 }, { 1143, 559 } }
local function col(id, n, msg)
    at(id, COL[n][1], 42, COL[n][2], 975, msg)
end

local function three(...)
    for i, app in ipairs({ ... }) do
        mac.open(i, app, f(i * 10), app == "Wide" and { minw = 700 } or nil)
    end
    run()
end

test("dropping a small window on the line makes columns, with it in the middle", function()
    three("A", "B", "C")
    dragTo(1200, 550, 870, 500, 3, function()
        assert(
            #mac.target == 3 and mac.target[2].strong and mac.target[2].outlined and not mac.target[1].strong,
            "outline"
        )
        assert(math.abs(mac.target[2].x - 575) <= 2 and math.abs(mac.target[2].w - 560) <= 4)
    end)
    run()
    col(1, 1, "main")
    col(3, 2, "dropped")
    col(2, 3, "other")
    assert(#alerts == 0 and mac.canvases == 1)
    local m = moves
    run(50)
    assert(moves == m, "kept moving")
    dragTo(700, 50, 300, 300, 3)
    run()
    col(3, 1, "swap")
    col(1, 2, "swap")
    col(2, 3, "swap") -- the middle of a column still swaps
    dragTo(300, 50, 500, 950, 3)
    run()
    col(3, 1, "own bottom: goes back")
    dragTo(300, 50, 1300, 950, 3, function()
        assert(#mac.target == 3 and mac.target[3].strong and mac.target[1].h > 900, "outline")
    end)
    run()
    at(1, 8, 42, 843, 975, "the third is main")
    at(2, 859, 42, 843, 484, "stacked on")
    at(3, 859, 534, 843, 483, "dropped below")
end)

test("the large window on the line goes in the middle too", function()
    three("A", "B", "C")
    dragTo(300, 50, 850, 400, 1)
    run()
    col(2, 1, "")
    col(1, 2, "")
    col(3, 3, "")
end)

test("a drag that starts on the line has to leave it first", function()
    three("A", "B", "C")
    dragTo(870, 550, 850, 600, 3)
    run()
    at(3, 859, 534, 843, 483, "never left")
    assert(#mac.lit == 0)
    dragTo(870, 550, 1200, 200, 3)
    run()
    at(3, 859, 42, 843, 484, "left it, then swapped")
end)

test("zones never overlap, and hold on a little at the borders", function()
    three("A", "B", "C")
    local kinds = {}
    local a = { ids = { 1, 2, 3 }, apps = "x", area = AREA, columns = false, spots = mod._spots(3, AREA, 0.5) }
    for _, columns in ipairs({ false, true }) do
        a.columns = columns
        if columns then a.spots = mod._columns(AREA, { 1 / 3, 1 / 3, 1 / 3 }, {}) end
        for id = 1, 3 do
            for x = -20, 1730, 5 do
                for y = 0, 1100, 5 do
                    local act = mod._dropAction(a, id, { x = x, y = y }, nil, true)
                    local kind = act and act.kind or "none"
                    kinds[kind] = (kinds[kind] or 0) + 1
                    local s = a.spots[id]
                    local own = x >= s.x and x < s.x + s.w and y >= s.y and y < s.y + s.h
                    if y < 34 or y >= 1025 or x < 0 or x >= 1710 then
                        assert(kind == "none", "outside the screen")
                    elseif not columns and math.abs(x - 855) <= 50 then
                        assert(kind == "columns" and act.order[2] == id)
                    elseif own then
                        assert(kind == "none", "over itself")
                    elseif columns and kind ~= "none" then
                        assert((kind == "big") == (y >= 42 + 975 * 0.7), kind .. " at " .. y)
                        if kind == "big" then assert(act.order[3] == id) end
                    else
                        assert(kind == "swap" or kind == "none")
                    end
                end
            end
        end
    end
    assert(kinds.swap > 1000 and kinds.columns > 1000 and kinds.big > 1000)
    a.columns, a.spots = false, mod._spots(3, AREA, 0.5)
    local on = mod._dropAction(a, 3, { x = 905, y = 200 }, nil, true)
    assert(on.kind == "columns")
    assert(mod._dropAction(a, 3, { x = 915, y = 200 }, on, true).kind == "columns", "lets go too soon")
    assert(mod._dropAction(a, 3, { x = 915, y = 200 }, nil, true).kind == "swap")
    assert(mod._dropAction(a, 3, { x = 925, y = 200 }, on, true).kind == "swap", "won't let go")
    a.ids = { 1, 2 }
    a.spots = mod._spots(2, AREA, 0.5)
    assert(mod._dropAction(a, 2, { x = 850, y = 200 }, nil, true).kind == "swap", "two windows have no columns")
end)

test("each stage remembers, by its apps, also after a restart", function()
    three("A", "B", "C")
    dragTo(1200, 550, 860, 500, 3)
    run()
    col(3, 2, "made")
    mac.open(4, "D", f(4))
    run()
    at(1, 8, 42, 843, 484, "four are quadrants")
    mac.close(4)
    run()
    col(3, 2, "back to three")
    mac.close(2)
    run()
    mac.open(9, "B", f(9))
    run()
    col(9, 3, "B reopened")
    mac.open(5, "X", f(1))
    mac.open(6, "Y", f(2))
    mac.open(7, "Z", f(3))
    mac.strip = { [1] = true, [3] = true, [9] = true }
    run()
    at(5, 8, 42, 843, 975, "another stage has its own")
    local kept = saved["scooch.stages"]
    assert(#kept == 1 and kept[1].apps == "test.A test.B test.C" and kept[1].three == "columns")
    reset(true)
    three("C", "A", "B")
    col(1, 1, "after a restart")
    saved["scooch.stages"] = { "x", { apps = 3 }, { apps = "test.A test.B test.C", three = "blob" } }
    reset(true)
    three("A", "B", "C")
    at(1, 8, 42, 843, 975, "junk")
end)

test("the menu switches, and the default in settings is for stages without a choice", function()
    three("A", "B", "C")
    mac.focus = 1
    pick("Switch to Three Columns")
    run()
    col(1, 1, "menu")
    pick("Switch to One Large, Two Small")
    run()
    at(1, 8, 42, 843, 975, "menu back")
    pick("Settings…")
    mac.post({ gap = 8, edge = 8, size = 75, shape = "full", three = "columns" })
    run()
    at(1, 8, 42, 843, 975, "it had a choice")
    mac.close(3)
    run()
    mac.open(4, "D", f(4))
    run()
    col(1, 1, "a new stage")
    mac.post({ gap = 8, edge = 8, size = 75, shape = "full", three = "big" })
    pass(0.2)
    assert(mac.get(1).f.w ~= 843, "it should glide")
    run()
    at(1, 8, 42, 843, 975, "default changed")
    for _, item in ipairs(mac.bar.menu()) do
        if item.title:find("^Switch") then assert(not item.disabled) end
    end
    mac.close(4)
    run()
    for _, item in ipairs(mac.bar.menu()) do
        if item.title:find("^Switch") then assert(item.disabled) end
    end
end)

test("column edges, wider and narrower, and spacing", function()
    three("A", "B", "C")
    pick("Switch to Three Columns")
    run()
    mac.at = { x = 567, y = 500 }
    pass(0.1)
    mac.mouse = true
    for i = 1, 5 do
        mac.at.x = 567 + i * 20
        mac.get(1).f.w = 559 + i * 20
        pass(0.05)
    end
    mac.mouse = false
    run()
    at(1, 8, 42, 659, 975, "first edge")
    at(2, 675, 42, 460, 975, "first edge")
    at(3, 1143, 42, 559, 975, "the third stays")
    mac.at = { x = 1144, y = 500 }
    pass(0.1)
    mac.mouse = true
    for i = 1, 5 do
        mac.at.x = 1144 + i * 20
        local w = mac.get(3).f
        w.x, w.w = 1143 + i * 20, 559 - i * 20
        pass(0.05)
    end
    mac.mouse = false
    run()
    at(1, 8, 42, 659, 975, "second edge")
    at(2, 675, 42, 560, 975, "second edge")
    at(3, 1243, 42, 459, 975, "second edge")
    assert(#mac.lit == 0)
    keys.l()
    run()
    assert(mac.get(1).f.w == 743, mac.get(1).f.w)
    for _ = 1, 30 do
        keys.l()
        pass(0.5)
    end
    run()
    for i = 1, 3 do
        assert(mac.get(i).f.w >= 251, "squashed: " .. mac.get(i).f.w)
    end
    pick("Settings…")
    mac.post({ gap = 20, edge = 0, size = 75, shape = "full", three = "big" })
    run()
    assert(mac.get(2).f.x - mac.get(1).f.w == 20 and mac.get(3).f.x + mac.get(3).f.w == 1710)
end)

test("a window too wide for its column gets the room it needs", function()
    three("A", "Wide", "C")
    pick("Switch to Three Columns")
    run(20)
    at(2, 505, 42, 700, 975, "wide")
    at(1, 8, 42, 489, 975, "narrower")
    at(3, 1213, 42, 489, 975, "narrower")
    assert(#alerts == 0)
    local m = moves
    run(50)
    assert(moves == m, "kept moving")
end)

test("no room for columns: says so and goes back, never overlapping", function()
    three("Wide", "Wide", "Wide")
    dragTo(1200, 550, 860, 500, 3)
    run(30)
    assert(alerts[1] == "Not enough room here for three columns" and #alerts == 1, #alerts)
    at(1, 8, 42, 843, 975, "one large")
    assert(saved["scooch.stages"][1].three == "big")
    local m = moves
    run(50)
    assert(moves == m, "kept moving")
    dragTo(1200, 50, 860, 500, 3, function()
        assert(not mac.target, "outlined though it can't be")
    end)
    run()
    assert(#alerts == 2)
    at(3, 859, 42, 843, 484, "went back")
end)

test("a slow window isn't taken for a wide one", function()
    three("A", "B", "C")
    local w = mac.get(2)
    pick("Switch to Three Columns")
    w.minw = 843
    run(3)
    w.minw = nil
    run(20)
    col(2, 2, "slow, then fine")
    col(1, 1, "slow, then fine")
end)

local function stage2()
    mac.auto = true
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    mac.open(3, "C", f(3))
    mac.open(4, "D", f(4))
    mac.strip = { [3] = true, [4] = true }
    run()
    at(1, 8, 42, 843, 975, "two")
end

local function wide(msg)
    at(1, 8, 42, 843, 975, msg)
    at(2, 859, 42, 843, 975, msg)
end

local function aside(msg)
    at(1, 168, 42, 763, 975, msg)
    at(2, 939, 42, 763, 975, msg)
end -- measured strip: 160
local function rest(x, y)
    mac.at = { x = x, y = y }
end

test("resting near the edge moves windows aside, and leaving brings them back", function()
    stage2()
    wide("before")
    rest(15, 500)
    pass(0.2)
    wide("not yet")
    pass(2)
    assert(mac.out, "the strip didn't come out")
    at(2, 954 - 0, 42, 748, 975, "aside")
    local m = moves
    pass(20)
    assert(moves == m, "stirs while you're there")
    rest(120, 400)
    pass(3)
    assert(mac.out and moves == m, "over the strip")
    rest(700, 500)
    pass(0.4)
    assert(moves == m, "too eager")
    pass(2)
    wide("back")
    rest(1200, 300)
    m = moves
    pass(5)
    assert(moves == m)
    wide("still")
end)

test("a pointer that jumps, stops short, or lands just outside", function()
    stage2()
    for _, x in ipairs({ 0, 3, 12, 22, -2 }) do
        rest(x, 600)
        pass(2)
        assert(mac.get(1).f.x > 150, "missed at " .. x)
        rest(1500, 200)
        pass(3)
        wide("back from " .. x)
    end
    rest(30, 600)
    pass(2)
    wide("30 is too far")
    rest(16, 60)
    pass(2)
    wide("beside the title bar")
    rest(6, 60)
    pass(2)
    assert(mac.get(1).f.x > 150, "the very edge counts there too")
end)

test("passing by, dragging and clicking don't set it off", function()
    stage2()
    local m = moves
    for _ = 1, 10 do
        rest(10, 500)
        pass(0.15)
        rest(400, 500)
        pass(0.3)
    end
    assert(moves == m, "flaps")
    rest(10, 500)
    mac.mouse = true
    pass(3)
    mac.mouse = false
    pass(0.5)
    assert(moves == m, "right after a click")
    rest(500, 500)
    pass(1)
    dragTo(300, 50, 10, 500, 1)
    pass(1.2)
    wide("goes home after the drag, not aside")
    pass(3)
    wide("and stays")
    rest(500, 500)
    pass(0.2)
    rest(10, 500)
    pass(2)
    assert(mac.get(1).f.x > 150, "then counts again")
end)

test("picking an app from the strip arranges the new stage", function()
    stage2()
    rest(10, 500)
    pass(2)
    rest(80, 480)
    pass(0.3)
    mac.mouse = true
    pass(0.1)
    mac.mouse = false
    mac.strip = { [1] = true, [2] = true }
    run()
    at(3, 8, 42, 843, 975, "picked")
    at(4, 859, 42, 843, 975, "picked")
    pass(3)
    at(3, 8, 42, 843, 975, "doesn't bounce")
    rest(800, 500)
    pass(1)
    rest(10, 500)
    pass(2)
    assert(mac.get(3).f.x > 150, "works again")
    mac.strip = { [1] = true, [2] = true, [4] = true }
    run()
    at(3, 219, 42, 1271, 975, "one left alone")
end)

test("a mouse that pushes the strip out itself: nothing is touched, whatever macOS shifts", function()
    stage2()
    mac.push, mac.shift = true, 60
    local m = moves
    rest(0, 500)
    pass(0.2)
    rest(60, 500)
    mac.push = false
    mac.auto = nil
    mac.out = true
    pass(6)
    assert(moves == m, "moved while the strip was out")
    mac.out = false
    rest(900, 500)
    pass(3)
    assert(moves == m, "took the shift for yours")
    wide("after")
    mac.get(1).f.w = 700
    rest(840, 500)
    pass(1)
end)

test("a lasting shift is put right, not taken for a move or a split", function()
    stage2()
    mac.auto = nil
    mac.out = true
    rest(1, 500)
    pass(0.2)
    mac.get(1).f.x, mac.get(1).f.w = 200, 651
    pass(1)
    rest(900, 500)
    mac.out = false
    pass(3)
    wide("put right")
    reset()
    mac.open(1, "A", f(1))
    mac.strip = {}
    run()
    rest(1, 500)
    pass(1)
    mac.get(1).f.x = 300
    pass(0.5)
    rest(900, 500)
    pass(3)
    at(1, 219, 42, 1271, 975, "a lone one too")
end)

test("always leaving room, for any number of windows", function()
    stage2()
    pick("Settings…")
    mac.post({ gap = 8, edge = 8, size = 75, shape = "full", three = "big", room = true, peek = true })
    run(20)
    assert(mac.out, "in view")
    local x = mac.get(1).f.x
    assert(x == 168 or x == 178, x)
    assert(mac.get(2).f.x + mac.get(2).f.w == 1702)
    local m = moves
    rest(5, 500)
    pass(3)
    rest(900, 500)
    pass(3)
    assert(moves == m, "no need to move aside")
    mac.strip = { [4] = true, [2] = true }
    run(20)
    assert(mac.get(1).f.x == x and mac.get(3).f.x > 900 and mac.get(3).f.x + mac.get(3).f.w == 1702, "two others")
    mac.strip = { [2] = true, [3] = true, [4] = true }
    run(20)
    local s = mac.get(1).f
    assert(s.x > x and math.abs((s.x - x) - (1702 - s.x - s.w)) <= 1, "centered in what's left")
    mac.strip = {}
    run(20)
    assert(mac.get(1).f.x == 8, "nothing in the strip, so no room kept: " .. mac.get(1).f.x)
    m = moves
    run(40)
    assert(moves == m, "kept moving")
    reset(true)
    assert(saved.scooch.room == true)
end)

test("Show the Strip in the menu", function()
    stage2()
    mac.focus = 1
    pick("Show the Strip")
    pass(4)
    assert(mac.out and mac.get(1).f.x > 150)
    pass(6)
    wide("after a while")
    pick("Show the Strip")
    pass(2)
    mac.strip = { [1] = true, [2] = true }
    run()
    at(3, 8, 42, 843, 975, "picked")
    mac.strip = {}
    mac.close(3)
    mac.close(4)
    run()
    for _, i in ipairs(mac.bar.menu()) do
        if i.title == "Show the Strip" then assert(i.disabled, "nothing to show") end
    end
end)

test("a lone window with room beside it stays put", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    mac.strip = { [2] = true }
    run()
    at(1, 219, 42, 1271, 975, "alone")
    rest(10, 500)
    pass(3)
    at(1, 219, 42, 1271, 975, "nothing to free")
end)

test("the switch turns resting off", function()
    stage2()
    pick("Settings…")
    mac.post({ gap = 8, edge = 8, size = 75, shape = "full", three = "big", room = false, peek = false })
    run()
    rest(10, 500)
    pass(4)
    wide("off")
end)

test("the Dock on the left puts the strip on the right", function()
    reset()
    mac.dock = "left"
    mac.auto = nil
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    mac.open(3, "C", f(3))
    mac.strip = { [3] = true }
    run()
    wide("before")
    rest(5, 500)
    pass(3)
    wide("the left edge is nothing now")
    rest(1700, 500)
    pass(2)
    local r = mac.get(2).f
    assert(mac.get(1).f.x == 8 and r.x + r.w < 1560, "aside on the right")
    rest(600, 500)
    pass(2)
    wide("back")
end)

test("several displays: only the one with the strip", function()
    reset()
    mac.screens = {
        { full = { x = 0, y = 0, w = 1710, h = 1107 }, area = AREA },
        { full = { x = 1710, y = 0, w = 1920, h = 1080 }, area = { x = 1710, y = 25, w = 1920, h = 1055 } },
    }
    mac.stripOn = 2
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    mac.open(5, "E", f(1800))
    mac.open(6, "F", f(2700))
    mac.open(9, "S", f(2000))
    mac.strip = { [9] = true }
    run()
    wide("first display")
    at(5, 1718, 33, 948, 1039, "second display")
    rest(10, 500)
    pass(3)
    wide("no strip on this one")
    rest(1722, 500)
    pass(2)
    assert(mac.get(5).f.x > 1860, "aside on the second")
    wide("first untouched")
    rest(2500, 500)
    pass(3)
    at(5, 1718, 33, 948, 1039, "back")
end)

test("drag to swap with a pointer that jumps", function()
    stage2()
    rest(200, 900)
    pass(0.2)
    rest(1200, 50)
    mac.mouse = true
    pass(0.02)
    mac.get(2).f = f(-41, 292, 843, 975)
    rest(300, 300)
    pass(0.4)
    mac.mouse = false
    run()
    at(2, 8, 42, 843, 975, "one jump")
    rest(1200, 50)
    pass(0.1)
    mac.mouse = true
    rest(300, 300)
    pass(0.35)
    mac.get(1).f = f(-41, 292, 843, 975)
    pass(0.1)
    mac.mouse = false
    run()
    at(1, 8, 42, 843, 975, "the window lags behind")
end)

test("stopping takes everything away, and starting again carries on", function()
    mac.open(1, "A", f(1))
    mac.open(2, "B", f(2))
    run()
    assert(mac.bar and next(mac.timers) and next(keys))
    assert(mod:stop() == mod and mac.bar == nil and next(mac.timers) == nil and next(keys) == nil)
    assert(mod:stop() == mod, "twice")
    mac.get(1).f = f(5)
    local m = moves
    assert(mod:start() == mod and mod:start() == mod)
    mac.open(3, "C", f(3))
    run()
    assert(moves > m and mac.bar)
    at(1, 8, 42, 843, 975, "again")
    at(3, 859, 534, 843, 483, "again")
end)

test("shortcuts are optional, and only the ones you name", function()
    mod:stop()
    mod:start()
    assert(next(keys) == nil)
    mod:bindHotkeys({ pause = { { "cmd" }, "p" }, nonsense = { {}, "x" } })
    assert(keys.p and not keys.x and not keys.t)
end)

print("ok: " .. count .. " tests")
