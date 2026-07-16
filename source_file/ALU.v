//////////////////////////////////////////////////////////////////////////////////
// Module Name  : ALU
// Engineer     : xjs 
// Date         : 2026.06.27
// Version      : 2.1
// Description  : RISC-V integer arithmetic logic unit with optional M extension.
//                The module keeps the original top-level interface, replaces the
//                final wide mask-or result tree with a case-based result mux, and
//                keeps the shared adder structure for ADD/SUB/SLT/SLTU.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module ALU(
  input  wire              i_ALU_clk,
  input  wire              i_ALU_rst_n,
  input  wire              i_ALU_out_stall,
  input  wire [4:0]        i_ALU_ctl,
  input  wire [`XLEN-1:0]  i_ALU_src1,
  input  wire [`XLEN-1:0]  i_ALU_src2,
  output wire [`XLEN-1:0]  o_ALU_result,
  output wire              o_ALU_busy
);

//------------------------------------------------------------------------------
// parameter define
//------------------------------------------------------------------------------
  localparam [`XLEN-1:0] ZERO_DATA = {`XLEN{1'b0}};

//------------------------------------------------------------------------------
// reg & wire
//------------------------------------------------------------------------------
  wire                    alu_is_add;
  wire                    alu_is_sub;
  wire                    alu_is_sll;
  wire                    alu_is_slt;
  wire                    alu_is_sltu;
  wire                    alu_is_xor;
  wire                    alu_is_srl;
  wire                    alu_is_sra;
  wire                    alu_is_or;
  wire                    alu_is_and;

`ifdef CPU_IS_RV64I
  wire                    alu_is_addw;
  wire                    alu_is_subw;
  wire                    alu_is_sllw;
  wire                    alu_is_srlw;
  wire                    alu_is_sraw;
`endif

`ifdef CPU_HAS_M_EXT
  wire                    alu_is_mul;
  wire                    alu_is_mulh;
  wire                    alu_is_mulhsu;
  wire                    alu_is_mulhu;
  wire                    alu_is_div;
  wire                    alu_is_divu;
  wire                    alu_is_rem;
  wire                    alu_is_remu;
`endif

`ifdef CPU_IS_RV64M
  wire                    alu_is_mulw;
  wire                    alu_is_divw;
  wire                    alu_is_divuw;
  wire                    alu_is_remw;
  wire                    alu_is_remuw;
`endif

`ifdef CPU_HAS_M_EXT
  wire                    alu_is_mdu_op;
  wire                    mdu_start;
  wire                    mdu_busy;
  wire                    mdu_valid;
  wire [`XLEN-1:0]        mdu_result;
`endif

  wire                    add_sub_sel;
  wire [`XLEN-1:0]        add_src2_mux;
  wire [`XLEN:0]          add_full;
  wire [`XLEN-1:0]        add_result;

  wire [`SHF_WID-1:0]     shift_amount;
  wire [`XLEN-1:0]        sll_result;
  wire [`XLEN-1:0]        srl_result;
  wire [`XLEN-1:0]        sra_result;

  wire                    src1_sign;
  wire                    src2_sign;
  wire                    sub_result_sign;
  wire                    slt_result_bit;
  wire                    sltu_result_bit;

`ifdef CPU_IS_RV64I
  wire                    addw_subw_sel;
  wire [31:0]             src1_low32;
  wire [31:0]             src2_low32;
  wire [31:0]             addw_src2_mux;
  wire [32:0]             addw_full;
  wire [31:0]             addw_result;
  wire [4:0]              shift_amount_w;
  wire [31:0]             sllw_result_raw;
  wire [31:0]             srlw_result_raw;
  wire [31:0]             sraw_result_raw;
  wire [`XLEN-1:0]        addw_result_sext;
  wire [`XLEN-1:0]        subw_result_sext;
  wire [`XLEN-1:0]        sllw_result_sext;
  wire [`XLEN-1:0]        srlw_result_sext;
  wire [`XLEN-1:0]        sraw_result_sext;
`endif

  reg  [`XLEN-1:0]        alu_result_mux;

//------------------------------------------------------------------------------
// logic
//------------------------------------------------------------------------------
  assign alu_is_add  = (i_ALU_ctl == `ALU_ADD);
  assign alu_is_sub  = (i_ALU_ctl == `ALU_SUB);
  assign alu_is_sll  = (i_ALU_ctl == `ALU_SLL);
  assign alu_is_slt  = (i_ALU_ctl == `ALU_SLT);
  assign alu_is_sltu = (i_ALU_ctl == `ALU_SLTU);
  assign alu_is_xor  = (i_ALU_ctl == `ALU_XOR);
  assign alu_is_srl  = (i_ALU_ctl == `ALU_SRL);
  assign alu_is_sra  = (i_ALU_ctl == `ALU_SRA);
  assign alu_is_or   = (i_ALU_ctl == `ALU_OR);
  assign alu_is_and  = (i_ALU_ctl == `ALU_AND);

`ifdef CPU_IS_RV64I
  assign alu_is_addw = (i_ALU_ctl == `ALU_ADDW);
  assign alu_is_subw = (i_ALU_ctl == `ALU_SUBW);
  assign alu_is_sllw = (i_ALU_ctl == `ALU_SLLW);
  assign alu_is_srlw = (i_ALU_ctl == `ALU_SRLW);
  assign alu_is_sraw = (i_ALU_ctl == `ALU_SRAW);
`endif

`ifdef CPU_HAS_M_EXT
  assign alu_is_mul    = (i_ALU_ctl == `ALU_MUL);
  assign alu_is_mulh   = (i_ALU_ctl == `ALU_MULH);
  assign alu_is_mulhsu = (i_ALU_ctl == `ALU_MULHSU);
  assign alu_is_mulhu  = (i_ALU_ctl == `ALU_MULHU);
  assign alu_is_div    = (i_ALU_ctl == `ALU_DIV);
  assign alu_is_divu   = (i_ALU_ctl == `ALU_DIVU);
  assign alu_is_rem    = (i_ALU_ctl == `ALU_REM);
  assign alu_is_remu   = (i_ALU_ctl == `ALU_REMU);
`endif

`ifdef CPU_IS_RV64M
  assign alu_is_mulw  = (i_ALU_ctl == `ALU_MULW);
  assign alu_is_divw  = (i_ALU_ctl == `ALU_DIVW);
  assign alu_is_divuw = (i_ALU_ctl == `ALU_DIVUW);
  assign alu_is_remw  = (i_ALU_ctl == `ALU_REMW);
  assign alu_is_remuw = (i_ALU_ctl == `ALU_REMUW);
`endif

`ifdef CPU_HAS_M_EXT
  assign alu_is_mdu_op = alu_is_mul    || alu_is_mulh  || alu_is_mulhsu || alu_is_mulhu ||
                         alu_is_div    || alu_is_divu  || alu_is_rem    || alu_is_remu
`ifdef CPU_IS_RV64M
                         || alu_is_mulw || alu_is_divw || alu_is_divuw  || alu_is_remw || alu_is_remuw
`endif
                         ;
  assign mdu_start     = alu_is_mdu_op && !mdu_busy && !mdu_valid;
  assign o_ALU_busy    = alu_is_mdu_op && !mdu_valid;
`else
  assign o_ALU_busy    = 1'b0;
`endif

  assign add_sub_sel     = alu_is_sub || alu_is_slt || alu_is_sltu;
  assign add_src2_mux    = add_sub_sel ? ~i_ALU_src2 : i_ALU_src2;
  assign add_full        = {1'b0, i_ALU_src1} + {1'b0, add_src2_mux} + {{`XLEN{1'b0}}, add_sub_sel};
  assign add_result      = add_full[`XLEN-1:0];

  assign shift_amount    = i_ALU_src2[`SHF_WID-1:0];
  assign sll_result      = i_ALU_src1 << shift_amount;
  assign srl_result      = i_ALU_src1 >> shift_amount;
  assign sra_result      = $signed(i_ALU_src1) >>> shift_amount;

  assign src1_sign       = i_ALU_src1[`XLEN-1];
  assign src2_sign       = i_ALU_src2[`XLEN-1];
  assign sub_result_sign = add_result[`XLEN-1];
  assign slt_result_bit  = (src1_sign ^ src2_sign) ? src1_sign : sub_result_sign;
  assign sltu_result_bit = ~add_full[`XLEN];

`ifdef CPU_IS_RV64I
  assign addw_subw_sel    = alu_is_subw;
  assign src1_low32       = i_ALU_src1[31:0];
  assign src2_low32       = i_ALU_src2[31:0];
  assign addw_src2_mux    = addw_subw_sel ? ~src2_low32 : src2_low32;
  assign addw_full        = {1'b0, src1_low32} + {1'b0, addw_src2_mux} + {32'd0, addw_subw_sel};
  assign addw_result      = addw_full[31:0];
  assign shift_amount_w   = i_ALU_src2[4:0];
  assign sllw_result_raw  = src1_low32 << shift_amount_w;
  assign srlw_result_raw  = src1_low32 >> shift_amount_w;
  assign sraw_result_raw  = $signed(src1_low32) >>> shift_amount_w;
  assign addw_result_sext = {{32{addw_result[31]}}, addw_result};
  assign subw_result_sext = {{32{addw_result[31]}}, addw_result};
  assign sllw_result_sext = {{32{sllw_result_raw[31]}}, sllw_result_raw};
  assign srlw_result_sext = {{32{srlw_result_raw[31]}}, srlw_result_raw};
  assign sraw_result_sext = {{32{sraw_result_raw[31]}}, sraw_result_raw};
`endif

  always @(*) begin
    case (i_ALU_ctl)
      `ALU_ADD  : alu_result_mux = add_result;
      `ALU_SUB  : alu_result_mux = add_result;
      `ALU_SLL  : alu_result_mux = sll_result;
      `ALU_SLT  : alu_result_mux = {{`XLEN-1{1'b0}}, slt_result_bit};
      `ALU_SLTU : alu_result_mux = {{`XLEN-1{1'b0}}, sltu_result_bit};
      `ALU_XOR  : alu_result_mux = i_ALU_src1 ^ i_ALU_src2;
      `ALU_SRL  : alu_result_mux = srl_result;
      `ALU_SRA  : alu_result_mux = sra_result;
      `ALU_OR   : alu_result_mux = i_ALU_src1 | i_ALU_src2;
      `ALU_AND  : alu_result_mux = i_ALU_src1 & i_ALU_src2;
`ifdef CPU_IS_RV64I
      `ALU_ADDW : alu_result_mux = addw_result_sext;
      `ALU_SUBW : alu_result_mux = subw_result_sext;
      `ALU_SLLW : alu_result_mux = sllw_result_sext;
      `ALU_SRLW : alu_result_mux = srlw_result_sext;
      `ALU_SRAW : alu_result_mux = sraw_result_sext;
`endif
`ifdef CPU_HAS_M_EXT
      `ALU_MUL   : alu_result_mux = mdu_result;
      `ALU_MULH  : alu_result_mux = mdu_result;
      `ALU_MULHSU: alu_result_mux = mdu_result;
      `ALU_MULHU : alu_result_mux = mdu_result;
      `ALU_DIV   : alu_result_mux = mdu_result;
      `ALU_DIVU  : alu_result_mux = mdu_result;
      `ALU_REM   : alu_result_mux = mdu_result;
      `ALU_REMU  : alu_result_mux = mdu_result;
`endif
`ifdef CPU_IS_RV64M
      `ALU_MULW  : alu_result_mux = mdu_result;
      `ALU_DIVW  : alu_result_mux = mdu_result;
      `ALU_DIVUW : alu_result_mux = mdu_result;
      `ALU_REMW  : alu_result_mux = mdu_result;
      `ALU_REMUW : alu_result_mux = mdu_result;
`endif
      default    : alu_result_mux = ZERO_DATA;
    endcase
  end

  assign o_ALU_result = alu_result_mux;

//------------------------------------------------------------------------------
// module
//------------------------------------------------------------------------------
`ifdef CPU_HAS_M_EXT
  MDU MDU_u0(
    .i_MDU_clk       (i_ALU_clk),
    .i_MDU_rst_n     (i_ALU_rst_n),
    .i_MDU_start     (mdu_start),
    .i_MDU_out_stall (i_ALU_out_stall),
    .i_MDU_op        (i_ALU_ctl),
    .i_MDU_src1      (i_ALU_src1),
    .i_MDU_src2      (i_ALU_src2),
    .o_MDU_result    (mdu_result),
    .o_MDU_busy      (mdu_busy),
    .o_MDU_valid     (mdu_valid)
  );
`endif

endmodule
