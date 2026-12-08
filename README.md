# Antigravity 桌面宠物「嘟嘟」(Antigravity Dudu Pet)

基于 Codex 桌面宠物「嘟嘟」（`dudu` / `dudu-window`）改造的 macOS 原生悬浮桌面宠物，专为 **Google Antigravity** 适配，实时感知并展示正在运行的全部会话状态。

## 核心特性

- **实时会话状态融合**：只读结合 `conversation_summaries.db`、Antigravity 生命周期 Hook（无 `PreToolUse` 拦截）与 `transcript.jsonl` 尾部精确账本，识别：
  - **等待批准**（`ask_question`、文档审阅、`Allow write/read access` 文件权限弹窗、命令授权）
  - **正在执行**（思考中 / 调用工具详情）
  - **后台任务** / **执行出错** / **待查看** / **空闲**
- **完整会话列表（无 3 条上限）**：单行紧凑卡片展示全部活跃或最近会话，悬停显示完整工具详情与所属项目。
- **点击直达对应会话**：配套 `dudu-bridge` 官方 Sidecar 插件，点击任意会话即可置前 Antigravity 并直接切换到该会话。
- **多显示器自由拖动**：支持跨屏接缝顺滑拖拽、L 形死角安全吸附与拔屏恢复；会话浮窗始终锚定在嘟嘟下方。
- **外观与动画可调**：支持 `嘟嘟（坐姿）` / `嘟嘟（窗台）` 切换、4 档大小（128–248pt）与 5 档动画速度（默认**静止**，零帧循环唤醒）。

## 目录结构

- `Sources/AntigravityDudu/`：Swift + AppKit 核心逻辑与 UI
- `Sources/antigravity-dudu-pet/`：可执行入口（支持 `--dump-sessions` 命令行调试）
- `Resources/pets/`：`dudu` 与 `dudu-window` 精灵图资源
- `plugin/`：零干扰 Antigravity Hook 与 `dudu-bridge` Sidecar 插件源码
- `Tests/`：Swift 与 Python 单元测试
- `scripts/`：安装插件、编译、打包 `.app` 与测试脚本

## 快速使用

```bash
# 1. 安装 Antigravity 插件（零 PreToolUse 拦截 + Sidecar 跳转桥）
./scripts/install_plugin.sh

# 2. 运行全部单元测试（Swift + Python）
./scripts/test.sh

# 3. 编译并打包为 macOS 应用（build/AntigravityDuduPet.app）
./scripts/build_app.sh

# 4. 启动应用
open build/AntigravityDuduPet.app
```

## 鼠标交互

- **左键单击**：展开 / 收起会话列表
- **左键双击**：唤醒 Antigravity
- **左键拖拽**：跨显示器自由移动并自动记忆位置
- **右键菜单**：切换外观、调整大小、设置动画速度（静止 / 极慢 / 舒缓 / 标准 / 轻快）、固定面板、显示空闲会话等
