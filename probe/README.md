# probe/

引擎变体的独立探针目录。这里的程序不是引擎源码，不参与 `LuaWAG` 可执行文件。

## 内容

```text
probe/
├─ container_live_probe.cpp   内部探针：for_each_live 位图 / kill / recycle / reuse
├─ project/main.lua           运行期成功/L2 冒烟 Project：spawn_batch / kill_batch
├─ failure/main.lua           运行期 L3 失败探针 Project：每个 case 独立进程
└─ run_probes.ps1            编译内部探针、临时安装 root、启动引擎并检查日志
```

## 运行

先构建引擎：

```powershell
C:\msys64\ucrt64\bin\cmake.exe --build --preset debug-with-deps
```

再运行：

```powershell
powershell -ExecutionPolicy Bypass -File probe/run_probes.ps1
```

可选参数：

```powershell
powershell -ExecutionPolicy Bypass -File probe/run_probes.ps1 `
  -BuildDir debug-with-deps `
  -Gxx C:\msys64\ucrt64\bin\g++.exe
```

## 通过标准

```text
container_live_probe.exe 输出 CONTAINER_LIVE_PROBE PASS
引擎日志包含 BATCH_PROBE PASS
没有 BATCH_PROBE FAIL / [L4]
7 个 L3 case 各自输出 L3_PROBE BEGIN 并在触发后终止
每个 L3 case 都未出现 L3_PROBE UNEXPECTED_SUCCESS
run_probes.ps1 输出 PROBES PASS
```

## L3 失败探针 case

```text
duplicate_field    shared / columns 同名字段
length_mismatch    columns 数组长度不等于 count
hit_mixed          hit 公共半径与逐容器半径混用
unregistered_class 未注册 class（先于坏逐容器字段报出）
pool_full          填满 32767 槽后再次批量生成
kill_dead          kill_batch 传死句柄
kill_non_table     kill_batch 传非表
```

L3 会终止进程，所以这些 case 每个都单独启动一次引擎，并检查：
触发标记存在、预期错误文本出现、没有 UNEXPECTED_SUCCESS。

运行期间会生成：

```text
build/<BuildDir>/probe-bin/      内部探针 exe
build/<BuildDir>/probe-root/     临时安装根与 engine.log
```

两者都在 `build/` 下，已被 `.gitignore` 忽略。
