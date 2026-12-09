<div align="center">

# kindle-notebook-plus

**Kindle Scribe 3 官方原生笔记本增强套件（固件 `5.20.1.0.2`）**

1/4 页纵向连续滑动 · 原生工具栏录音 · 普通笔压感粗细变化

[English](README.md) | [简体中文](README_ZH.md)

![Kindle Scribe 3](https://img.shields.io/badge/Device-Kindle%20Scribe%203-black)
![Firmware 5.20.1.0.2](https://img.shields.io/badge/Firmware-5.20.1.0.2-blue)
![Session Only](https://img.shields.io/badge/RootFS-不修改系统分区%20%2F%20完全可逆-green)
![License MIT](https://img.shields.io/badge/License-MIT-lightgrey)

<br>

<img src="assets/continuous-scroll.png" alt="kindle-notebook-plus 在 Kindle Scribe 3 真机运行效果" width="440" />

*三项功能在官方原生笔记本内同时运行：顶部压感手写（`test. / 测试`）、左侧原生工具栏麦克风录音图标、底部 1/4 页连续滑动与黑色实线分页分割线。*

</div>

---

## 项目简介

**kindle-notebook-plus** 直接对 Kindle Scribe 3 官方笔记本应用（`KPPMainAppV2`）进行无侵入的内存级增强，**完整保留原生低延迟书写体验、原生 `.nbk` 存储格式以及亚马逊官方云同步**。

只需一条 `./install.sh` 命令即可一键编译、部署并同时启用全部三项增强功能；随时可通过 `./install.sh remove` 或重启设备完全还原。

---

## 功能详解

### 1. 连续滑动笔记（`continuous-notes/`）

<img src="assets/continuous-seam.png" alt="1/4 页连续滑动与 4px 黑色分割线特写" width="600" />

- **1/4 页纵向单指连续滑动**：单指上下滑动即可按 `3/4 + 1/4`、`2/4 + 2/4`、`1/4 + 3/4`、整页步进顺滑滚动，正向与反向倒滑均无整页闪跳、无局部白屏。
- **4 px 黑色实线分页分割线**：在上下两页交界处渲染清晰的 4 px 黑色实线（`divider.svg`），页面边界一目了然。
- **末页自动加页**：滑动到最后一页底部继续上滑时，自动调用原生 `EditorManager::addPage` 创建新页并无缝衔接。
- **跨分割线连续书写与擦除**：跨越黑色分割线的笔画与橡皮擦会自动在笔画坐标系（`Kindle::Stroke`）中精确拆分，分别写入上下两页原生页面，并调用 `DryInkManager::clearFrontBufferStateAll` 彻底消除滑动时的湿墨残影。
- **纯虚表 Hook**：仅修改 `KPPMainAppV2` 的 10 个虚表槽位，不修改任何 `.text` 指令代码。关闭笔记时会清除其滚动状态，在书籍和文档中滑动不受影响。

---

### 2. 原生工具栏录音（`recorder/`）

<table>
<tr>
<td valign="top" width="140" align="center">
<img src="assets/recorder-toolbar.png" alt="原生工具栏麦克风录音按钮特写" width="96" />
</td>
<td valign="top">

- **原生工具栏入口**：在官方笔记工具栏分割线上方直接注入麦克风按钮，视觉风格与系统图标完全一致。
- **一键启停录音**：点击麦克风开始录音（图标自动切换为停止方块），再次点击即刻停止并保存。
- **工作区录音提示**会在搜索栏下方显示正在录音的笔记名称。一次只能为一本笔记录音。在其他笔记里点击麦克风会显示提示，原录音继续。回到原笔记即可停止并保存。如果原笔记已不在设备上，在任意笔记点击麦克风即可停止并保存。
- **录音删除保护**会在工作区发起永久删除和确认删除时核对笔记 ID，删除文件夹时会核对其中各层级的所有笔记。删除正在录音的笔记或包含它的文件夹会提示“笔记正在录音”。停止录音后即可删除。删除操作需要本机录音服务正常响应。
- **按笔记本与页面自动归档 WAV**：通过 ALSA `arecord`（`hw:0,14`）录制 **16 kHz / 16-bit 单声道 PCM WAV**，自动保存至：
  ```text
  documents/Recordings/<NotebookId>/<PageId>/<YYYY-MM-DD_HH-MM-SS>-<id>.wav
  ```
  连接 USB 即可直接拷贝读取。录音过程中翻页或连续滚动，音频仍归属到开始录音的那一页。录音服务会记录当前笔记的页面事件，系统日志轮转后仍能识别当前页。
- **权限隔离架构**：通过轻量级 `luajit` Unix Socket 守护进程（`bridge.lua`）仅接受 UID `9000`（`framework`）的状态、启停与删除核对请求，实际录音由低权限用户 `voicetranscriptiond` 执行。

</td>
</tr>
</table>

---

### 3. 普通笔压感（`pen-pressure/`）

<img src="assets/pen-pressure.png" alt="普通钢笔压感书写效果（test. / 测试）" width="420" />

- **让普通钢笔拥有自然笔锋粗细变化**：通过 LIPC 向 `WetInkHandler` 注入 `thicknessPressureControlPoints` 曲线（`[[0,-0.5],[0.20,-0.10],[0.55,0.55],[1,1.0]]`），在保留普通钢笔（`mode 0`）圆润笔触的同时启用笔尖压感。
- **50% ~ 200% 动态线宽**：工具栏粗细档位决定基准线宽；轻落笔最细约 0.5 倍，重压最粗可达约 2.0 倍，中英文书写均可自然出锋。
- **原生持久化保存**：每条笔画的实时线宽数据随原生笔记一同保存，重新打开或同步后依然完整保留。

---

## 环境要求与兼容性

| 项目 | 说明 |
| --- | --- |
| **设备与固件** | **Kindle Scribe 3**，固件版本 **`5.20.1.0.2`**，已开启 root SSH 访问 |
| **二进制安全校验** | 注入前严格校验 `KPPMainAppV2`（同时兼容官方原版与汉化补丁版）及 `WetInkHandler` 的 SHA-256 哈希 |
| **Kindle 端依赖** | `gdb`、`arecord`、`flock` 以及 `luajit`（录音桥接会自动查找 KOReader 附带的 `/mnt/userstore/koreader/luajit` 或 `/mnt/us/koreader/luajit`） |
| **电脑端依赖** | `zig`（`brew install zig` 或 `pip install ziglang`），用于交叉编译 ARM32 硬浮点 `.so` 模块 |

---

## 快速开始

### 1. 一键安装并启用全部三项功能

将下方 `kindle` 替换为你的 SSH Host 别名或 `root@<Kindle IP>`：

```bash
git clone https://github.com/wyxu95/kindle-notebook-plus.git
cd kindle-notebook-plus

./install.sh install kindle
```

安装完成后，重新打开笔记本（或翻页一次）即可看到新的工具栏录音图标并启用连续滑动布局。

### 2. 查看实时状态

```bash
./install.sh status kindle
```

正常输出示例：
```text
KPPMainApp pid: 19502
continuous-notes: installed (setup=0xb8ad8460 pan=0xb8ad9a50 stroke=0xb8ada71c layer=0xb8adb39c)
recorder: installed (layout=0xb8a90598 tap=0xb8a90bd8)
recorder-bridge: running (socket ready)
pen-pressure: on (WetInkHandler pid=10061)
```

### 3. 一键还原

```bash
./install.sh remove kindle
```

如有正在进行的录音请先停止，再执行 `remove` 并重新打开笔记本，即可完全恢复官方默认状态。

### 按需启用与编译选项

```bash
# 只启用部分功能
./install.sh install kindle --no-recorder     # 仅连续滑动 + 普通笔压感
./install.sh install kindle --no-pressure     # 仅连续滑动 + 工具栏录音
./install.sh install kindle --no-continuous   # 仅工具栏录音 + 普通笔压感

# 跳过本地重新编译（直接部署已有 build/*.so）
./install.sh install kindle --no-build

# 使用 Python ziglang 代替全局 zig 命令
ZIG="python3 -m ziglang" ./install.sh install kindle
```

---

## 架构与安全性

三个功能分别作用于完全解耦的层级，在同一个 `KPPMainApp` 会话中互不干扰：

| 功能模块 | 实现机制 | 运行时目录 | 持久化影响 |
| --- | --- | --- | --- |
| **连续滑动笔记** | `KPPMainAppV2` 10 个纯虚表 Hook | `/var/run/kindle-continuous-notes` | 无（仅当前会话生效） |
| **工具栏录音** | `KPPMainAppV2` 2 处工具栏 Hook + 2 个删除操作虚表 Hook + `luajit` Socket | `/var/run/kindle-notebook-recorder` | WAV 保存至 `documents/Recordings/` |
| **普通笔压感** | LIPC `com.lab126.wetinkhandler setAllInOneCustomConfig` | `/var/run/kindle-pen-pressure` | 笔迹线宽原生保存于笔记中 |

- **不写入系统分区（RootFS）**：所有运行时文件均部署在 `/var/run`（tmpfs）中。设备重启后所有 Hook 自动失效，重新执行 `./install.sh install kindle` 即可恢复启用；已保存的笔记与 WAV 录音不受任何影响。
- **热更新防崩溃**：部署脚本使用原子 `mv` 并按 SHA-256 哈希命名加载 `.so`，避免原地覆写已被进程 `mmap` 的动态库。

---

## 目录结构

```text
kindle-notebook-plus/
├── install.sh                 # 统一编译、部署、状态查询与卸载脚本
├── Makefile                   # 通过 Zig 交叉编译两个 ARM32 .so 模块
├── assets/                    # Kindle Scribe 3 真机功能截图
├── continuous-notes/
│   ├── continuous_notes.c     # 1/4 页滑动、跨页笔迹拆分、分割线、自动加页
│   ├── divider.svg            # 4 px 黑色实线分割线
│   └── hook.sh                # 10 槽位纯虚表 Hook 安装/还原脚本
├── recorder/
│   ├── native-toolbar.c       # 原生工具栏按钮 Hook（5 KB 独立 ARM32 .so）
│   ├── bridge.lua             # 仅校验 UID 9000 的 Unix Socket 桥接守护进程
│   ├── notice.lua             # 工作区录音提示和跨笔记录音冲突提示
│   ├── recording.sh           # arecord 录音进程与 flock 并发控制
│   ├── active-page.sh         # 当前活跃页面 ID 解析脚本
│   ├── hook.sh                # 工具栏 Hook 安装/还原脚本
│   ├── microphone.svg         # 待机麦克风图标
│   └── stop.svg               # 录音中停止图标
└── pen-pressure/
    └── pen-pressure.sh        # WetInkHandler LIPC 压感曲线开关与状态脚本
```

## 开源协议

MIT — 详见 [LICENSE](LICENSE)。
