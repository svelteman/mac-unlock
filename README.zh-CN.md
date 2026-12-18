# mac-unlock

[English](README.md)

按需运行的原生 Mac 普通锁屏解锁工具，为本地自动化提供 JSON 回执。

仅在已登录且通过核验的本人控制台会话内运行。不含蓝牙、网络监听、常驻守护进程或定时任务；不支持唤醒已进入系统睡眠的电脑、FileVault、首次登录或已注销会话。显示器唤醒须逐次显式开启（`--wake-display`）。

## 构建与安装

需要 macOS 以及 Xcode Command Line Tools 提供的 Swift（`xcode-select --install`）。

```sh
git clone https://github.com/Juns-g/mac-unlock.git
cd mac-unlock
sh build.sh
sh test.sh
sh install.sh
```

程序安装至 `~/Applications/MacUnlock.app`，CLI 安装至 `~/.local/bin/mac-unlock`。请自行将该目录加入 PATH，或使用完整路径调用。若已存在同名 App 或命令，安装脚本会拒绝覆盖。构建与测试脚本支持可选的输出目录参数。

- `sh install.sh --upgrade [App]`：把已安装 App 移到 `~/Applications/.MacUnlock.app.bak-<时间戳>` 后替换 App 与 CLI；仅当新 App 的 designated requirement 与已安装版本完全一致时才执行（临时签名永远不一致，请使用稳定签名）。
- `sh install.sh --cli-only`：只更新 `~/.local/bin/mac-unlock`。

CLI 通过 LaunchServices 启动 App。若由 Agent 宿主直接调用原生二进制，系统权限可能归属于宿主而非 App。`--app /path/MacUnlock.app` 仅供**只读**构建验证。

## 本机首次设置

1. 在「系统设置 → 隐私与安全性」中，为 **MacUnlock.app** 授予所需的辅助功能访问及事件投递权限（macOS 27 位于「设备控制和数据访问」，旧版为「辅助功能」）。本工具仅检查权限，不主动触发授权弹窗。
2. 在本人会话已解锁状态下，双击已安装的 App，或亲自运行 `mac-unlock setup --local-user`，在本地遮蔽输入框中录入登录密码。

密码仅存入本工具专属、非同步的通用 Keychain 条目，访问严格限定于已安装的可执行文件。绝不接受密码参数、环境变量、管道、剪贴板或明文文件。Agent 严禁执行 setup 或无参数启动 App。

构建默认采用临时签名与标识 `com.example.MacUnlock`。临时签名重新构建会改变代码签名：须在系统设置中重新授权 App；若 Keychain 拒绝访问，须由本人重新录入。请保持安装路径固定。

稳定签名可在重新构建后保留 TCC 与 Keychain ACL：

```sh
MAC_UNLOCK_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MAC_UNLOCK_BUNDLE_ID=com.example.MacUnlock sh build.sh   # bundle id 可选
sh install.sh --upgrade
```

Keychain service 为 `<bundle id>.password`。若修改 `MAC_UNLOCK_BUNDLE_ID`，运行 `install.sh` 与 `mac-unlock` 时须导出相同值，并重新 setup。签名使用 `--timestamp=none`（不联网）。

## 使用

```sh
mac-unlock status
mac-unlock preflight --clear-first
mac-unlock unlock --dry-run --clear-first
# 仅在用户明确授权本次机器操作与清空此密码框时执行：
mac-unlock unlock --authorize --clear-first
# 全自动远程解锁（SSH）：唤醒、显示密码框、单次提交：
mac-unlock unlock --authorize --wake-display --prepare-field --clear-first --wait-desktop
```

`status`、`preflight` 与 `--dry-run` 绝不读取凭据；它们唯一可能发出的输出事件是 `--prepare-field` 的一次 Return 按键（绝不输入或提交密码）。`already_unlocked` 仅表示无需操作（no-op），不证明权限或凭据已就绪。无参数运行 CLI 仅输出帮助；`mac-unlock --help` 列出所有命令（包括经显式授权的重新锁屏）。

默认解锁要求密码框经核验为空；若 macOS 未暴露字符数则直接阻断。经显式授权的 `--clear-first` 会在单次提交前向已核验的密码框发送 Command-A/Delete。目标与凭据检查优先执行，凭据读取失败即刻中止且不清空。回执记录实际空框证据，不声称已独立证实清空。

退出码：`0` 结果已确认或无需操作；`2` 阻断；`3` 已尝试输入或完成状态未知；`64` 参数无效。失败或回执超时不得触发自动重试。

命令之后的参数顺序任意；未知或重复参数一律拒绝（退出码 64）。

### 显示器就绪与唤醒

显示器睡眠时，安全密码框仍可能被辅助功能读到已聚焦、已启用，但锁屏密码视图已隐藏，输入会失败（`View is hidden`）。因此每份回执都包含 `displayAsleep`（任一在线显示器睡眠或无在线显示器）和 `lockUIVisible`（已核验 `loginwindow` 有屏上窗口）。unlock、preflight 与 dry-run 会以 `display_asleep` 或 `lock_ui_not_visible` 阻断，而非返回 `ready`。

```sh
mac-unlock preflight --clear-first --wake-display
mac-unlock unlock --authorize --clear-first --wake-display --wait-desktop
```

- `--wake-display`（preflight、dry-run、unlock）：用 `IOPMAssertionDeclareUserActivity` 声明用户活动（不发按键、不涉及密码），最多等待 6 秒直到显示器唤醒且锁屏界面可见，然后重新执行全部常规检查。回执字段 `wakePerformed`。不加此参数则不唤醒。不能把电脑从系统睡眠中恢复。
- `--wait-desktop`（授权解锁）：`unlocked_confirmed` 后最多等待 5 秒，直到锁屏界面离开屏幕。回执字段 `desktopReady`（为 `false` 不改变退出码 0）。
- CLI 按命令等待回执（只读 20 秒、解锁 30 秒、带唤醒的解锁 45 秒、setup 30 分钟；`--prepare-field` 增加 10 秒）。超时输出 `receipt_timeout_no_retry` 并附 App 的 `stderrTail`（App 从不输出密码）。

### 密码框预准备（`--prepare-field`）

唤醒显示器后，锁屏可能停留在时钟视图，没有聚焦的密码框（`field_role_unverified`）。`--prepare-field`（preflight、dry-run、unlock）只解决这一种状态：

- 先核验锁定的控制台会话、输入权限、显示器已唤醒，以及同用户唯一 `loginwindow` 的屏上锁屏界面——与解锁相同的检查。
- 若安全密码框已可核验，则不发送任何事件（`already_verified`）。
- 否则，仅当焦点证据能排除「安全密码框正被聚焦」时（例如 `field_role_unverified` 或 AX 焦点错误），才向已核验的 loginwindow PID 投递一次 Return 按键，然后最多等待 4 秒让密码框可核验。没有第二次按键、没有打字、不读取凭据；preflight 与 dry-run 绝不触碰 Keychain。
- 无法排除「安全密码框正被聚焦」的证据（例如 `field_enabled_unverified`、`field_focused_unverified`）会以 `field_evidence_unsafe` 阻断而不发送 Return，因此该按键永远不会提交密码。
- 回执字段：`prepareFieldRequested`、`prepareReturnSent`、`prepareFieldResult`（`already_verified`、`field_verified_after_return`、`field_unverified_after_return`，或阻断原因如 `display_asleep`）。

```sh
mac-unlock preflight --wake-display --prepare-field
mac-unlock unlock --authorize --wake-display --prepare-field --clear-first --wait-desktop
```

预准备会发送输入，因此与解锁共用同一用户级互斥锁，并发运行无法交错。预准备之后，正常解锁流程仍执行全部检查，包括每个按键对之前的同字段核验。

尝试失败后先停止，不要重复提交。`View is hidden`、`userIsActiveCheck` 返回 `0` 等日志表示界面未就绪，不代表密码错误。新的尝试须由用户重新请求并重新预检。

### 钩子（Hooks）

钩子在 `mac-unlock` shell 包装脚本中运行，绝不在 App 内运行，因此 App 的权限面不扩大。目录：`${MAC_UNLOCK_HOOK_DIR:-~/.config/mac-unlock/hooks}`。钩子须为普通文件（非符号链接）、归当前用户所有、无任何 group/other 权限位（模式 `0700`），否则跳过并记录 `hook_rejected_permissions`。`--no-hooks` 可对单次调用禁用两个钩子。

| 钩子 | 运行时机 | 超时 | 效果 |
|---|---|---|---|
| `pre-wake` | 仅带 `--wake-display` 时，在启动 App 之前 | 10 秒 | 退出 0 继续；非零输出 `{"code":2,"result":"pre_wake_hook_vetoed","hookOutput":"…"}` 并退出 2；超时为 `pre_wake_hook_timeout` |
| `post-unlock` | 仅在 `result == "unlocked_confirmed"` 之后 | 15 秒 | 不改变退出码 |

环境变量：`MAC_UNLOCK_PHASE`（`pre-wake`/`post-unlock`）、`MAC_UNLOCK_STATE_DIR`（同一次调用两个阶段共享的私有 0700 目录，结束后删除）、`MAC_UNLOCK_RESULT`（App 运行前为 `pending`，之后为 App 结果）。stdin 为 `/dev/null`，stderr 丢弃；`hookOutput` 取 stdout 最后一行，清洗后不超过 200 字符。

输出格式：**第一行始终是未经修改的 App 回执**，钩子状态以额外 JSON 行附在其后：

```json
{"hook":"post-unlock","status":"ok|failed|timeout|skipped|hook_rejected_permissions","output":"tv_off"}
```

`skipped` 表示存在 post-unlock 钩子但未运行（结果不符或 `--no-hooks`）。权限不合格的 pre-wake 钩子按失败关闭处理：不唤醒，输出 `{"code":2,"result":"pre_wake_hook_rejected_permissions"}` 并以 2 退出。

### 示例：通过 Home Assistant 控制 HDMI-CEC 电视

[`examples/hooks/ha-tv-guard`](examples/hooks/ha-tv-guard) 用一个脚本处理两个阶段（POSIX sh、`/usr/bin/curl`、`/usr/bin/plutil`）。唤醒 Mac 可能让 CEC 电视切到 Mac 输入。该钩子会把电视放回原先的输入或应用，且只在不会打扰你时才关电视。

```sh
mkdir -p ~/.config/mac-unlock/hooks
install -m 700 examples/hooks/ha-tv-guard ~/.config/mac-unlock/hooks/pre-wake
install -m 700 examples/hooks/ha-tv-guard ~/.config/mac-unlock/hooks/post-unlock
install -m 600 /dev/null ~/.config/mac-unlock/ha-tv-guard.conf
```

`~/.config/mac-unlock/ha-tv-guard.conf`（会被 source，须归本人所有且为 `0600`）：

```sh
HA_URL=https://homeassistant.local:8123
HA_ENTITY=media_player.lg_42c6
HA_MAC_SOURCE=Mac
HA_TOKEN_CMD='op read op://Private/HomeAssistant/token'   # stdout 为长期令牌
IDLE_BEFORE_OFF=120
REQUIRE_VIRTUAL_DISPLAY_CMD=''   # 可选；关电视前须退出 0
OTHER_INPUT=restore              # 或 veto：电视在其他输入/应用时拒绝唤醒
```

- pre-wake：电视 `off`/`standby` → 允许（`tv_before=off`）；`on` 且信号源为 `HA_MAC_SOURCE` → 允许（`tv_before=mac`）；`on` 且为其他信号源/应用 → 允许并记下原输入（`tv_before=other`，另存 `prev_source`/`prev_app`），设 `OTHER_INPUT=veto` 时改为否决 `tv_busy_other_input:<source>`；`unavailable` 或查询失败 → 否决 `tv_state_unknown`。同时把 HID 空闲秒数记为 `idle_before`。
- post-unlock：等待 2 秒后重新查询。电视原本在其他输入或应用时绝不关电视；若被 CEC 切到 Mac，则重新打开原输入/应用（`system.launcher/launch`，失败回退 `select_source`），核验后最多再试一次，输出 `tv_restored:<输入>`（或 `tv_kept:restore_unverified:<当前>`）。其余情况仅当电视为 `on` 且信号源为 Mac，并且 `tv_before=off` 或空闲 ≥ `IDLE_BEFORE_OFF`，且可选命令成功时，才调用 `media_player/turn_off`。无 pre-wake 状态时只按空闲规则（此刻测量）。输出 `tv_off` 或 `tv_kept:<原因>`。
- 令牌通过 `0600` 头文件（`-H @file`）传给 curl，绝不出现在参数、环境变量或输出中。

## 安全与限制

- 必须核验本人控制台 UID/会话与锁屏状态。目标必须是同用户唯一的 `loginwindow` 进程及其精确 bundle 与可执行文件，且密码框必须安全、已启用并已聚焦。
- `--prepare-field` 最多发送一次 Return 按键，仅发给已核验的 loginwindow PID，且仅在焦点证据证明没有安全密码框被聚焦时；无法确认的字段状态绝不发送按键。
- 权限与目标守卫通过后才读取独立凭据；Keychain 拒绝即刻终止，不弹窗提示，亦不清空输入框。
- 解锁前预先分配所有输入事件，定向投递到已核验的 PID，并在每对事件前复核同一字段与会话。焦点改变或部分输入立即终止且无重试。并发尝试不可交错。
- 成功必须以独立观察到会话转为已解锁为准；仅投递事件不构成确认。macOS 辅助功能与事件投递仍受系统竞态限制；本工具并非特权登录插件。
- 不更改系统安全设置、登录密码、FileVault 配置或全局权限。
- 已在 macOS 27.3 实测一次（Mac mini、HDMI-CEC 电视加虚拟显示器、Developer ID 签名）：锁屏后 `lockUIVisible:true`、`ready`；息屏时 `display_asleep`；`unlock --authorize --clear-first --wake-display --wait-desktop` 得到 `unlocked_confirmed`、`wakePerformed:true`、`desktopReady:true`；示例 post-unlock 钩子返回 `tv_off`；电视停在其他输入时，CEC 把它切到了 Mac，钩子返回 `tv_restored:HDMI 4`，10 秒后电视仍在该输入。一次成功不代表其他系统版本、显示器组合或签名身份同样可用。兼容性取决于系统能否暴露可核验目标及用户本机授权。

## 许可证与致谢

MIT 许可证；详见 [LICENSE](LICENSE)。独立实现，未复制上游源文件。Keychain 至 CGEvent 的解锁机制受 [ts1/BLEUnlock](https://github.com/ts1/BLEUnlock) 启发。
