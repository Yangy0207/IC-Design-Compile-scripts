//////////////////////////////////////////////////////////////////////////////////
// Project Name : CK_riscv
// Author       : Core_kingdom (Mod by xjs)
// Website      : https://blog.csdn.net/weixin_40377195
// Create Time  : 2022-03-12
// File Name    : mem_wb.v
// Module Name  : MEMWB
// Version     : 1.1
// Description : RISC-V RV32I/RV64I 自适应 MEM/WB 流水线寄存器
//               功能：1. 将 MEM 阶段的控制信号和数据信号打一拍传入 WB 阶段
//                     2. 支持流水线冻结 (Stall)，由 Cache Miss 触发
//                     3. 自动适配 RV32I/RV64I 指令集
//               修改：1. 统一代码格式与全信号注释
//                     2. 修正信号命名（rstn→rst_n）
//                     3. 删除重复的 Body 区域
//                     4. Stall 逻辑显式化（与其他流水线寄存器统一）
//                     5. 补充原代码修复说明到文件头
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module MEMWB(
  // 时钟与复位信号
  input  wire                 i_MEMWB_clk,         // 时钟信号
  input  wire                 i_MEMWB_rst_n,       // 异步复位信号 (低电平有效)
 
  // 流水线控制信号
  input  wire                 i_MEMWB_stall,       // 流水线冻结信号 (1:保持当前状态, 0:正常执行)

  // --- 来自 MEM 阶段的控制信号 ---
  input  wire                 i_MEMWB_wb_en,       // 写回使能信号，来自 MEM 阶段
  input  wire                 i_MEMWB_wb_L,        // 写回源选择信号，来自 MEM 阶段

  // --- 来自 MEM 阶段的数据信号 ---
  input  wire [`XLEN-1:0]     i_MEMWB_DCache_data, // D-Cache 读数据，来自 LDU/DCache
  input  wire [`XLEN-1:0]     i_MEMWB_alu_result,  // ALU 运算结果，来自 EX/MEM 流水线寄存器
  input  wire [4      :0]     i_MEMWB_rd_addr,     // 目的寄存器地址，来自 EX/MEM 流水线寄存器

  // --- 输出到 WB 阶段的控制信号 ---
  output reg                  o_MEMWB_wb_en,       // 写回使能信号，发往 WB 阶段
  output reg                  o_MEMWB_wb_L,        // 写回源选择信号，发往 WB 阶段

  // --- 输出到 WB 阶段的数据信号 ---
  output reg  [`XLEN-1:0]     o_MEMWB_DCache_data, // D-Cache 读数据，发往 WB 阶段
  output reg  [`XLEN-1:0]     o_MEMWB_alu_result,  // ALU 运算结果，发往 WB 阶段
  output reg  [4      :0]     o_MEMWB_rd_addr      // 目的寄存器地址，发往 WB 阶段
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
  // -------------------------- 1. 时序逻辑：MEM/WB 流水线寄存器更新 --------------------------
  // 优先级：复位 > Stall (冻结) > 正常打拍
  always @(posedge i_MEMWB_clk or negedge i_MEMWB_rst_n) begin
    if (!i_MEMWB_rst_n) begin
      // 异步复位：所有控制信号置0，数据信号置0
      o_MEMWB_wb_en       <= 1'b0;
      o_MEMWB_wb_L        <= 1'b0;
      o_MEMWB_alu_result  <= `XLEN'b0;
      o_MEMWB_rd_addr     <= 5'd0;
      o_MEMWB_DCache_data <= `XLEN'b0;
    end 
    else if (i_MEMWB_stall) begin
      // 流水线冻结：保持当前所有寄存器值不变
      o_MEMWB_wb_en       <= o_MEMWB_wb_en;
      o_MEMWB_wb_L        <= o_MEMWB_wb_L;
      o_MEMWB_alu_result  <= o_MEMWB_alu_result;
      o_MEMWB_rd_addr     <= o_MEMWB_rd_addr;
      o_MEMWB_DCache_data <= o_MEMWB_DCache_data;
    end
    else begin
      // 正常执行：将 MEM 阶段信号打一拍传入 WB 阶段
      o_MEMWB_wb_en       <= i_MEMWB_wb_en;
      o_MEMWB_wb_L        <= i_MEMWB_wb_L;
      o_MEMWB_alu_result  <= i_MEMWB_alu_result;
      o_MEMWB_rd_addr     <= i_MEMWB_rd_addr;
      o_MEMWB_DCache_data <= i_MEMWB_DCache_data;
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
