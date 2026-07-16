//////////////////////////////////////////////////////////////////////////////////
// Module Name : IDEX
// Engineer    : xjs
// Date        : 2026.04.12
// Version     : 3.1
// Description : RISC-V RV32I/RV64I 自适应 ID/EX 流水线寄存器
//               功能：1. 将 ID 阶段的控制信号和数据信号打一拍传入 EX 阶段
//                     2. 支持流水线冻结 (Stall)，由 HazardDetect 触发
//                     3. 支持流水线气泡冲刷 (Flush)，由分支预测错误触发
//                     4. 自动适配 RV32I/RV64I 指令集
//               修改：1. 统一代码格式与全信号注释
//                     2. 修正 Flush/Stall 优先级（Flush 优先级更高）
//                     3. 修正 o_IDEX_inst 复位位宽错误
//                     4. 删除原代码末尾多余的 endmodule
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module IDEX(
  // 时钟与复位信号
  input  wire                 i_IDEX_clk,   // 时钟信号
  input  wire                 i_IDEX_rst_n, // 异步复位信号 (低电平有效)

  // 流水线控制信号
  input  wire                 i_IDEX_flush, // 流水线气泡冲刷信号 (1:插入气泡, 0:正常执行)
  input  wire                 i_IDEX_stall, // 流水线冻结信号 (1:保持当前状态, 0:正常执行)

  // --- 来自 ID 阶段的数据信号 ---
  input  wire [`XLEN-1:0]     i_IDEX_rs1_data, // 源寄存器 1 数据，来自 ID 阶段
  input  wire [`XLEN-1:0]     i_IDEX_rs2_data, // 源寄存器 2 数据，来自 ID 阶段
  input  wire [`XLEN-1:0]     i_IDEX_imm,      // 立即数，来自 ImmGen
  input  wire [`INST_WIDTH-1:0] i_IDEX_inst,   // 指令，来自 IF/ID 流水线寄存器
  input  wire [`PC_SIZE-1:0]   i_IDEX_pc,      // 当前 PC，来自 IF/ID 流水线寄存器

  // --- 来自 CtrlGen 的控制信号 ---
  input  wire                 i_IDEX_wb_en,        // 写回使能信号，来自 CtrlGen
  input  wire                 i_IDEX_wb_L,         // 写回源选择信号，来自 CtrlGen
  input  wire                 i_IDEX_mem_ren,      // 内存读使能信号，来自 CtrlGen
  input  wire                 i_IDEX_mem_wen,      // 内存写使能信号，来自 CtrlGen
  input  wire [2:0]           i_IDEX_mem_type,     // 内存访问类型信号，来自 CtrlGen
  input  wire [1:0]           i_IDEX_alu_src1_sel, // ALU 操作数 1 选择信号，来自 CtrlGen
  input  wire [1:0]           i_IDEX_alu_src2_sel, // ALU 操作数 2 选择信号，来自 CtrlGen
  input  wire [4:0]           i_IDEX_alu_ctl,      // ALU 操作控制信号，来自 CtrlGen
  input  wire                 i_IDEX_csr_en,       // CSR 访问使能信号，来自 CtrlGen
  input  wire                 i_IDEX_predict_taken,// 分支预测结果，来自 BHT

  // --- 输出到 EX 阶段的数据信号 ---
  output reg  [`XLEN-1:0]     o_IDEX_rs1_data, // 源寄存器 1 数据，发往 EX 阶段
  output reg  [`XLEN-1:0]     o_IDEX_rs2_data, // 源寄存器 2 数据，发往 EX 阶段
  output reg  [`XLEN-1:0]     o_IDEX_imm,      // 立即数，发往 EX 阶段
  output reg  [`INST_WIDTH-1:0] o_IDEX_inst,   // 指令，发往 EX 阶段
  output reg  [`PC_SIZE-1:0]   o_IDEX_pc,      // 当前 PC，发往 EX 阶段

  // --- 输出到 EX 阶段的控制信号 ---
  output reg                  o_IDEX_wb_en,        // 写回使能信号，发往 EX 阶段
  output reg                  o_IDEX_wb_L,         // 写回源选择信号，发往 EX 阶段
  output reg                  o_IDEX_mem_ren,      // 内存读使能信号，发往 EX 阶段
  output reg                  o_IDEX_mem_wen,      // 内存写使能信号，发往 EX 阶段
  output reg  [2:0]           o_IDEX_mem_type,     // 内存访问类型信号，发往 EX 阶段
  output reg  [1:0]           o_IDEX_alu_src1_sel, // ALU 操作数 1 选择信号，发往 EX 阶段
  output reg  [1:0]           o_IDEX_alu_src2_sel, // ALU 操作数 2 选择信号，发往 EX 阶段
  output reg  [4:0]           o_IDEX_alu_ctl,      // ALU 操作控制信号，发往 EX 阶段
  output reg                  o_IDEX_csr_en,       // CSR 访问使能信号，发往 EX 阶段
  output reg                  o_IDEX_predict_taken  // 分支预测结果，发往 EX 阶段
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
  // -------------------------- 1. 时序逻辑：ID/EX 流水线寄存器更新 --------------------------
  // 优先级：复位 > Flush (冲刷气泡) > Stall (冻结) > 正常打拍
  always @(posedge i_IDEX_clk or negedge i_IDEX_rst_n) begin
    if (!i_IDEX_rst_n) begin
      // 异步复位：所有控制信号置0，数据信号置0
      o_IDEX_rs1_data      <= `XLEN'd0;
      o_IDEX_rs2_data      <= `XLEN'd0;
      o_IDEX_imm           <= `XLEN'd0;
      o_IDEX_inst          <= `INST_WIDTH'd0;
      o_IDEX_pc            <= `PC_SIZE'd0;
      o_IDEX_wb_en         <= 1'b0;
      o_IDEX_wb_L          <= 1'b0;
      o_IDEX_mem_ren       <= 1'b0;
      o_IDEX_mem_wen       <= 1'b0;
      o_IDEX_mem_type      <= 3'd0;
      o_IDEX_alu_src1_sel  <= 2'b00;
      o_IDEX_alu_src2_sel  <= 2'b00;
      o_IDEX_alu_ctl       <= 5'b00000;
      o_IDEX_csr_en        <= 1'b0;
      o_IDEX_predict_taken <= 1'b0;
    end
    else if (i_IDEX_flush) begin
      // 流水线冲刷：插入气泡，阻断所有对后续有影响的使能信号
      // 注意：Flush 优先级必须高于 Stall，否则 mret/branch 的冲刷可能被冻结吞掉。
      o_IDEX_rs1_data      <= `XLEN'd0;
      o_IDEX_rs2_data      <= `XLEN'd0;
      o_IDEX_imm           <= `XLEN'd0;
      o_IDEX_inst          <= `INST_WIDTH'd0;
      o_IDEX_pc            <= `PC_SIZE'd0;
      o_IDEX_wb_en         <= 1'b0;
      o_IDEX_wb_L          <= 1'b0;
      o_IDEX_mem_ren       <= 1'b0;
      o_IDEX_mem_wen       <= 1'b0;
      o_IDEX_mem_type      <= 3'd0;
      o_IDEX_alu_src1_sel  <= 2'b00;
      o_IDEX_alu_src2_sel  <= 2'b00;
      o_IDEX_alu_ctl       <= 5'b00000;
      o_IDEX_csr_en        <= 1'b0;
      o_IDEX_predict_taken <= 1'b0;
    end
    else if (i_IDEX_stall) begin
      // 流水线冻结：保持当前所有寄存器值不变
      o_IDEX_rs1_data      <= o_IDEX_rs1_data;
      o_IDEX_rs2_data      <= o_IDEX_rs2_data;
      o_IDEX_imm           <= o_IDEX_imm;
      o_IDEX_inst          <= o_IDEX_inst;
      o_IDEX_pc            <= o_IDEX_pc;
      o_IDEX_wb_en         <= o_IDEX_wb_en;
      o_IDEX_wb_L          <= o_IDEX_wb_L;
      o_IDEX_mem_ren       <= o_IDEX_mem_ren;
      o_IDEX_mem_wen       <= o_IDEX_mem_wen;
      o_IDEX_mem_type      <= o_IDEX_mem_type;
      o_IDEX_alu_src1_sel  <= o_IDEX_alu_src1_sel;
      o_IDEX_alu_src2_sel  <= o_IDEX_alu_src2_sel;
      o_IDEX_alu_ctl       <= o_IDEX_alu_ctl;
      o_IDEX_csr_en        <= o_IDEX_csr_en;
      o_IDEX_predict_taken <= o_IDEX_predict_taken;
    end
    else begin
      // 正常执行：将 ID 阶段信号打一拍传入 EX 阶段
      o_IDEX_rs1_data      <= i_IDEX_rs1_data;
      o_IDEX_rs2_data      <= i_IDEX_rs2_data;
      o_IDEX_imm           <= i_IDEX_imm;
      o_IDEX_inst          <= i_IDEX_inst;
      o_IDEX_pc            <= i_IDEX_pc;
      o_IDEX_wb_en         <= i_IDEX_wb_en;
      o_IDEX_wb_L          <= i_IDEX_wb_L;
      o_IDEX_mem_ren       <= i_IDEX_mem_ren;
      o_IDEX_mem_wen       <= i_IDEX_mem_wen;
      o_IDEX_mem_type      <= i_IDEX_mem_type;
      o_IDEX_alu_src1_sel  <= i_IDEX_alu_src1_sel;
      o_IDEX_alu_src2_sel  <= i_IDEX_alu_src2_sel;
      o_IDEX_alu_ctl       <= i_IDEX_alu_ctl;
      o_IDEX_csr_en        <= i_IDEX_csr_en;
      o_IDEX_predict_taken <= i_IDEX_predict_taken;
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
