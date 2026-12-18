-- =============================================================================
-- probe/failure/main.lua
--
-- L3 失败探针。每个 case 由 --start-node=<mode> 选择，并且必须让引擎终止；
-- 如果本应失败的调用意外返回，会写 L3_PROBE UNEXPECTED_SUCCESS 供 runner 判定失败。
--
-- 这些 case 到达 L3 后不会再走正常退出；runner 以每个 case 独立进程运行。
-- =============================================================================

local object = require("Lumi.Basic.object")

local CLASS = 61001
local UNREGISTERED_CLASS = 65534
local M = { done = false }

local function begin(mode)
    wag.log.info("L3_PROBE BEGIN " .. tostring(mode))
end

local function unexpected(mode)
    wag.log.warn("L3_PROBE UNEXPECTED_SUCCESS " .. tostring(mode))
    M.done = true
end

local function run_case(mode, pool)
    if mode == "duplicate_field" then
        begin(mode)
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            x = 1,
        }, {
            x = { 1, 2 },
        })
        unexpected(mode)
    elseif mode == "length_mismatch" then
        begin(mode)
        wag.container.spawn_batch(pool, 3, {
            class = CLASS,
        }, {
            vx = { 1, 2 },
        })
        unexpected(mode)
    elseif mode == "hit_mixed" then
        begin(mode)
        wag.container.spawn_batch(pool, 2, {
            class = CLASS,
            collides = true,
            hit = { kind = "ellipse", rx = 5, ry = 6 },
        }, {
            hit_rx = { 1, 2 },
            hit_ry = { 1, 2 },
        })
        unexpected(mode)
    elseif mode == "unregistered_class" then
        -- class 的 L3 必须先于逐容器字段的 L2；这里故意同时放一个坏类型。
        begin(mode)
        wag.container.spawn_batch(pool, 2, {
            class = UNREGISTERED_CLASS,
        }, {
            vx = { 1, "bad" },
        })
        unexpected(mode)
    elseif mode == "pool_full" then
        begin(mode)
        wag.container.spawn_batch(pool, 32767, {
            class = CLASS,
        }, {})
        wag.container.spawn_batch(pool, 1, {
            class = CLASS,
        }, {})
        unexpected(mode)
    elseif mode == "kill_dead" then
        begin(mode)
        local handles = wag.container.spawn_batch(pool, 1, {
            class = CLASS,
        }, {})
        wag.container.kill_batch(handles)
        wag.container.kill_batch(handles)
        unexpected(mode)
    elseif mode == "kill_non_table" then
        begin(mode)
        wag.container.kill_batch(123)
        unexpected(mode)
    else
        error("unknown L3_PROBE mode: " .. tostring(mode))
    end
end

function GameInit()
    local mode = wag.argv.start_node()
    object.register(CLASS, {})
    local pool = wag.container.new_pool("probe-l3")
    run_case(mode, pool)
end

function MainFrameFunc(_info)
    if M.done then
        wag.engine.exit()
    end
end

function MainRenderFunc(_info)
end
