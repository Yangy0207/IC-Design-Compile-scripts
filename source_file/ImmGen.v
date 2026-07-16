//////////////////////////////////////////////////////////////////////////////////
// Module Name : ImmGen
// Engineer    : xjs
// Date        : 2026.04.06
// Version     : 1.3
// Description : RISC-V RV32I/RV64I 自适应立即数生成单元
//               功能：1. 纯组合逻辑实现，根据指令类型生成 XLEN 位符号扩展立即数
//                     2. 支持 RV32I/RV64I 指令集自适应（RV64新增I32指令）
//                     3. 支持所有标准立即数类型：I/S/B/U/J
//               修改：1. 统一代码格式与全信号注释
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module ImmGen(
  // --- 输入信号 ---
  input  wire [`INST_WIDTH-1:0] i_ImmGen_inst, // 32位 RISC-V 指令，来自 IF/ID 流水线寄存器

  // --- 输出信号 ---
  output wire [`XLEN-1      :0] o_ImmGen_imm   // XLEN 位符号扩展立即数，发往 ID 阶段
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 注：所有位宽参数均来自 `defines.v`

//=================================================================================
// Signal Definition
//=================================================================================
  wire [6:0] op      = i_ImmGen_inst[6:0]; // 指令操作码，用于判断指令类型
  wire       inst_31 = i_ImmGen_inst[`INST_WIDTH-1]; // 指令最高位（符号位）

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. RV32I 立即数生成 --------------------------
`ifdef CPU_IS_RV32I
  assign o_ImmGen_imm = 
    // I-type (ADDI, SLTI, LB, LW, JALR)：符号位扩展 inst[31:20]
    (op == `OP_I || op == `OP_L || op == `OP_JALR) ? {{20{inst_31}}, i_ImmGen_inst[31:20]} :
    // S-type (SB, SH, SW)：符号位扩展 {inst[31:25], inst[11:7]}
    (op == `OP_S)                                  ? {{20{inst_31}}, i_ImmGen_inst[31:25], i_ImmGen_inst[11:7]} :
    // B-type (BEQ, BNE, BLT, BGE)：符号位扩展 {inst[31], inst[7], inst[30:25], inst[11:8], 1'b0}
    (op == `OP_B)                                  ? {{19{inst_31}}, inst_31, i_ImmGen_inst[7], i_ImmGen_inst[30:25], i_ImmGen_inst[11:8], 1'b0} :
    // U-type (LUI, AUIPC)：{inst[31:12], 12'b0}
    (op == `OP_LUI || op == `OP_AUIPC)             ? {i_ImmGen_inst[31:12], 12'b0} :
    // J-type (JAL)：符号位扩展 {inst[31], inst[19:12], inst[20], inst[30:21], 1'b0}
    (op == `OP_JAL)                                ? {{11{inst_31}}, inst_31, i_ImmGen_inst[19:12], i_ImmGen_inst[20], i_ImmGen_inst[30:21], 1'b0} :
    // 默认：输出全0
    `XLEN'd0;
`endif

  // -------------------------- 2. RV64I 立即数生成 --------------------------
`ifdef CPU_IS_RV64I
  assign o_ImmGen_imm = 
    // I-type (ADDI, SLTI, LB, LW, JALR, ADDIW等)：符号位扩展 inst[31:20]
    (op == `OP_I || op == `OP_L || op == `OP_JALR || op == `OP_I_32) ? {{52{inst_31}}, i_ImmGen_inst[31:20]} :
    // S-type (SB, SH, SW)：符号位扩展 {inst[31:25], inst[11:7]}
    (op == `OP_S)                                  ? {{52{inst_31}}, i_ImmGen_inst[31:25], i_ImmGen_inst[11:7]} :
    // B-type (BEQ, BNE, BLT, BGE)：符号位扩展 {inst[31], inst[7], inst[30:25], inst[11:8], 1'b0}
    (op == `OP_B)                                  ? {{51{inst_31}}, inst_31, i_ImmGen_inst[7], i_ImmGen_inst[30:25], i_ImmGen_inst[11:8], 1'b0} :
    // U-type (LUI, AUIPC)：符号位扩展 {inst[31:12], 12'b0} 到 64 位
    (op == `OP_LUI || op == `OP_AUIPC)             ? {{32{inst_31}}, i_ImmGen_inst[31:12], 12'b0} :
    // J-type (JAL)：符号位扩展 {inst[31], inst[19:12], inst[20], inst[30:21], 1'b0} 到 64 位
    (op == `OP_JAL)                                ? {{43{inst_31}}, inst_31, i_ImmGen_inst[19:12], i_ImmGen_inst[20], i_ImmGen_inst[30:21], 1'b0} :
    // 默认：输出全0
    `XLEN'd0;
`endif

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为纯组合逻辑立即数生成单元，无状态机)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为底层立即数生成单元，无需例化其他子模块)

endmodule
