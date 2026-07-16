//////////////////////////////////////////////////////////////////////////////////
// Module Name : EXMEM
// Engineer    : xjs
// Date        : 2026.04.11
// Version     : 1.5
// Description : RISC-V RV32I/RV64I 流水线 EX/MEM 阶段寄存器
//               功能：1. 将 EX 阶段的控制信号和数据信号打一拍传入 MEM 阶段
//                     2. 支持流水线冻结 (Stall)，由 Cache Miss 触发
//                     3. 支持流水线气泡冲刷 (Flush)
//               修改：只传递 MEM/WB 与 Forward 真正需要的指令字段，避免整条指令部分 bit 未使用告警。
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module EXMEM(
  // 时钟与复位信号
  input  wire                  i_EXMEM_clk        , // 时钟信号
  input  wire                  i_EXMEM_rst_n      , // 异步复位信号 (低电平有效)
   
  // 流水线控制信号 
  input  wire                  i_EXMEM_stall      , // 流水线冻结信号 (1:保持当前状态, 0:正常执行)
  input  wire                  i_EXMEM_flush      , // 流水线气泡冲刷信号 (1:插入气泡, 0:正常执行)
  
  // 输入控制信号 (来自 EX 阶段)
  input  wire                  i_EXMEM_wb_en      , // 写回使能信号 (来自 EX)
  input  wire                  i_EXMEM_wb_L       , // 写回源选择信号 (来自 EX)
  input  wire                  i_EXMEM_mem_ren    , // 内存读使能信号 (来自 EX)
  input  wire                  i_EXMEM_mem_wen    , // 内存写使能信号 (来自 EX)
  input  wire [2            :0] i_EXMEM_mem_type  , // 内存访问类型信号 (来自 EX)
  
  // 输入数据信号 (来自 EX 阶段)
  input  wire [4            :0] i_EXMEM_rd_addr   , // 目的寄存器地址 inst[11:7]
  input  wire [4            :0] i_EXMEM_rs2_addr  , // 源寄存器 2 地址 inst[24:20]
  input  wire [`XLEN-1      :0] i_EXMEM_alu_result, // ALU 运算结果 (来自 EX)
  input  wire [`XLEN-1      :0] i_EXMEM_rs2_data  , // 源寄存器 2 数据 (来自 EX)
  
  // 输出控制信号 (发往 MEM 阶段)
  output reg                    o_EXMEM_wb_en     , // 写回使能信号 (发往 MEM)
  output reg                    o_EXMEM_wb_L      , // 写回源选择信号 (发往 MEM)
  output reg                    o_EXMEM_mem_ren   , // 内存读使能信号 (发往 MEM)
  output reg                    o_EXMEM_mem_wen   , // 内存写使能信号 (发往 MEM)
  output reg  [2            :0] o_EXMEM_mem_type  , // 内存访问类型信号 (发往 MEM)
  
  // 输出数据信号 (发往 MEM 阶段)
  output reg  [4            :0] o_EXMEM_rd_addr   , // 目的寄存器地址
  output reg  [4            :0] o_EXMEM_rs2_addr  , // 源寄存器 2 地址
  output reg  [`XLEN-1      :0] o_EXMEM_alu_result, // ALU 运算结果 (发往 MEM)
  output reg  [`XLEN-1      :0] o_EXMEM_rs2_data    // 源寄存器 2 数据 (发往 MEM)
);

//=================================================================================
// Logical
//=================================================================================
  // 优先级：复位 > Flush (冲刷气泡) > Stall (冻结) > 正常打拍
  always @(posedge i_EXMEM_clk or negedge i_EXMEM_rst_n) begin
    if (!i_EXMEM_rst_n) begin
      o_EXMEM_wb_en      <= 1'b0;
      o_EXMEM_wb_L       <= 1'b0;
      o_EXMEM_mem_ren    <= 1'b0;
      o_EXMEM_mem_wen    <= 1'b0;
      o_EXMEM_mem_type   <= 3'd0;
      o_EXMEM_rd_addr    <= 5'd0;
      o_EXMEM_rs2_addr   <= 5'd0;
      o_EXMEM_alu_result <= {`XLEN{1'b0}};
      o_EXMEM_rs2_data   <= {`XLEN{1'b0}};
    end else if (i_EXMEM_flush) begin
      o_EXMEM_wb_en      <= 1'b0;
      o_EXMEM_wb_L       <= 1'b0;
      o_EXMEM_mem_ren    <= 1'b0;
      o_EXMEM_mem_wen    <= 1'b0;
      o_EXMEM_mem_type   <= 3'd0;
      o_EXMEM_rd_addr    <= 5'd0;
      o_EXMEM_rs2_addr   <= 5'd0;
      o_EXMEM_alu_result <= {`XLEN{1'b0}};
      o_EXMEM_rs2_data   <= {`XLEN{1'b0}};
    end else if (!i_EXMEM_stall) begin
      o_EXMEM_wb_en      <= i_EXMEM_wb_en;
      o_EXMEM_wb_L       <= i_EXMEM_wb_L;
      o_EXMEM_mem_ren    <= i_EXMEM_mem_ren;
      o_EXMEM_mem_wen    <= i_EXMEM_mem_wen;
      o_EXMEM_mem_type   <= i_EXMEM_mem_type;
      o_EXMEM_rd_addr    <= i_EXMEM_rd_addr;
      o_EXMEM_rs2_addr   <= i_EXMEM_rs2_addr;
      o_EXMEM_alu_result <= i_EXMEM_alu_result;
      o_EXMEM_rs2_data   <= i_EXMEM_rs2_data;
    end
  end

endmodule
