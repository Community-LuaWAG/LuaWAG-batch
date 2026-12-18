# LuaWAG-batch

`LuaWAG-batch` 是 LuaWAG 的一个轻量分支，专注于**容器批量处理**。

它保留 LuaWAG 原有的运行时、渲染、脚本和容器语义，只增加批量容器原语，并附带一组面向这些原语的内部探针和运行期冒烟测试。

这个仓库只提供引擎和基础运行层，不包含具体项目内容。

---

## 本仓库新增的内容

### `wag.container.spawn_batch`

一次调用创建 N 个普通容器，减少逐容器调用 `spawn` 带来的 Lua→C 交接和重复校验开销。

```lua
local handles = wag.container.spawn_batch(pool, count, shared, columns)
```

- `shared`：公共 spawn 参数表。
- `columns`：逐容器字段到数组的映射。
- 返回 `1..count` 的句柄数组。

逐容器白名单：

```text
x, y, vx, vy, rot, sx, sy, z, rgba, frame,
blend, vcolor, tex_alpha, hit_rx, hit_ry
```

公共字段保持公共，例如：

```text
class, group, img, collides, hit.kind,
motion, visible, layer
```

同一个字段不能同时出现在 `shared` 与 `columns`。

### `wag.container.kill_batch`

一次调用按顺序处理一批容器句柄。

```lua
wag.container.kill_batch(handles)
```

- 按输入顺序处理。
- 空数组是合法 no-op。
- 无效或已销毁的句柄按引擎错误等级处理。
- 库层自己的“死句柄跳过并记 L2”留在库层；引擎不替库层做过滤。

### `for_each_live` 的遍历优化

`container_pool` 内部增加按池维护的存活位图。

- 保持槽位升序遍历。
- 不新增容器字段。
- 不改变 dead 槽与回收语义。
- 不改变 `emit_containers` 的结果或顺序。
- 不新增公开脚本接口。

---

## 语义约定

### `spawn_batch`

- 保持现有 `spawn` 的字段默认值、字段校验规则、池容量和句柄顺序。
- 不在批量前预检池容量，不因池满做回滚。
- 在真正分配前完成 `shared`、`columns` 的结构校验和全部逐容器字段校验。
- 因此字段级的 L2 错误不会留下“已经创建但句柄未返回”的半批容器。
- 池满属于 L3，可能在分配过程中发生。
- `frame` 越界沿用原有行为：记录 L2，落回默认帧，不抛错。
- `hit` 支持两种 ellipse 模式：
  - 公共半径：`shared.hit = { kind = "ellipse", rx = ..., ry = ... }`
  - 逐容器半径：`shared.hit = { kind = "ellipse" }`，并在 `columns` 中同时提供 `hit_rx`、`hit_ry`
- `point` 和 `rect` 使用公共 `shared.hit`；第一版不支持逐容器 `rect.w / rect.h`。
- `hit` 表本身保持公共，不引入逐容器 Lua 表。

### `kill_batch`

- 与单句柄 `kill` 共用内部死亡路径。
- 不提前回收。
- 不改变帧末 `del` 派发。
- 不增加逐对象回调。

### 不变式

这个仓库不改变 LuaWAG 的容器基础约定：

- 容器仍是引擎唯一的个体系统。
- 不新增容器字段。
- 池容量仍为 32767。
- dead 槽在帧末回收前不算空位。
- 不新增逐对象回调。
- 现有 `spawn`、`kill` 等接口的行为保持不变。
- 引擎只暴露通用容器能力，不携带具体业务层的数据布局；`WagLib` 仍是原本的启动引导层。

---

## 仓库结构

```text
CMakeLists.txt
CMakePresets.json
cmake/              构建配置
src/                引擎源码
third_party/        第三方头文件和源码
runtime/            基础运行层（WagLib / Lumi Basic）
probe/              探针与冒烟测试
icon.ico / icon.png 引擎图标
LICENSE
NOTICE.md
```

`runtime/Luminosa` 只包含基础运行层，不包含游戏 Project。直接启动构建出的引擎时，如果安装根下没有 `Luminosa/Project`，进入的是没有 Project 内容的默认画面。

---

## 构建

当前验证环境为 Windows x64 + MSYS2 UCRT64。需要：

- CMake 3.28+
- Ninja
- UCRT64 GCC（C++20）
- SDL3
- LuaJIT 2.1

依赖包示例：

```powershell
pacman -S mingw-w64-ucrt-x86_64-sdl3 mingw-w64-ucrt-x86_64-luajit
```

使用预设构建：

```powershell
$env:PATH = "C:\msys64\ucrt64\bin;$env:PATH"
cmake --preset debug-with-deps
cmake --build --preset debug-with-deps
```

当前预设中的编译器路径指向 `C:/msys64/ucrt64`；MSYS2 安装位置不同时需调整 `CMakePresets.json`。

产物位于：

```text
build/debug-with-deps/bin/LuaWAG-Luminosa-ver<version>/
```

---

## 探针与冒烟测试

先构建 `debug-with-deps`，然后运行：

```powershell
powershell -ExecutionPolicy Bypass -File probe/run_probes.ps1
```

该脚本包含三组：

1. 内部 C++ 探针：容量池 live bitset 的分配、kill、recycle、复用和遍历顺序。
2. 运行期成功/L2 冒烟：`spawn_batch`、`kill_batch`、15 个字段、公共/逐容器 hit、L2 不产生半批容器。
3. L3 失败探针：每个终止级 case 使用独立引擎进程，检查触发标记、预期错误文本和终止结果。

最近一次验证结果：

```text
CONTAINER_LIVE_PROBE PASS
BATCH_PROBE PASS
7 个 L3 失败探针 PASS
PROBES PASS
```

L3 case 覆盖：

```text
shared / columns 同名字段重复
columns 数组长度不等于 count
hit 公共半径与逐容器半径混用
未注册 class
池满
kill_batch 死句柄
kill_batch 非表输入
```

更详细的探针说明见 [probe/README.md](probe/README.md)。

---

## 当前状态与范围

已完成：

```text
spawn_batch
kill_batch
for_each_live live bitset 优化
内部探针、运行期冒烟和 L3 失败探针
```

不在本仓库范围内：

```text
碰撞网格增量维护
光照遮蔽体遍历优化
批量 set_hit / replace / 按组清弹
按组清弹、批量碰撞、批量 Graze 等新语义
```

引擎端只处理通用容器字段和 hit 输入，不携带具体业务层的数据布局。
