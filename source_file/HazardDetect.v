//////////////////////////////////////////////////////////////////////////////////
// Module Name : HazardDetect
// Engineer    : xjs / modified
// Date        : 2026.06.23
// Version     : 2.2 (timing optimized)
// Description : RISC-V Load-Use 冒险检测单元
//               1. 保持原端口不变。
//               2. 预先生成 ex_rd_valid 与 rs match，减少重复比较链。
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module HazardDetect(
  input  wire [4:0] i_HD_id_rs1_addr,
  input  wire [4:0] i_HD_id_rs2_addr,
  input  wire [4:0] i_HD_ex_rd_addr,
  input  wire       i_HD_ex_mem_ren,

  output wire       o_HD_pc_stall,
  output wire       o_HD_ifid_stall,
  output wire       o_HD_idex_flush
);

  wire ex_rd_valid;
  wire rs1_dep;
  wire rs2_dep;
  wire load_use_hazard;

  assign ex_rd_valid = i_HD_ex_mem_ren && (|i_HD_ex_rd_addr);
  assign rs1_dep = (i_HD_ex_rd_addr == i_HD_id_rs1_addr);
  assign rs2_dep = (i_HD_ex_rd_addr == i_HD_id_rs2_addr);
  assign load_use_hazard = ex_rd_valid && (rs1_dep || rs2_dep);

  assign o_HD_pc_stall   = load_use_hazard;
  assign o_HD_ifid_stall = load_use_hazard;
  assign o_HD_idex_flush = load_use_hazard;

endmodule
