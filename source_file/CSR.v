//////////////////////////////////////////////////////////////////////////////////
// Module Name : CSR
// Engineer    : xjs
// Date        : 2026.04.19
// Version     : 1.8-riscv-tests
// Description : RISC-V RV32I/RV64I 控制状态寄存器模块
//               支持：1. M态核心异常 CSR (mstatus/mtvec/mepc/mcause)
//                2. riscv-tests 启动代码常用 CSR (stvec/medeleg/mie/mscratch/mtval/mhartid/0xbfc)
//                     3. 只读周期计数器 (cycle/rdcycle/mcycle)
//                     4. 标准 CSR 指令操作 (CSRRW/CSRRS/CSRRC/CSRRWI/CSRRSI/CSRRCI)
//               注意：本模块只负责 CSR 读写；mret 的 PC 跳转需要在 riscv_core.v 中实现。
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module CSR (
  input  wire             i_CSR_clk  , // 时钟信号
  input  wire             i_CSR_rst_n, // 异步复位信号 (低电平有效)
  input  wire             i_CSR_en   , // CSR 写使能信号 (来自 ID/EX 段)
  input  wire [11     :0] i_CSR_addr , // 12位 CSR 地址 (来自指令)
  input  wire [`XLEN-1:0] i_CSR_wdata, // CSR 写数据 (来自 Regfile/Forward 或 zimm)
  input  wire [2      :0] i_CSR_func3, // 指令 func3 字段 (用于选择写操作类型)
  output wire [`XLEN-1:0] o_CSR_rdata, // CSR 读数据输出

  // 给 mret / 异常控制逻辑使用
  output wire [`XLEN-1:0] o_CSR_mepc,
  output wire [`XLEN-1:0] o_CSR_mtvec
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // S-mode dummy CSR：rv32ui 启动代码可能会写 stvec，本核暂不实现 S-mode，仅做可读写寄存器
  localparam CSR_STVEC    = 12'h105;

  // M-mode CSR
  localparam CSR_MSTATUS  = 12'h300;
  localparam CSR_MEDELEG  = 12'h302;
  localparam CSR_MIE      = 12'h304;
  localparam CSR_MTVEC    = 12'h305;

  localparam CSR_MSCRATCH = 12'h340;
  localparam CSR_MEPC     = 12'h341;
  localparam CSR_MCAUSE   = 12'h342;
  localparam CSR_MTVAL    = 12'h343;

  // Counter / hart id
  // CoreMark 当前 ELF 使用 csrr a0,mcycle，即 CSR 0xB00。
  // 原版本只实现了 cycle/rdcycle 0xC00，所以读 mcycle 会返回 0。
  localparam CSR_MCYCLE   = 12'hB00;
  localparam CSR_MCYCLEH  = 12'hB80;
  localparam CSR_RDCYCLE  = 12'hC00;
  localparam CSR_RDCYCLEH = 12'hC80;
  localparam CSR_MHARTID  = 12'hF14;

  // Nuclei/riscv-tests 环境中可能出现的平台相关 CSR，先做 dummy 可读写寄存器
  localparam CSR_BFC      = 12'hBFC;

//=================================================================================
// Signal Definition
//=================================================================================
  reg [`XLEN-1:0] stvec;

  reg [`XLEN-1:0] mstatus;
  reg [`XLEN-1:0] medeleg;
  reg [`XLEN-1:0] mie;
  reg [`XLEN-1:0] mtvec;

  reg [`XLEN-1:0] mscratch;
  reg [`XLEN-1:0] mepc;
  reg [`XLEN-1:0] mcause;
  reg [`XLEN-1:0] mtval;

  reg [63:0] cycle_cnt;
  reg [`XLEN-1:0] csr_bfc;

  wire [`XLEN-1:0] cycle_lo;
  wire [`XLEN-1:0] cycle_hi;

  assign cycle_lo = cycle_cnt[`XLEN-1:0];
  assign cycle_hi = {{(`XLEN-32){1'b0}}, cycle_cnt[63:32]};

//=================================================================================
// Function Definition
//=================================================================================
  // 函数名: csr_write_operation
  // 功能: 根据 func3 字段实现标准 CSR 写操作
  // 输入: current_value (寄存器当前值), write_data (待写入数据), func3 (指令功能码)
  // 输出: 寄存器更新后的值
  function [`XLEN-1:0] csr_write_operation;
    input [`XLEN-1:0] current_value;
    input [`XLEN-1:0] write_data;
    input [2      :0] func3;
    begin
      case (func3)
        3'b001, 3'b101: csr_write_operation = write_data;                 // CSRRW/CSRRWI: 直接写
        3'b010, 3'b110: csr_write_operation = current_value | write_data ;// CSRRS/CSRRSI: 置位
        3'b011, 3'b111: csr_write_operation = current_value & ~write_data;// CSRRC/CSRRCI: 清零
        default:        csr_write_operation = current_value;              // 非 CSR 写操作保持
      endcase
    end
  endfunction

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 组合逻辑：CSR 读操作 --------------------------
  assign o_CSR_rdata =  ({`XLEN{(i_CSR_addr == CSR_STVEC)}}    & stvec)
                      | ({`XLEN{(i_CSR_addr == CSR_MSTATUS)}}  & mstatus)
                      | ({`XLEN{(i_CSR_addr == CSR_MEDELEG)}}  & medeleg)
                      | ({`XLEN{(i_CSR_addr == CSR_MIE)}}      & mie)
                      | ({`XLEN{(i_CSR_addr == CSR_MTVEC)}}    & mtvec)
                      | ({`XLEN{(i_CSR_addr == CSR_MSCRATCH)}} & mscratch)
                      | ({`XLEN{(i_CSR_addr == CSR_MEPC)}}     & mepc)
                      | ({`XLEN{(i_CSR_addr == CSR_MCAUSE)}}   & mcause)
                      | ({`XLEN{(i_CSR_addr == CSR_MTVAL)}}    & mtval)
                      | ({`XLEN{(i_CSR_addr == CSR_MCYCLE)}}   & cycle_lo)
                      | ({`XLEN{(i_CSR_addr == CSR_MCYCLEH)}}  & cycle_hi)
                      | ({`XLEN{(i_CSR_addr == CSR_RDCYCLE)}}  & cycle_lo)
                      | ({`XLEN{(i_CSR_addr == CSR_RDCYCLEH)}} & cycle_hi)
                      | ({`XLEN{(i_CSR_addr == CSR_MHARTID)}}  & {`XLEN{1'b0}}) // 单核 hartid 固定为0
                      | ({`XLEN{(i_CSR_addr == CSR_BFC)}}      & csr_bfc);

  assign o_CSR_mepc  = mepc;
  assign o_CSR_mtvec = mtvec;

  // -------------------------- 2. 时序逻辑：复位 & CSR 写操作 --------------------------
  always @(posedge i_CSR_clk or negedge i_CSR_rst_n) begin
    if (!i_CSR_rst_n) begin
      stvec    <= {`XLEN{1'b0}};

      mstatus  <= {`XLEN{1'b0}};
      medeleg  <= {`XLEN{1'b0}};
      mie      <= {`XLEN{1'b0}};
      mtvec    <= {`XLEN{1'b0}};

      mscratch <= {`XLEN{1'b0}};
      mepc     <= {`XLEN{1'b0}};
      mcause   <= {`XLEN{1'b0}};
      mtval    <= {`XLEN{1'b0}};

      cycle_cnt <= 64'd0;
      csr_bfc  <= {`XLEN{1'b0}};
    end 
    else begin
      // 只读周期计数器：每个时钟周期自动 +1
      // 同时作为 cycle/rdcycle(0xC00) 与 mcycle(0xB00) 的返回值。
      cycle_cnt <= cycle_cnt + 64'd1;

      // CSR 写使能有效时，更新对应寄存器
      if (i_CSR_en) begin
        case (i_CSR_addr)
          CSR_STVEC:    stvec    <= csr_write_operation(stvec,    i_CSR_wdata, i_CSR_func3);

          CSR_MSTATUS:  mstatus  <= csr_write_operation(mstatus,  i_CSR_wdata, i_CSR_func3);
          CSR_MEDELEG:  medeleg  <= csr_write_operation(medeleg,  i_CSR_wdata, i_CSR_func3);
          CSR_MIE:      mie      <= csr_write_operation(mie,      i_CSR_wdata, i_CSR_func3);
          CSR_MTVEC:    mtvec    <= csr_write_operation(mtvec,    i_CSR_wdata, i_CSR_func3);

          CSR_MSCRATCH: mscratch <= csr_write_operation(mscratch, i_CSR_wdata, i_CSR_func3);
          CSR_MEPC:     mepc     <= csr_write_operation(mepc,     i_CSR_wdata, i_CSR_func3);
          CSR_MCAUSE:   mcause   <= csr_write_operation(mcause,   i_CSR_wdata, i_CSR_func3);
          CSR_MTVAL:    mtval    <= csr_write_operation(mtval,    i_CSR_wdata, i_CSR_func3);

          CSR_BFC:      csr_bfc  <= csr_write_operation(csr_bfc,  i_CSR_wdata, i_CSR_func3);

          // 只读 CSR：cycle/mcycle/mhartid 不允许写
          CSR_MCYCLE:   ;
          CSR_MCYCLEH:  ;
          CSR_RDCYCLE:  ;
          CSR_RDCYCLEH: ;
          CSR_MHARTID:  ;

          default:      ;
        endcase
      end
    end
  end

endmodule
