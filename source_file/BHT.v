//////////////////////////////////////////////////////////////////////////////////
// Module Name : BHT
// Engineer    : xzk
// Date        : 2026.04.19
// Version     : 1.0.1 (Fixed Lint Warning by Renaming)
// Description : RISC-V RV32I 分支历史表 (Branch History Table)
//               实现：2位饱和计数器 (2-bit Saturating Counter)
//               功能：基于 PC 索引进行分支跳转预测
//               修改：将 state 重命名为 bht_counters 以避免 Lint 误判为 FSM
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module BHT(
  input  wire                       i_BHT_clk         , // 时钟信号
  input  wire                       i_BHT_rst_n       , // 异步复位信号 (低电平有效)
  input  wire [`BHT_PC_WIDTH - 1:0] i_BHT_if_pc       , // IF 阶段 PC (低 `BHT_PC_WIDTH` 位，用于索引)
  input  wire                       i_BHT_update_en   , // BHT 更新使能信号 (来自 EX 阶段)
  input  wire                       i_BHT_branch_taken, // EX 阶段实际分支结果 (1:跳转, 0:不跳转)
  input  wire [`BHT_PC_WIDTH - 1:0] i_BHT_ex_pc       , // EX 阶段 PC (用于更新对应表项)
  output wire                       o_BHT_predict_taken // 预测结果输出 (1:预测跳转, 0:预测不跳转)
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 2位饱和计数器状态编码（明确命名，消除工具误判）
  localparam [1:0] STRONG_NOT_TAKEN = 2'b00; // 强不跳转
  localparam [1:0] WEAK_NOT_TAKEN   = 2'b01; // 弱不跳转
  localparam [1:0] WEAK_TAKEN       = 2'b10; // 弱跳转
  localparam [1:0] STRONG_TAKEN     = 2'b11; // 强跳转

  // 注：关键参数来自 `defines.v`
  // `BHT_PC_WIDTH : 索引位宽 (默认 6)
  // `BHT_SIZE     : 表项深度 (默认 64, 即 2^6)

//=================================================================================
// Signal Definition
//=================================================================================
  // BHT 存储阵列：64个 2位饱和计数器
  reg [1:0] bht_counters [0:`BHT_SIZE-1]; 
  
  // 计数器状态拆分信号（组合/时序分离）
  wire [1:0] curr_counter_val; // 当前计数器值（组合读取）
  reg  [1:0] next_counter_val; // 下一计数器值（组合计算）
  
  integer i; // 复位循环变量

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 0. 当前计数器值读取 --------------------------
  assign curr_counter_val = bht_counters[i_BHT_ex_pc];

  // -------------------------- 1. 组合逻辑：仅计算下一计数器值（无寄存器更新） --------------------------
  always @(*) begin
    // 默认保持当前值，避免锁存器
    next_counter_val = curr_counter_val;

    // 仅当更新使能有效时，计算新值
    if (i_BHT_update_en) begin
      if (i_BHT_branch_taken) begin
        // 实际跳转：计数器 +1，饱和到强跳转
        case (curr_counter_val)
          STRONG_NOT_TAKEN: next_counter_val = WEAK_NOT_TAKEN;
          WEAK_NOT_TAKEN:   next_counter_val = WEAK_TAKEN;
          WEAK_TAKEN:       next_counter_val = STRONG_TAKEN;
          STRONG_TAKEN:     next_counter_val = STRONG_TAKEN;
          default:          next_counter_val = STRONG_NOT_TAKEN;
        endcase
      end else begin
        // 实际不跳转：计数器 -1，饱和到强不跳转
        case (curr_counter_val)
          STRONG_NOT_TAKEN: next_counter_val = STRONG_NOT_TAKEN;
          WEAK_NOT_TAKEN:   next_counter_val = STRONG_NOT_TAKEN;
          WEAK_TAKEN:       next_counter_val = WEAK_NOT_TAKEN;
          STRONG_TAKEN:     next_counter_val = WEAK_TAKEN;
          default:          next_counter_val = STRONG_NOT_TAKEN;
        endcase
      end
    end
  end

  // -------------------------- 2. 时序逻辑：仅负责复位 & 寄存器更新（无组合计算） --------------------------
  always @(posedge i_BHT_clk or negedge i_BHT_rst_n) begin
    if (!i_BHT_rst_n) begin
      // 异步复位：将所有表项初始化为 "强不跳转"
      for (i = 0; i < `BHT_SIZE; i = i + 1) begin
        bht_counters[i] <= STRONG_NOT_TAKEN;
      end
    end 
    else if (i_BHT_update_en) begin
      // 仅更新对应PC索引的计数器，值来自组合逻辑预计算的next_counter_val
      bht_counters[i_BHT_ex_pc] <= next_counter_val;
    end
  end

  // -------------------------- 3. 组合逻辑：预测输出 --------------------------
  // 预测逻辑：最高位为1则预测跳转（10/11），为0则预测不跳转（00/01）
  assign o_BHT_predict_taken = bht_counters[i_BHT_if_pc][1];

//=================================================================================
// State Machine
//=================================================================================
  // (本模块为饱和计数器阵列，无独立FSM)

//=================================================================================
// Module Instantiation
//=================================================================================
  // (本模块为底层存储单元，无需例化其他子模块)

endmodule
