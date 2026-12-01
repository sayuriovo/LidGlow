# LidGlow

[English](README.md) · 简体中文

LidGlow 是一款菜单栏小工具，用来控制配备 PROLED XDR 显示屏的 MacBook Pro 背面那个会发光的 Apple 标志（下文简称 logo）。

<p align="center">
  <img src="docs/media/hero.gif" width="880" alt="示意图：MacBook Pro 盖子背面的灯从全暗慢慢呼吸到明亮。">
</p>

> ⚠️ **免责声明：非官方工具，与 Apple 无关。** 本项目使用 macOS 未公开的接口控制 logo 灯，并会修改系统 CoreBrightness 保存的 logo 亮度设置（修改前自动备份，可随时恢复）。系统更新后可能失效或行为异常。不需要 root，不关闭 SIP，不修改系统文件。**使用风险自负。**

**只能在**配备 PROLED XDR 显示屏的 MacBook Pro 上运行。**目前只提供源码**，需要用 Xcode 编译，见[编译和运行](#编译和运行)。

## 灯语

logo 只说三类话，同一时间只显示最重要的一件事。

| 类型 | 含义 | 灯效 |
|---|---|---|
| 提醒 | 需要你：AI 等你批准或回复 | 两下短促的柔和脉冲，默认每 2.5 秒 |
| 提醒 | 完成了：AI 做完、导出完成、脚本提醒 | 一次缓慢明亮的亮起，默认每 6 秒 |
| 状态 | 会议中（摄像头或麦克风在用） | 常亮，每 6 秒轻轻"眨"一下 |
| 状态 | AI 工作中 | 不会全暗的轻呼吸 |
| 状态 | 音乐律动 | 跟着电脑播放声音的低音起伏 |
| 状态 | 呼吸 | 从全暗到最亮 |
| 底色 | 跟随系统 / 由程序控制 | 系统自动调节 / 固定亮度或关灯 |

提醒明亮、有节奏，会重复到你碰一下电脑；状态柔和、持续，事情结束就停，同时发生时按会议中 › AI 工作中 › 音乐律动 › 呼吸的顺序只显示一个。碰一下键盘或触摸板就算"看到了"：提醒停止，logo 先熄灭几秒作为回应，再回到平时的状态。

<table>
  <tr>
    <td align="center"><img src="docs/media/needs-you.gif" width="400" alt="亮度曲线：每 2.5 秒两下短脉冲。"><br><sub>需要你</sub></td>
    <td align="center"><img src="docs/media/finished.gif" width="400" alt="亮度曲线：一次缓慢明亮的亮起。"><br><sub>完成了</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/meeting.gif" width="400" alt="常亮，每 6 秒短暂变暗一次。"><br><sub>会议中</sub></td>
    <td align="center"><img src="docs/media/agent.gif" width="400" alt="不会全暗的慢呼吸。"><br><sub>AI 工作中</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/media/ack.gif" width="600" alt="碰一下触控板后脉冲停止，灯熄灭 5 秒，再回到平时的亮度。">
  <br><sub>碰一下触控板：提醒停止，logo 先熄灭一会儿</sub>
</p>

音乐律动（请打开声音）：

https://github.com/user-attachments/assets/225b2df9-7daa-4924-ab84-d993311954f7

完整演示：

https://github.com/user-attachments/assets/c0188b34-beb2-48f2-9da7-8dac45962ce8

<sub>预览均为示意画面：亮度按 LidGlow 源码里的灯效曲线计算，音乐律动那段由配乐经 LidGlow 的音乐算法算出。盖子和灯是画出来的，不是实拍。</sub>

## 功能

- **菜单栏面板**：底色、亮度、关灯、呼吸、音乐律动的快速切换；顶部图标显示灯现在为什么在动。
- **设置窗口**：通用 / 灯效 / 提醒 / 自动化 / AI 助手 / 关于。
- **AI 助手状态灯**：一键连接 Claude Code（`~/.claude/settings.json`）和 Codex（`~/.codex/hooks.json`）。修改前自动备份，断开时只移除 LidGlow 添加的部分。
- **导出 / 渲染完成提醒**：监视你选的输出文件夹，适用于 Final Cut Pro、Premiere Pro、DaVinci Resolve、After Effects、剪映、HandBrake、Blender、Logic Pro 等。
- **自动化**：会议指示灯、夜间时段自动关灯、合盖使用（需接电源、外接显示器和外接键盘或鼠标）。
- **脚本触发**：`logoctl trigger alert`、`logoctl trigger pulse 3`。
- **命令行工具 `logoctl`**：`get / set / off / on / breathe / pulse / trigger / doctor`。
- **中英双语**：按系统语言自动切换，也可以在设置 › 关于里手动选择。

## 支持的设备

| 机型 | macOS | 状态 |
|---|---|---|
| Mac17,13（MacBook Pro，M5 Pro，PROLED XDR） | 27.2.1 | ✅ 已测试 |

其他带发光 logo 的机型理论上可能可以用，但没有测试过。欢迎运行 `logoctl doctor` 并在 issue 里贴出结果。

## 编译和运行

目前没有现成的安装包，需要自己编译。

**需要**

- 配备 PROLED XDR 显示屏的 MacBook Pro，也就是背面标志会发光的那款。其他 Mac 没有这盏灯，LidGlow 没有东西可控制。
- Xcode 或 Command Line Tools（`xcode-select --install`），Swift 5.10 以上。

**步骤**

1. 下载代码并编译：

   ```bash
   git clone https://github.com/sayuriovo/LidGlow.git
   cd LidGlow
   scripts/build-app.sh          # 生成 build/LidGlow.app（内含 logoctl）
   ```

2. 检查这台 Mac 能不能用。这一步只读取信息，不会动灯：

   ```bash
   .build/release/logoctl doctor
   ```

   看到 `✅ 找到 logo 灯` 就可以继续。如果看到 `❌`，先停下，把输出贴到 issue 里。

3. 把 App 移到「应用程序」文件夹再打开：

   ```bash
   mv build/LidGlow.app /Applications/
   open /Applications/LidGlow.app
   ```

   请在连接 Claude Code / Codex、打开「开机自启」之前完成这一步。这两项会记住 App 所在的位置，之后再移动 App 就会失效。

4. 看屏幕右上角的菜单栏。LidGlow 没有 Dock 图标，打开后也不会弹出窗口。点菜单栏里的笔记本电脑图标打开面板，**设置…** 在面板最下面。

如果钥匙串里有 "Apple Development" 证书，打包脚本会自动用它签名；否则使用 ad-hoc 签名，**每次重新打包后需要重新授权「屏幕与系统录音」**（音乐律动用）。

**更新**：退出 LidGlow，运行 `git pull` 和 `scripts/build-app.sh`，再用新的 `build/LidGlow.app` 替换「应用程序」里的那个。

**命令行**：`logoctl` 在 App 里面，可以用完整路径运行，或者加一个别名：

```bash
/Applications/LidGlow.app/Contents/MacOS/logoctl doctor
echo 'alias logoctl="/Applications/LidGlow.app/Contents/MacOS/logoctl"' >> ~/.zshrc
```

只编译命令行工具、不要 App：

```bash
swift build -c release        # .build/release/logoctl
.build/release/logoctl doctor
```

## 恢复和卸载

想让 logo 回到系统默认行为：在设置里把底色改回「跟随系统」，或者运行 `scripts/restore.sh`，然后随便调一下屏幕亮度，系统就会按原来的规则重新计算。

卸载：打开设置 › 通用 › 卸载 LidGlow…。它会先把系统设置恢复原样、移除 AI 助手的 hooks 和开机自启，再把 App 移到废纸篓。

> ⚠️ **注意**：「由程序控制」模式改的是系统的亮度对照表，重启后依然有效。如果你直接把 App 拖进废纸篓，请先运行一次 `scripts/restore.sh`，否则 logo 会一直停在之前设置的亮度。

## 原理

logo 灯在系统里是一个叫 `bklb-backlight` 的 PWM 设备。

- **动画**（呼吸、提醒、音乐律动）：直接向设备写入 `set-duty-cycle`、`set-enabled`（必须是布尔值）和 `set-hz`。在很暗的范围里会降低 PWM 频率，让亮度变化更细腻，避免一顿一顿。
- **系统维持**（由程序控制模式）：通过 CoreBrightness 的 `BrightnessSystemClient` 把「屏幕亮度 → logo 亮度」的对照表改成平坦的，并放宽环境光限制，系统就会自己把 logo 维持在设定的亮度，不和系统抢，也不闪。修改前会备份原表，恢复时逐项核对。

本项目只研究了 Apple 自己的系统行为，没有参考任何第三方代码。

## 已知限制

- 目前只在一台机器（Mac17,13，macOS 27.2.1）上测试过。
- 用到的是 Apple 没有公开的接口，系统更新后可能失效。启动时会先检查，接口变了会停用对应功能，而不是乱写。
- 「由程序控制」模式下，第一次调屏幕亮度时 logo 可能会短暂暗一下。
- 灯效运行期间（例如 AI 工作中），「跟随系统」会暂时停住，灯效结束后自动恢复。

## 排查问题

打开设置 › 关于 › 记录调试日志，日志会写到 `~/Library/Logs/LidGlow.log`。提 issue 时请附上这个日志和 `logoctl doctor` 的输出。

## 许可证

[GPL-3.0](LICENSE)
