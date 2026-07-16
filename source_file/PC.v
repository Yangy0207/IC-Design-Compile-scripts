//////////////////////////////////////////////////////////////////////////////////
// Project Name : CK_riscv
// Author       : xzk
// Date         : 2026.04.19
// Version      : 1.1
// Description : RISC-V RV32I/RV64I 自适应PC生成模块（含分支预测）
//               功能：1. 纯时序逻辑实现，根据PC选择信号选择下一条指令的PC
//                     2. 支持4种PC来源：PC+4、BTB预测、EX修正PC+4、EX真实跳转
//                     3. 支持多种Stall控制：冒险检测Stall、ICache Stall、ALU Stall（预留）
//                     4. 复位完成标志rst_done，避免复位释放后立即更新PC
//               修改：1. 统一代码格式与全信号注释
//                     2. 修正 o_PC_if_pc 复位值位宽错误
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module PC(
  // 时钟与复位信号
  input  wire                 i_PC_clk,          // 时钟信号
  input  wire                 i_PC_rst_n,        // 异步复位信号 (低电平有效)

  // --- Stall 控制信号 ---
  input  wire                 i_PC_hd_pc_stall,  // 冒险检测暂停信号，来自 HazardDetect
  input  wire                 i_PC_cpu_stall,    // ICache 暂停信号，来自 ICache
  input  wire                 i_PC_alu_busy,     // IF 阶段 ALU 暂停信号（预留，视设计而定）

  // --- PC 选择信号 ---
  input  wire [1         :0]  i_PC_sel,          // PC 选择信号，来自 PC_sel 逻辑，00:PC+4，01:BTB，10:EX修正PC+4，11:EX真实跳转

  // --- 4 个 PC 来源 ---
  input  wire [`PC_SIZE-1:0]  i_PC_plus_4,       // 当前 PC+4（IF阶段），来自 IF 阶段加法器
  input  wire [`PC_SIZE-1:0]  i_PC_btb_pc,       // 预测跳转目标（BTB），来自 BTB
  input  wire [`PC_SIZE-1:0]  i_PC_ex_plus_4,    // 修正用 PC+4（EX阶段），来自 EX/MEM 流水线寄存器
  input  wire [`PC_SIZE-1:0]  i_PC_ex_bju_pc,    // 真实跳转目标（EX阶段），来自 ALU  

  // --- 输出信号 ---
  output reg  [`PC_SIZE-1:0]   o_PC_if_pc        // 下一条指令的 PC，发往 IF 阶段
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 注：所有位宽参数均来自 `defines.v`

//=================================================================================
// Signal Definition
//=================================================================================
  reg rst_done; // 复位完成标志，1:复位释放后已稳定，0:复位中或刚释放

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 时序逻辑：PC 生成与更新 --------------------------
  // 优先级：复位 > Stall (冻结) > 正常更新（需rst_done=1）
  always @(posedge i_PC_clk or negedge i_PC_rst_n) begin
    if (!i_PC_rst_n) begin
      // 异步复位：PC 置0，复位完成标志置0
      o_PC_if_pc <= `PC_SIZE'd0;
      rst_done   <= 1'b0;
    end 
    else if (i_PC_hd_pc_stall || i_PC_cpu_stall || i_PC_alu_busy) begin
      // 流水线冻结：Hazard/Cache/MDU 忙碌时保持当前 PC 不变
      o_PC_if_pc <= o_PC_if_pc;
    end
    else begin
      // 复位释放后置 1
      rst_done <= 1'b1;

      // 只有 rst_done=1 且不暂停时才更新 PC
      if (rst_done) begin
        case (i_PC_sel)
          2'd0: o_PC_if_pc <= i_PC_plus_4;        // 选择 PC+4
          2'd1: o_PC_if_pc <= i_PC_btb_pc;        // 选择 BTB 预测
          2'd2: o_PC_if_pc <= i_PC_ex_plus_4;  // 选择 EX 修正 PC+4
          2'd3: o_PC_if_pc <= i_PC_ex_bju_pc; // 选择 EX 真实跳转
          default: o_PC_if_pc <= i_PC_plus_4;     // 默认选择 PC+4
        endcase
      end
    end
  end

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为纯时序逻辑PC生成单元，无状态机)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为顶层PC生成单元，无需例化其他子模块)

endmodule
