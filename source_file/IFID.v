//////////////////////////////////////////////////////////////////////////////////
// Module Name : IFID
// Engineer    : xzk
// Date        : 2026.04.19
// Version     : 4.1
// Description : RISC-V RV32I/RV64I 自适应 IF/ID 流水线寄存器
//               功能：1. 将 IF 阶段的 PC 和指令打一拍传入 ID 阶段
//                     2. 支持流水线冻结 (Stall)，由 HazardDetect 触发
//                     3. 支持流水线气泡冲刷 (Flush)，由分支预测错误触发
//                     4. 自动适配 RV32I/RV64I 指令集
//               修改：1. 统一代码格式与全信号注释
//                     2. 修正 Flush/Stall 优先级（Flush 优先级更高）
//                     3. 修正 o_IFID_pc/o_IFID_inst 复位位宽错误
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module IFID(
  // 时钟与复位信号
  input  wire                   i_IFID_clk,           // 时钟信号
  input  wire                   i_IFID_rst_n,         // 异步复位信号 (低电平有效)

  // 流水线控制信号
  input  wire                   i_IFID_flush,         // 流水线气泡冲刷信号 (1:插入气泡, 0:正常执行)
  input  wire                   i_IFID_stall,         // 流水线冻结信号 (1:保持当前状态, 0:正常执行)

  // --- 来自 IF 阶段的输入信号 ---
  input  wire [`PC_SIZE-1   :0] i_IFID_pc,            // 当前 PC，来自 IF 阶段
  input  wire [`INST_WIDTH-1:0] i_IFID_inst,          // 指令，来自 ICache/IMem
  input  wire                   i_IFID_Predict_Taken, // 分支预测结果，来自 BHT

  // --- 输出到 ID 阶段的信号 ---
  output reg                    o_IFID_Predict_Taken, // 分支预测结果，发往 ID 阶段
  output reg  [`PC_SIZE-1   :0] o_IFID_pc,            // 当前 PC，发往 ID 阶段
  output reg  [`INST_WIDTH-1:0] o_IFID_inst           // 指令，发往 ID 阶段
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 注：所有位宽参数均来自 `defines.v`

//=================================================================================
// Signal Definition
//=================================================================================
  // (本模块为纯时序流水线寄存器，无内部组合逻辑信号)

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 时序逻辑：IF/ID 流水线寄存器更新 --------------------------
  // 优先级：复位 > Flush (冲刷气泡) > Stall (冻结) > 正常打拍
  always @(posedge i_IFID_clk or negedge i_IFID_rst_n) begin
    if (!i_IFID_rst_n) begin
      // 异步复位：所有信号置0
      o_IFID_pc          <= `PC_SIZE'd0;
      o_IFID_inst        <= `INST_WIDTH'd0;
      o_IFID_Predict_Taken <= 1'b0;
    end 
    else if (i_IFID_flush) begin
      // 流水线冲刷：插入气泡，清空所有信号
      o_IFID_pc          <= `PC_SIZE'd0;
      o_IFID_inst        <= `INST_WIDTH'd0;
      o_IFID_Predict_Taken <= 1'b0;
    end
    else if (i_IFID_stall) begin
      // 流水线冻结：保持当前所有寄存器值不变
      o_IFID_pc          <= o_IFID_pc;
      o_IFID_inst        <= o_IFID_inst;
      o_IFID_Predict_Taken <= o_IFID_Predict_Taken;
    end
    else begin
      // 正常执行：将 IF 阶段信号打一拍传入 ID 阶段
      o_IFID_pc          <= i_IFID_pc;
      o_IFID_inst        <= i_IFID_inst;
      o_IFID_Predict_Taken <= i_IFID_Predict_Taken;
    end
  end

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为纯时序流水线寄存器，无状态机)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为底层流水线寄存器，无需例化其他子模块)

endmodule
