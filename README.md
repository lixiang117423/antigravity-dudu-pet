**简体中文** | [English](README_EN.md)

# Antigravity 桌面宠物「嘟嘟」(Antigravity Dudu Pet)

原生 macOS（Swift + AppKit）悬浮桌面宠物应用，默认以「嘟嘟」为桌面伙伴，专为 **Google Antigravity** 适配：实时感知全部正在运行的会话状态、在单行紧凑浮窗中展示完整会话列表，并支持点击直达对应会话。

## 核心特性

- **默认嘟嘟 + 12 款内置宠物自由切换**：默认使用「嘟嘟（坐姿）」，并内置 10 款来自开源社区（仅收录 **MIT** / **CC BY 4.0** 协议且无第三方版权冲突）的可爱宠物；兼容 Codex Pet **v1（1536×1872，8×9）** 与 **v2（1536×2288，8×11）** 精灵图。
- **本地自定义宠物热扩展**：支持直接把任意 Codex Pet 精灵图目录放入 `~/.gemini/antigravity-dudu-pet/pets/` 或 `~/.codex/pets/`，无需重新编译即可在右键菜单中切换。
- **实时多源会话状态融合**：只读结合 `conversation_summaries.db`、Antigravity 生命周期 Hook（**无 `PreToolUse` 拦截**）与 `transcript.jsonl` 尾部精确账本，识别：
  - **等待批准**：`ask_question`、文档审阅、`Allow write/read access` 文件权限弹窗、命令授权
  - **正在执行**：思考中 / 实时工具调用详情
  - **后台任务** / **执行出错** / **待查看** / **空闲**
- **完整单行会话列表（Liquid Glass 液态玻璃）**：macOS 26+ 原生 `NSGlassEffectView` 液态玻璃浮窗（低版本自动平滑回退毛玻璃），无 3 条数量上限，紧凑卡片展示全部活跃或最近会话，标题下方以小号次级字体直出所属项目名，浅色/深色模式自动高对比度适配，悬停查看完整工具与项目详情。
- **字体大小实时可调**：支持 `小 (11pt)` / `标准 (12pt，默认)` / `大 (14pt)` / `超大 (16pt)` 四档字体，可通过右键菜单或浮窗顶栏 `A-` / `A+` 按钮一键切换，卡片行高、面板宽度与状态胶囊同步缩放。
- **浮窗宽高自由拖拽**：拖拽会话浮窗左/右/下边缘或底角即可实时调整宽度与高度（自动记忆持久化），双击底角或右键点击「重置浮窗大小」可一键恢复自适应尺寸。
- **点击直达对应会话**：配套 `dudu-bridge` 官方 Sidecar 插件，点击任意会话即可置前 Antigravity 并直接切换到该会话。
- **跨显示器自由拖动**：支持多屏接缝顺滑拖拽、L 形死角安全吸附与拔屏恢复；会话浮窗始终锚定在宠物下方。
- **大小与动画速度可调**：4 档尺寸（`128pt` / `164pt` 默认 / `204pt` / `248pt`）与 5 档动画速度（默认**静止**，零帧循环唤醒，另有极慢 / 舒缓 / 标准 / 轻快）。

## 内置宠物列表

除默认自带的「嘟嘟（坐姿）」与「嘟嘟（窗台）」外，另精选内置 10 款 **MIT / CC BY 4.0** 开源社区宠物（详细署名与校验哈希见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)）：

| 名称 | ID | 规格 | 协议 | 作者 |
| :--- | :--- | :---: | :--- | :--- |
| **嘟嘟（坐姿）** *(默认)* | `dudu` | v1 (8×9) | 本地内置 | — |
| **嘟嘟（窗台）** | `dudu-window` | v1 (8×9) | 本地内置 | — |
| **Corgi Companion** | `corgi-companion--cxian0928-afk` | v1 (8×9) | MIT | cxian0928-afk |
| **Desk Otter** | `desk-otter--zihualiu1997` | v1 (8×9) | MIT | zihualiu1997 |
| **咕咚** | `gudong--rank` | v2 (8×11) | CC BY 4.0 | Rank |
| **Minty** | `minty--somnusochi` | v2 (8×11) | MIT | Somnusochi |
| **奶蛙** | `naiwa--sandytruant` | v2 (8×11) | MIT | Yitian Sun |
| **Panda** | `panda--jason-bai` | v1 (8×9) | MIT | Jason Bai |
| **Pixel Duck** | `pixel-duck--flamurmaliqi` | v1 (8×9) | CC BY 4.0 | Flamur Maliqi |
| **Starcorn** | `starcorn--alterhq` | v1 (8×9) | MIT | Alter |
| **团团** | `tuantuan--jbbom` | v1 (8×9) | MIT | JbBom |
| **Xian Xiao Lu** | `xian-xiao-lu--qingyunagi` | v1 (8×9) | MIT | qingyunAGI |

> 如需在本地个人使用更多二次元/同人角色（例如流萤、芙宁娜等 `CC BY-NC` 或个人非商授权作品），可自行从 [awesome-antigravity-pet](https://github.com/wangshuaifbj-collab/awesome-antigravity-pet) 或 [awesome-codex-pet](https://github.com/legeling/awesome-codex-pet) 下载对应宠物目录，放入 `~/.gemini/antigravity-dudu-pet/pets/` 即可。

## 快速开始

### 环境要求
- macOS 14.0+（需要 Xcode Command Line Tools 自带的 `swiftc`）
- Google Antigravity（用于会话监听与 Sidecar 跳转）

### 安装与启动

```bash
# 1. 安装 Antigravity 插件（零 PreToolUse 拦截 + dudu-bridge Sidecar 跳转桥）
./scripts/install_plugin.sh

# 2. 运行全部单元测试（Swift + Python）
./scripts/test.sh

# 3. 编译并打包为 macOS 应用（build/AntigravityDuduPet.app）
./scripts/build_app.sh

# 4. 安装到 /Applications 供聚焦搜索（⌘ + 空格）随时打开，并启动应用
./scripts/install_app.sh
open /Applications/AntigravityDuduPet.app
```

> 命令行调试当前融合后的会话状态：
> ```bash
> .build/antigravity-dudu-pet --dump-sessions
> ```

## 鼠标交互与右键菜单

- **左键单击**：展开 / 收起会话列表
- **左键双击**：唤醒 Antigravity
- **左键拖拽**：跨显示器自由移动并自动记忆位置
- **右键菜单**：
  - **切换宠物**：在嘟嘟、10 款内置宠物与本地自定义宠物间切换；支持一键打开自定义宠物目录
  - **宠物大小**：`128pt` / `164pt` / `204pt` / `248pt`
  - **字体大小**：`小 (11pt)` / `标准 (12pt，默认)` / `大 (14pt)` / `超大 (16pt)`（亦可点击浮窗顶栏 `A-` / `A+`）
  - **动画速度**：静止（默认）/ 极慢 / 舒缓 / 标准 / 轻快
  - **会话面板**：固定面板、活跃时自动展开、显示最近空闲会话、始终置顶

## 目录结构

- `Sources/AntigravityDudu/`：核心 Swift + AppKit 源码（状态融合、目录发现、精灵图切分、浮窗 UI）
- `Sources/antigravity-dudu-pet/`：可执行入口（支持 `--dump-sessions`）
- `Resources/pets/`：内置 12 款宠物精灵图与 `pet.json`
- `plugin/`：零拦截 Antigravity Hook 与 `dudu-bridge` Sidecar 插件源码
- `Tests/`：Swift 与 Python 单元测试
- `scripts/`：插件安装、编译、`.app` 打包与测试脚本

## 致谢与协议

- 精灵图规格与开源社区宠物精选参考自 [awesome-codex-pet](https://github.com/legeling/awesome-codex-pet) 与 [awesome-antigravity-pet](https://github.com/wangshuaifbj-collab/awesome-antigravity-pet)。
- 各内置第三方宠物的完整署名、协议与校验信息见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
