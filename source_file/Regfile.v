//////////////////////////////////////////////////////////////////////////////////
// name        : Regfile
// engineer    : xjs / ChatGPT
// date        : 2026.06.29
// version     : v1.8 explicit async-read + EX/MEM live read ports
// description : RISC-V general purpose register file.
//               - ID/EX/MEM read ports are pure continuous assignments.
//               - Same-cycle WB bypass is explicit on every read port.
//               - x0 is hardwired to zero.
//
// Why:
//   The previous function-based async read port can stay stale in some simulators
//   because the function body references data_buff[addr]. The latest L_test log showed:
//
//     x5=0x00fff014
//     EXMEM_rs2_addr=x5
//     Regfile_mem_rs2_data=0x00000000
//
//   Therefore the port existed, but the read output did not follow data_buff[5].
//   This version removes the read function and uses explicit assign expressions.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module Regfile(
  input  wire             i_Regfile_clk,
  input  wire             i_Regfile_rst_n,

  // ID-stage read ports
  input  wire [      4:0] i_Regfile_rs1_addr,
  input  wire [      4:0] i_Regfile_rs2_addr,
  output wire [`XLEN-1:0] o_Regfile_rs1_data,
  output wire [`XLEN-1:0] o_Regfile_rs2_data,

  // EX-stage live read ports
  input  wire [      4:0] i_Regfile_ex_rs1_addr,
  input  wire [      4:0] i_Regfile_ex_rs2_addr,
  output wire [`XLEN-1:0] o_Regfile_ex_rs1_data,
  output wire [`XLEN-1:0] o_Regfile_ex_rs2_data,

  // MEM-stage live read port for store data
  input  wire [      4:0] i_Regfile_mem_rs2_addr,
  output wire [`XLEN-1:0] o_Regfile_mem_rs2_data,

  // WB write port
  input  wire             i_Regfile_rd_en,
  input  wire [      4:0] i_Regfile_rd_addr,
  input  wire [`XLEN-1:0] i_Regfile_rd_data
);

  localparam REG_NUM = 32;

  integer i;
  reg [`XLEN-1:0] data_buff [0:REG_NUM-1];

  wire rd_write_valid;

  assign rd_write_valid = i_Regfile_rd_en && (i_Regfile_rd_addr != 5'd0);

  assign o_Regfile_rs1_data =
      (i_Regfile_rs1_addr == 5'd0) ? `XLEN'd0 :
      ((rd_write_valid && (i_Regfile_rs1_addr == i_Regfile_rd_addr)) ? i_Regfile_rd_data :
                                                                        data_buff[i_Regfile_rs1_addr]);

  assign o_Regfile_rs2_data =
      (i_Regfile_rs2_addr == 5'd0) ? `XLEN'd0 :
      ((rd_write_valid && (i_Regfile_rs2_addr == i_Regfile_rd_addr)) ? i_Regfile_rd_data :
                                                                        data_buff[i_Regfile_rs2_addr]);

  assign o_Regfile_ex_rs1_data =
      (i_Regfile_ex_rs1_addr == 5'd0) ? `XLEN'd0 :
      ((rd_write_valid && (i_Regfile_ex_rs1_addr == i_Regfile_rd_addr)) ? i_Regfile_rd_data :
                                                                           data_buff[i_Regfile_ex_rs1_addr]);

  assign o_Regfile_ex_rs2_data =
      (i_Regfile_ex_rs2_addr == 5'd0) ? `XLEN'd0 :
      ((rd_write_valid && (i_Regfile_ex_rs2_addr == i_Regfile_rd_addr)) ? i_Regfile_rd_data :
                                                                           data_buff[i_Regfile_ex_rs2_addr]);

  assign o_Regfile_mem_rs2_data =
      (i_Regfile_mem_rs2_addr == 5'd0) ? `XLEN'd0 :
      ((rd_write_valid && (i_Regfile_mem_rs2_addr == i_Regfile_rd_addr)) ? i_Regfile_rd_data :
                                                                            data_buff[i_Regfile_mem_rs2_addr]);

  always @(posedge i_Regfile_clk or negedge i_Regfile_rst_n) begin
    if (!i_Regfile_rst_n) begin
      for (i = 0; i < REG_NUM; i = i + 1) begin
        data_buff[i] <= `XLEN'd0;
      end
    end else begin
      data_buff[0] <= `XLEN'd0;
      if (rd_write_valid) begin
        data_buff[i_Regfile_rd_addr] <= i_Regfile_rd_data;
      end
    end
  end

endmodule
