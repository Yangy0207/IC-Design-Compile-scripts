//////////////////////////////////////////////////////////////////////////////////
// Module Name : BJU
// Engineer    : xjs
// Date        : 2026.04.19
// Version     : 2.0
// Description : RISC-V RV32I 分支跳转处理单元 (Branch/Jump Unit)
//               功能：1. 分支条件判断 (BEQ/BNE/BLT/BGE/BLTU/BGEU)
//                     2. 跳转指令处理 (JAL/JALR)
//                     3. 跳转目标地址计算
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"
module BJU(
  input  wire [6         :0] i_BJU_inst_op   ,  // 指令操作码 (来自 IF/ID 段)
  input  wire [2         :0] i_BJU_inst_func3,  // 指令功能码 (来自 IF/ID 段)
  input  wire [`XLEN-1   :0] i_BJU_rs1_data  ,  // 源寄存器 1 数据 (来自 Regfile)
  input  wire [`XLEN-1   :0] i_BJU_rs2_data  ,  // 源寄存器 2 数据 (来自 Regfile)
  input  wire [`XLEN-1   :0] i_BJU_imm       ,  // 立即数 (来自 ImmGen)
  input  wire [`PC_SIZE-1:0] i_BJU_pc        ,  // 当前程序计数器 (来自 IF 段)
  
  output wire                o_BJU_taken     ,  // 跳转/分支生效标志 (1:跳转, 0:顺序执行)
  output wire [`PC_SIZE-1:2] o_BJU_pc_target ,  // 跳转/分支目标 word address，低 2 位由 Core 统一补 0
  output wire                o_BJU_is_branch    // 当前指令为分支指令 (OP_B)
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 注：关键参数来自 `defines.v`
  // `OP_B    : 分支指令操作码
  // `OP_JAL  : JAL 指令操作码
  // `OP_JALR : JALR 指令操作码
  // `F3_*    : 分支指令 func3 码

//=================================================================================
// Signal Definition
//=================================================================================
  // -------------------------- 1. 指令码简化信号 --------------------------
  wire [6:0]  op;    // 操作码别名 (简化代码书写)
  wire [2:0]  func3; // 功能码别名 (简化代码书写)

  // -------------------------- 2. 比较运算结果信号 --------------------------
  wire eq;     // 相等比较结果 (rs1 == rs2)
  wire lt_u;   // 无符号小于比较结果 (rs1 < rs2)
  wire lt_s;   // 有符号小于比较结果 ($signed(rs1) < $signed(rs2))

  // -------------------------- 3. 分支条件判断信号 --------------------------
  wire cond_beq;  // BEQ 条件满足
  wire cond_bne;  // BNE 条件满足
  wire cond_blt;  // BLT 条件满足
  wire cond_bge;  // BGE 条件满足
  wire cond_bltu; // BLTU 条件满足
  wire cond_bgeu; // BGEU 条件满足

  // -------------------------- 4. 控制信号 --------------------------
  wire branch_taken; // 分支指令条件满足
  wire is_jal;       // 当前为 JAL 指令
  wire is_jalr;      // 当前为 JALR 指令
  wire BJU_taken;    // 最终跳转使能 (内部信号)

  // -------------------------- 5. 目标地址 word address 计算 --------------------------
  // 直接计算 target[PC_SIZE-1:2]，避免在 Core 中产生 target[1:0] 赋值但不读取的 lint 告警。
  wire                  rel_low_carry;     // PC[1:0] + imm[1:0] 产生的 bit2 进位
  wire                  abs_low_carry;     // rs1[1:0] + imm[1:0] 产生的 bit2 进位
  wire [`PC_SIZE-1:2]   rel_target_word;   // JAL/Branch 目标 word address
  wire [`PC_SIZE-1:2]   abs_target_word;   // JALR 目标 word address

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 指令码简化赋值 --------------------------
  assign op    = i_BJU_inst_op;
  assign func3 = i_BJU_inst_func3;

  // -------------------------- 2. 比较运算逻辑 --------------------------
  // 基础比较运算，为所有分支指令共用
  assign eq        = (i_BJU_rs1_data == i_BJU_rs2_data);
  assign lt_u      = (i_BJU_rs1_data <  i_BJU_rs2_data);
  assign lt_s      = $signed(i_BJU_rs1_data) < $signed(i_BJU_rs2_data);

  // -------------------------- 3. 分支条件生成 --------------------------
  // 根据 func3 生成具体的分支条件
  assign cond_beq  = eq;
  assign cond_bne  = ~eq;
  assign cond_blt  = lt_s;
  assign cond_bge  = ~lt_s;
  assign cond_bltu = lt_u;
  assign cond_bgeu = ~lt_u;

  // -------------------------- 4. 分支条件满足判断 --------------------------
  // 检查当前分支指令的条件是否满足
  assign branch_taken = (func3 == `F3_BEQ  && cond_beq ) ||
                        (func3 == `F3_BNE  && cond_bne ) ||
                        (func3 == `F3_BLT  && cond_blt ) ||
                        (func3 == `F3_BGE  && cond_bge ) ||
                        (func3 == `F3_BLTU && cond_bltu) ||
                        (func3 == `F3_BGEU && cond_bgeu);

  // -------------------------- 5. 指令类型判断 --------------------------
  assign o_BJU_is_branch = (op == `OP_B);   // 分支指令 (B-type)
  assign is_jal          = (op == `OP_JAL);  // 跳转并链接 (J-type)
  assign is_jalr         = (op == `OP_JALR); // 跳转并链接寄存器 (I-type)

  // -------------------------- 6. 最终跳转使能 --------------------------
  // JAL/JALR 无条件跳转，分支指令需条件满足
  assign BJU_taken = is_jal || is_jalr || (o_BJU_is_branch && branch_taken);

  // -------------------------- 7. 跳转目标地址计算 --------------------------
  // JAL/B-type: PC + 立即数；JALR: rs1 + 立即数。Core 只需要 word address。
  // 这里显式读取低 2 位并生成进位，保证 target[PC_SIZE-1:2] 与完整字节地址相加后再右移 2 位等价。
  // 不再保存完整 3-bit low_sum，避免 low_sum[1:0] 被赋值但不读取的 lint 告警。
  assign rel_low_carry  = (i_BJU_pc[1] & i_BJU_imm[1]) |
                          ((i_BJU_pc[1] ^ i_BJU_imm[1]) & (i_BJU_pc[0] & i_BJU_imm[0]));
  assign abs_low_carry  = (i_BJU_rs1_data[1] & i_BJU_imm[1]) |
                          ((i_BJU_rs1_data[1] ^ i_BJU_imm[1]) & (i_BJU_rs1_data[0] & i_BJU_imm[0]));
  assign rel_target_word = i_BJU_pc[`PC_SIZE-1:2] + i_BJU_imm[`PC_SIZE-1:2] + {{(`PC_SIZE-3){1'b0}}, rel_low_carry};
  assign abs_target_word = i_BJU_rs1_data[`PC_SIZE-1:2] + i_BJU_imm[`PC_SIZE-1:2] + {{(`PC_SIZE-3){1'b0}}, abs_low_carry};

  assign o_BJU_pc_target = BJU_taken ? (
        ((is_jal || o_BJU_is_branch) ? rel_target_word :
        (is_jalr)                    ? abs_target_word :
        {(`PC_SIZE-2){1'b0}})
        ) : {(`PC_SIZE-2){1'b0}};

  // -------------------------- 8. 最终输出 --------------------------
  assign o_BJU_taken = BJU_taken;

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为纯组合逻辑，无独立状态机)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为底层控制单元，无需例化其他子模块)

endmodule