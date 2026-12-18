# probe/

引擎变体的独立探针目录。这里的程序不是引擎源码，不参与 `LuaWAG` 可执行文件。

## 内容

```text
probe/
├─ container_live_probe.cpp   内部探针：for_each_live 位图 / kill / recycle / reuse
├─ project/main.lua           运行期冒烟 Project：spawn_batch / kill_batch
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
run_probes.ps1 输出 PROBES PASS
```

运行期间会生成：

```text
build/<BuildDir>/probe-bin/      内部探针 exe
build/<BuildDir>/probe-root/     临时安装根与 engine.log
```

两者都在 `build/` 下，已被 `.gitignore` 忽略。
