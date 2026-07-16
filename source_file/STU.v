//////////////////////////////////////////////////////////////////////////////////
// Project Name : CK_riscv
// Engineer    : 
// Date        : 2026.04.25
// Version     : 1.4
// Description : RISC-V RV32I/RV64I 自适应写数据处理单元
//               功能：1. 根据访存类型和地址低位生成写掩码
//                     2. 自动适配 RV32/RV64 指令集（RV64新增SD）
//                     3. 对原始未对齐写数据做左移预对齐
//               修改：使用条件编译区分 RV32/RV64 写掩码宽度，消除 Shift overflow lint 告警。
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module STU(
  // --- 输入信号 ---
  input  wire                 i_mem_wen,       // 内存写使能
  input  wire [2         :0]  i_mem_type,      // 内存操作类型（func3）
`ifdef XLEN_IS_64
  input  wire [2         :0]  i_mem_addr_lsb,  // RV64 访存地址低 3 位
`else
  input  wire [1         :0]  i_mem_addr_lsb,  // RV32 访存地址低 2 位
`endif
  input  wire [`XLEN-1   :0]  i_write_data,    // 原始未对齐写数据

  // --- 输出信号 ---
  output wire [`XLEN-1   :0]  o_dcache_data,   // 移位后的对齐数据
  output reg  [`XLEN_MW-1:0]  o_dcache_strb    // 写掩码
);

//=================================================================================
// Logical
//=================================================================================
  // 数据对齐逻辑：按字节偏移量左移
  assign o_dcache_data = i_write_data << {i_mem_addr_lsb, 3'b000};

  // 掩码生成：使用预编译分支裁剪无效位宽，避免 RV32 下分析到 8-bit 掩码分支。
  always @(*) begin
    o_dcache_strb = {`XLEN_MW{1'b0}};

    if (i_mem_wen) begin
      case (i_mem_type)
        `F3_SB: begin
`ifdef XLEN_IS_64
          o_dcache_strb = 8'b0000_0001 << i_mem_addr_lsb;
`else
          o_dcache_strb = 4'b0001 << i_mem_addr_lsb;
`endif
        end

        `F3_SH: begin
`ifdef XLEN_IS_64
          o_dcache_strb = 8'b0000_0011 << i_mem_addr_lsb;
`else
          o_dcache_strb = 4'b0011 << i_mem_addr_lsb;
`endif
        end

        `F3_SW: begin
`ifdef XLEN_IS_64
          o_dcache_strb = 8'b0000_1111 << i_mem_addr_lsb;
`else
          o_dcache_strb = 4'b1111;
`endif
        end

`ifdef XLEN_IS_64
        `F3_SD: begin
          o_dcache_strb = 8'b1111_1111;
        end
`endif

        default: begin
          o_dcache_strb = {`XLEN_MW{1'b0}};
        end
      endcase
    end
  end

endmodule
