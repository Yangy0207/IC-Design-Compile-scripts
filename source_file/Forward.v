//////////////////////////////////////////////////////////////////////////////////
// name        : Forward
// engineer    : xjs / ChatGPT
// date        : 2026.06.29
// version     : v1.3.0 load-forward-block
// description : Forwarding unit for the five-stage RISC-V pipeline.
//               EX/MEM forwarding is disabled when EX/MEM is a load instruction,
//               because EXMEM_alu_result is only the load address, not load data.
//               This prevents BJU branch comparison from using a load address
//               instead of the real loaded value in CoreMark mixed sequences.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module Forward(
  input  wire [4:0] i_Forward_id_ex_rs1_addr,
  input  wire [4:0] i_Forward_id_ex_rs2_addr,

  input  wire [4:0] i_Forward_ex_mem_rs2_addr,
  input  wire [4:0] i_Forward_ex_mem_rd_addr,
  input  wire       i_Forward_ex_mem_wb_en,
  input  wire       i_Forward_ex_mem_wb_L,

  input  wire [4:0] i_Forward_mem_wb_rd_addr,
  input  wire       i_Forward_mem_wb_wb_en,

  output wire [1:0] o_Forward_forwardA,
  output wire [1:0] o_Forward_forwardB,
  output wire       o_Forward_forwardC
);

/******************************/
/* reg & wire                 */
/******************************/
  wire exmem_rd_nonzero;
  wire memwb_rd_nonzero;

  wire exmem_can_forward;
  wire memwb_can_forward;

  wire exmem_rs1_match;
  wire exmem_rs2_match;
  wire memwb_rs1_match;
  wire memwb_rs2_match;
  wire memwb_store_match;

  wire forward_a_exmem;
  wire forward_a_memwb;
  wire forward_b_exmem;
  wire forward_b_memwb;

/******************************/
/* logic                      */
/******************************/
  assign exmem_rd_nonzero = |i_Forward_ex_mem_rd_addr;
  assign memwb_rd_nonzero = |i_Forward_mem_wb_rd_addr;

  // EX/MEM can forward only ALU/CSR/JAL result.
  // For load, EXMEM_alu_result is memory address, so it must not be forwarded
  // to ALU or BJU operands. The loaded value is available through WB_rd_data
  // after MEM/WB.
  assign exmem_can_forward = i_Forward_ex_mem_wb_en &&
                             exmem_rd_nonzero &&
                             !i_Forward_ex_mem_wb_L;

  assign memwb_can_forward = i_Forward_mem_wb_wb_en &&
                             memwb_rd_nonzero;

  assign exmem_rs1_match   = i_Forward_ex_mem_rd_addr == i_Forward_id_ex_rs1_addr;
  assign exmem_rs2_match   = i_Forward_ex_mem_rd_addr == i_Forward_id_ex_rs2_addr;
  assign memwb_rs1_match   = i_Forward_mem_wb_rd_addr == i_Forward_id_ex_rs1_addr;
  assign memwb_rs2_match   = i_Forward_mem_wb_rd_addr == i_Forward_id_ex_rs2_addr;
  assign memwb_store_match = i_Forward_mem_wb_rd_addr == i_Forward_ex_mem_rs2_addr;

  assign forward_a_exmem = exmem_can_forward && exmem_rs1_match;
  assign forward_a_memwb = memwb_can_forward && memwb_rs1_match;
  assign forward_b_exmem = exmem_can_forward && exmem_rs2_match;
  assign forward_b_memwb = memwb_can_forward && memwb_rs2_match;

  assign o_Forward_forwardA = forward_a_exmem ? 2'b01 :
                              forward_a_memwb ? 2'b10 :
                                                2'b00;

  assign o_Forward_forwardB = forward_b_exmem ? 2'b01 :
                              forward_b_memwb ? 2'b10 :
                                                2'b00;

  assign o_Forward_forwardC = memwb_can_forward && memwb_store_match;

endmodule
