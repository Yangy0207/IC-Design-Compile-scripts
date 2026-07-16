//////////////////////////////////////////////////////////////////////////////////
// Module Name : LDU
// Engineer    : 
// Date        : 2026.04.25
// Version     : 1.2
// Description : RISC-V RV32I/RV64I 自适应读数据处理单元
//               功能：1. 根据访存类型和地址低位截取 D-Cache 数据
//                     2. 自动适配 RV32/RV64 指令集（RV64新增LWU/LD）
//                     3. 支持符号扩展和零扩展
//               修改：只保留实际使用的地址低位端口，避免地址高位未使用告警。
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module LDU(
  // --- 输入信号 ---
  input  wire [2:0]           i_mem_type,     // 访存指令类型（func3）
`ifdef XLEN_IS_64
  input  wire [2:0]           i_mem_addr_lsb, // RV64 访存地址低 3 位
`else
  input  wire [1:0]           i_mem_addr_lsb, // RV32 访存地址低 2 位
`endif
  input  wire [`XLEN-1:0]     i_cache_data,   // D-Cache 吐出的原始对齐块数据

  // --- 输出信号 ---
  output reg  [`XLEN-1:0]     o_load_data     // 扩展格式化后的数据
);

//=================================================================================
// Signal Definition
//=================================================================================
  // 数据右移对齐：利用右移将目标数据拉回最低位，抽取稳健
  wire [`XLEN-1:0] shifted_data = i_cache_data >> {i_mem_addr_lsb, 3'b000};

  // 不同宽度数据截取
  wire [7:0]  byte_data = shifted_data[7:0];
  wire [15:0] half_data = shifted_data[15:0];
  wire [31:0] word_data = shifted_data[31:0];

//=================================================================================
// Logical
//=================================================================================
  always @(*) begin
    case (i_mem_type)
      `F3_LB : o_load_data = {{`XLEN-8{byte_data[7]}}, byte_data};
      `F3_LBU: o_load_data = {{`XLEN-8{1'b0}}, byte_data};
      `F3_LH : o_load_data = {{`XLEN-16{half_data[15]}}, half_data};
      `F3_LHU: o_load_data = {{`XLEN-16{1'b0}}, half_data};
      `F3_LW : begin
        `ifdef XLEN_IS_64
          o_load_data = {{32{word_data[31]}}, word_data};
        `else
          o_load_data = word_data;
        `endif
      end
      `ifdef XLEN_IS_64
      `F3_LWU: o_load_data = {{32{1'b0}}, word_data};
      `F3_LD : o_load_data = i_cache_data;
      `endif
      default: o_load_data = i_cache_data;
    endcase
  end

endmodule
