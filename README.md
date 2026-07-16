# DC Synthesis Flow — RISC-V 五级流水线处理器逻辑综合

基于 Synopsys Design Compiler 2018 + RP90T2 180nm 工艺，完成 RV32IM RISC-V 处理器（ICache/DCache/BHT/BTB）从 RTL 到门级网表的全流程综合。

## 设计简介

| 项目 | 说明 |
|------|------|
| 处理器 | RV32IM RISC-V Core（CK_riscv v3.6） |
| 流水线 | IF / ID / EX / MEM / WB 五级 |
| 缓存 | ICache (256×128b) + DCache (2-way, 64-set) |
| 分支预测 | BHT (64-entry) + BTB (64-entry) |
| 面积 | ~1.1 mm² @ 180nm（42,734 标准单元） |
| 当前状态 | 综合流程已跑通，时序收敛中 |

## 特性

- **单文件即用** — `script/top_syn.tcl` 一个文件包含完整流程，配置集中在文件头部，换项目只改前 40 行
- **`glob` 自动抓取 RTL** — 扫描 `source_file/*.v`，无需维护文件列表
- **`compile_ultra -area_high_effort_script`** — 面积优先策略，兼顾时序优化
- **`set_driving_cell` + `set_load`** — 驱动/负载建模，DC 根据寄生参数自行计算 transition_time，比硬写 `set_input_transition` 更贴近物理
- **`remove_from_collection` 排除时钟** — 时钟端口 `set_drive 0` 独立约束，非时钟端口设 IO delay，纪律清晰
- **`set_dont_touch_network`** — 时钟树属性向下传递，不被综合优化扰动
- **`expr` 自适应 IO Delay** — `IN_DLY = CLK_PERIOD * 0.3`，换频率约束自动跟随
- **两轮增量编译** — `compile_ultra` + `compile_ultra -inc` 迭代收敛时序
- **SVF + 命令日志** — Formality 形式验证对接 + 完整命令/错误日志
- **版本隔离** — 改 `FILE_VERSION` 自动隔离 WORK/RPT/OUT 目录

## 工具版本

| 工具 | 版本 |
|------|------|
| Design Compiler | O-2018.06-SP1 |
| 工艺库 | RP90T2 0.18um G3 (CSMC) |

## 快速开始

```bash
# 1. 修改 script/top_syn.tcl 头部配置区（第 9-40 行）
#    TOP_DESIGN       顶层模块名
#    TOP_CLK          时钟端口名
#    CLK_PERIOD       时钟周期 (ns)
#    LIB_HOME         你的库 .db 路径
#    TARGET_LIB       库名（不含 .db）
#    DRIVING_CELL     库中反相器名
#    LOAD_CELL        库中 buffer 名
#    FALSE_PATH_PORTS 复位/异步端口

# 2. 把 RTL 代码放到 source_file/ 目录

# 3. 启动 DC
dc_shell -f script/top_syn.tcl | tee dc.log

# 4. 查看结果
ls OUT/dc_v1/     # 网表、SDF、SDC、DDC
ls RPT/dc_v1/     # 12 份报告（时序/面积/功耗/DRC…）
ls SVF/            # Formality SVF
```

## 文件结构

```
DC流程/
├── script/
│   └── top_syn.tcl           ← 完整 DC 综合脚本（单文件）
├── source_file/              ← RTL 源代码（.v，30 个文件）
├── RPT/dc_v1/                ← 运行产物：12 份综合报告
├── OUT/dc_v1/                ← 运行产物：.v / .sdf / .sdc / .ddc
├── SVF/                      ← Formality 形式验证 SVF
├── WORK/dc_v1/               ← DC 编译缓存 + 命令日志
├── README.md
└── .gitignore
```

## 脚本结构

`top_syn.tcl` 按功能分为 13 段：

| 段落 | 内容 |
|------|------|
| 1. 项目配置 | 顶层名、时钟周期、库路径、约束参数（换设计只改这里） |
| 2. 路径 | 工作/报告/输出/SVF 目录定义 |
| 3. 目录 + SVF + 日志 | 自动目录创建 + SVF + 命令日志 |
| 4. 库配置 | search_path / target_library / link_library / define_design_lib |
| 5. 读入 RTL | glob 自动扫描 + read_sverilog |
| 6. 综合参数 | 编译变量、HDL 规则、Verilog 输出规则 |
| 7. 设计环境 | 驱动/负载模型、max_transition、max_fanout |
| 8. 时序约束 | 时钟定义、uncertainty、latency、IO delay、false path |
| 9. 综合前检查 | report_clock、report_port |
| 10. 命名规范 | define_name_rules + 两级 change_names |
| 11. 综合 | compile_ultra 全量 + 增量 |
| 12. 报告 | constraint/timing/area/power/cell/QOR 共 12 份 |
| 13. 导出 | .v 网表 / .sdf / .sdc / .ddc |

## 综合结果（dc_v1）

| 指标 | 数值 |
|------|------|
| 工艺 | RP90T2 0.18um (slow corner) |
| 时钟 | sys_clk @ 10ns |
| 标准单元数 | 42,734 |
| 组合逻辑单元 | 36,587 |
| 时序逻辑单元 | 6,137 |
| Buffer/Inverter | 8,354 |
| 总面积 | 1,100,252 μm² (~1.1 mm²) |
| 组合逻辑面积 | 600,317 μm² |
| 非组合逻辑面积 | 499,935 μm² |
| 最差 Setup Slack | -64.79 ns（时序收敛中） |
| Hold 违例 | 0 |
| 编译耗时 | ~5 分钟 |

## 输出产物

| 产物 | 路径 | 用途 |
|------|------|------|
| 门级网表 | `OUT/dc_v1/<design>.v` | 后端 PR (ICC2/Innovus) 输入 |
| 时延文件 | `OUT/dc_v1/<design>.sdf` | 后仿真时序反标 |
| 时序约束 | `OUT/dc_v1/<design>.sdc` | PR / PrimeTime STA 输入 |
| 设计缓存 | `OUT/dc_v1/<design>.ddc` | DC 迭代恢复，免重编译 |
| 形式验证 | `SVF/<design>.svf` | Formality LEC 输入 |

## 后续计划

- [ ] 多工艺角约束（`set_min_library` + fast corner hold 检查）
- [ ] 门控时钟插入（`set_clock_gating_style`）
- [ ] Multi-Vt 低功耗策略（`set_multi_vt_constraint`）
- [ ] PR 流程脚本（ICC2 / Innovus）
- [ ] PrimeTime STA 签核脚本

## 参考

- Synopsys Design Compiler User Guide (2018)
- Synopsys Timing Constraints and Optimization User Guide
- RP90T2 0.18um Standard Cell Library Documentation
