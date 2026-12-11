# BingWallpaperLite · 极简必应每日壁纸

[English](README.md) | **简体中文**

用**一份 PowerShell 脚本**，把微软 Bing Wallpaper（应用商店版 1.1.476.0）里**唯一有用的那个功能**——每天把必应首页那张图设成桌面壁纸——重新实现一遍。

不装商店应用、不常驻后台、不加右键菜单、不弹通知、不装第三方依赖。整个仓库 **8 个文件、不到 30 KB**，几分钟就能读完、审完。

---

## 为什么会有这个项目

官方 Bing Wallpaper 除了换壁纸，还塞了一堆东西：文件夹右键菜单 COM 组件、开机常驻任务、Toast 通知、自定义协议、主题商店、Visual Search、每日小知识、新闻流、遥测……

如果你只想要「每天换一张好看的壁纸」，这些全是负担。于是有了这个项目：

- **只做一件事**：取必应每日一图 → 设成壁纸。
- **无驻留**：靠计划任务每天跑一次，跑完就退出，不占内存、不挂后台。
- **可审计**：所有逻辑都在一个 `.ps1` 里，没有二进制、没有混淆、没有网络回调。
- **零依赖**：Windows 10/11 自带的 Windows PowerShell 5.1 就能跑，也兼容 PowerShell 7。
- **不需要管理员**：只改当前用户的注册表项。
- **中文友好**：`zh-CN` / `en-US` / `ja-JP` 等市场随你选，标题跟着市场走。

## 功能对比

| 能力 | 官方版 | 本项目 |
|---|:---:|:---:|
| 每日自动更换必应壁纸 | ✅ | ✅ |
| UHD 4K 原图 | ✅ | ✅ |
| 开机后自动补一次 | ✅ | ✅（计划任务，登录后 1 分钟） |
| 文件夹右键菜单 | ✅ | ❌ 不做 |
| 常驻后台进程 / 托盘图标 | ✅ | ❌ 不做 |
| 通知、新闻、每日小知识、Visual Search、主题商店 | ✅ | ❌ 不做 |
| 遥测 | ✅ | ❌ 没有 |
| 每台显示器不同壁纸 | ✅ | ❌ 所有显示器同一张 |
| 安装方式 | 商店应用 | 绿色文件夹 + 一条计划任务 |

## 快速开始

```powershell
# 1. 克隆到任意目录（示例）
git clone https://github.com/minzhon/BingWallpaperLite.git C:\Tools\BingWallpaperLite
cd C:\Tools\BingWallpaperLite

# 2. 立刻换一次壁纸看看效果
powershell -NoProfile -ExecutionPolicy Bypass -File .\BingWallpaperLite.ps1

# 3. 装成每天自动更新（每天 00:10 + 登录后 1 分钟，隐藏窗口）
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

也可以直接双击 **`run.cmd`** 手动刷新（会显示控制台输出）。

## 日常使用

```powershell
# 普通刷新：如果今天已经是这张图，直接跳过，不重复下载
.\BingWallpaperLite.ps1

# 强制重新下载并应用
.\BingWallpaperLite.ps1 -Force

# 换个市场、换个显示方式
.\BingWallpaperLite.ps1 -Market ja-JP -Style Fit

# 静默运行：只写日志，不在控制台输出（计划任务就用这个模式）
.\BingWallpaperLite.ps1 -Quiet
```

| 参数 | 说明 |
|---|---|
| `-Market` | 市场代码：`zh-CN`、`en-US`、`ja-JP`、`de-DE`…… 决定标题语言（有时也决定图片本身）。默认读 `config.json`，再默认跟随系统区域 |
| `-Style` | `Fill`（默认）、`Fit`、`Stretch`、`Center`、`Span`、`Tile` |
| `-Force` | 忽略「今天已是最新」的判断 |
| `-Quiet` | 不打印到控制台，只写 `data\log.txt` |

### config.json

```json
{ "market": "", "style": "Fill" }
```

`"market": ""` 表示「跟随 Windows 显示语言」。优先级：命令行 > `config.json` > 系统区域 > `Fill`。

## 它到底做了什么（4 步）

```
GET https://services.bingapis.com/ge-apps/api/v2/bwc/hpimages?mkt=zh-CN
        ↓  images[0].urlbase（3840×2160 UHD 原图）
下载到 data\images\<日期>_<图片ID>.jpg
        ↓
写 HKCU\Control Panel\Desktop 的 Wallpaper / WallpaperStyle / TileWallpaper
        ↓
SystemParametersInfo(SPI_SETDESKWALLPAPER, …, SPIF_UPDATEINIFILE|SPIF_SENDCHANGE)
        ↓ 桌面立刻换图，并写入 data\state.json
```

下次运行会比对「图片 ID + 当前壁纸路径 + 显示方式」，三者都没变就直接退出，**不会重复下载**。

> 细节：中文市场的图片 URL 会在 `ts1`~`ts4.tc.mm.bing.net` 之间轮换，所以判断「是不是同一张图」用的是 URL 里的 `id=` 参数，而不是整条 URL。

### 为什么不用 `IDesktopWallpaper` COM 接口？

官方版两条路都有。实测在目标机器上 COM 这条路是坏的：`SetWallpaper` 返回 `S_OK` 但桌面毫无变化，`GetPosition` 返回 `E_INVALIDARG`，`SetPosition` 甚至让调用进程**访问违例崩溃**（`0xC0000005`）。而「注册表 + `SystemParametersInfo`」这条路会真正改写 `%APPDATA%\Microsoft\Windows\Themes\TranscodedWallpaper` 并立即生效——官方版自己也是靠这套注册表键落地的。所以本项目只保留后者。

## 安装了什么

`install.ps1` 会注册一个名为 `BingWallpaperLite-Daily` 的计划任务：

- 触发：每天 `00:10`；以及每次登录后 1 分钟（错过会补跑）
- 动作：`wscript.exe "run-hidden.vbs"` → 隐藏窗口启动 PowerShell，**不会闪黑框**
- 启动器等待 PowerShell 结束，并将退出码传给计划任务，以便识别失败。
- 身份：当前用户、交互式、普通权限
- 失败重试 2 次（间隔 5 分钟），单次最长 15 分钟

更新已有安装后，再运行一次 `install.ps1 -SkipFirstRun`，即可重新生成隐藏启动器，不会立即刷新壁纸。

## 文件说明

```
BingWallpaperLite.ps1   全部实现（约 360 行）
config.json             市场 / 显示方式
install.ps1             注册计划任务 + 生成隐藏启动器
uninstall.ps1           删除计划任务（-RemoveData 连图片一起删）
run.cmd                 双击手动运行
data\                   运行时生成：images\、state.json、log.txt（已在 .gitignore 中）
```

`data\` 和 `run-hidden.vbs` 都是运行时产物，随时可删，不影响仓库内容。

## 常见问题

**Q：跑完桌面没变化？**
Windows 会缓存壁纸。注销再登录一次，或再执行一遍 `.\BingWallpaperLite.ps1 -Force`。

**Q：官方 Bing Wallpaper 还装着，会冲突吗？**
会各自设置壁纸，但通常同一天是同一张图，所以无害。只想要精简版的话，去「设置 → 应用」把官方版卸载即可（`install.ps1` 检测到时会提示）。

**Q：多显示器能每台不同图吗？**
不能。这个接口和 `SystemParametersInfo` 都是"一张图铺满所有显示器"。需要每屏不同请用官方版。

**Q：安全吗？会联网到哪里？**
只访问 `services.bingapis.com`（图片列表）和必应图片 CDN（下载图片），没有任何遥测或第三方上报。代码全部可读，不会写系统目录。

**Q：需要管理员权限吗？**
不需要，只写 `HKCU` 和用户自己的计划任务。唯一例外：如果历史任务是由管理员创建的，改动它需要以管理员身份运行一次脚本。

## 卸载

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
# 连下载的图片和日志一起清理：
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1 -RemoveData
```

卸载只删计划任务和启动器，**不会**把壁纸改回去。
如果删除计划任务失败，脚本会报错停止，保留启动器和数据（即使指定了 `-RemoveData`）。

## 已验证

- Windows PowerShell 5.1 与 PowerShell 7 双引擎可运行
- 幂等：第二次运行输出「已是这张图，跳过」
- 只改显示方式时复用已下载图片
- 计划任务隐藏执行成功，`LastTaskResult = 0`
- 下载的 UHD 图约 3.7 MB，磁盘只保留最近 30 张

## 许可证

[MIT](LICENSE) © 2026 BingWallpaperLite contributors
