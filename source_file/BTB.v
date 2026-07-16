//////////////////////////////////////////////////////////////////////////////////
// Module Name : BTB
// Engineer    : xjs
// Date        : 2026.04.24
// Version     : 1.2
// Description : RISC-V RV32/RV64 自适应分支目标缓冲 (Branch Target Buffer)
//               BTB 接口直接接收去掉低 2 位后的 PC[PC_SIZE-1:2]，
//               避免模块端口包含永远不用的字节偏移位。
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module BTB(
    input  wire                       i_BTB_clk         , // 时钟信号
    input  wire                       i_BTB_rst_n       , // 异步复位信号 (低电平有效)
    input  wire [`PC_SIZE - 1     :2] i_BTB_if_PC       , // IF 阶段 PC 去掉低 2 位后的地址
    input  wire [`PC_SIZE - 1     :2] i_BTB_ex_PC       , // EX 阶段 PC 去掉低 2 位后的地址
    input  wire [`PC_SIZE - 1     :0] i_Branch_PC       , // EX 阶段实际跳转目标地址
    input  wire                       i_BTB_branch_taken, // EX 阶段实际跳转结果
    output wire [`PC_SIZE - 1     :0] o_BTB_PC          , // 预测的跳转目标地址
    output wire                       o_BTB_valid         // BTB 表项有效且 tag 命中
);

//=================================================================================
// Signal Definition
//=================================================================================
  // 输入 PC 已经去掉低 2 位，索引仍对应原始 PC[BTB_PC_WIDTH+1:2]。
  wire [`BTB_PC_WIDTH-1:0] if_index;
  wire [`BTB_PC_WIDTH-1:0] ex_index;

  // tag 保存 index 以上的 PC 高位，避免不同 PC 低位相同造成 BTB 别名误命中。
  localparam TAG_WIDTH = `PC_SIZE - `BTB_PC_WIDTH - 2;
  wire [TAG_WIDTH-1:0] if_tag;
  wire [TAG_WIDTH-1:0] ex_tag;

  reg [`PC_SIZE - 1:0] BTB   [0:`BTB_SIZE-1]; // 目标地址表
  reg [TAG_WIDTH-1:0]  Tag   [0:`BTB_SIZE-1]; // tag 表
  reg                  Valid [0:`BTB_SIZE-1]; // 有效位表

  integer i;

//=================================================================================
// Logical
//=================================================================================
  assign if_index = i_BTB_if_PC[`BTB_PC_WIDTH + 1 : 2];
  assign ex_index = i_BTB_ex_PC[`BTB_PC_WIDTH + 1 : 2];
  assign if_tag   = i_BTB_if_PC[`PC_SIZE - 1 : `BTB_PC_WIDTH + 2];
  assign ex_tag   = i_BTB_ex_PC[`PC_SIZE - 1 : `BTB_PC_WIDTH + 2];

  assign o_BTB_PC    = BTB[if_index];
  assign o_BTB_valid = Valid[if_index] && (Tag[if_index] == if_tag);

  always @(posedge i_BTB_clk or negedge i_BTB_rst_n) begin
    if (!i_BTB_rst_n) begin
      for (i = 0; i < `BTB_SIZE; i = i + 1) begin
        BTB[i]   <= {`PC_SIZE{1'b0}};
        Tag[i]   <= {TAG_WIDTH{1'b0}};
        Valid[i] <= 1'b0;
      end
    end
    else begin
      if (i_BTB_branch_taken) begin
        BTB[ex_index]   <= i_Branch_PC;
        Tag[ex_index]   <= ex_tag;
        Valid[ex_index] <= 1'b1;
      end
    end
  end

endmodule
