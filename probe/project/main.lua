-- =============================================================================
-- probe/project/main.lua
--
-- 运行期冒烟/探针 Project：直接调用引擎原语，不依赖 THSTGlib。
--   · 覆盖 spawn_batch 的成功路径、公共 hit、逐容器 hit、L2 不产生半批容器
--   · 覆盖 kill_batch 的数组成功路径与空数组
--   · 失败只记录 BATCH_PROBE FAIL，不伪造引擎错误等级
--
-- 由 probe/run_probes.ps1 放入临时安装根的 Luminosa/Project/main.lua。
-- =============================================================================

local object = require("Lumi.Basic.object")

local CLASS = 61001
local M = { done = false }

local function check(condition, message)
    if not condition then
        error("BATCH_PROBE FAIL: " .. tostring(message), 2)
    end
end

local function count_live(pool)
    return wag.container.count_live(pool)
end

local function run()
    object.register(CLASS, {})

    local pool = wag.container.new_pool("probe-batch")
    check(count_live(pool) == 0, "initial live count is zero")

    -- ---- 15 个逐容器字段全部走 arrays，hit 走逐容器 ellipse 模式 ----
    local shared = {
        class = CLASS,
        group = 9,
        img = 0,
        layer = 0,
        collides = true,
        visible = true,
        motion = 0,
        hit = { kind = "ellipse" },
    }
    local columns = {
        x = { 1, 2, 3 },
        y = { 4, 5, 6 },
        vx = { 10, 20, 30 },
        vy = { 1, 2, 3 },
        rot = { 0, 1, 2 },
        sx = { 1, 2, 3 },
        sy = { 1, 2, 3 },
        z = { 0, 1, 2 },
        rgba = { 0xFFFFFFFF, 0xFF00FF00, 0xFF0000FF },
        frame = { 0, 0, 0 },
        blend = { 0, 1, 2 },
        vcolor = { 0, 1, 2 },
        tex_alpha = { 0, 1, 0 },
        hit_rx = { 3, 4, 5 },
        hit_ry = { 6, 7, 8 },
    }

    local handles = wag.container.spawn_batch(pool, 3, shared, columns)
    check(#handles == 3, "spawn_batch returned 3 handles")
    check(count_live(pool) == 3, "live count after spawn_batch is 3")
    for i = 1, 3 do
        check(wag.container.alive(handles[i]), "handle " .. i .. " alive")
    end

    wag.container.kill_batch(handles)
    check(count_live(pool) == 0, "live count after kill_batch is zero")
    for i = 1, 3 do
        check(not wag.container.alive(handles[i]), "handle " .. i .. " dead")
    end
    wag.container.kill_batch({})

    -- ---- 公共 ellipse hit：不带 hit_rx / hit_ry columns ----
    local common_ellipse = {
        class = CLASS,
        collides = true,
        hit = { kind = "ellipse", rx = 5, ry = 6 },
    }
    local h_common = wag.container.spawn_batch(pool, 2, common_ellipse, {})
    check(#h_common == 2 and count_live(pool) == 2, "common ellipse hit")
    wag.container.kill_batch(h_common)

    -- ---- point / rect 保持公共 hit ----
    local h_point = wag.container.spawn_batch(pool, 1, {
        class = CLASS,
        collides = true,
        hit = { kind = "point" },
    }, {})
    check(#h_point == 1 and count_live(pool) == 1, "common point hit")
    wag.container.kill_batch(h_point)

    local h_rect = wag.container.spawn_batch(pool, 1, {
        class = CLASS,
        collides = true,
        hit = { kind = "rect", w = 12, h = 14 },
    }, {})
    check(#h_rect == 1 and count_live(pool) == 1, "common rect hit")
    wag.container.kill_batch(h_rect)

    -- ---- L2：count=0、列类型、未知列、hit 缺失/错形状，均不得造成半批 ----
    local function expect_no_partial(label, fn)
        local before = count_live(pool)
        local ok = pcall(fn)
        check(not ok, label .. " must be rejected")
        check(count_live(pool) == before, label .. " must not allocate")
    end

    expect_no_partial("count=0", function()
        wag.container.spawn_batch(pool, 0, { class = CLASS }, {})
    end)

    expect_no_partial("non-number column", function()
        wag.container.spawn_batch(pool, 2, { class = CLASS }, {
            vx = { 1, "bad" },
        })
    end)

    expect_no_partial("unknown column", function()
        wag.container.spawn_batch(pool, 2, { class = CLASS }, {
            bogus = { 1, 2 },
        })
    end)

    expect_no_partial("ellipse missing one radius axis", function()
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            collides = true,
            hit = { kind = "ellipse" },
        }, {
            hit_rx = { 1, 2 },
        })
    end)

    expect_no_partial("point with hit arrays", function()
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            collides = true,
            hit = { kind = "point" },
        }, {
            hit_rx = { 1, 2 },
            hit_ry = { 1, 2 },
        })
    end)

    expect_no_partial("negative hit radius", function()
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            collides = true,
            hit = { kind = "ellipse" },
        }, {
            hit_rx = { -1, 2 },
            hit_ry = { 1, 1 },
        })
    end)

    expect_no_partial("hit arrays without ellipse kind", function()
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
        }, {
            hit_rx = { 1, 2 },
            hit_ry = { 1, 2 },
        })
    end)

    expect_no_partial("collides without hit", function()
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            collides = true,
        }, {})
    end)

    check(count_live(pool) == 0, "probe leaves no live containers")
end

function GameInit()
    local ok, err = pcall(run)
    if ok then
        wag.log.info("BATCH_PROBE PASS")
    else
        wag.log.warn("BATCH_PROBE FAIL: " .. tostring(err))
    end
    M.done = true
end

function MainFrameFunc(_info)
    if M.done then
        wag.engine.exit()
    end
end

function MainRenderFunc(_info)
end
