//////////////////////////////////////////////////////////////////////////////////
// Module Name : CtrlGen
// Engineer    : xjs
// Date        : 2026.04.06
// Version     : 1.7
// Description : RISC-V RV32I/RV64I 主控制 + ALU 控制整合模块
//               功能：1. 根据指令 opcode/func3/func7 生成流水线全链路控制信号
//                     2. 生成 ALU 操作控制码 alu_ctl
//                     3. 支持 RV32I/RV64I/RV32M/RV64M 指令集自适应配置
//               修改：o_CtrlGen_alu_ctl 改为并行与或选择结构
//               Patch：SYSTEM 中只有 funct3 != 000 的 CSR 指令写回/访问 CSR；mret/ecall 不写回
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module CtrlGen(
  input  wire [6:0] i_CtrlGen_inst_op     , // 指令操作码 opcode[6:0]，来自 IF/ID 段
  input  wire [2:0] i_CtrlGen_inst_func3  , // 指令功能码 func3[2:0]，来自 IF/ID 段
  input  wire       i_CtrlGen_inst_func7_5, // 指令 func7[5] 位，用于区分 ADD/SUB、SRL/SRA 等
  input  wire       i_CtrlGen_inst_func7_0, // 指令 func7[0] 位，用于区分基础指令与乘除法扩展指令

  // 寄存器写回控制信号
  output wire       o_CtrlGen_wb_en       , // 寄存器写回使能，1:允许写回Regfile，0:禁止写回
  output wire       o_CtrlGen_wb_L        , // 写回数据源选择，1:来自数据内存，0:来自ALU运算结果

  // 数据内存访问控制信号
  output wire       o_CtrlGen_mem_ren     , // 数据内存读使能，1:执行读内存操作
  output wire       o_CtrlGen_mem_wen     , // 数据内存写使能，1:执行写内存操作
  output wire [2:0] o_CtrlGen_mem_type    , // 内存访问类型，对应func3，控制字节/半字/字/无符号扩展

  // ALU 源操作数选择信号
  output wire [1:0] o_CtrlGen_alu_src1_sel, // ALU 操作数1选择信号，00:rs1，01:PC，10:立即数，11:默认值
  output wire [1:0] o_CtrlGen_alu_src2_sel, // ALU 操作数2选择信号，00:rs2，01:立即数，10:4，11:默认值

  // ALU & CSR 控制信号
  output wire [4:0] o_CtrlGen_alu_ctl     , // ALU 操作控制码，直接送入ALU模块
  output wire       o_CtrlGen_csr_en        // CSR 访问使能，1:执行CSR读写操作
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 注：所有指令操作码、ALU控制编码、位宽参数均来自 `defines.v`

//=================================================================================
// Signal Definition
//=================================================================================
  wire [6:0] op = i_CtrlGen_inst_op; // 指令操作码别名，简化后续代码书写
  wire       is_system;              // SYSTEM opcode 指令
  wire       is_csr_op;              // 真正的 CSR 读写指令：SYSTEM 且 funct3 != 000

  // 指令类型判断信号
  wire is_R_type_base;               // 基础 R-type 寄存器-寄存器指令判定
  wire is_I_shift_base;              // 基础 I-type 移位指令判定
  wire is_R_type;                    // 最终 R-type 指令判定（含RV64I的R32指令）
  wire is_I_shift;                   // 最终 I-type 移位指令判定（含RV64I的I32移位指令）

  // ALU 译码辅助信号
  wire valid_func7_5;                // 有效func7[5]信号，仅R-type/移位指令有效
  wire valid_func7_0;                // 有效func7[0]信号，仅R-type指令有效
  wire [4:0] alu_sel;                // ALU 内部选择编码，组合{func7_0, func7_5, func3}

  // 基础 ALU 操作选择信号
  wire sel_ADD;    // 加法操作选择信号
  wire sel_SUB;    // 减法操作选择信号
  wire sel_SLL;    // 逻辑左移操作选择信号
  wire sel_SLT;    // 有符号小于比较操作选择信号
  wire sel_SLTU;   // 无符号小于比较操作选择信号
  wire sel_XOR;    // 异或操作选择信号
  wire sel_SRL;    // 逻辑右移操作选择信号
  wire sel_SRA;    // 算术右移操作选择信号
  wire sel_OR;     // 或操作选择信号
  wire sel_AND;    // 与操作选择信号

`ifdef CPU_IS_RV32M
  // RV32M 乘除法扩展操作选择信号
  wire sel_MUL;    // 乘法操作选择信号
  wire sel_MULH;   // 有符号乘法高32位操作选择信号
  wire sel_MULHSU; // 有符号*无符号乘法高32位操作选择信号
  wire sel_MULHU;  // 无符号乘法高32位操作选择信号
  wire sel_DIV;    // 有符号除法操作选择信号
  wire sel_DIVU;   // 无符号除法操作选择信号
  wire sel_REM;    // 有符号取余操作选择信号
  wire sel_REMU;   // 无符号取余操作选择信号
`endif

`ifdef CPU_IS_RV64I
  // RV64I 32位操作选择信号
  wire sel_ADDW;   // 32位加法操作选择信号
  wire sel_SUBW;   // 32位减法操作选择信号
  wire sel_SLLW;   // 32位逻辑左移操作选择信号
  wire sel_SRLW;   // 32位逻辑右移操作选择信号
  wire sel_SRAW;   // 32位算术右移操作选择信号
`endif

`ifdef CPU_IS_RV64M
  // RV64M 乘除法扩展操作选择信号
  wire sel_MUL;    // 乘法操作选择信号
  wire sel_MULH;   // 有符号乘法高64位操作选择信号
  wire sel_MULHSU; // 有符号*无符号乘法高64位操作选择信号
  wire sel_MULHU;  // 无符号乘法高64位操作选择信号
  wire sel_DIV;    // 有符号除法操作选择信号
  wire sel_DIVU;   // 无符号除法操作选择信号
  wire sel_REM;    // 有符号取余操作选择信号
  wire sel_REMU;   // 无符号取余操作选择信号
  wire sel_MULW;   // 32位乘法低位结果符号扩展操作选择信号
  wire sel_DIVW;   // 有符号32位除法商符号扩展操作选择信号
  wire sel_DIVUW;  // 无符号32位除法商符号扩展操作选择信号
  wire sel_REMW;   // 有符号32位取余符号扩展操作选择信号
  wire sel_REMUW;  // 无符号32位取余符号扩展操作选择信号
`endif

`ifdef CPU_IS_RV32I
  wire alu_op;     // RV32I ALU 操作类型，1:ALU运算指令，0:非ALU运算指令
`endif

`ifdef CPU_IS_RV64I
  wire [1:0] alu_op; // RV64I ALU 操作类型，01:64位运算指令，10:32位运算指令，00:非ALU运算指令
`endif

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 指令类型基础判定 --------------------------
  assign is_system = (op == `OP_SYSTEM);
  assign is_csr_op = is_system && (i_CtrlGen_inst_func3 != `F3_ECALL_EBREAK);

  assign is_R_type_base  = (op == `OP_R);
  assign is_I_shift_base = (op == `OP_I) &&
                          (i_CtrlGen_inst_func3 == `F3_SLL ||
                           i_CtrlGen_inst_func3 == `F3_SRL_SRA);

  // -------------------------- 2. RV64I 扩展指令类型判定 --------------------------
`ifdef CPU_IS_RV64I
  assign is_R_type  = is_R_type_base || (op == `OP_R_32);
  assign is_I_shift = is_I_shift_base ||
                      ((op == `OP_I_32) &&
                      (i_CtrlGen_inst_func3 == `F3_SLL ||
                       i_CtrlGen_inst_func3 == `F3_SRL_SRA));
`else
  assign is_R_type  = is_R_type_base;
  assign is_I_shift = is_I_shift_base;
`endif

  // -------------------------- 3. ALU 译码辅助信号生成 --------------------------
  // 仅R-type/移位指令需要校验func7位，非相关指令固定为0
  assign valid_func7_5 = (is_R_type || is_I_shift) ? i_CtrlGen_inst_func7_5 : 1'b0;
  assign valid_func7_0 = is_R_type ? i_CtrlGen_inst_func7_0 : 1'b0;
  // 组合生成ALU内部选择编码，用于后续操作选择
  assign alu_sel = {valid_func7_0, valid_func7_5, i_CtrlGen_inst_func3};

  // -------------------------- 4. 通用控制信号生成 --------------------------
  assign o_CtrlGen_wb_L           = (op == `OP_L);                          // LOAD指令，写回源为内存
  assign o_CtrlGen_mem_wen        = (op == `OP_S);                          // STORE指令，使能内存写
  assign o_CtrlGen_mem_ren        = (op == `OP_L);                          // LOAD指令，使能内存读
  assign o_CtrlGen_csr_en         = is_csr_op;                              // 仅 CSRRS/CSRRW/CSRRC/立即数CSR 指令使能CSR访问
  assign o_CtrlGen_mem_type       = (op == `OP_L || op == `OP_S) ? i_CtrlGen_inst_func3 : 3'd0; // 内存访问类型取自func3

  // -------------------------- 5. RV32I 专用控制信号 --------------------------
`ifdef CPU_IS_RV32I
  // 写回使能：所有需要写回寄存器的指令
  assign o_CtrlGen_wb_en        = (op == `OP_R || op == `OP_I || op == `OP_L || op == `OP_JAL || op == `OP_JALR || op == `OP_LUI || op == `OP_AUIPC || is_csr_op);
  // ALU操作数1选择
  assign o_CtrlGen_alu_src1_sel = (op == `OP_R || op == `OP_I || op == `OP_L || op == `OP_S) ? 2'b00 : 
                                  (op == `OP_JAL || op == `OP_JALR || op == `OP_AUIPC) ? 2'b01 : 
                                  (op == `OP_LUI)? 2'b10 : 2'b11;
  // ALU操作数2选择
  assign o_CtrlGen_alu_src2_sel = (op == `OP_R) ? 2'b00 :
                                  (op == `OP_I || op == `OP_L || op == `OP_S || op == `OP_LUI || op == `OP_AUIPC) ? 2'b01 : 
                                  (op == `OP_JAL || op == `OP_JALR) ? 2'b10 : 2'b11;
  // ALU操作类型：仅R/I型指令为ALU运算指令
  assign alu_op                 = (op == `OP_R || op == `OP_I) ? 1'b1 : 1'b0;
`endif

  // -------------------------- 6. RV64I 专用控制信号 --------------------------
`ifdef CPU_IS_RV64I
  // 写回使能：新增RV64I的R32/I32指令
  assign o_CtrlGen_wb_en        = (op == `OP_R || op == `OP_I || op == `OP_L || op == `OP_JAL || op == `OP_JALR || op == `OP_LUI || op == `OP_AUIPC || op == `OP_R_32 || op == `OP_I_32 || is_csr_op);
  // ALU操作数1选择：新增RV64I的R32/I32指令
  assign o_CtrlGen_alu_src1_sel = (op == `OP_R || op == `OP_I || op == `OP_L || op == `OP_S || op == `OP_R_32 || op == `OP_I_32) ? 2'b00 : 
                                  (op == `OP_JAL || op == `OP_JALR || op == `OP_AUIPC) ? 2'b01 : 
                                  (op == `OP_LUI)? 2'b10 : 2'b11;
  // ALU操作数2选择：新增RV64I的R32/I32指令
  assign o_CtrlGen_alu_src2_sel = (op == `OP_R || op == `OP_R_32) ? 2'b00 :
                                  (op == `OP_I || op == `OP_L || op == `OP_S || op == `OP_LUI || op == `OP_AUIPC || op == `OP_I_32) ? 2'b01 : 
                                  (op == `OP_JAL || op == `OP_JALR) ? 2'b10 : 2'b11;
  // ALU操作类型：区分64位/32位运算指令
  assign alu_op                 = (op == `OP_R    || op == `OP_I   ) ? 2'b01 :        
                                  (op == `OP_R_32 || op == `OP_I_32) ? 2'b10 : 2'b00;
`endif

  // -------------------------- 7. RV32I 基础 ALU 选择信号 --------------------------
`ifdef CPU_IS_RV32I
  assign sel_ADD    = (alu_op == 1'b1) && (alu_sel == `ALU_ADD);
  assign sel_SUB    = (alu_op == 1'b1) && (alu_sel == `ALU_SUB);
  assign sel_SLL    = (alu_op == 1'b1) && (alu_sel == `ALU_SLL);
  assign sel_SLT    = (alu_op == 1'b1) && (alu_sel == `ALU_SLT);
  assign sel_SLTU   = (alu_op == 1'b1) && (alu_sel == `ALU_SLTU);
  assign sel_XOR    = (alu_op == 1'b1) && (alu_sel == `ALU_XOR);
  assign sel_SRL    = (alu_op == 1'b1) && (alu_sel == `ALU_SRL);
  assign sel_SRA    = (alu_op == 1'b1) && (alu_sel == `ALU_SRA);
  assign sel_OR     = (alu_op == 1'b1) && (alu_sel == `ALU_OR);
  assign sel_AND    = (alu_op == 1'b1) && (alu_sel == `ALU_AND);
`endif

  // -------------------------- 8. RV64I 基础 ALU 选择信号 --------------------------
`ifdef CPU_IS_RV64I
  assign sel_ADD    = (alu_op == 2'b01) && (alu_sel == `ALU_ADD);
  assign sel_SUB    = (alu_op == 2'b01) && (alu_sel == `ALU_SUB);
  assign sel_SLL    = (alu_op == 2'b01) && (alu_sel == `ALU_SLL);
  assign sel_SLT    = (alu_op == 2'b01) && (alu_sel == `ALU_SLT);
  assign sel_SLTU   = (alu_op == 2'b01) && (alu_sel == `ALU_SLTU);
  assign sel_XOR    = (alu_op == 2'b01) && (alu_sel == `ALU_XOR);
  assign sel_SRL    = (alu_op == 2'b01) && (alu_sel == `ALU_SRL);
  assign sel_SRA    = (alu_op == 2'b01) && (alu_sel == `ALU_SRA);
  assign sel_OR     = (alu_op == 2'b01) && (alu_sel == `ALU_OR);
  assign sel_AND    = (alu_op == 2'b01) && (alu_sel == `ALU_AND);
`endif

  // -------------------------- 9. RV32M 乘除法选择信号 --------------------------
`ifdef CPU_IS_RV32M
  assign sel_MUL    = (alu_op == 1'b1) && (alu_sel == `ALU_MUL);
  assign sel_MULH   = (alu_op == 1'b1) && (alu_sel == `ALU_MULH);
  assign sel_MULHSU = (alu_op == 1'b1) && (alu_sel == `ALU_MULHSU);
  assign sel_MULHU  = (alu_op == 1'b1) && (alu_sel == `ALU_MULHU);
  assign sel_DIV    = (alu_op == 1'b1) && (alu_sel == `ALU_DIV);
  assign sel_DIVU   = (alu_op == 1'b1) && (alu_sel == `ALU_DIVU);
  assign sel_REM    = (alu_op == 1'b1) && (alu_sel == `ALU_REM);
  assign sel_REMU   = (alu_op == 1'b1) && (alu_sel == `ALU_REMU);
`endif

  // -------------------------- 10. RV64I 32位指令选择信号 --------------------------
`ifdef CPU_IS_RV64I
  assign sel_ADDW   = (alu_op == 2'b10) && (alu_sel == `ALU_ADD);
  assign sel_SUBW   = (alu_op == 2'b10) && (alu_sel == `ALU_SUB);
  assign sel_SLLW   = (alu_op == 2'b10) && (alu_sel == `ALU_SLL);
  assign sel_SRLW   = (alu_op == 2'b10) && (alu_sel == `ALU_SRL);
  assign sel_SRAW   = (alu_op == 2'b10) && (alu_sel == `ALU_SRA);
`endif

  // -------------------------- 11. RV64M 乘除法选择信号 --------------------------
`ifdef CPU_IS_RV64M
  assign sel_MUL    = (alu_op == 2'b01) && (alu_sel == `ALU_MUL);
  assign sel_MULH   = (alu_op == 2'b01) && (alu_sel == `ALU_MULH);
  assign sel_MULHSU = (alu_op == 2'b01) && (alu_sel == `ALU_MULHSU);
  assign sel_MULHU  = (alu_op == 2'b01) && (alu_sel == `ALU_MULHU);
  assign sel_DIV    = (alu_op == 2'b01) && (alu_sel == `ALU_DIV);
  assign sel_DIVU   = (alu_op == 2'b01) && (alu_sel == `ALU_DIVU);
  assign sel_REM    = (alu_op == 2'b01) && (alu_sel == `ALU_REM);
  assign sel_REMU   = (alu_op == 2'b01) && (alu_sel == `ALU_REMU);

  // OP_R_32 且 funct7=0000001 时为 RV64M word 类指令。
  assign sel_MULW   = (alu_op == 2'b10) && (alu_sel == `ALU_MUL);
  assign sel_DIVW   = (alu_op == 2'b10) && (alu_sel == `ALU_DIV);
  assign sel_DIVUW  = (alu_op == 2'b10) && (alu_sel == `ALU_DIVU);
  assign sel_REMW   = (alu_op == 2'b10) && (alu_sel == `ALU_REM);
  assign sel_REMUW  = (alu_op == 2'b10) && (alu_sel == `ALU_REMU);
`endif

  // -------------------------- 12. 最终 ALU 控制输出 --------------------------
  // 并行与或选择结构，根据操作选择信号输出对应的ALU控制码
  assign o_CtrlGen_alu_ctl =
      ({5{sel_ADD}}  & `ALU_ADD)   | ({5{sel_SUB}}  & `ALU_SUB)   |
      ({5{sel_SLL}}  & `ALU_SLL)   | ({5{sel_SLT}}  & `ALU_SLT)   |
      ({5{sel_SLTU}} & `ALU_SLTU)  | ({5{sel_XOR}}  & `ALU_XOR)   |
      ({5{sel_SRL}}  & `ALU_SRL)   | ({5{sel_SRA}}  & `ALU_SRA)   |
      ({5{sel_OR}}   & `ALU_OR)    | ({5{sel_AND}}  & `ALU_AND)

`ifdef CPU_IS_RV32M
      | ({5{sel_MUL}}    & `ALU_MUL)    | ({5{sel_MULH}}   & `ALU_MULH)
      | ({5{sel_MULHSU}} & `ALU_MULHSU) | ({5{sel_MULHU}}  & `ALU_MULHU)
      | ({5{sel_DIV}}    & `ALU_DIV)    | ({5{sel_DIVU}}   & `ALU_DIVU)
      | ({5{sel_REM}}    & `ALU_REM)    | ({5{sel_REMU}}   & `ALU_REMU)
`endif

`ifdef CPU_IS_RV64I
      | ({5{sel_ADDW}} & `ALU_ADDW) | ({5{sel_SUBW}} & `ALU_SUBW)
      | ({5{sel_SLLW}} & `ALU_SLLW) | ({5{sel_SRLW}} & `ALU_SRLW)
      | ({5{sel_SRAW}} & `ALU_SRAW)
`endif

`ifdef CPU_IS_RV64M
      | ({5{sel_MUL}}    & `ALU_MUL)    | ({5{sel_MULH}}   & `ALU_MULH)
      | ({5{sel_MULHSU}} & `ALU_MULHSU) | ({5{sel_MULHU}}  & `ALU_MULHU)
      | ({5{sel_DIV}}    & `ALU_DIV)    | ({5{sel_DIVU}}   & `ALU_DIVU)
      | ({5{sel_REM}}    & `ALU_REM)    | ({5{sel_REMU}}   & `ALU_REMU)
      | ({5{sel_MULW}}   & `ALU_MULW)   | ({5{sel_DIVW}}   & `ALU_DIVW)
      | ({5{sel_DIVUW}}  & `ALU_DIVUW)  | ({5{sel_REMW}}   & `ALU_REMW)
      | ({5{sel_REMUW}}  & `ALU_REMUW)
`endif
  ;

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为纯组合逻辑控制单元，无状态机)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为底层控制单元，无需例化其他子模块)

endmodule
