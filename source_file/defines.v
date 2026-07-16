//=====================================================================
// Module Name  : defines.v
// Project      : CK_Riscv RISC-V Processor Core
// Description  : 固定定义 + 根据 config.v 的推导宏
//              : 包含指令编码、ALU 控制信号、架构相关位宽、
//              : Cache 结构参数计算等
//=====================================================================
`include "config.v"

`ifndef DEFINES_V
`define DEFINES_V

//=====================================================================
// 1. 位宽推导（根据 config.v 中的 CPU_IS_RV32I / RV64I）
//=====================================================================
`ifdef CPU_IS_RV32I
    `define XLEN_IS_32
    `define ADDR_SIZE_IS_32
    `define PC_SIZE_IS_32
    `define XLEN                32
    `define XLEN_MW             4
    `define ADDR_SIZE           32
    `define PC_SIZE             32
    `define SHF_WID             5
`endif

`ifdef CPU_IS_RV64I
    `define XLEN_IS_64
    `define ADDR_SIZE_IS_64
    `define PC_SIZE_IS_64
    `define XLEN                64
    `define XLEN_MW             8
    `define ADDR_SIZE           64
    `define PC_SIZE             64
    `define SHF_WID             6
`endif

//=====================================================================
// 2. RISC-V 指令编码（固定内容）
//=====================================================================
// opcode
`define OP_R              7'b0110011
`define OP_I              7'b0010011
`define OP_L              7'b0000011
`define OP_S              7'b0100011
`define OP_B              7'b1100011
`define OP_JALR           7'b1100111
`define OP_JAL            7'b1101111
`define OP_LUI            7'b0110111
`define OP_AUIPC          7'b0010111
`define OP_SYSTEM         7'b1110011

`ifdef XLEN_IS_64
`define OP_R_32           7'b0111011
`define OP_I_32           7'b0011011
`endif

// funct3
`define F3_ADD_SUB        3'b000
`define F3_SLL            3'b001
`define F3_SLT            3'b010
`define F3_SLTU           3'b011
`define F3_XOR            3'b100
`define F3_SRL_SRA        3'b101
`define F3_OR             3'b110
`define F3_AND            3'b111

`ifdef XLEN_IS_64
`define F3_ADDW_SUBW      3'b000
`define F3_SLLW           3'b001
`define F3_SRLW_SRAW      3'b101
`endif

`define F3_ADDI           3'b000
`define F3_SLTI           3'b010
`define F3_SLTIU          3'b011
`define F3_XORI           3'b100
`define F3_ORI            3'b110
`define F3_ANDI           3'b111
`define F3_SLLI           3'b001
`define F3_SRLI_SRAI      3'b101

`ifdef XLEN_IS_64
`define F3_ADDIW          3'b000
`define F3_SLLIW          3'b001
`define F3_SRLIW_SRAIW    3'b101
`endif

`define F3_LB             3'b000
`define F3_LH             3'b001
`define F3_LW             3'b010
`define F3_LBU            3'b100
`define F3_LHU            3'b101
`ifdef XLEN_IS_64
`define F3_LD             3'b011
`define F3_LWU            3'b110
`endif

`define F3_SB             3'b000
`define F3_SH             3'b001
`define F3_SW             3'b010
`ifdef XLEN_IS_64
`define F3_SD             3'b011
`endif

`define F3_BEQ            3'b000
`define F3_BNE            3'b001
`define F3_BLT            3'b100
`define F3_BGE            3'b101
`define F3_BLTU           3'b110
`define F3_BGEU           3'b111

`define F3_ECALL_EBREAK   3'b000

`define F3_MUL            3'b000
`define F3_MULH           3'b001
`define F3_MULHSU         3'b010
`define F3_MULHU          3'b011
`define F3_DIV            3'b100
`define F3_DIVU           3'b101
`define F3_REM            3'b110
`define F3_REMU           3'b111

// funct7
`define F7_ADD            7'b0000000
`define F7_SUB            7'b0100000
`define F7_SLL            7'b0000000
`define F7_SRL            7'b0000000
`define F7_SRA            7'b0100000
`define F7_SLLI           7'b0000000
`define F7_SRLI           7'b0000000
`define F7_SRAI           7'b0100000
`define F7_M_EXT          7'b0000001

`ifdef XLEN_IS_64
`define F7_ADDW           7'b0000000
`define F7_SUBW           7'b0100000
`define F7_SLLW           7'b0000000
`define F7_SRLW           7'b0000000
`define F7_SRAW           7'b0100000
`define F7_SLLIW          7'b0000000
`define F7_SRLIW          7'b0000000
`define F7_SRAIW          7'b0100000
`endif

//=====================================================================
// 3. ALU 控制信号（固定编码）
//=====================================================================
`define ALU_ADD           5'b00000
`define ALU_SUB           5'b01000
`define ALU_SLL           5'b00001
`define ALU_SLT           5'b00010
`define ALU_SLTU          5'b00011
`define ALU_XOR           5'b00100
`define ALU_SRL           5'b00101
`define ALU_SRA           5'b01101
`define ALU_OR            5'b00110
`define ALU_AND           5'b00111

`ifdef CPU_IS_RV64I
`define ALU_ADDW          5'b01001
`define ALU_SUBW          5'b01010
`define ALU_SLLW          5'b01011
`define ALU_SRLW          5'b01100
`define ALU_SRAW          5'b01110
`endif

`ifdef CPU_IS_RV32M
    `define CPU_HAS_M_EXT
`endif
`ifdef CPU_IS_RV64M
    `define CPU_HAS_M_EXT
`endif

`ifdef CPU_HAS_M_EXT
`define ALU_MUL           5'b10000
`define ALU_MULH          5'b10001
`define ALU_MULHSU        5'b10010
`define ALU_MULHU         5'b10011
`define ALU_DIV           5'b10100
`define ALU_DIVU          5'b10101
`define ALU_REM           5'b10110
`define ALU_REMU          5'b10111

`ifdef CPU_IS_RV64M
`define ALU_MULW          5'b11000
`define ALU_DIVW          5'b11001
`define ALU_DIVUW         5'b11010
`define ALU_REMW          5'b11011
`define ALU_REMUW         5'b11100
`endif
`endif

//=====================================================================
// 4. ICache 衍生参数
//=====================================================================
`define ICACHE_LINE_WORDS  (`CACHE_LINE_W / `INST_WIDTH)

//=====================================================================
// 5. DCache 结构参数计算（依赖 config.v 的 DCACHE_ 配置项）
//=====================================================================
`ifdef CPU_HAS_DCACHE
    `define DCACHE_INDEX_WIDTH      6    // log2(DCACHE_SET_NUM) = log2(64)
    `define DCACHE_WORD_OFFSET_WIDTH 3   // log2(DCACHE_BLOCK_WORD_SIZE) = log2(8)

    `ifdef XLEN_IS_32
        `define DCACHE_DATA_WIDTH   32
        `define DCACHE_OFFSET_WIDTH 5    // 8字×4B = 32B → 2^5
        `define DCACHE_TAG_WIDTH    21   // 32 - 6 - 5
    `endif

    `ifdef XLEN_IS_64
        `define DCACHE_DATA_WIDTH   64
        `define DCACHE_OFFSET_WIDTH 6    // 8字×8B = 64B → 2^6
        `define DCACHE_TAG_WIDTH    20   // 32 - 6 - 6
    `endif
`endif

`endif // DEFINES_V
